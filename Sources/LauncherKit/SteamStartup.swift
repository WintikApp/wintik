import Foundation

/// Now and then the Steam client freezes on its loading screen, most often right after it was
/// installed, and keeps freezing until its web cache is gone. Its log shows how far it got.
enum SteamStartup: Equatable {
    /// The part that draws the windows has not started yet.
    case notYet
    /// It has started and is loading the interface; `attempt` tells one start from the next.
    case loading(attempt: Int)
    case loaded

    /// `log` is Steam's own `logs/webhelper.txt`.
    static func read(_ log: String) -> SteamStartup {
        let attempts = log.components(separatedBy: "Startup - webhelper launched")
        guard attempts.count > 1, let last = attempts.last, last.contains("STARTUP BrowserCreated") else { return .notYet }
        // Any of these is enough, in case a client update drops one of the lines.
        for sign in ["STARTUP LoadStart", "STARTUP LoadEnd", "SP Desktop"] where last.contains(sign) { return .loaded }
        return .loading(attempt: attempts.count)
    }
}

extension Bottle {
    /// Returns true once the client has been stuck on its loading screen for `patience` seconds,
    /// false as soon as it gets past it. A normal start takes 3 to 15 seconds.
    func steamFreezes(_ steam: SteamLibrary, since start: Date, patience: Int = 40) async -> Bool {
        let file = steam.root.appending(path: "logs/webhelper.txt")
        var attempt = 0, seconds = 0
        while (try? await Task.sleep(for: .seconds(1))) != nil {
            guard let changed = try? FileManager.default.attributesOfItem(atPath: file.path)[.modificationDate] as? Date, changed >= start,
                  let data = try? Data(contentsOf: file) else { continue }
            switch SteamStartup.read(String(decoding: data, as: UTF8.self)) {
            case .notYet: seconds = 0
            case .loaded: return false
            case .loading(let current):
                if current != attempt { (attempt, seconds) = (current, 0) }
                seconds += 1
                if seconds >= patience { return true }
            }
        }
        return false
    }

    /// Only web pages are kept there; the sign-in and the games live elsewhere.
    func clearSteamWebCache() {
        let users = driveC.appending(path: "users")
        for user in (try? FileManager.default.contentsOfDirectory(at: users, includingPropertiesForKeys: nil)) ?? [] {
            try? FileManager.default.removeItem(at: user.appending(path: "AppData/Local/Steam/htmlcache"))
        }
    }
}
