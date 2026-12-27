import AppKit
import LauncherKit

/// Covers: Steam's own art for Steam games, the program's icon for the rest,
/// and whatever picture the person chose above both.
@MainActor
final class ArtStore: ObservableObject {
    struct Art { var cover: NSImage?; var hero: NSImage?; var icon: NSImage?; var tint: NSColor }

    @Published private(set) var art: [UUID: Art] = [:]
    private let paths: Paths
    private var loading: Set<UUID> = []
    init(paths: Paths) { self.paths = paths }

    private func file(_ name: String) -> URL { paths.covers.appending(path: name) }

    func load(_ game: Game) {
        guard art[game.id] == nil || hasNewCover(game), loading.insert(game.id).inserted else { return }
        Task {
            art[game.id] = await build(game)
            loading.remove(game.id)
        }
    }

    /// Steam gets a new game's pictures a little later than Wintik sees the game.
    private func hasNewCover(_ game: Game) -> Bool {
        guard let id = game.steamAppID, let known = art[game.id], known.cover == nil else { return false }
        return SteamLibrary(bottle: paths.bottle(game.bottle)).copy(of: .cover, id) != nil
    }

    /// Pictures the person can choose for a game.
    enum Picture: String, CaseIterable { case cover = "custom", background }
    private func own(_ picture: Picture, _ id: UUID) -> URL { file("\(id).\(picture.rawValue)") }

    func set(_ picture: Picture, _ image: URL, for game: Game) throws {
        // Read first: the old picture stays if this one can't be used.
        let data = try Data(contentsOf: image)
        guard NSImage(data: data) != nil else { throw LauncherError("This picture can’t be opened.") }
        try FileManager.default.createDirectory(at: paths.covers, withIntermediateDirectories: true)
        try data.write(to: own(picture, game.id), options: .atomic)
        art[game.id] = nil
        load(game)
    }

    func hasOwnPictures(_ game: Game) -> Bool {
        Picture.allCases.contains { FileManager.default.fileExists(atPath: own($0, game.id).path) }
    }

    func restore(_ game: Game) {
        forget(game.id)
        load(game)
    }

    func forget(_ id: UUID) {
        art[id] = nil
        for picture in Picture.allCases { try? FileManager.default.removeItem(at: own(picture, id)) }
    }

    private func build(_ game: Game) async -> Art {
        var result = Art(tint: NSColor(srgbRed: 0.18, green: 0.35, blue: 0.78, alpha: 1))
        switch game.source {
        case .steamApp(let id):
            let steam = SteamLibrary(bottle: paths.bottle(game.bottle))
            async let cover = picture(steam.sources(.cover, of: id), "steam-\(id).jpg")
            async let hero = picture(steam.sources(.hero, of: id), "steam-\(id)-hero.jpg")
            (result.cover, result.hero) = (await cover, await hero)
        case .program(let path):
            let url = URL(filePath: path)
            let data = await Task.detached { PEFile(url: url)?.icon }.value
            result.icon = data.flatMap(NSImage.init(data:))
        case .steam:
            // The store's own icon, from the copy on this Mac.
            let client = SteamLibrary(bottle: paths.bottle(game.bottle)).client
            let data = await Task.detached { PEFile(url: client)?.icon }.value
            result.icon = data.flatMap(NSImage.init(data:))
        }
        if game.steamAppID == nil { result.hero = Artwork.hero }
        // The background follows a cover the person chose, unless they chose a background too.
        if let cover = NSImage(contentsOf: own(.cover, game.id)) { (result.cover, result.hero) = (cover, cover.fillsWideSpace ? cover : nil) }
        if let background = NSImage(contentsOf: own(.background, game.id)) { result.hero = background }
        if let source = result.cover ?? result.icon, let c = source.dominantColor { result.tint = c }
        return result
    }

    private func picture(_ sources: [URL], _ name: String) async -> NSImage? {
        let local = file(name)
        if let image = NSImage(contentsOf: local) { return image }
        for url in sources {
            // Not kept: next time the server may have a better one.
            if url.isFileURL { return NSImage(contentsOf: url) }
            guard let (data, response) = try? await URLSession.shared.data(from: url),
                  (response as? HTTPURLResponse)?.statusCode == 200, let image = NSImage(data: data) else { continue }
            try? data.write(to: local, options: .atomic)
            return image
        }
        return nil
    }
}

/// Our own pictures for whatever has none.
@MainActor
enum Artwork {
    static let hero = load("hero"), empty = load("empty")
    private static func load(_ name: String) -> NSImage? {
        Bundle.main.url(forResource: name, withExtension: "jpg", subdirectory: "scenes").flatMap(NSImage.init(contentsOf:))
    }
}

extension NSImage {
    /// Wide and large enough to stay sharp across the top of the window.
    var fillsWideSpace: Bool {
        guard let rep = representations.max(by: { $0.pixelsWide < $1.pixelsWide }) else { return false }
        return rep.pixelsWide >= 1200 && Double(rep.pixelsWide) >= 1.5 * Double(rep.pixelsHigh)
    }

    /// The most present saturated colour, darkened enough to sit behind white text.
    var dominantColor: NSColor? {
        let side = 24
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8, samplesPerPixel: 4,
                                         hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        draw(in: NSRect(x: 0, y: 0, width: side, height: side))
        NSGraphicsContext.restoreGraphicsState()
        var bins = [Double](repeating: 0, count: 24), sat = bins
        for x in 0..<side {
            for y in 0..<side {
                guard let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB), c.alphaComponent > 0.5 else { continue }
                let bin = min(Int(c.hueComponent * 24), 23), weight = Double(c.saturationComponent * c.brightnessComponent)
                bins[bin] += weight
                sat[bin] += weight * Double(c.saturationComponent)
            }
        }
        guard let best = bins.indices.max(by: { bins[$0] < bins[$1] }), bins[best] > 6 else { return nil }
        return NSColor(hue: (CGFloat(best) + 0.5) / 24, saturation: min(CGFloat(sat[best] / bins[best]), 0.8), brightness: 0.55, alpha: 1)
    }
}
