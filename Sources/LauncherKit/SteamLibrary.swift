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

    public enum Picture: String, Sendable {
        case cover = "library_600x900.jpg", hero = "library_hero.jpg"
    }

    /// Where to look for a game's picture, best first. Newer games keep theirs under an address nobody
    /// can guess, and for some older ones the server has none left; Steam's own copy helps with both.
    public func sources(_ picture: Picture, of id: Int) -> [URL] {
        let server = URL(string: "https://shared.steamstatic.com/store_item_assets/steam/apps/\(id)")!
        var found = [server.appending(path: picture.rawValue)]
        guard let copy = copy(of: picture, id) else { return found }
        let folder = copy.deletingLastPathComponent().lastPathComponent, name = copy.lastPathComponent
        if folder != String(id) {
            let address = server.appending(path: folder)
            // Steam keeps a small cover; the server has it twice as large.
            if name == "library_capsule.jpg" { found.append(address.appending(path: "library_capsule_2x.jpg")) }
            found.append(address.appending(path: name))
        }
        return found + [copy]
    }

    /// The picture that the Steam client has already downloaded.
    public func copy(of picture: Picture, _ id: Int) -> URL? {
        let fm = FileManager.default, folder = root.appending(path: "appcache/librarycache/\(id)")
        let inside = ((try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []).sorted { $0.path < $1.path }
        let names = picture == .cover ? [picture.rawValue, "library_capsule.jpg"] : [picture.rawValue]
        return ([folder] + inside).flatMap { place in names.map { place.appending(path: $0) } }.first { fm.fileExists(atPath: $0.path) }
    }

    public static let installer = URL(string: "https://cdn.cloudflare.steamstatic.com/client/installer/SteamSetup.exe")!
}
