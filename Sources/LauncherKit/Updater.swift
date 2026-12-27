import Foundation
import Security

/// Updates the app from GitHub Releases: find a newer version, fetch its .dmg,
/// check it, and hand a ready bundle to the helper that swaps it in after quit.
public struct Updater: Sendable {
    public struct Release: Equatable, Sendable {
        public let version: String, dmg: URL, sha256: String, bytes: Int64
    }

    public let paths: Paths
    public let feed: URL

    public init(paths: Paths, feed: URL? = nil) {
        self.paths = paths
        self.feed = feed ?? Self.developmentFeed ?? URL(string: "https://api.github.com/repos/\(Brand.repository)/releases/latest")!
    }

    /// `LAUNCHER_UPDATE_FEED` points a test build at a local server.
    public static let developmentFeed = ProcessInfo.processInfo.environment["LAUNCHER_UPDATE_FEED"].flatMap(URL.init(string:))

    private var folder: URL { paths.root.appending(path: "update", directoryHint: .isDirectory) }
    public var staged: URL { folder.appending(path: "\(Brand.name).app", directoryHint: .isDirectory) }

    // MARK: Finding

    /// The newest published release, or nil when there is none (or the repository is still private).
    public func latest() async throws -> Release? {
        var request = URLRequest(url: feed, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        let (data, response) = try await session.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return Self.parse(data)
    }

    static func parse(_ data: Data) -> Release? {
        struct Asset: Decodable { let name: String, browser_download_url: URL, digest: String?, size: Int64 }
        struct Body: Decodable { let tag_name: String, draft: Bool?, prerelease: Bool?, assets: [Asset] }
        guard let body = try? JSONDecoder().decode(Body.self, from: data), body.draft != true, body.prerelease != true,
              let asset = body.assets.first(where: { $0.name.hasPrefix(Brand.name) && $0.name.hasSuffix(".dmg") }),
              let digest = asset.digest, digest.hasPrefix("sha256:") else { return nil }
        let version = body.tag_name.hasPrefix("v") ? String(body.tag_name.dropFirst()) : body.tag_name
        return Release(version: version, dmg: asset.browser_download_url, sha256: String(digest.dropFirst(7)), bytes: asset.size)
    }

    public static func isNewer(_ a: String, than b: String) -> Bool {
        func parts(_ s: String) -> [Int] { s.split(separator: ".").map { Int($0.prefix { $0.isNumber }) ?? 0 } }
        let x = parts(a), y = parts(b)
        for i in 0..<max(x.count, y.count) {
            let l = i < x.count ? x[i] : 0, r = i < y.count ? y[i] : 0
            if l != r { return l > r }
        }
        return false
    }

    // MARK: Fetching

    public static func version(of app: URL) -> String? { info(app)?["CFBundleShortVersionString"] as? String }
    private static func info(_ app: URL) -> [String: Any]? { NSDictionary(contentsOf: app.appending(path: "Contents/Info.plist")) as? [String: Any] }

    /// A bundle prepared earlier that is still newer than the running app.
    public func readyVersion(current: String) -> String? {
        guard let v = Self.version(of: staged), Self.isNewer(v, than: current) else { return nil }
        return v
    }

    public func fetch(_ release: Release, replacing current: URL) async throws {
        let fm = FileManager.default
        try? fm.removeItem(at: folder)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let dmg = folder.appending(path: "update.dmg"), partial = folder.appending(path: "partial.app")
        try await Downloader(expected: release.bytes) { _ in }.download(release.dmg, to: dmg)
        guard try Engine.sha256(of: dmg) == release.sha256 else { throw LauncherError("The update download was damaged.") }
        try await DiskImage.withMounted(dmg) { volume in
            try fm.copyItem(at: volume.appending(path: "\(Brand.name).app"), to: partial)
        }
        try verify(partial, version: release.version, replacing: current)
        try fm.moveItem(at: partial, to: staged)
        try? fm.removeItem(at: dmg)
    }

    /// The bundle must be ours, intact, the promised version, and signed by the same
    /// team as the running app once the app has a Developer ID signature.
    func verify(_ app: URL, version: String, replacing current: URL) throws {
        let bad = LauncherError("The update could not be verified.")
        guard Self.info(app)?["CFBundleIdentifier"] as? String == Brand.bundleID, Self.version(of: app) == version else { throw bad }
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code,
              SecStaticCodeCheckValidity(code, SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode | kSecCSStrictValidate), nil) == errSecSuccess else { throw bad }
        if let team = Self.team(of: current), team != Self.team(of: app) { throw bad }
    }

    static func team(of app: URL) -> String? {
        var code: SecStaticCode?, info: CFDictionary?
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code,
              SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess else { return nil }
        return (info as? [String: Any])?[kSecCodeInfoTeamIdentifier as String] as? String
    }

    // MARK: Installing

    /// Starts the helper that waits for this process to quit, swaps the bundles and opens the new one.
    public func launchInstaller(helper source: URL, app: URL) throws {
        let fm = FileManager.default
        guard fm.isWritableFile(atPath: app.deletingLastPathComponent().path) else { throw LauncherError("No permission to replace the app in its folder.") }
        let helper = folder.appending(path: "helper")
        try Data(contentsOf: source).write(to: helper, options: .atomic)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: helper.path)
        let p = Process()
        p.executableURL = helper
        p.arguments = ["--update", String(ProcessInfo.processInfo.processIdentifier), app.path]
        try p.run()
    }

    /// Called by the helper. The old bundle is put back if the new one can't take its place.
    public func swap(into app: URL) throws {
        let fm = FileManager.default
        let old = folder.appending(path: "old.app")
        try? fm.removeItem(at: old)
        try fm.moveItem(at: app, to: old)
        do { try fm.moveItem(at: staged, to: app) } catch {
            try? fm.moveItem(at: old, to: app)
            throw error
        }
        try? fm.removeItem(at: old)
    }

    public func cleanUp() { try? FileManager.default.removeItem(at: folder) }
}
