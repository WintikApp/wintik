import Foundation
import Testing
@testable import LauncherKit

private func scratch() throws -> URL {
    let u = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
    return u
}
private func touch(_ url: URL, _ bytes: Int = 16) throws {
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data(count: bytes).write(to: url)
}

@Test func purgeRemovesOwnFilesAndNothingElse() throws {
    let home = try scratch()
    let paths = Paths(home: home)
    try touch(paths.bottle("a").appending(path: "drive_c/save.dat"))
    for t in paths.systemTraces { try touch(t) }
    let stranger = home.appending(path: "Library/Application Support/Other/keep.txt")
    let real = home.appending(path: "Documents/precious.txt")
    try touch(stranger); try touch(real)
    // A link inside a bottle must be removed as a link, never followed.
    try FileManager.default.createSymbolicLink(at: paths.bottle("a").appending(path: "docs"), withDestinationURL: home.appending(path: "Documents"))
    #expect(Uninstaller(paths: paths).purge().isEmpty)
    #expect(!FileManager.default.fileExists(atPath: paths.root.path))
    for t in paths.systemTraces { #expect(!FileManager.default.fileExists(atPath: t.path)) }
    #expect(FileManager.default.fileExists(atPath: stranger.path))
    #expect(FileManager.default.fileExists(atPath: real.path))
}

@Test func watcherOnlyForInstalledApp() {
    let home = URL(filePath: "/Users/x", directoryHint: .isDirectory)
    #expect(Uninstaller.isInstalledProperly(URL(filePath: "/Applications/L.app"), home: home))
    #expect(Uninstaller.isInstalledProperly(URL(filePath: "/Users/x/Applications/L.app"), home: home))
    #expect(!Uninstaller.isInstalledProperly(URL(filePath: "/Volumes/L/L.app"), home: home))
}

@Test func findsTheGameAmongHelpers() throws {
    let dir = try scratch().appending(path: "Hollow Night")
    try touch(dir.appending(path: "HollowNight.exe"), 600_000)
    try touch(dir.appending(path: "UnityCrashHandler64.exe"), 1_100_000)
    try touch(dir.appending(path: "unins000.exe"), 3_000_000)
    try touch(dir.appending(path: "_CommonRedist/vcredist/x.exe"), 9_000_000)
    #expect(ProgramFinder.candidates(in: dir).map(\.lastPathComponent) == ["HollowNight.exe"])
}

@Test func classifiesDrops() throws {
    let d = try scratch()
    for n in ["Setup_Game.exe", "game.exe", "a.msi", "b.zip", "c.txt"] { try touch(d.appending(path: n)) }
    #expect(ProgramFinder.classify(d.appending(path: "Setup_Game.exe")) == .installer(d.appending(path: "Setup_Game.exe")))
    #expect(ProgramFinder.classify(d.appending(path: "game.exe")) == .program(d.appending(path: "game.exe")))
    #expect(ProgramFinder.classify(d.appending(path: "c.txt")) == .unsupported(d.appending(path: "c.txt")))
}

@Test func parsesSteamManifest() {
    let app = SteamLibrary.parse("\"AppState\"\n{\n\t\"appid\"\t\t\"620\"\n\t\"name\"\t\t\"Portal \\\"2\\\"\"\n\t\"StateFlags\"\t\t\"4\"\n\t\"installdir\"\t\t\"Portal 2\"\n}")
    #expect(app == .init(id: 620, name: "Portal \"2\"", folder: "Portal 2", installed: true))
}

@Test func splitsArguments() {
    #expect(Shell.split("-windowed  -path \"C:\\My Games\" \"\"") == ["-windowed", "-path", "C:\\My Games", ""])
}

@Test func rejectsGarbagePE() {
    #expect(PEFile(data: Data()) == nil)
    var d = Data(count: 128); d[0] = 0x4D; d[1] = 0x5A; d[0x3C] = 0xFF; d[0x3D] = 0xFF
    #expect(PEFile(data: d) == nil)
}

@Test func donationIsRare() {
    var p = DonationPolicy()
    p.finishedSession(seconds: 5)
    #expect(p.sessions == 0 && !p.shouldAsk())
    for _ in 0..<3 { p.finishedSession(seconds: 900) }
    #expect(p.shouldAsk())
    p.lastAsked = Date()
    #expect(!p.shouldAsk())
    p.lastAsked = Date(timeIntervalSinceNow: -46 * 24 * 3600)
    #expect(p.shouldAsk())
    p.supported = true
    #expect(!p.shouldAsk())
}

@Test func portableGameIsAddedAndRemovedWithoutTouchingItsFiles() async throws {
    let base = try scratch()
    let exe = base.appending(path: "My Game/MyGame.exe")
    try touch(exe, 4096)
    let paths = Paths(home: base, root: base.appending(path: "root"))
    let service = try GameService(paths: paths)
    guard case .added(let game) = try await service.add(exe.deletingLastPathComponent()) else { Issue.record("expected one match"); return }
    #expect(game.title == "My Game")
    #expect(try LibraryStore(paths: paths).load() == [game])
    try await service.remove(game.id)
    #expect(await service.all().isEmpty)
    #expect(FileManager.default.fileExists(atPath: exe.path))
}

@Test func steamGamesFollowTheClient() async throws {
    let base = try scratch()
    let paths = Paths(home: base, root: base.appending(path: "root"))
    let apps = SteamLibrary(bottle: paths.bottle(GameService.steamBottle)).root.appending(path: "steamapps")
    try FileManager.default.createDirectory(at: apps, withIntermediateDirectories: true)
    let manifest = apps.appending(path: "appmanifest_70.acf")
    try "\"appid\" \"70\"\n\"name\" \"Half-Life\"\n\"StateFlags\" \"4\"".write(to: manifest, atomically: true, encoding: .utf8)
    let service = try GameService(paths: paths)
    #expect(try await service.syncSteam().map(\.title) == ["Half-Life"])
    #expect(try await service.syncSteam().count == 1)
    try FileManager.default.removeItem(at: manifest)
    #expect(try await service.syncSteam().isEmpty)
}

@Test func comparesVersions() {
    #expect(Updater.isNewer("0.2.0", than: "0.1.9"))
    #expect(Updater.isNewer("0.10", than: "0.9.5"))
    #expect(!Updater.isNewer("1.0", than: "1.0.0"))
    #expect(!Updater.isNewer("0.1.0", than: "0.2.0"))
}

@Test func readsGitHubRelease() {
    func json(_ digest: String, pre: Bool = false) -> Data {
        Data("""
        {"tag_name":"v0.2.0","draft":false,"prerelease":\(pre),"assets":[
         {"name":"notes.txt","browser_download_url":"https://x/notes.txt","digest":null,"size":1},
         {"name":"\(Brand.name)-0.2.0.dmg","browser_download_url":"https://x/a.dmg","digest":\(digest),"size":9}]}
        """.utf8)
    }
    #expect(Updater.parse(json("\"sha256:ab\"")) == .init(version: "0.2.0", dmg: URL(string: "https://x/a.dmg")!, sha256: "ab", bytes: 9))
    #expect(Updater.parse(json("null")) == nil)          // nothing to check the file against
    #expect(Updater.parse(json("\"sha256:ab\"", pre: true)) == nil)
    #expect(Updater.parse(Data("{\"message\":\"Not Found\"}".utf8)) == nil)
}

@Test func swapReplacesTheAppOrKeepsTheOldOne() throws {
    let base = try scratch()
    let updater = Updater(paths: Paths(home: base, root: base.appending(path: "root")))
    let app = base.appending(path: "Apps/L.app")
    try touch(app.appending(path: "old"))
    #expect(throws: (any Error).self) { try updater.swap(into: app) }   // nothing staged
    #expect(FileManager.default.fileExists(atPath: app.appending(path: "old").path))
    try touch(updater.staged.appending(path: "new"))
    try updater.swap(into: app)
    #expect(FileManager.default.fileExists(atPath: app.appending(path: "new").path))
    #expect(!FileManager.default.fileExists(atPath: app.appending(path: "old").path))
}

@Test func followsTheMacsLanguage() {
    #expect(L10n.systemLanguage(["ru-RU", "en-US"]) == "ru")
    #expect(L10n.systemLanguage(["en-GE", "uk-GE"]) == "en")
    #expect(L10n.systemLanguage(["uk-UA", "ru-UA"]) == "ru")
    #expect(L10n.systemLanguage(["de-DE"]) == "en")
}

@Test func readsSteamsOwnUpdate() {
    #expect(SteamUpdate.parse("[t] Downloading update (1 of 4 KB)...\n[t] Downloading update (128,000 of 256,000 KB)...\n[202") == .downloading(0.5))
    #expect(SteamUpdate.parse("[t] Downloading update (9 of 9 KB)...\n[t] Installing update...") == .installing)
    #expect(SteamUpdate.parse("[t] Update complete, launching Steam...\nGPU info") == .launching)
    #expect(SteamUpdate.parse("nothing here") == nil)
}

@Test func tellsProcessesApart() {
    let client = WindowsProcess(pid: 1, command: #"C:\Program Files (x86)\Steam\Steam.exe"#)
    let game = WindowsProcess(pid: 2, command: #"C:\Program Files (x86)\Steam\steamapps\common\Portal 2\portal2.exe -game"#)
    let steam = Game(title: "", source: .steam, bottle: "steam"), portal = Game(title: "", source: .steamApp(id: 620), bottle: "steam")
    #expect(client.belongs(to: steam, steamFolder: nil) && !game.belongs(to: steam, steamFolder: nil))
    #expect(game.belongs(to: portal, steamFolder: "Portal 2") && !client.belongs(to: portal, steamFolder: "Portal 2"))
    let own = Game(title: "", source: .program(path: "/x/bottles/a/drive_c/Games/Foo/foo.exe"), bottle: "a")
    #expect(WindowsProcess(pid: 3, command: #"C:\games\foo\bin\real.exe"#).belongs(to: own, steamFolder: nil))
    #expect(WindowsProcess(pid: 4, command: "wine /x/bottles/a/drive_c/Games/Foo/foo.exe").belongs(to: own, steamFolder: nil))
    #expect(!WindowsProcess(pid: 5, command: "wine /x/bottles/b/drive_c/Games/Bar/bar.exe").belongs(to: own, steamFolder: nil))
    #expect(ProgramFinder.windowsFolder("/Users/me/Foo/foo.exe") == #"Z:\Users\me\Foo\"#)
}

/// LAUNCHER_TOOLKIT_IMAGE=<image shaped like Apple's toolkit, licence included> swift test
private let toolkitImage = ProcessInfo.processInfo.environment["LAUNCHER_TOOLKIT_IMAGE"]

@Suite struct ToolkitTests {
    private func metal() -> D3DMetal {
        D3DMetal(paths: Paths(root: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)))
    }

    @Test func licenceTextLosesTheQuestion() {
        let output = "Terms\n\n1. Be kind.\nAgree Y/N? hdiutil: attach canceled\n"
        #expect(DiskImage.licenseText(output) == "Terms\n\n1. Be kind.")
    }

    @Test(.enabled(if: toolkitImage != nil)) func asksBeforeAccepting() async throws {
        let metal = metal(), image = URL(filePath: toolkitImage ?? "")
        defer { try? FileManager.default.removeItem(at: metal.paths.root) }
        try FileManager.default.createDirectory(at: metal.paths.root, withIntermediateDirectories: true)
        await #expect(throws: CancellationError.self) { try await metal.importImage(image) { _ in false } }
        #expect(!metal.isInstalled)
        try await metal.importImage(image) { text in text.contains("Be kind") && !text.contains("Y/N") }
        #expect(metal.isInstalled)
    }

    @Test func refusesWhatIsNotAnImage() async throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).dmg")
        try Data("not an image".utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        await #expect(throws: LauncherError.self) { try await metal().importImage(file) { _ in true } }
    }
}

@Test func reportFillsTheForm() {
    let url = ProblemReport.url(language: "ru", version: "1.2", game: "A+B & C").absoluteString
    #expect(url.contains("1FAIpQLSeionuha") && url.contains("hl=ru") && url.contains("entry.1501290939=1.2"))
    #expect(url.contains("entry.1723581346=A%2BB%20%26%20C"))
    #expect(ProblemReport.url(language: "de", version: "1").absoluteString.contains("hl=en"))
}

@Test func seesWhereSteamIsStuck() {
    let start = "[1] Startup - webhelper launched pid: 4\n", created = "[2] UB-65536: STARTUP BrowserCreated t=2.0\n"
    let good = start + created + "[3] SP Shared JS Context: STARTUP LoadStart t=3.5\n"
    #expect(SteamStartup.read("") == .notYet)
    #expect(SteamStartup.read(start) == .notYet)
    #expect(SteamStartup.read(good) == .loaded)
    // An earlier good start says nothing about this one.
    #expect(SteamStartup.read(good + start + created) == .loading(attempt: 3))
}

@Test func seesGamesEnd() {
    let hl = PlayedGame(title: "Half-Life 2", steamID: 220), other = PlayedGame(title: "Portal", steamID: 400), t = Date()
    var s = GameSessions(grace: 8)
    #expect(s.update([hl], now: t).isEmpty)
    #expect(s.update([hl, other], now: t + 60).isEmpty)
    // The starter has closed, the game opens a moment later.
    #expect(s.update([other], now: t + 63).isEmpty)
    #expect(s.update([hl, other], now: t + 66).isEmpty)
    #expect(s.update([other], now: t + 75) == [.init(game: hl, seconds: 66)])
    #expect(!s.isEmpty)
}

@Test func asksOnceAboutAGame() throws {
    let hl = PlayedGame(title: "Half-Life 2", steamID: 220)
    var p = VerdictPolicy()
    #expect(p.shouldAsk(about: hl))
    p.noteAsked(about: hl)
    p = try JSONDecoder().decode(VerdictPolicy.self, from: JSONEncoder().encode(p))
    #expect(!p.shouldAsk(about: hl) && p.shouldAsk(about: PlayedGame(title: "Portal", steamID: 400)))
    p.enabled = false
    #expect(!p.shouldAsk(about: PlayedGame(title: "Portal", steamID: 400)))
}

@Test func resultCarriesOnlyWhatWasPromised() {
    let r = GameResult(PlayedGame(title: "A+B & C", steamID: 7), works: false, version: "1.2")
    let body = String(decoding: r.post.request.httpBody!, as: UTF8.self)
    #expect(body.contains("A%2BB%20%26%20C") && body.contains("entry.1970827425=does%20not%20work"))
    #expect(r.fields.count == 7 && !body.contains(NSUserName()) && !body.contains(NSFullUserName()))
}

@Test func reportNamesTheLog() {
    #expect(ProblemReport.url(language: "en", version: "1.2", log: "KFQ347").absoluteString.contains("entry.1501290939=1.2,%20log%20KFQ347"))
}

@Test func threadsComeDownToALineEach() {
    // From Left 4 Dead 2 waiting for an answer about the microphone.
    let sample = """
    Call graph:
        576 Thread_1186191   DispatchQueue_1: com.apple.main-thread  (serial)
        + 576 start  (in dyld) + 3253  [0x3002340f5]
        +   576 __wine_main  (in ntdll.so) + 463  [0x2086e0a1f]
        576 Thread_1186193: com.apple.rosetta.exceptionserver
        + 472 ???  (in Rosetta Runtime Routines)  [0x7ff7ffd46ed0]
        576 Thread_1186197
        + 576 __wine_unix_call_dispatcher  (in ntdll.so) + 244  [0x2086f5c44]
        +   576 unix_create_stream  (in winecoreaudio.so) + 1166  [0x21f2427be]
        +   ! 570 CoreAudio_request_capture_authorization  (in winecoreaudio.so) + 252  [0x21f241c5c]
        +   ! 6 something_else  (in winecoreaudio.so) + 2  [0x21f241c5c]
        576 Thread_1186251
        + 576 NtWaitForSingleObject  (in ntdll.so) + 183  [0x20870ca27]
        576 Thread_1186252
        + 576 NtWaitForSingleObject  (in ntdll.so) + 183  [0x20870ca27]

    Total number in stack (recursive counted multiple, when >=5):

    Binary Images:
           0x200000000 -        0x200001ff7 +wine (11.19 - 0) <AA953E59> /Users/*/wine
           0x2087d5000 -        0x20f19effb  libz.dylib (0) <2E5CCE83> /usr/lib/libz.dylib
    """
    #expect(ThreadSample.condense(sample) == """
    DispatchQueue_1: com.apple.main-thread (serial): __wine_main (ntdll.so) < start (dyld)
    com.apple.rosetta.exceptionserver: (only Windows code)
    GAME'S MAIN THREAD: CoreAudio_request_capture_authorization (winecoreaudio.so) < unix_create_stream (winecoreaudio.so)
    thread: NtWaitForSingleObject (ntdll.so)  [2 alike]
    Loaded: wine
    """)
}

@Test func logForgetsThePerson() {
    let users = "\"users\"\n{\n\t\"76561198000000001\"\n\t{\n\t\t\"AccountName\"\t\t\"ann_lee\"\n\t\t\"PersonaName\"\t\t\"Ann ♕ Lee\"\n"
    let names = LogPrivacy.names(inLoginUsers: users)
    #expect(names == ["ann_lee", "Ann ♕ Lee"])
    let raw = """
    err:module:load_dll C:\\users\\crossover\\x.dll in /Users/ann/Games/a.exe and Z:\\Users\\ann\\b
    Hello Ann ♕ Lee (ann_lee), 76561198000000001 [U:1:39734273] userdata\\39734273\\550
    mail a.lee@example.com from 192.168.100.5:27015 https://example.com/x?key=abc&u=1
    steam.exe -login ann_lee hunter2pass token=abc123 sha 9f86d081884c7d659a2feaa0c55ad015a3bf4f1b
    err:d3d:wined3d_adapter_create 11.19 0x7ff8092dabc6
    """
    let clean = LogPrivacy.clean(raw, names: names, secrets: true)
    for secret in ["/ann", "\\ann", "ann_lee", "Lee", "7656", "39734273", "example.com ", "192.168", "key=abc", "abc123", "9f86d", "a.lee"] {
        #expect(!clean.contains(secret), "\(secret) in \(clean)")
    }
    #expect(clean.contains("users\\crossover\\x.dll") && clean.contains("/Users/<user>/Games/a.exe"))
    #expect(clean.contains("err:d3d:wined3d_adapter_create 11.19 0x7ff8092dabc6"))
}

@Test func outputLosesRepeats() {
    let raw = "[mvk-info] MoltenVK\n\tmodel: Apple M1\n01a8:err:x same\n020c:err:x same\n020c:err:y other\n"
    #expect(GameLog.tidy(raw) == "01a8:err:x same  [×2]\n020c:err:y other")
    #expect(GameLog.clip(String(repeating: "я", count: 100_000), to: GameLog.limit).utf16.count <= GameLog.limit)
}

@Suite struct RecorderTests {
    @Test func keepsTheRunAfterTheLogIsOverwritten() async throws {
        let paths = Paths(root: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory))
        defer { try? FileManager.default.removeItem(at: paths.root) }
        try paths.createFolders()
        let log = paths.logs.appending(path: "steam.log"), game = PlayedGame(title: "Half-Life 2", steamID: 220), t = Date()
        try Data((String(repeating: "old line\n", count: 1000) + "020c:err:hl2 broke\n").utf8).write(to: log)
        let recorder = RunRecorder(paths: paths)
        // This very process stands in for the game.
        let run = RunRecorder.Running(pids: [getpid()], settings: "Graphics: test", log: log)
        #expect(await recorder.look(at: [game: run], now: t).isEmpty)
        #expect(await recorder.look(at: [game: run], now: t + 60).isEmpty)
        #expect(await recorder.look(at: [:], now: t + 70).count == 1)
        #expect(await recorder.isEmpty)
        try Data("a new start\n".utf8).write(to: log)
        let record = try #require(await RunRecorder(paths: paths).recent().first)
        let text = GameLog(record, version: "1.2", engine: "v1", steam: SteamLibrary(bottle: paths.bottle("steam"))).text
        #expect(text.contains("Half-Life 2 (Steam 220)") && text.contains("Ran for 60 s") && text.contains("020c:err:hl2 broke"))
        #expect(!text.contains("a new start") && record.peakMemory > 0)
        await recorder.forget(game)
        #expect(await RunRecorder(paths: paths).recent().isEmpty)
    }

    /// LAUNCHER_LIVE_LOG=1 sends one full-size log to the real form.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["LAUNCHER_LIVE_LOG"] != nil)) func sendsAFullLog() async throws {
        let paths = Paths(root: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory))
        defer { try? FileManager.default.removeItem(at: paths.root) }
        try paths.createFolders()
        let log = paths.logs.appending(path: "x.log")
        try Data((0..<900).map { "020c:err:test строка \($0) = + \"quoted\" & more" }.joined(separator: "\n").utf8).write(to: log)
        var record = RunRecord(game: PlayedGame(title: "Wintik test"), settings: "", logFile: log, logStart: 0)
        record.threads = String(repeating: "поток: ждёт\n", count: 2000)
        let sent = GameLog(record, version: "test", engine: "test", steam: SteamLibrary(bottle: paths.root))
        print("LIVE \(sent.code) \(sent.text.utf16.count) end: \(sent.text.suffix(60))")
        #expect(await sent.send())
    }
}

/// LAUNCHER_LIVE_PID=<a Windows program that hangs> LAUNCHER_HOME=<where to keep its log>
/// follows it like a game until its threads are noted.
@Test(.enabled(if: ProcessInfo.processInfo.environment["LAUNCHER_LIVE_PID"] != nil)) func notesWhatAHungGameWaitsFor() async throws {
    let pid = try #require(pid_t(ProcessInfo.processInfo.environment["LAUNCHER_LIVE_PID"] ?? "")), paths = Paths.current
    let recorder = RunRecorder(paths: paths), game = PlayedGame(title: "Terraria", steamID: 105600)
    let run = RunRecorder.Running(pids: [pid], settings: "Graphics: test\nLaunch options: none", log: paths.logs.appending(path: "steam.log"))
    for _ in 0..<13 {
        _ = await recorder.look(at: [game: run])
        try await Task.sleep(for: .seconds(2))
    }
    _ = await recorder.look(at: [:], now: Date() + 9)
    let record = try #require(await recorder.recent().first)
    print(GameLog(record, version: "test", engine: "test", steam: SteamLibrary(bottle: paths.bottle("steam"))).text)
    #expect(record.threads?.contains("GAME'S MAIN THREAD") == true && record.waited ?? 0 >= 20)
}

@Test func shimsAreLoadedOnlyWhenTheyAreThere() throws {
    let paths = Paths(home: try scratch()), shims = Shims(paths: paths)
    var env: [String: String] = [:]
    shims.apply(to: &env, microphone: false)
    #expect(env.isEmpty)

    let app = try scratch()
    for name in ["capture.dylib", "glsl.dylib", "x87.dylib", "x87sidecar", "softfault"] { try touch(app.appending(path: name)) }
    try shims.install(from: app)
    let root = paths.root.path
    shims.apply(to: &env, microphone: false)
    #expect(env == ["DYLD_INSERT_LIBRARIES": "\(root)/capture.dylib:\(root)/glsl.dylib:\(root)/x87.dylib"])
    shims.apply(to: &env, microphone: true)
    #expect(env == ["DYLD_INSERT_LIBRARIES": "\(root)/glsl.dylib:\(root)/x87.dylib"])
    #expect(FileManager.default.isExecutableFile(atPath: "\(root)/x87sidecar"))

    let list = paths.root.appending(path: "x87.txt")
    try shims.speedUp([URL(filePath: "/Games/Old Game")])
    #expect(try String(contentsOf: list, encoding: .utf8) == "/Games/Old Game\n")
    try shims.speedUp([])
    #expect(!FileManager.default.fileExists(atPath: list.path))
}

@Test func aGameWithOnlySharedFilesIsNotListed() {
    func manifest(_ flags: Int) -> String { "\"AppState\"\n{\n\t\"appid\"\t\t\"42690\"\n\t\"name\"\t\t\"Multiplayer\"\n\t\"StateFlags\"\t\t\"\(flags)\"\n\t\"installdir\"\t\t\"Game\"\n}" }
    #expect(SteamLibrary.parse(manifest(4))?.installed == true)
    #expect(SteamLibrary.parse(manifest(4 | 64)) == nil)
}

@Test func oldGamesThatNeedItAreSpedUpUnlessThePersonSaysNo() {
    var known = Game(title: "", source: .steamApp(id: 41070), bottle: "steam")
    #expect(known.isFaster)
    known.fasterMath = false
    #expect(!known.isFaster)
    var other = Game(title: "", source: .steamApp(id: 1), bottle: "steam")
    #expect(!other.isFaster && !Game(title: "", source: .steam, bottle: "steam").isFaster)
    other.fasterMath = true
    #expect(other.isFaster)
}

@Test func fixesReachTheEngineAndOnlyAoE2GetsItsOwn() async throws {
    let paths = Paths(home: try scratch()), engine = Engine(paths: paths), fixes = try scratch(), fm = FileManager.default
    let d3d11 = engine.libraries.appending(path: "DXMT/x64/d3d11.dll"), unix = "lib/wine/x86_64-unix/ntdll.so"
    try touch(d3d11); try touch(engine.wineRoot.appending(path: unix))
    try touch(engine.wineRoot.appending(path: "lib/wine/x86_64-windows/kernel32.dll"))
    try touch(fixes.appending(path: "x64/d3d11.dll"), 5); try touch(fixes.appending(path: "ntdll.so"), 7)
    let copy = paths.engine.appending(path: "aoe2/Wine/\(unix)"), shims = Shims(paths: paths)

    try EngineFixes(engine: engine, source: fixes).apply()
    #expect(try Data(contentsOf: d3d11).count == 5)
    #expect(!fm.fileExists(atPath: copy.path))
    // A new engine takes the copy away; it comes back for those who use it.
    try shims.helpAoE2([URL(filePath: "/Games/AoE2DE")])
    try EngineFixes(engine: engine, source: fixes).apply()
    #expect(try Data(contentsOf: copy).count == 7)
    #expect(engine.sharesPrograms(with: paths.engine.appending(path: "aoe2/Wine")))
    #expect(try Data(contentsOf: engine.wineRoot.appending(path: unix)).count == 16)
}

@Test func directX12GetsAnEngineOfItsOwn() async throws {
    let paths = Paths(home: try scratch()), engine = Engine(paths: paths), metal = D3DMetal(paths: paths), fm = FileManager.default
    let dll = "wine/x86_64-windows/d3d12.dll", link = "wine/x86_64-unix/d3d12.so"
    try touch(engine.wineRoot.appending(path: "lib/\(dll)"))
    try touch(engine.wineRoot.appending(path: "lib/external/README"))
    try touch(engine.wineRoot.appending(path: "lib/wine/x86_64-unix/ntdll.so"))
    try touch(engine.wineRoot.appending(path: "lib/wine/x86_64-windows/kernel32.dll"))
    try metal.prepareEngine(engine)
    #expect(!fm.fileExists(atPath: metal.wineRoot.path))
    // What 0.1.19 left behind: a plain copy, in which Steam's overlay crashes the game.
    try fm.createDirectory(at: metal.wineRoot.deletingLastPathComponent(), withIntermediateDirectories: true)
    try fm.copyItem(at: engine.wineRoot, to: metal.wineRoot)
    #expect(!engine.sharesPrograms(with: metal.wineRoot))

    try touch(paths.d3dmetal.appending(path: dll), 5)
    try touch(paths.d3dmetal.appending(path: "external/libd3dshared.dylib"), 7)
    try touch(paths.d3dmetal.appending(path: "external/D3DMetal.framework/D3DMetal"))
    try fm.createDirectory(at: paths.d3dmetal.appending(path: "wine/x86_64-unix"), withIntermediateDirectories: true)
    try fm.createSymbolicLink(atPath: paths.d3dmetal.appending(path: link).path, withDestinationPath: "../../external/libd3dshared.dylib")
    try metal.prepareEngine(engine)
    #expect(try Data(contentsOf: metal.wineRoot.appending(path: "lib/\(dll)")).count == 5)
    #expect(engine.sharesPrograms(with: metal.wineRoot))
    #expect(try Data(contentsOf: metal.wineRoot.appending(path: "lib/\(link)")).count == 7)
    #expect(try Data(contentsOf: engine.wineRoot.appending(path: "lib/\(dll)")).count == 16)
    #expect(engine.enginesWithoutPluginList().map(\.wine.path) == [engine.wineRoot.path, metal.wineRoot.path])
    try touch(engine.pluginList); try touch(paths.engine.appending(path: "d3dmetal/gstreamer.bin"))
    #expect(engine.enginesWithoutPluginList().isEmpty)
    try metal.remove()
    #expect(!fm.fileExists(atPath: metal.wineRoot.path))
}

@Test func knownGamesGetWhatTheyNeed() {
    var game = Game(title: "", source: .steamApp(id: 41070), bottle: "steam")
    game.arguments = "-a"
    #expect(game.launchArguments(hasD3DMetal: false) == ["-a", "+gfx_strAPI", "OpenGL"])
    game.arguments = "+gfx_strAPI Direct3D9"
    #expect(game.launchArguments(hasD3DMetal: false) == ["+gfx_strAPI", "Direct3D9"])
    #expect(Game(title: "", source: .steamApp(id: 1), bottle: "steam").launchArguments(hasD3DMetal: false).isEmpty)
    var modern = Game(title: "", source: .steamApp(id: 4275420), bottle: "steam")
    #expect(modern.usesD3DMetal)
    #expect(modern.launchArguments(hasD3DMetal: true) == ["-dx12"])
    #expect(modern.launchArguments(hasD3DMetal: false).isEmpty)
    modern.usesD3DMetal = false
    #expect(!modern.usesD3DMetal && modern.launchArguments(hasD3DMetal: true).isEmpty)
}

@Test func coversAreFoundWhereSteamKeepsThem() throws {
    let steam = SteamLibrary(bottle: try scratch()), cache = steam.root.appending(path: "appcache/librarycache")
    let server = "https://shared.steamstatic.com/store_item_assets/steam/apps"
    #expect(steam.sources(.cover, of: 7).map(\.absoluteString) == ["\(server)/7/library_600x900.jpg"])
    let new = cache.appending(path: "7/ab12/library_capsule.jpg"), old = cache.appending(path: "8/library_600x900.jpg")
    try touch(new); try touch(old)
    #expect(steam.sources(.cover, of: 7).map(\.lastPathComponent) == ["library_600x900.jpg", "library_capsule_2x.jpg", "library_capsule.jpg", "library_capsule.jpg"])
    #expect(steam.sources(.cover, of: 7)[1].absoluteString == "\(server)/7/ab12/library_capsule_2x.jpg")
    #expect(steam.sources(.cover, of: 7).last?.resolvingSymlinksInPath().path == new.resolvingSymlinksInPath().path)
    #expect(steam.sources(.cover, of: 8).map(\.isFileURL) == [false, true])
    #expect(steam.sources(.hero, of: 8).count == 1)
}

@Test func crashesAreToldFromQuitting() async throws {
    for code: Int64 in [-1073741819, 0xC000_0005, -529697949] { #expect(Crash.isCrash(code)) }
    for code: Int64 in [0, 1, 5, -1, 0xC000_013A] { #expect(!Crash.isCrash(code)) }

    let paths = Paths(home: try scratch()), steam = SteamLibrary(bottle: paths.bottle("steam"))
    let noted = steam.root.appending(path: "logs/gameprocess_log.txt"), log = paths.logs.appending(path: "steam.log")
    try touch(noted); try touch(log)
    let game = PlayedGame(title: "Old", steamID: 7), now = Date()
    let stamp = DateFormatter()
    stamp.locale = Locale(identifier: "en_US_POSIX")
    stamp.dateFormat = "yyyy-MM-dd HH:mm:ss"
    func line(_ after: Double, _ code: Int) -> String { "[\(stamp.string(from: now + after))] AppID 7 no longer tracking PID 9, exit code \(code)\n" }
    // The crash of an earlier run doesn't count, that of this one does.
    for (text, crashed) in [(line(-30, -1073741819) + line(20, 0), false), (line(20, -1073741819), true)] {
        try Data(text.utf8).write(to: noted)
        let recorder = RunRecorder(paths: paths)
        _ = await recorder.look(at: [game: .init(pids: [], settings: "", log: log)], now: now)
        let ended = await recorder.look(at: [:], now: now + 30)
        #expect(ended.map(\.crashed) == [crashed])
    }

    // A program that breaks at once still leaves a log, with Wine's description but not the raw memory.
    let own = Paths(home: try scratch()), bottle = own.bottle("b"), run = own.logs.appending(path: "own.log")
    try touch(run); try touch(bottle.appending(path: "drive_c/\(Crash.file)"))
    try Data("wine: Unhandled page fault on read access\n".utf8).write(to: run)
    try Data("Unhandled exception: page fault\nStack dump:\n0x0036fe4c:  004014f2 00152cf0\nBacktrace:\n".utf8).write(to: bottle.appending(path: "drive_c/\(Crash.file)"))
    #expect(Crash.isIn(log: run))
    let recorder = RunRecorder(paths: own), old = PlayedGame(title: "Own")
    await recorder.add(old, .init(pids: [], settings: "", log: run, bottle: bottle), started: now - 5)
    let record = try #require(await recorder.record(of: old))
    #expect(record.crash == "Unhandled exception: page fault\nStack dump:\nBacktrace:")
    #expect(GameLog(record, version: "1", engine: "1", steam: steam).text.contains("== Crash\nUnhandled exception"))
    #expect(Crash.text(bottle: bottle, since: Date() + 60) == nil)
}

@Test func rockstarLauncherGetsDXVK() throws {
    let paths = Paths(home: try scratch()), engine = Engine(paths: paths), fm = FileManager.default
    let bottle = Bottle(id: "steam", engine: engine), steam = SteamLibrary(bottle: bottle.url)
    let club = bottle.url.appending(path: "drive_c/Program Files/Rockstar Games/Social Club")
    for f in ["DXVK/x64/d3d11.dll", "DXVK/x64/d3d10core.dll", "Wine/lib/wine/x86_64-windows/dxgi.dll"] { try touch(engine.libraries.appending(path: f)) }
    try bottle.equipSteam(steam)
    #expect(!fm.fileExists(atPath: club.path))   // no Rockstar, nothing made
    try touch(club.appending(path: "SocialClubHelper.exe"))
    try bottle.equipSteam(steam)
    #expect(Set(try fm.contentsOfDirectory(atPath: club.path)) == ["SocialClubHelper.exe", "d3d11.dll", "d3d10core.dll", "dxgi.dll"])
}

@Test func nothingIsEndedWhileTheServerIsNotKnownToBeGone() throws {
    let paths = Paths(home: try scratch()), bottle = Bottle(id: "a", engine: Engine(paths: paths)), fm = FileManager.default
    #expect(!bottle.serverIsGone)   // no such bottle
    try fm.createDirectory(at: bottle.url, withIntermediateDirectories: true)
    #expect(!bottle.serverIsGone)   // never had a server, so nothing is known
    #expect(bottle.endLeftovers(among: [WindowsProcess(pid: getpid(), command: "")]).isEmpty)
}

@Test func tellsAProcessFolderAndAge() {
    #expect(WindowsProcess.folder(of: getpid()) == FileManager.default.currentDirectoryPath)
    #expect((0..<3600).contains(WindowsProcess.age(of: getpid())))
}

/// Needs a real engine: `LAUNCHER_LIVE_BOTTLE` names a throwaway bottle in `LAUNCHER_HOME`.
@Test(.enabled(if: ProcessInfo.processInfo.environment["LAUNCHER_LIVE_BOTTLE"] != nil)) func endsProgramsThatOutliveTheirServer() async throws {
    try #require(ProcessInfo.processInfo.environment["LAUNCHER_HOME"]?.isEmpty == false)   // never the person's own games
    let engine = Engine(paths: .current), bottle = Bottle(id: ProcessInfo.processInfo.environment["LAUNCHER_LIVE_BOTTLE"] ?? "", engine: engine)
    try bottle.createIfNeeded()
    func left() -> [WindowsProcess] { WindowsProcess.running(engine: engine).filter { WindowsProcess.folder(of: $0.pid).hasPrefix(bottle.url.path + "/") } }
    func begin() async throws -> Process {
        let p = Process(), input = Pipe()
        p.executableURL = engine.wine; p.arguments = ["cmd"]; p.environment = bottle.environment(); p.standardInput = input
        p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        try p.run()
        try await Task.sleep(for: .seconds(8))
        return p
    }
    var program = try await begin()
    let before = left().count
    #expect(before > 0 && !bottle.serverIsGone)
    #expect(bottle.endLeftovers().isEmpty && left().count >= before)   // a living bottle is left alone

    _ = try await Shell.run("/usr/bin/pkill", ["-9", "-f", engine.paths.root.path + "/.*wineserver"])
    try await Task.sleep(for: .seconds(3))
    #expect(bottle.serverIsGone && !left().isEmpty)
    #expect(bottle.endLeftovers(olderThan: 3600).isEmpty)
    #expect(!bottle.endLeftovers().isEmpty)
    try await Task.sleep(for: .seconds(1))
    #expect(left().isEmpty)
    if program.isRunning { program.terminate() }

    program = try await begin()
    #expect(!left().isEmpty)
    await bottle.stop()
    try await Task.sleep(for: .seconds(1))
    #expect(left().isEmpty)
}
