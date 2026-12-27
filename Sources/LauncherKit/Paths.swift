import Foundation

/// Every file the launcher ever creates lives under a path listed here.
/// Keep it that way: `Uninstaller` removes exactly this list and nothing else.
public struct Paths: Sendable {
    public static let bundleID = Brand.bundleID
    public static let agentLabel = bundleID + ".cleaner"

    public let home: URL
    public let root: URL

    public init(home: URL = FileManager.default.homeDirectoryForCurrentUser, root: URL? = nil) {
        self.home = home
        self.root = root ?? home.appending(path: "Library/Application Support/\(Brand.name)", directoryHint: .isDirectory)
    }

    /// `LAUNCHER_HOME` points the app at a throwaway folder during development.
    public static let current: Paths = {
        if let custom = ProcessInfo.processInfo.environment["LAUNCHER_HOME"], !custom.isEmpty {
            return Paths(root: URL(filePath: custom, directoryHint: .isDirectory))
        }
        return Paths()
    }()

    public var engine: URL { root.appending(path: "engine", directoryHint: .isDirectory) }
    public var bottles: URL { root.appending(path: "bottles", directoryHint: .isDirectory) }
    public var template: URL { root.appending(path: "template", directoryHint: .isDirectory) }
    public var covers: URL { root.appending(path: "covers", directoryHint: .isDirectory) }
    public var downloads: URL { root.appending(path: "downloads", directoryHint: .isDirectory) }
    public var logs: URL { root.appending(path: "logs", directoryHint: .isDirectory) }
    public var d3dmetal: URL { root.appending(path: "d3dmetal", directoryHint: .isDirectory) }
    public var library: URL { root.appending(path: "library.json") }
    public var cleaner: URL { root.appending(path: "cleaner") }
    public var agentPlist: URL { home.appending(path: "Library/LaunchAgents/\(Self.agentLabel).plist") }

    public func bottle(_ id: String) -> URL { bottles.appending(path: id, directoryHint: .isDirectory) }

    /// What macOS itself writes on behalf of the app, outside `root`.
    public var systemTraces: [URL] {
        let lib = home.appending(path: "Library", directoryHint: .isDirectory)
        let id = Self.bundleID
        return [
            agentPlist,
            lib.appending(path: "Preferences/\(id).plist"),
            lib.appending(path: "Caches/\(id)"),
            lib.appending(path: "HTTPStorages/\(id)"),
            lib.appending(path: "HTTPStorages/\(id).binarycookies"),
            lib.appending(path: "WebKit/\(id)"),
            lib.appending(path: "Saved Application State/\(id).savedState"),
        ]
    }

    public func createFolders() throws {
        for dir in [root, bottles, covers, downloads, logs] {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
    }
}
