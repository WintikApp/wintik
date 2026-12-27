import Foundation

public enum Renderer: String, Codable, CaseIterable, Sendable {
    case auto, dxmt, dxvk, d3dmetal, wine
}

public struct Game: Codable, Identifiable, Hashable, Sendable {
    public enum Source: Codable, Hashable, Sendable {
        /// A Windows program at a macOS path.
        case program(path: String)
        /// The Steam client itself.
        case steam
        /// A game installed by the Steam client.
        case steamApp(id: Int)
    }

    public var id: UUID
    public var title: String
    public var source: Source
    public var bottle: String
    public var added: Date
    public var lastPlayed: Date?
    public var playSeconds: Double
    public var renderer: Renderer
    public var arguments: String
    /// Steam only: draw at the full resolution of a Retina display. Not set means yes.
    public var sharpText: Bool?
    /// The person's own choice whether to speed the game up, see `isFaster`.
    public var fasterMath: Bool?

    public init(id: UUID = UUID(), title: String, source: Source, bottle: String) {
        self.id = id
        self.title = title
        self.source = source
        self.bottle = bottle
        self.added = Date()
        self.playSeconds = 0
        self.renderer = .auto
        self.arguments = ""
    }

    public var steamAppID: Int? {
        if case .steamApp(let id) = source { return id }
        return nil
    }

    /// A store's client rather than a game.
    public var isStore: Bool { source == .steam }

    /// What some Steam games need on a Mac: the option and its value.
    private static let needed: [Int: [String]] = [
        41070: ["+gfx_strAPI", "OpenGL"],   // Serious Sam 3: its menu stays black in Direct3D 9
    ]

    /// Old games known to need the faster arithmetic: a person tried each of them with it and without.
    private static let needsFasterMath: Set<Int> = [
        41070,     // Serious Sam 3
        1262560,   // Need for Speed: Most Wanted (2012)
        333420,    // Cossacks 3
    ]

    /// Whether the game is sped up, see `SpeedUp` and Shim/x87.c. The person's choice wins.
    public var isFaster: Bool { fasterMath ?? steamAppID.map(Self.needsFasterMath.contains) ?? false }

    /// The person's launch options, which win, and what the game is known to need.
    var launchArguments: [String] {
        let own = Shell.split(arguments), needed = steamAppID.flatMap { Self.needed[$0] } ?? []
        guard let option = needed.first, !own.contains(option) else { return own }
        return own + needed
    }

    /// Steam and its games share one bottle; everything else gets its own.
    public var ownsBottle: Bool {
        if case .program = source { return true }
        return false
    }
}

/// What Wintik can do for a slow game.
public enum SpeedUp: Sendable {
    /// Replaces Rosetta's slow arithmetic for a 32-bit game.
    case arithmetic
    /// Age of Empires II: Definitive Edition hardly moves without a changed part of Wine.
    case aoe2
    public static let aoe2AppID = 813780
}

public struct LibraryStore: Sendable {
    private let paths: Paths
    public init(paths: Paths) { self.paths = paths }

    public func load() throws -> [Game] {
        guard FileManager.default.fileExists(atPath: paths.library.path) else { return [] }
        return try JSONDecoder().decode([Game].self, from: Data(contentsOf: paths.library))
    }

    public func save(_ games: [Game]) throws {
        try FileManager.default.createDirectory(at: paths.root, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(games).write(to: paths.library, options: .atomic)
    }
}
