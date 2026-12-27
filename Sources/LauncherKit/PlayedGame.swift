import Foundation

/// A game that ran, whether Wintik started it or the person did from inside Steam.
public struct PlayedGame: Hashable, Identifiable, Sendable {
    public let title: String, steamID: Int?
    /// The same game keeps its id when it is installed again.
    public var id: String { steamID.map { "steam-\($0)" } ?? "name-\(title.lowercased())" }

    public init(title: String, steamID: Int? = nil) {
        self.title = title
        self.steamID = steamID
    }
    public init(_ game: Game) { self.init(title: game.title, steamID: game.steamAppID) }
}

/// Tells from repeated looks at the running programs when a game has ended.
public struct GameSessions: Sendable {
    public struct Ended: Equatable, Sendable {
        public let game: PlayedGame, seconds: Double
        /// Set by `RunRecorder`, which knows the logs.
        public var crashed = false
    }
    private var seen: [PlayedGame: (first: Date, last: Date)] = [:]
    /// A starter program closes a moment before the real game opens.
    private let grace: TimeInterval
    public init(grace: TimeInterval = 8) { self.grace = grace }

    public var isEmpty: Bool { seen.isEmpty }

    public mutating func update(_ running: Set<PlayedGame>, now: Date = Date()) -> [Ended] {
        for game in running { seen[game] = (seen[game]?.first ?? now, now) }
        let gone = seen.filter { now.timeIntervalSince($0.value.last) >= grace }
        for game in gone.keys { seen[game] = nil }
        return gone.map { Ended(game: $0.key, seconds: $0.value.last.timeIntervalSince($0.value.first)) }
    }
}

/// Asks "did it work?" once for each game, unless the person said not to.
public struct VerdictPolicy: Codable, Equatable, Sendable {
    public var enabled = true
    public private(set) var asked: Set<String> = []
    public init() {}

    public func shouldAsk(about game: PlayedGame) -> Bool { enabled && !asked.contains(game.id) }
    public mutating func noteAsked(about game: PlayedGame) { asked.insert(game.id) }
}
