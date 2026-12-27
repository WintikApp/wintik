import AppKit
import LauncherKit
import UniformTypeIdentifiers

@MainActor
final class AppModel: ObservableObject {
    enum Phase: Equatable { case welcome, preparing(Engine.Step), ready }
    enum Busy: Equatable { case adding(String), store(String, Double?) }
    /// What a started game is doing until its window appears.
    enum Launch: Equatable { case starting, throughSteam, updating(SteamUpdate) }
    struct Report: Identifiable { let id = UUID(); let games: [PlayedGame]; var crashed = false }
    struct Choice: Identifiable { let id: String; let programs: [URL] }
    struct CloseQuestion {
        let game: Game, open: [String]
    }
    struct Failure: Identifiable { let id = UUID(); let message: String; var log: URL?; var game: Game? }

    let paths: Paths
    let service: GameService
    let engine: Engine
    let art: ArtStore
    let updater: Updater
    private let launched = Date()

    @Published var phase: Phase
    @Published var games: [Game] = []
    @Published var featuredID: UUID?
    /// Started here and not over yet.
    @Published private var playing: Set<UUID> = []
    /// Seen running, whoever started it: Steam opens along with its games.
    @Published private var seen: Set<UUID> = []
    @Published private(set) var closing: Set<UUID> = []
    /// Closed with the button, so whatever the log says is no crash.
    private var closed: Set<UUID> = []
    /// Closing Steam would close these games too, so the person is asked.
    @Published var askToClose: CloseQuestion?
    @Published var askToSpeedUp: Game?
    var running: Set<UUID> { playing.union(seen) }
    @Published var launching: [UUID: Launch] = [:]
    private var windows: [UUID: Set<pid_t>] = [:]
    @Published var busy: Busy?
    @Published var choice: Choice?
    @Published var failure: Failure?
    @Published var editing: Game?
    @Published var showSettings = false
    @Published var askForSupport = false
    @Published var reporting: Report?
    /// The game the "Did it work?" question is about.
    @Published var askAbout: PlayedGame?
    @Published var asksAboutGames: Bool { didSet { verdicts.enabled = asksAboutGames } }
    /// Version of an update that is downloaded and waits for a quiet moment.
    @Published var updateReady: String?
    @Published var autoUpdate: Bool { didSet { defaults.set(autoUpdate, forKey: "autoUpdate") } }
    @Published var language: String? { didSet { L10n.use(language) } }

    private let defaults = UserDefaults.standard

    init() throws {
        paths = .current
        service = try GameService(paths: paths)
        engine = service.engine
        art = ArtStore(paths: paths)
        phase = engine.isReady ? .ready : .welcome
        language = defaults.string(forKey: L10n.defaultsKey)
        autoUpdate = defaults.object(forKey: "autoUpdate") as? Bool ?? true
        updater = Updater(paths: paths)
        asksAboutGames = Self.loadVerdicts(defaults).enabled
    }

    var featured: Game? {
        games.first { $0.id == featuredID } ?? games.max { ($0.lastPlayed ?? $0.added) < ($1.lastPlayed ?? $1.added) }
    }
    var hasSteam: Bool { games.contains { $0.source == .steam } }

    // MARK: First start

    func start() {
        guard !started else { return }
        started = true
        Task {
            await refresh()
            showForDevelopment()
        }
        installWatcher()
        try? Shims(paths: paths).install(from: Bundle.main.bundleURL.appending(path: "Contents/Helpers"))
        if engine.isReady { try? EngineFixes(engine: engine).apply() }
        followGames()
        // A new app version may bring a new engine; games and bottles stay.
        if phase == .welcome, engine.installedVersion != nil { prepare() }
        Task {
            while true {
                await lookForUpdate()
                try? await Task.sleep(for: .seconds(6 * 3600))
            }
        }
    }
    private var started = false

    /// `LAUNCHER_SHOW` opens one of the sheets right away, to look at it.
    private func showForDevelopment() {
        switch ProcessInfo.processInfo.environment["LAUNCHER_SHOW"] {
        case "settings", "license": showSettings = true
        case "support": askForSupport = true
        case "verdict": askAbout = games.last.map(PlayedGame.init)
        case "report": reportProblem()
        case "crash": if let game = games.last { reporting = Report(games: [PlayedGame(game)], crashed: true) }
        case "game": editing = games.first { $0.ownsBottle } ?? games.first
        case "steam": installSteam()
        case "play": if let game = games.first { play(game) }
        case "running", "closing":
            let ids = Set(games.map(\.id))
            if ProcessInfo.processInfo.environment["LAUNCHER_SHOW"] == "closing" { closing = ids }
            Task { try? await Task.sleep(for: .seconds(3.3)); seen = ids }   // after `followGames` has looked
        case "speedup": askToSpeedUp = games.first
        case "close": if let game = games.first { askToClose = CloseQuestion(game: game, open: ["Cossacks 3"]) }
        case "progress": phase = .preparing(.downloading(0.43))
        case "failure": fail(LauncherError("The update could not be verified."))
        default: break
        }
    }

    // MARK: Updates

    private var version: String { Updater.version(of: Bundle.main.bundleURL) ?? "0" }
    private var canUpdate: Bool {
        Uninstaller.isInstalledProperly(Bundle.main.bundleURL, home: paths.home) || Updater.developmentFeed != nil
    }
    /// Nothing the person would lose: no game, installer or open question.
    private var isIdle: Bool {
        if case .preparing = phase { return false }
        return running.isEmpty && busy == nil && choice == nil && editing == nil && failure == nil && !showSettings && askAbout == nil && !askForSupport && reporting == nil && askToClose == nil && askToSpeedUp == nil
    }

    private func lookForUpdate() async {
        guard autoUpdate, canUpdate else { return }
        if updater.readyVersion(current: version) == nil {
            // Offline, no release yet, damaged download: stay quiet and try again later.
            guard let release = try? await updater.latest(), Updater.isNewer(release.version, than: version) else { return }
            do { try await updater.fetch(release, replacing: Bundle.main.bundleURL) } catch { return updater.cleanUp() }
        }
        updateReady = updater.readyVersion(current: version)
        applyUpdateWhenQuiet()
    }

    /// Restarts by itself only right after launch or while the app is in the
    /// background; otherwise a button in the window offers it.
    private func applyUpdateWhenQuiet() {
        guard updateReady != nil, isIdle, Date().timeIntervalSince(launched) < 90 || !NSApp.isActive else { return }
        installUpdate()
    }

    func installUpdate() {
        guard updateReady != nil, isIdle else { return }
        do {
            try updater.launchInstaller(helper: Bundle.main.bundleURL.appending(path: "Contents/Helpers/cleaner"), app: Bundle.main.bundleURL)
            NSApp.terminate(nil)
        } catch {
            updateReady = nil
            fail(error)
        }
    }

    func prepare() {
        phase = .preparing(Engine.hasRosetta ? .downloading(0) : .rosetta)
        Task {
            do {
                if !Engine.hasRosetta { try await Engine.installRosetta() }
                try await engine.install { step in Task { @MainActor in self.phase = .preparing(step) } }
                // Late progress reports must not overwrite the final state.
                await Task.yield()
                phase = .ready
            } catch {
                phase = .welcome
                fail(error)
            }
        }
    }

    private func installWatcher() {
        let app = Bundle.main.bundleURL
        let cleaner = app.appending(path: "Contents/Helpers/cleaner")
        guard Uninstaller.isInstalledProperly(app, home: paths.home), FileManager.default.fileExists(atPath: cleaner.path) else { return }
        Task.detached { [paths] in try? await Uninstaller(paths: paths).installWatcher(app: app, cleaner: cleaner) }
    }

    // MARK: Library

    func refresh() async {
        games = (try? await service.syncSteam()) ?? games
        games.forEach(art.load)
        Task { [service] in await service.prepareVideos() }
    }

    func chooseFile() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.allowedContentTypes = ["exe", "msi", "zip"].compactMap { UTType(filenameExtension: $0) }
        panel.prompt = L("Add")
        panel.message = L("Choose a game: an installer, an .exe file, a .zip archive or a folder")
        if panel.runModal() == .OK, let url = panel.url { add(url) }
    }

    func add(_ url: URL) {
        guard phase == .ready, busy == nil else { return }
        busy = .adding(url.deletingPathExtension().lastPathComponent)
        Task {
            defer { busy = nil }
            do {
                switch try await service.add(url) {
                case .added(let game): await show(game)
                case .choose(let bottle, let programs): choice = Choice(id: bottle, programs: programs)
                }
            } catch { fail(error) }
        }
    }

    func finish(_ choice: Choice, with program: URL?) {
        self.choice = nil
        Task {
            guard let program else { return await service.cancelAdd(bottle: choice.id) }
            do { await show(try await service.register(program, bottle: choice.id)) } catch { fail(error) }
        }
    }

    func installSteam() { install("Steam", service.installSteam) }

    private func install(_ name: String, _ install: @escaping (@escaping @Sendable (Double) -> Void) async throws -> Game) {
        guard phase == .ready, busy == nil else { return }
        busy = .store(name, 0)
        Task {
            defer { busy = nil }
            do {
                let game = try await install { p in Task { @MainActor in if self.busy != nil { self.busy = .store(name, p < 1 ? p : nil) } } }
                await show(game)
                play(game)
            } catch { fail(error) }
        }
    }

    private func show(_ game: Game) async {
        await refresh()
        featuredID = game.id
    }

    func save(_ game: Game) {
        Task {
            do { try await service.update(game.id) { $0 = game } } catch { fail(error) }
            await refresh()
        }
    }

    /// The switch beside Play. Age of Empires II is turned on in its settings, next to the warning about online play.
    func toggle(_ speedUp: SpeedUp, for game: Game) {
        if speedUp == .aoe2, !game.isFaster { return editing = game }
        var game = game
        game.fasterMath = !game.isFaster
        save(game)
    }

    func remove(_ game: Game) {
        Task {
            do {
                try await service.remove(game.id)
                art.forget(game.id)
                featuredID = nil
            } catch { fail(error) }
            await refresh()
        }
    }

    func change(_ picture: ArtStore.Picture, of game: Game) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        if panel.runModal() == .OK, let url = panel.url {
            do { try art.set(picture, url, for: game) } catch { fail(error) }
        }
    }

    // MARK: Playing

    /// Asks once before the first start of Age of Empires II whether to use its fix.
    func play(_ game: Game) {
        if game.steamAppID == SpeedUp.aoe2AppID, game.fasterMath == nil { askToSpeedUp = game } else { launch(game) }
    }

    func answer(_ game: Game, speedUp: Bool) {
        Task {
            do { try await service.update(game.id) { $0.fasterMath = speedUp } } catch { return fail(error) }
            await refresh()
            launch(game)
        }
    }

    private func launch(_ game: Game) {
        guard !closing.contains(game.id), playing.insert(game.id).inserted else { return }
        featuredID = game.id
        launching[game.id] = .starting
        Task { await watch(game) }
        followGames()
        Task {
            await capture.askIfNeeded()
            do {
                let seconds = try await service.play(game.id)
                // The end of a Steam game is seen by `followGames`, whoever started it.
                if service.crashed(game), !closed.contains(game.id) { showCrash(of: PlayedGame(game)) }
                let asked = game.ownsBottle && ask(about: PlayedGame(game), after: seconds)
                noteSession(seconds, mayAsk: !asked)
            } catch {
                if service.crashed(game), !closed.contains(game.id) { showCrash(of: PlayedGame(game)) }
                else { failure = Failure(message: error.localizedDescription, log: service.log(of: game), game: game) }
            }
            closed.remove(game.id)
            playing.remove(game.id)
            seen.remove(game.id)
            launching[game.id] = nil
            windows[game.id] = nil
            await refresh()
            applyUpdateWhenQuiet()
        }
    }

    /// Follows a started game: says what it is waiting for and brings each of its programs forward once.
    private func watch(_ game: Game) async {
        let log = service.log(of: game), service = service
        let steam = Game(title: "", source: .steam, bottle: game.bottle)
        var raised: Set<pid_t> = [], since: [pid_t: Date] = [:]
        while playing.contains(game.id) {
            let (own, client) = await Task.detached {
                (Set(service.processes(of: game).map(\.pid)), game.steamAppID == nil ? [] : Set(service.processes(of: steam).map(\.pid)))
            }.value
            let visible = GameWindows.visible()
            let shown = own.intersection(visible)
            // Steam may have to ask something before the game can start, such as the password.
            // A game gets time to settle first: the copy protection of GTA IV breaks if the window is activated under it.
            for pid in shown where since[pid] == nil { since[pid] = Date() }
            let settled = shown.filter { since[$0].map { Date().timeIntervalSince($0) > 10 } ?? false }
            let fresh = settled.union(own.isEmpty ? client.intersection(visible) : []).subtracting(raised)
            if !fresh.isEmpty, GameWindows.mayComeForward(engine: engine) { fresh.forEach(GameWindows.raise) }
            raised.formUnion(fresh)
            guard playing.contains(game.id) else { return }
            windows[game.id] = shown.isEmpty ? client.intersection(visible) : shown
            let update = game.ownsBottle ? nil : SteamUpdate.read(log)
            let next: Launch? = switch (game.source, update) {
            case (.steam, .downloading?), (.steam, .installing?): .updating(update!)
            case (.steamApp, .downloading?), (.steamApp, .installing?): shown.isEmpty ? .updating(update!) : nil
            default: shown.isEmpty ? (client.isEmpty ? .starting : .throughSteam) : nil
            }
            if launching[game.id] != next { launching[game.id] = next }
            try? await Task.sleep(for: .milliseconds(next == nil ? 1500 : 500))
        }
    }

    func bringForward(_ game: Game) {
        let service = service
        Task {
            let own = await Task.detached { Set(service.processes(of: game).map(\.pid)) }.value
            let shown = own.intersection(GameWindows.visible()).union(windows[game.id] ?? [])
            // Steam goes on without a window once that is closed.
            if shown.isEmpty, game.source == .steam { return await service.showSteam() }
            shown.forEach(GameWindows.raise)
        }
    }

    func stop(_ game: Game) {
        guard !closing.contains(game.id) else { return }
        Task {
            if game.source == .steam {
                let games = await service.gamesRunning().games.keys.filter { $0.steamID != nil }.map(\.title).sorted()
                if !games.isEmpty { return askToClose = CloseQuestion(game: game, open: games) }
            }
            await close(game)
        }
    }

    func close(_ game: Game) async {
        guard closing.insert(game.id).inserted else { return }
        if playing.contains(game.id) { closed.insert(game.id) }
        await service.stop(game.id)
        seen = await service.gamesRunning().ids
        closing.remove(game.id)
    }

    // MARK: Did it work?

    private static func loadVerdicts(_ defaults: UserDefaults) -> VerdictPolicy {
        defaults.data(forKey: "verdicts").flatMap { try? JSONDecoder().decode(VerdictPolicy.self, from: $0) } ?? VerdictPolicy()
    }
    private var verdicts: VerdictPolicy {
        get { Self.loadVerdicts(defaults) }
        set { defaults.set(try? JSONEncoder().encode(newValue), forKey: "verdicts") }
    }

    /// Watches every game that runs, for the logs and to notice Steam games that end.
    private func followGames() {
        guard following == nil else { return }
        following = Task {
            defer { following = nil }
            while true {
                // A game that breaks down while it starts may be there for only a moment.
                try? await Task.sleep(for: .seconds(launching.isEmpty ? 3 : 1))
                let now = await service.gamesRunning()
                for ended in await service.recorder.look(at: now.games) where ended.game.steamID != nil {
                    if ended.crashed { showCrash(of: ended.game) } else { ask(about: ended.game, after: ended.seconds) }
                }
                if seen != now.ids {
                    seen = now.ids
                    if seen.isEmpty { applyUpdateWhenQuiet() }
                }
                if running.isEmpty, await service.recorder.isEmpty { return }
            }
        }
    }
    private var following: Task<Void, Never>?

    /// Takes the place of Wine's own crash window.
    private func showCrash(of game: PlayedGame) {
        guard reporting == nil, askAbout == nil else { return }
        reporting = Report(games: [game], crashed: true)
        if ProcessInfo.processInfo.environment["LAUNCHER_SHOW"] == nil { NSApp.activate() }
    }

    /// Asks once about each game. A game that closed at once is worth asking about too.
    @discardableResult
    private func ask(about game: PlayedGame, after seconds: Double) -> Bool {
        guard seconds > 0, askAbout == nil, reporting == nil, !askForSupport, verdicts.shouldAsk(about: game) else { return false }
        askAbout = game
        return true
    }

    /// `works` is nil when the person skipped the question.
    func answer(_ game: PlayedGame, works: Bool?) {
        verdicts.noteAsked(about: game)
        guard let works else { return }
        let result = GameResult(game, works: works, version: version)
        Task { await result.send() }
    }

    // MARK: Support

    private var donation: DonationPolicy {
        get { defaults.data(forKey: "donation").flatMap { try? JSONDecoder().decode(DonationPolicy.self, from: $0) } ?? DonationPolicy() }
        set { defaults.set(try? JSONEncoder().encode(newValue), forKey: "donation") }
    }

    private func noteSession(_ seconds: Double, mayAsk: Bool) {
        var d = donation
        d.finishedSession(seconds: seconds)
        if mayAsk, askAbout == nil, reporting == nil, !Brand.donationURL.isEmpty, d.shouldAsk() {
            d.lastAsked = Date()
            askForSupport = true
        }
        donation = d
    }

    /// Without a game, the window offers the ones that were played lately.
    func reportProblem(_ game: PlayedGame? = nil) {
        Task {
            var games = await service.recorder.recent().map(\.played)
            if let game, !games.contains(where: { $0.id == game.id }) { games = [] }
            // Nothing to send along: straight to the form.
            guard !games.isEmpty else { return openForm(game) }
            reporting = Report(games: game.map { [$0] } ?? games)
        }
    }

    func openForm(_ game: PlayedGame?, log: GameLog? = nil) {
        let language = L10n.locale.language.languageCode?.identifier ?? "en"
        NSWorkspace.shared.open(ProblemReport.url(language: language, version: version, game: game?.title, log: log?.code))
    }

    func gameLog(_ game: PlayedGame) async -> GameLog? { await service.gameLog(game, version: version) }

    // MARK: Microphone

    let capture = Capture()

    func useMicrophone(_ on: Bool) async {
        capture.want(on)
        await capture.askIfNeeded()
        if on, capture.isBlocked { NSWorkspace.shared.open(Capture.privacySettings) }
    }

    func openSupport() {
        guard let url = URL(string: Brand.donationURL) else { return }
        var d = donation
        d.supported = true
        donation = d
        askForSupport = false
        NSWorkspace.shared.open(url)
    }

    // MARK: Leaving

    /// Deletes everything and moves the app itself to the Trash.
    func uninstall() {
        let bundled = Bundle.main.bundleURL.appending(path: "Contents/Helpers/cleaner")
        do {
            // The helper outlives both the app and its folder, so it runs from a temporary copy.
            let helper = FileManager.default.temporaryDirectory.appending(path: "\(Brand.bundleID)-cleaner")
            try Data(contentsOf: bundled).write(to: helper, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: helper.path)
            let p = Process()
            p.executableURL = helper
            p.arguments = ["--purge", String(ProcessInfo.processInfo.processIdentifier)]
            try p.run()
        } catch { return fail(error) }
        NSWorkspace.shared.recycle([Bundle.main.bundleURL]) { _, _ in
            Task { @MainActor in NSApp.terminate(nil) }
        }
    }

    func fail(_ error: Error, log: URL? = nil) {
        failure = Failure(message: error.localizedDescription, log: log)
    }
}
