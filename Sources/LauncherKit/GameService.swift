import CoreGraphics
import Foundation

/// Everything the interface can ask for, without any interface in it:
/// add a game, play it, stop it, remove it.
public actor GameService {
    public enum AddResult: Sendable {
        case added(Game)
        /// Several programs look plausible; the person picks one, best guess first.
        case choose(bottle: String, programs: [URL])
    }

    public static let steamBottle = "steam"

    public nonisolated let paths: Paths
    public nonisolated let engine: Engine
    public nonisolated let recorder: RunRecorder
    private let store: LibraryStore
    private var games: [Game]
    /// Engines whose plugins were looked at since the app started, whether it worked or not.
    private var listed: Set<URL> = []

    public init(paths: Paths = .current) throws {
        self.paths = paths
        engine = Engine(paths: paths)
        recorder = RunRecorder(paths: paths)
        store = LibraryStore(paths: paths)
        games = try store.load()
        try? Self.noteSpeedUps(games, engine)
    }

    public func all() -> [Game] { games }

    // MARK: Adding

    /// Takes whatever was dropped on the window. Installers run to completion first.
    public func add(_ url: URL) async throws -> AddResult {
        let bottleID = UUID().uuidString.lowercased()
        let bottle = Bottle(id: bottleID, engine: engine)
        do {
            switch ProgramFinder.classify(url) {
            case .program(let exe):
                return .added(try register(exe, bottle: bottleID))
            case .folder(let folder):
                return try pick(ProgramFinder.candidates(in: folder), bottle: bottleID)
            case .archive(let zip):
                try bottle.createIfNeeded()
                let target = bottle.driveC.appending(path: "Games/\(zip.deletingPathExtension().lastPathComponent)", directoryHint: .isDirectory)
                try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
                let r = try await Shell.run("/usr/bin/ditto", ["-xk", zip.path, target.path])
                guard r.code == 0 else { throw LauncherError(toolOutput: r.output) }
                return try pick(ProgramFinder.candidates(in: target), bottle: bottleID)
            case .installer(let setup):
                try bottle.createIfNeeded()
                let args = setup.pathExtension.lowercased() == "msi" ? ["msiexec", "/i", setup.path] : [setup.path]
                _ = try await bottle.run(args, cwd: setup.deletingLastPathComponent(), log: log("install-\(bottleID)"))
                return try pick(ProgramFinder.candidates(in: bottle.driveC), bottle: bottleID)
            case .unsupported(let file):
                throw LauncherError("“%@” is not a Windows game.", file.lastPathComponent)
            }
        } catch {
            try? FileManager.default.removeItem(at: bottle.url)
            throw error
        }
    }

    /// Finishes an `add` that returned `.choose`.
    public func register(_ exe: URL, bottle: String) throws -> Game {
        let game = Game(title: ProgramFinder.title(for: exe), source: .program(path: exe.path), bottle: bottle)
        games.append(game)
        try store.save(games)
        return game
    }

    /// Drops an unfinished `add` and everything it installed.
    public func cancelAdd(bottle: String) {
        guard !games.contains(where: { $0.bottle == bottle }) else { return }
        try? FileManager.default.removeItem(at: paths.bottle(bottle))
    }

    private func pick(_ programs: [URL], bottle: String) throws -> AddResult {
        switch programs.count {
        case 0: throw LauncherError("No game was found there.")
        case 1: return .added(try register(programs[0], bottle: bottle))
        default: return .choose(bottle: bottle, programs: programs)
        }
    }

    // MARK: Steam

    public func installSteam(progress: @escaping @Sendable (Double) -> Void) async throws -> Game {
        if let steam = games.first(where: { $0.source == .steam }) { return steam }
        let bottle = Bottle(id: Self.steamBottle, engine: engine)
        let steam = SteamLibrary(bottle: bottle.url)
        if !steam.isInstalled {
            try paths.createFolders()
            let setup = paths.downloads.appending(path: "SteamSetup.exe")
            try await Downloader(progress: progress).download(SteamLibrary.installer, to: setup)
            defer { try? FileManager.default.removeItem(at: setup) }
            _ = try await bottle.run([setup.path, "/S"], log: log("install-steam"))
            guard steam.isInstalled else { throw LauncherError("%@ could not be installed.", "Steam") }
        }
        let game = Game(title: "Steam", source: .steam, bottle: Self.steamBottle)
        games.append(game)
        try store.save(games)
        return game
    }

    /// Mirrors what the Steam client has installed or removed since the last look.
    @discardableResult
    public func syncSteam() throws -> [Game] {
        let apps = SteamLibrary(bottle: paths.bottle(Self.steamBottle)).apps().filter(\.installed)
        let installed = Set(apps.map(\.id))
        let before = games
        games.removeAll { $0.steamAppID.map { !installed.contains($0) } ?? false }
        let known = Set(games.compactMap(\.steamAppID))
        for app in apps where !known.contains(app.id) {
            games.append(Game(title: app.name, source: .steamApp(id: app.id), bottle: Self.steamBottle))
        }
        if games != before {
            try store.save(games)
            try Self.noteSpeedUps(games, engine)
        }
        return games
    }

    /// Does the slow part of a game's first video ahead of time, in the background.
    public func prepareVideos() async {
        guard engine.isReady else { return }
        // Apple's file may have been added just now.
        try? Self.noteSpeedUps(games, engine)
        for (wine, list) in engine.enginesWithoutPluginList() where listed.insert(wine).inserted {
            await engine.listPlugins(of: wine, in: list)
        }
    }

    // MARK: Playing

    /// Runs the game and returns how long it lasted, in seconds.
    public func play(_ id: UUID) async throws -> Double {
        guard let game = games.first(where: { $0.id == id }) else { throw LauncherError("This game is no longer in the library.") }
        let bottle = Bottle(id: game.bottle, engine: engine)
        let steam = SteamLibrary(bottle: bottle.url)
        let hasD3DMetal = D3DMetal(paths: paths).isInstalled
        // Apple's file may have come or gone since the last note.
        if game.steamAppID != nil { try Self.noteSpeedUps(games, engine) }
        let extra = game.launchArguments(hasD3DMetal: hasD3DMetal)
        let logFile = log(of: game)
        let started = Date()
        cancelled.remove(id)
        let equipping = Task { if !game.ownsBottle { await bottle.keepSteamEquipped(steam) } }
        defer { equipping.cancel() }
        var code: Int32 = 0
        var seconds: Double
        switch game.source {
        case .program(let path):
            let exe = URL(filePath: path)
            guard FileManager.default.fileExists(atPath: path) else { throw LauncherError("The game’s files were moved or deleted.") }
            let renderer = RendererChoice.resolve(game.renderer, program: exe, hasD3DMetal: hasD3DMetal)
            code = try await bottle.run([path] + extra, renderer: renderer, cwd: exe.deletingLastPathComponent(), log: logFile)
            if Crash.isIn(log: logFile) {
                let run = RunRecorder.Running(pids: [], settings: Self.settings(game, metal: hasD3DMetal), log: logFile, bottle: bottle.url)
                await recorder.add(PlayedGame(game), run, started: started)
            }
            // A starter program often opens the real game and quits right away.
            if code == 0 { await outlast(game, grace: 2) }
            seconds = Date().timeIntervalSince(started)
        case .steam:
            // A second start only asks the client that is already open to show its window.
            let sharp = sharpText(game)
            let reviving = Task { if sharp != nil { await revive(game, extra, sharp: sharp, bottle: bottle, steam: steam, log: logFile) } }
            defer { reviving.cancel() }
            code = try await bottle.runSteam(sharp == nil ? ["steam://open/main"] : extra, sharp: sharp, steam: steam, log: sharp == nil ? log("steam-request") : logFile)
            // While it updates itself the client quits and starts again, several times on the first day.
            if code == 0 || Date().timeIntervalSince(started) > 15 { await outlast(game, grace: 8) }
            seconds = Date().timeIntervalSince(started)
        case .steamApp(let app):
            seconds = try await playSteamApp(game, app: app, args: extra, bottle: bottle, steam: steam, log: logFile)
        }
        try update(id) { $0.lastPlayed = started; $0.playSeconds += seconds }
        // A non-zero code after a long session is just how some games quit.
        if code != 0, seconds < 15 { throw LauncherError("The game closed right after launch (code %d).", code) }
        return seconds
    }

    /// Starts the client once more, with an empty web cache, if it freezes while opening.
    private func revive(_ client: Game, _ args: [String], sharp: Bool?, bottle: Bottle, steam: SteamLibrary, log: URL) async {
        guard await bottle.steamFreezes(steam, since: Date()), isRunning(client), !Task.isCancelled else { return }
        await bottle.stop()
        bottle.clearSteamWebCache()
        _ = try? await bottle.runSteam(args, sharp: sharp, steam: steam, log: log)
    }

    /// Whether to start the Steam client with sharp text; nil when it is already open.
    private func sharpText(_ client: Game) -> Bool? {
        if isRunning(client) { return nil }
        return games.first { $0.source == .steam }?.sharpText != false && Self.hasRetinaDisplay
    }

    private static var hasRetinaDisplay: Bool {
        guard let mode = CGDisplayCopyDisplayMode(CGMainDisplayID()) else { return false }
        return mode.pixelWidth >= 2 * mode.width
    }

    /// Steam starts the game, so the client's own exit says nothing about it: watch for the game's process.
    private func playSteamApp(_ game: Game, app: Int, args: [String], bottle: Bottle, steam: SteamLibrary, log: URL) async throws -> Double {
        let client = Game(title: "", source: .steam, bottle: game.bottle)
        let sharp = sharpText(client), request = ["-applaunch", String(app)] + args
        let start = Task { try await bottle.runSteam(request, sharp: sharp, steam: steam, log: sharp == nil ? self.log("steam-request") : log) }
        let reviving = Task { if sharp != nil { await revive(client, request, sharp: sharp, bottle: bottle, steam: steam, log: log) } }
        defer { reviving.cancel() }
        var quiet = 0
        while !isRunning(game) {
            // Signing in, an update or the first set-up of a game can take minutes; give up only once Steam is gone.
            quiet = isRunning(client) ? 0 : quiet + 1
            if quiet > 30 || cancelled.contains(game.id) {
                if quiet > 30 { _ = try await start.value }
                return 0
            }
            try await Task.sleep(for: .seconds(1))
        }
        let began = Date()
        await outlast(game, grace: 4)
        return Date().timeIntervalSince(began)
    }

    // MARK: Watching

    private var cancelled: Set<UUID> = []

    private nonisolated func steamFolder(_ game: Game) -> String? {
        game.steamAppID.flatMap { id in SteamLibrary(bottle: paths.bottle(game.bottle)).apps().first { $0.id == id }?.folder }
    }

    /// The game's own processes; for Steam, the client's.
    public nonisolated func processes(of game: Game) -> [WindowsProcess] {
        let folder = steamFolder(game)
        return WindowsProcess.running(engine: engine).filter { $0.belongs(to: game, steamFolder: folder) }
    }

    /// What runs now, whoever started it: Steam opens with its games, and games from inside Steam.
    public struct Snapshot: Sendable {
        public var games: [PlayedGame: RunRecorder.Running] = [:]
        /// The same as entries of the library, and Steam itself.
        public var ids: Set<UUID> = []
    }

    public func gamesRunning() async -> Snapshot {
        let library = games, engine = engine, paths = paths
        return await Task.detached { [self] in
            var running = WindowsProcess.running(engine: engine)
            if !running.isEmpty {
                var ended: Set<pid_t> = []
                for bottle in Set(library.map(\.bottle) + [Self.steamBottle]) {
                    ended.formUnion(Bottle(id: bottle, engine: engine).endLeftovers(among: running, olderThan: 15))
                }
                running.removeAll { ended.contains($0.pid) }
            }
            guard !running.isEmpty else { return Snapshot() }
            let client = Game(title: "", source: .steam, bottle: Self.steamBottle)
            let metal = D3DMetal(paths: paths).isInstalled
            var now = Snapshot()
            for app in SteamLibrary(bottle: paths.bottle(Self.steamBottle)).apps() {
                let own = library.first { $0.steamAppID == app.id }
                let game = own ?? Game(title: app.name, source: .steamApp(id: app.id), bottle: Self.steamBottle)
                let pids = running.filter { $0.belongs(to: game, steamFolder: app.folder) }.map(\.pid)
                guard !pids.isEmpty else { continue }
                now.games[PlayedGame(title: app.name, steamID: app.id)] = .init(pids: pids, settings: Self.settings(game, metal: metal), log: log(of: game), bottle: paths.bottle(game.bottle))
                now.ids.insert(game.id)
            }
            for game in library where game.ownsBottle {
                let pids = running.filter { $0.belongs(to: game, steamFolder: nil) }.map(\.pid)
                guard !pids.isEmpty else { continue }
                now.games[PlayedGame(game)] = .init(pids: pids, settings: Self.settings(game, metal: metal), log: log(of: game), bottle: paths.bottle(game.bottle))
                now.ids.insert(game.id)
            }
            if running.contains(where: { $0.belongs(to: client, steamFolder: nil) }) {
                now.ids.formUnion(library.filter { $0.source == .steam }.map(\.id))
            }
            return now
        }.value
    }

    private static func settings(_ game: Game, metal: Bool) -> String {
        var graphics = game.usesD3DMetal && metal ? "D3DMetal" : "DXMT, chosen by Steam’s bottle"
        if case .program(let path) = game.source {
            graphics = "\(RendererChoice.resolve(game.renderer, program: URL(filePath: path), hasD3DMetal: metal).rawValue), set to \(game.renderer.rawValue)"
        }
        let options = game.launchArguments(hasD3DMetal: metal).joined(separator: " ")
        return "Graphics: \(graphics)\nSpeed-up: \(game.isFaster ? "on" : "off")\nLaunch options: \(options.isEmpty ? "none" : options)"
    }

    public nonisolated func isRunning(_ game: Game) -> Bool { !processes(of: game).isEmpty }

    /// Returns once none of the game's processes has been seen for `grace` seconds.
    private func outlast(_ game: Game, grace: Int) async {
        var quiet = 0
        while quiet < grace, !cancelled.contains(game.id) {
            quiet = isRunning(game) ? 0 : quiet + 1
            guard (try? await Task.sleep(for: .seconds(1))) != nil else { return }
        }
    }

    public func stop(_ id: UUID) async {
        guard let game = games.first(where: { $0.id == id }) else { return }
        await recorder.willStop(PlayedGame(game))
        switch game.source {
        case .program: await Bottle(id: game.bottle, engine: engine).stop()
        // Only the game: Steam and its other downloads go on.
        case .steamApp:
            cancelled.insert(id)
            for p in processes(of: game) { kill(p.pid, SIGKILL) }
        case .steam: await closeSteam(game)
        }
    }

    /// Asks Steam to quit, as its own menu does: it writes its settings, such as Small Mode, only
    /// then. Its games are ended first, or it would wait for them.
    private func closeSteam(_ client: Game) async {
        let bottle = Bottle(id: client.bottle, engine: engine), steam = SteamLibrary(bottle: bottle.url)
        let open = await gamesRunning().games
        for (game, run) in open where game.steamID != nil {
            await recorder.willStop(game)
            for pid in run.pids { kill(pid, SIGKILL) }
        }
        let request = Task { try? await bottle.runSteam(["-shutdown"], sharp: nil, steam: steam, log: log("steam-request")) }
        for _ in 0..<25 where isRunning(client) {
            try? await Task.sleep(for: .seconds(1))
            // Steam has quit, but one of its programs hangs on.
            bottle.endLeftovers(olderThan: 15)
        }
        // Frozen, or still at its first set-up, where it doesn't listen.
        if isRunning(client) { await bottle.stop() }
        request.cancel()
        cancelled.insert(client.id)
    }

    /// Brings back Steam's window after it was closed; Steam itself stays open without one.
    public func showSteam() async {
        let bottle = Bottle(id: Self.steamBottle, engine: engine)
        _ = try? await bottle.runSteam(["steam://open/main"], sharp: nil, steam: SteamLibrary(bottle: bottle.url), log: log("steam-request"))
    }

    public nonisolated func log(_ name: String) -> URL { paths.logs.appending(path: "\(name).log") }

    /// Steam's games write into the log of the client that started them.
    public nonisolated func log(of game: Game) -> URL { log(game.ownsBottle ? game.id.uuidString : "steam") }

    /// The last run of a game, readable and without anything personal.
    public func gameLog(_ game: PlayedGame, version: String) async -> GameLog? {
        guard let record = await recorder.record(of: game) else { return nil }
        let engine = engine.installedVersion ?? "none", steam = SteamLibrary(bottle: paths.bottle(Self.steamBottle))
        return await Task.detached { GameLog(record, version: version, engine: engine, steam: steam) }.value
    }

    // MARK: Changing and removing

    public func update(_ id: UUID, _ change: @Sendable (inout Game) -> Void) throws {
        guard let i = games.firstIndex(where: { $0.id == id }) else { return }
        change(&games[i])
        try store.save(games)
        try Self.noteSpeedUps(games, engine)
    }

    // MARK: Faster games

    /// Where the game's programs lie.
    private static func folder(of game: Game, _ steam: SteamLibrary, _ apps: [SteamLibrary.App]) -> URL? {
        switch game.source {
        case .program(let path): return URL(filePath: path).deletingLastPathComponent()
        case .steamApp(let id): return apps.first { $0.id == id && !$0.folder.isEmpty }.map { steam.root.appending(path: "steamapps/common/\($0.folder)") }
        case .steam: return nil
        }
    }

    /// Notes the chosen games where every starting program looks.
    private static func noteSpeedUps(_ games: [Game], _ engine: Engine) throws {
        let fast = games.filter(\.isFaster), shims = Shims(paths: engine.paths)
        let metal = D3DMetal(paths: engine.paths), modern = metal.isInstalled ? games.filter(\.usesD3DMetal) : []
        let steam = SteamLibrary(bottle: engine.paths.bottle(steamBottle)), apps = fast.isEmpty && modern.isEmpty ? [] : steam.apps()
        func folders(aoe2: Bool) -> [URL] {
            fast.filter { ($0.steamAppID == SpeedUp.aoe2AppID) == aoe2 }.compactMap { folder(of: $0, steam, apps) }
        }
        try shims.speedUp(folders(aoe2: false))
        var aoe2 = folders(aoe2: true)
        if !aoe2.isEmpty, !shims.canHelpAoE2 { aoe2 = [] }
        if !aoe2.isEmpty { try EngineFixes(engine: engine).prepareAoE2() }
        try shims.helpAoE2(aoe2)
        if !modern.isEmpty { try metal.prepareEngine(engine) }
        try shims.useD3DMetal(modern.compactMap { folder(of: $0, steam, apps) })
    }

    public nonisolated func speedUp(for game: Game) async -> SpeedUp? {
        if game.steamAppID == SpeedUp.aoe2AppID { return .aoe2 }
        return await is32Bit(game) ? .arithmetic : nil
    }

    /// Whether a game from Steam can be moved to Apple's DirectX 12, which is only for 64-bit programs.
    public nonisolated func canUseD3DMetal(_ game: Game) async -> Bool {
        guard game.steamAppID != nil, D3DMetal(paths: paths).isInstalled else { return false }
        return await !is32Bit(game)
    }

    private nonisolated func is32Bit(_ game: Game) async -> Bool {
        let paths = paths
        return await Task.detached {
            if case .program(let path) = game.source { return PEFile(url: URL(filePath: path))?.machine == .x86 }
            let steam = SteamLibrary(bottle: paths.bottle(Self.steamBottle))
            guard let folder = Self.folder(of: game, steam, steam.apps()) else { return false }
            return ProgramFinder.candidates(in: folder).contains { PEFile(url: $0)?.machine == .x86 }
        }.value
    }

    /// Whether the last run of a program broke down. Steam's games are judged by the recorder.
    public nonisolated func crashed(_ game: Game) -> Bool { game.ownsBottle && Crash.isIn(log: log(of: game)) }

    /// Removes a game with its bottle. A program the person keeps elsewhere on the Mac is left alone.
    public func remove(_ id: UUID) async throws {
        guard let game = games.first(where: { $0.id == id }) else { return }
        if game.steamAppID != nil { throw LauncherError("Uninstall this game in Steam; it will disappear from here by itself.") }
        let bottle = Bottle(id: game.bottle, engine: engine)
        if bottle.exists {
            await bottle.stop()
            try FileManager.default.removeItem(at: bottle.url)
        }
        try? FileManager.default.removeItem(at: log(of: game))
        await recorder.forget(PlayedGame(game))
        try? FileManager.default.removeItem(at: log("install-\(game.bottle)"))
        games.removeAll { $0.bottle == game.bottle }
        try store.save(games)
    }
}
