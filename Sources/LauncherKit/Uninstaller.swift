import Foundation

/// Removes every trace of the launcher, and keeps a tiny launchd watcher so that
/// dragging the app to the Trash is enough to be offered the same clean-up.
public struct Uninstaller: Sendable {
    public let paths: Paths
    public init(paths: Paths) { self.paths = paths }

    public var bytesOnDisk: Int64 { Self.size(of: paths.root) }

    public static func size(of folder: URL) -> Int64 {
        guard let walker = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.totalFileAllocatedSizeKey]) else { return 0 }
        var total: Int64 = 0
        for case let f as URL in walker { total += Int64((try? f.resourceValues(forKeys: [.totalFileAllocatedSizeKey]))?.totalFileAllocatedSize ?? 0) }
        return total
    }

    /// Deletes the fixed list in `Paths`. Never follows a link out of it.
    @discardableResult
    public func purge() -> [URL] {
        let fm = FileManager.default
        var failed: [URL] = []
        for url in paths.systemTraces + [paths.root] {
            guard (try? fm.attributesOfItem(atPath: url.path)) != nil else { continue }
            do { try fm.removeItem(at: url) } catch { failed.append(url) }
        }
        return failed
    }

    // MARK: Watcher

    public static func isInstalledProperly(_ app: URL, home: URL) -> Bool {
        let parent = app.deletingLastPathComponent().standardizedFileURL.path
        return parent == "/Applications" || parent.hasPrefix("/Applications/") || parent == home.appending(path: "Applications").path
    }

    public func agentPropertyList(app: URL) -> [String: Any] {
        [
            "Label": Paths.agentLabel,
            "ProgramArguments": [paths.cleaner.path, "--watch", app.path],
            "WatchPaths": [app.path],
            "RunAtLoad": true,
            "ProcessType": "Background",
        ]
    }

    /// Installs or refreshes the watcher. Does nothing when already up to date.
    public func installWatcher(app: URL, cleaner source: URL) async throws {
        let fm = FileManager.default
        try paths.createFolders()
        let binary = try Data(contentsOf: source)
        let plist = try PropertyListSerialization.data(fromPropertyList: agentPropertyList(app: app), format: .xml, options: 0)
        let sameBinary = (try? Data(contentsOf: paths.cleaner)) == binary
        if sameBinary, (try? Data(contentsOf: paths.agentPlist)) == plist { return }
        try binary.write(to: paths.cleaner, options: .atomic)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: paths.cleaner.path)
        try fm.createDirectory(at: paths.agentPlist.deletingLastPathComponent(), withIntermediateDirectories: true)
        try plist.write(to: paths.agentPlist, options: .atomic)
        let domain = "gui/\(getuid())"
        _ = try? await Shell.run("/bin/launchctl", ["bootout", "\(domain)/\(Paths.agentLabel)"])
        let r = try await Shell.run("/bin/launchctl", ["bootstrap", domain, paths.agentPlist.path])
        guard r.code == 0 else { throw LauncherError(toolOutput: r.output) }
    }
}
