import Foundation

/// Reads what the Steam client has installed inside its bottle.
public struct SteamLibrary: Sendable {
    public struct App: Equatable, Sendable {
        public let id: Int, name: String, folder: String, installed: Bool
    }

    public let bottle: URL
    public init(bottle: URL) { self.bottle = bottle }

    public var root: URL { bottle.appending(path: "drive_c/Program Files (x86)/Steam", directoryHint: .isDirectory) }
    public var client: URL { root.appending(path: "steam.exe") }
    public var isInstalled: Bool { FileManager.default.fileExists(atPath: client.path) }

    public func apps() -> [App] {
        let dir = root.appending(path: "steamapps")
        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.lastPathComponent.hasPrefix("appmanifest_") && $0.pathExtension == "acf" }
            .compactMap { try? String(contentsOf: $0, encoding: .utf8) }
            .compactMap(Self.parse)
            .filter { $0.id != 228980 }   // Steamworks Common Redistributables
            .sorted { $0.name < $1.name }
    }

    static func parse(_ acf: String) -> App? {
        func value(_ key: String) -> String? {
            guard let r = acf.range(of: "\"\(key)\"\\s+\"((?:[^\"\\\\]|\\\\.)*)\"", options: [.regularExpression, .caseInsensitive]) else { return nil }
            let parts = acf[r].split(separator: "\"", omittingEmptySubsequences: false)
            return parts.count >= 4 ? parts[3...].dropLast().joined(separator: "\"").replacingOccurrences(of: "\\\"", with: "\"") : nil
        }
        guard let id = value("appid").flatMap(Int.init), let name = value("name") else { return nil }
        let flags = value("StateFlags").flatMap(Int.init) ?? 0
        // Only files it shares with another game are here, as with the multiplayer part of a game whose
        // campaign was installed. Steam lists it, but there is nothing to play.
        guard flags & 64 == 0 else { return nil }
        return App(id: id, name: name, folder: value("installdir") ?? "", installed: flags & 4 != 0)
    }

    public static func coverURL(_ id: Int) -> URL { URL(string: "https://shared.steamstatic.com/store_item_assets/steam/apps/\(id)/library_600x900.jpg")! }
    public static func heroURL(_ id: Int) -> URL { URL(string: "https://shared.steamstatic.com/store_item_assets/steam/apps/\(id)/library_hero.jpg")! }
    public static let installer = URL(string: "https://cdn.cloudflare.steamstatic.com/client/installer/SteamSetup.exe")!
}
