import CryptoKit
import Foundation

/// The Windows compatibility engine: a ready-made Wine build with its graphics
/// translators. It is downloaded once from its authors' release page and checked
/// against a pinned SHA-256, so the launcher never redistributes it.
public struct EngineRelease: Sendable {
    public let version: String, url: URL, sha256: String, bytes: Int64

    /// Where a person can read what the archive is.
    public var page: URL { URL(string: "https://github.com/frankea/Whisky/releases/tag/v\(version)")! }

    public static let current = EngineRelease(
        version: "4.8.11",
        url: URL(string: "https://github.com/frankea/Whisky/releases/download/v4.8.11/Libraries.tar.gz")!,
        sha256: "3eaf9e3679942b614ad7360ee99edbdb4fd4e053653d1adefa680b3d4307b852",
        bytes: 479_000_000
    )
}

public struct Engine: Sendable {
    public enum Step: Sendable, Equatable { case rosetta, downloading(Double), checking, unpacking, preparing }

    public let paths: Paths
    public let release: EngineRelease
    public init(paths: Paths, release: EngineRelease = .current) { self.paths = paths; self.release = release }

    public var libraries: URL { paths.engine.appending(path: "Libraries", directoryHint: .isDirectory) }
    public var wineRoot: URL { libraries.appending(path: "Wine", directoryHint: .isDirectory) }
    public var wine: URL { wineRoot.appending(path: "bin/wine") }
    public var wineserver: URL { wineRoot.appending(path: "bin/wineserver") }

    // MARK: Engines for single games

    /// A second Wine that some game needs changed. The Windows files are the very same ones, by hard
    /// link: wineserver gives every file its own place in memory, and Steam's overlay goes into a game
    /// at the address `kernel32.dll` has in Steam. With a copy of that file the game crashes at once.
    /// Whoever changes one of these files must put a new one in its place, never write into it.
    func copyWine(to copy: URL) throws {
        let fm = FileManager.default
        try fm.copyItem(at: wineRoot, to: copy)
        var shared = Self.windowsFolders + ["lib/gstreamer-1.0"]
        // macOS checks a library it hasn't seen for about a second, and there are hundreds.
        shared += ((try? fm.contentsOfDirectory(atPath: wineRoot.appending(path: "lib").path)) ?? []).filter { $0.contains(".dylib") }.map { "lib/\($0)" }
        for name in shared where fm.fileExists(atPath: wineRoot.appending(path: name).path) {
            try fm.removeItem(at: copy.appending(path: name))
            try fm.linkItem(at: wineRoot.appending(path: name), to: copy.appending(path: name))
        }
    }

    /// GStreamer's list of its plugins, which names them by path. Each engine keeps its own, or
    /// a game on another engine would wait for a new list; Shim/x87.c knows the same names.
    var pluginList: URL { paths.engine.appending(path: "gstreamer.bin") }

    /// Engines whose list is still missing. Without it a game's first video is a black screen for minutes.
    func enginesWithoutPluginList() -> [(wine: URL, list: URL)] {
        let copies = ["d3dmetal", "aoe2"].map { paths.engine.appending(path: $0) }
        let all = [(wine: wineRoot, list: pluginList)] + copies.map { (wine: $0.appending(path: "Wine"), list: $0.appending(path: "gstreamer.bin")) }
        let fm = FileManager.default
        return all.filter { fm.fileExists(atPath: $0.wine.path) && !fm.fileExists(atPath: $0.list.path) }
    }

    /// Makes one engine's list, see Shim/plugins.c. Takes a minute or two and hardly any processor time.
    func listPlugins(of wine: URL, in list: URL) async {
        let shim = Shims(paths: paths).file(Shims.x87), unix = wine.appending(path: "lib/wine/x86_64-unix")
        guard FileManager.default.fileExists(atPath: shim.path) else { return }
        var env = ProcessInfo.processInfo.environment.filter { ["HOME", "USER", "TMPDIR", "LANG", "PATH"].contains($0.key) }
        env["DYLD_INSERT_LIBRARIES"] = shim.path
        env["WINTIK_PLUGINS"] = wine.appending(path: "lib/libgstreamer-1.0.0.dylib").path
        env["GST_REGISTRY"] = list.path
        // Spelled as Wine spells it: the list is good only for the same words.
        env["GST_PLUGIN_SYSTEM_PATH_1_0"] = unix.path + "/../../gstreamer-1.0"
        _ = try? await Shell.run(unix.appending(path: "wine").path, [], env: env)
    }

    /// Whether `copy` was made from this engine by `copyWine`; earlier versions made plain copies.
    func sharesPrograms(with copy: URL) -> Bool {
        func number(_ root: URL) -> UInt64? {
            let file = root.appending(path: "\(Self.windowsFolders[0])/kernel32.dll")
            return (try? FileManager.default.attributesOfItem(atPath: file.path))?[.systemFileNumber] as? UInt64
        }
        guard let own = number(wineRoot) else { return false }
        return own == number(copy)
    }

    private static let windowsFolders = ["lib/wine/x86_64-windows", "lib/wine/i386-windows"]
    private var stamp: URL { paths.engine.appending(path: "version") }

    public var installedVersion: String? {
        try? String(contentsOf: stamp, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
    }
    public var isReady: Bool {
        installedVersion == release.version
            && FileManager.default.isExecutableFile(atPath: wine.path)
            && FileManager.default.fileExists(atPath: paths.template.appending(path: "system.reg").path)
    }

    /// Whether macOS can run the engine's Intel code.
    public static var hasRosetta: Bool {
        #if arch(arm64)
        FileManager.default.fileExists(atPath: "/Library/Apple/usr/share/rosetta/rosetta")
        #else
        true
        #endif
    }

    /// Call only after the person agreed: this accepts Apple's Rosetta licence for them.
    public static func installRosetta() async throws {
        let r = try await Shell.run("/usr/sbin/softwareupdate", ["--install-rosetta", "--agree-to-license"])
        guard r.code == 0, hasRosetta else { throw LauncherError("Rosetta could not be installed.") }
    }

    public func install(progress: @escaping @Sendable (Step) -> Void) async throws {
        let fm = FileManager.default
        try paths.createFolders()
        if installedVersion != release.version || !fm.isExecutableFile(atPath: wine.path) {
            let archive = paths.downloads.appending(path: "engine-\(release.version).tar.gz")
            var ready = false
            if fm.fileExists(atPath: archive.path) {
                progress(.checking)
                ready = (try? Self.sha256(of: archive)) == release.sha256
            }
            if !ready {
                try? fm.removeItem(at: archive)
                try await Downloader(expected: release.bytes) { progress(.downloading($0)) }.download(release.url, to: archive)
                progress(.checking)
                guard try Self.sha256(of: archive) == release.sha256 else {
                    try? fm.removeItem(at: archive)
                    throw LauncherError("The engine download was damaged. Please try again.")
                }
            }
            progress(.unpacking)
            let staging = paths.root.appending(path: "engine.partial", directoryHint: .isDirectory)
            try? fm.removeItem(at: staging)
            try fm.createDirectory(at: staging, withIntermediateDirectories: true)
            let r = try await Shell.run("/usr/bin/tar", ["-xzf", archive.path, "-C", staging.path])
            guard r.code == 0 else { throw LauncherError(toolOutput: r.output) }
            try release.version.write(to: staging.appending(path: "version"), atomically: true, encoding: .utf8)
            try? fm.removeItem(at: paths.engine)
            try fm.moveItem(at: staging, to: paths.engine)
            try? fm.removeItem(at: archive)
        }
        progress(.preparing)
        try EngineFixes(engine: self).apply()
        try await Bottle.buildTemplate(engine: self)
    }

    static func sha256(of url: URL) throws -> String {
        let h = try FileHandle(forReadingFrom: url)
        defer { try? h.close() }
        var hash = SHA256()
        while let chunk = try h.read(upToCount: 4 << 20), !chunk.isEmpty { hash.update(data: chunk) }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

/// A download that reports progress and survives a dropped connection.
public final class Downloader: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let expected: Int64
    private let progress: @Sendable (Double) -> Void
    private var continuation: CheckedContinuation<Void, Error>?
    private var destination: URL!
    private var failure: Error?
    private var retries = 0
    private var session: URLSession!

    public init(expected: Int64 = 0, progress: @escaping @Sendable (Double) -> Void) {
        self.expected = expected
        self.progress = progress
    }

    public func download(_ url: URL, to destination: URL) async throws {
        self.destination = destination
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 60
        config.waitsForConnectivity = true
        session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { c in
                continuation = c
                session.downloadTask(with: url).resume()
            }
        } onCancel: { session?.invalidateAndCancel() }
    }

    public func urlSession(_: URLSession, downloadTask: URLSessionDownloadTask, didWriteData _: Int64, totalBytesWritten done: Int64, totalBytesExpectedToWrite total: Int64) {
        let all = total > 0 ? total : expected
        if all > 0 { progress(min(Double(done) / Double(all), 1)) }
    }

    public func urlSession(_: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        do {
            if let code = (downloadTask.response as? HTTPURLResponse)?.statusCode, code >= 400 { throw LauncherError("HTTP \(code)") }
            try? FileManager.default.removeItem(at: destination)
            try FileManager.default.moveItem(at: location, to: destination)
        } catch { failure = error }
    }

    public func urlSession(_ s: URLSession, task _: URLSessionTask, didCompleteWithError error: Error?) {
        if let error = error as NSError?, let data = error.userInfo[NSURLSessionDownloadTaskResumeData] as? Data, retries < 5 {
            retries += 1
            s.downloadTask(withResumeData: data).resume()
            return
        }
        if let e = error ?? failure { continuation?.resume(throwing: e) } else { continuation?.resume() }
        continuation = nil
    }
}
