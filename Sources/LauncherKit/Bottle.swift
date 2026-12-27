import Darwin
import Foundation

/// An isolated Windows C: drive. Every game gets its own, cloned from one
/// prepared template: on APFS a clone is instant and takes no extra space.
public struct Bottle: Sendable {
    public let url: URL
    public let engine: Engine

    public init(id: String, engine: Engine) {
        self.url = engine.paths.bottle(id)
        self.engine = engine
    }
    private init(url: URL, engine: Engine) { self.url = url; self.engine = engine }

    public var exists: Bool { FileManager.default.fileExists(atPath: url.appending(path: "system.reg").path) }
    public var driveC: URL { url.appending(path: "drive_c", directoryHint: .isDirectory) }

    public func createIfNeeded() throws {
        guard !exists else { return }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? FileManager.default.removeItem(at: url)
        try FileManager.default.copyItem(at: engine.paths.template, to: url)
    }

    static func buildTemplate(engine: Engine) async throws {
        let fm = FileManager.default
        let final = engine.paths.template
        guard !fm.fileExists(atPath: final.appending(path: "system.reg").path) else { return }
        let bottle = Bottle(url: engine.paths.root.appending(path: "template.partial", directoryHint: .isDirectory), engine: engine)
        try? fm.removeItem(at: bottle.url)
        try fm.createDirectory(at: bottle.url, withIntermediateDirectories: true)
        let log = engine.paths.logs.appending(path: "setup.log")
        let r = try await Shell.run(engine.wine.path, ["wineboot", "--init"], env: bottle.environment(), log: log)
        await bottle.waitForServer()
        guard r.code == 0, bottle.exists else { throw LauncherError("Windows environment could not be prepared (code %d).", r.code) }
        try bottle.detachFromHome()
        try await bottle.hideCrashWindow()
        await bottle.waitForServer()
        try fm.moveItem(at: bottle.url, to: final)
    }

    /// Wine links "My Documents" and friends to the real home folder, some of them
    /// nested. Games would then scatter saves over the Mac, so each link that
    /// leaves the bottle becomes an ordinary folder inside it.
    func detachFromHome() throws {
        let fm = FileManager.default
        let users = driveC.appending(path: "users")
        guard let walker = fm.enumerator(at: users, includingPropertiesForKeys: [.isSymbolicLinkKey]) else { return }
        var links: [URL] = []
        for case let item as URL in walker where (try? item.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == true {
            links.append(item)
        }
        for link in links where try fm.destinationOfSymbolicLink(atPath: link.path).hasPrefix("/") {
            try fm.removeItem(at: link)
            try fm.createDirectory(at: link, withIntermediateDirectories: true)
        }
    }

    // MARK: Running

    public func environment(renderer: Renderer? = .wine) -> [String: String] {
        let inherited = ProcessInfo.processInfo.environment
        var env: [String: String] = [:]
        for key in ["HOME", "USER", "LOGNAME", "TMPDIR", "LANG", "LC_ALL", "PATH", "SHELL"] { env[key] = inherited[key] }
        if env["LANG"] == nil { env["LANG"] = Locale.current.identifier(.icu).prefix(5) + ".UTF-8" }
        env["WINEPREFIX"] = url.path
        env["WINEDEBUG"] = "fixme-all"
        env["WINEMSYNC"] = "1"
        env["WINEESYNC"] = "1"
        // No Start-menu shortcuts or file associations on the Mac.
        var overrides = ["winemenubuilder.exe=d"]
        switch renderer {
        case .dxmt: overrides.append("dxgi,d3d11,d3d10core=n,b")
        case .dxvk: overrides.append("d3d11,d3d10core=n,b;dxgi=b")   // this DXVK build runs on Wine's own dxgi
        case .d3dmetal?:
            overrides.append("dxgi,d3d10,d3d10core,d3d11,d3d12,d3d12core=b")
            env["CX_APPLEGPTK_LIBD3DSHARED_PATH"] = D3DMetal(paths: engine.paths).sharedLibrary.path
        // Say "builtin" outright: another translator's files may be left from an earlier run.
        case .auto, .wine: overrides.append("dxgi,d3d11,d3d10core=b")
        case nil: break   // the bottle's registry decides per program, see `prepareForSteam`
        }
        env["WINEDLLOVERRIDES"] = overrides.joined(separator: ";")
        env["GST_REGISTRY"] = engine.pluginList.path
        env["DXVK_ASYNC"] = "1"
        env["DXVK_LOG_LEVEL"] = "none"
        env["STEAM_DISABLE_CEF_SANDBOX"] = "1"
        Shims(paths: engine.paths).apply(to: &env, microphone: Capture().isAllowed)
        return env
    }

    /// Puts the chosen Direct3D translator into the bottle's system folders.
    public func apply(_ renderer: Renderer) throws {
        let fm = FileManager.default
        let source: String, names: [String]
        switch renderer {
        case .dxmt: (source, names) = ("DXMT", ["d3d11.dll", "dxgi.dll", "d3d10core.dll", "winemetal.dll"])
        case .dxvk: (source, names) = ("DXVK", ["d3d11.dll", "d3d10core.dll"])
        default: return
        }
        for (arch, folder) in [("x64", "system32"), ("x32", "syswow64")] {
            let from = engine.libraries.appending(path: "\(source)/\(arch)")
            let to = driveC.appending(path: "windows/\(folder)")
            guard fm.fileExists(atPath: to.path) else { continue }
            for name in names {
                let src = from.appending(path: name), dst = to.appending(path: name)
                guard fm.fileExists(atPath: src.path) else { continue }
                if fm.contentsEqual(atPath: src.path, andPath: dst.path) { continue }
                try? fm.removeItem(at: dst)
                try fm.copyItem(at: src, to: dst)
            }
        }
    }

    public func run(_ args: [String], renderer: Renderer = .wine, cwd: URL? = nil, log: URL) async throws -> Int32 {
        try createIfNeeded()
        try await hideCrashWindow()
        try apply(renderer)
        let metal = D3DMetal(paths: engine.paths)
        if renderer == .d3dmetal { try metal.prepareEngine(engine) }
        return try await Shell.run((renderer == .d3dmetal ? metal.wine : engine.wine).path, args, env: environment(renderer: renderer), cwd: cwd, log: log).code
    }

    // MARK: Steam

    /// Steam draws its windows from a second process, which only DXVK can do; the
    /// games it starts are better off with DXMT. Both live in one bottle, so the
    /// split is made per program: DXVK sits next to Steam's own executables and the
    /// registry holds the load order. `WINEDLLOVERRIDES` would leak into the games.
    public func prepareForSteam(_ steam: SteamLibrary) async throws {
        try apply(.dxmt)
        try equipSteam(steam)
        let fm = FileManager.default
        try await hideCrashWindow()
        let marker = url.appending(path: ".steam-ready-1")
        guard !fm.fileExists(atPath: marker.path) else { return }
        var reg = "REGEDIT4\r\n\r\n[HKEY_CURRENT_USER\\Software\\Wine\\DllOverrides]\r\n"
        for dll in ["d3d11", "d3d10core", "dxgi"] { reg += "\"\(dll)\"=\"native,builtin\"\r\n" }
        for exe in ["steam.exe", "steamwebhelper.exe", "gameoverlayui.exe", "gameoverlayui64.exe"] {
            reg += "\r\n[HKEY_CURRENT_USER\\Software\\Wine\\AppDefaults\\\(exe)\\DllOverrides]\r\n\"dxgi\"=\"builtin\"\r\n"
        }
        try await importRegistry(reg)
        fm.createFile(atPath: marker.path, contents: nil)
    }

    /// Wine would show its own window full of addresses. That text goes into a file for the log
    /// instead (see `Crash`), and Wintik says in plain words that the game crashed.
    private func hideCrashWindow() async throws {
        let marker = url.appending(path: ".crash-window-1"), fm = FileManager.default
        guard !fm.fileExists(atPath: marker.path) else { return }
        var reg = "REGEDIT4\r\n\r\n[HKEY_CURRENT_USER\\Software\\Wine\\WineDbg]\r\n\"ShowCrashDialog\"=dword:00000000\r\n"
        for software in ["Software", "Software\\Wow6432Node"] {
            reg += "\r\n[HKEY_LOCAL_MACHINE\\\(software)\\Microsoft\\Windows NT\\CurrentVersion\\AeDebug]\r\n"
                + "\"Debugger\"=\"cmd /c winedbg --auto %ld %ld > C:\\\\\(Crash.file) 2>&1\"\r\n"
        }
        try await importRegistry(reg)
        fm.createFile(atPath: marker.path, contents: nil)
    }

    private func importRegistry(_ reg: String) async throws {
        let file = driveC.appending(path: "steam.reg")
        try reg.write(to: file, atomically: true, encoding: .ascii)
        defer { try? FileManager.default.removeItem(at: file) }
        let r = try await Shell.run(engine.wine.path, ["regedit", "/S", "C:\\steam.reg"], env: environment())
        guard r.code == 0 else { throw LauncherError(toolOutput: r.output) }
    }

    /// Lets the Steam client, and only it, count in real pixels; games keep the usual screen size.
    /// Goes together with `sharpArguments`, or the client's windows come out half their size.
    private func setSharpText(_ on: Bool) async throws {
        let marker = url.appending(path: ".steam-sharp"), value = on ? "y" : "n"
        guard ((try? String(contentsOf: marker, encoding: .utf8)) ?? "n") != value else { return }
        var reg = "REGEDIT4\r\n"
        for exe in ["steam.exe", "steamwebhelper.exe"] {
            reg += "\r\n[HKEY_CURRENT_USER\\Software\\Wine\\AppDefaults\\\(exe)\\Mac Driver]\r\n\"RetinaMode\"=\"\(value)\"\r\n"
        }
        try await importRegistry(reg)
        try value.write(to: marker, atomically: true, encoding: .utf8)
    }
    static let sharpArguments = ["-forcedesktopscaling", "2"]

    /// Puts DXVK next to every Steam program that draws windows.
    func equipSteam(_ steam: SteamLibrary) throws {
        let fm = FileManager.default
        var folders = [(steam.root, "x32")]
        let cef = steam.root.appending(path: "bin/cef")
        for dir in (try? fm.contentsOfDirectory(at: cef, includingPropertiesForKeys: nil)) ?? [] {
            folders.append((dir, dir.lastPathComponent.contains("64") ? "x64" : "x32"))
        }
        // The client itself has been both 32- and 64-bit; follow the installed file.
        if PEFile(url: steam.client)?.machine == .x64 { folders[0].1 = "x64" }
        for (dir, arch) in folders {
            for name in ["d3d11.dll", "d3d10core.dll"] {
                let src = engine.libraries.appending(path: "DXVK/\(arch)/\(name)"), dst = dir.appending(path: name)
                guard fm.fileExists(atPath: src.path), !Self.isCopy(dst, of: src) else { continue }
                try? fm.removeItem(at: dst)
                try fm.copyItem(at: src, to: dst)
            }
        }
        try equipRockstar()
    }

    /// Rockstar's launcher, which Steam brings along with some games, draws its windows from a second
    /// process too: black with DXMT. It comes during a game's first start, so it is looked for all the time.
    private func equipRockstar() throws {
        let fm = FileManager.default, dir = driveC.appending(path: "Program Files/Rockstar Games/Social Club")
        guard fm.fileExists(atPath: dir.appending(path: "SocialClubHelper.exe").path) else { return }
        let dxvk = engine.libraries.appending(path: "DXVK/x64"), wine = engine.wineRoot.appending(path: "lib/wine/x86_64-windows")
        // DXVK runs on Wine's own dxgi; next to the program it goes before DXMT's in the system folder.
        for src in [dxvk.appending(path: "d3d11.dll"), dxvk.appending(path: "d3d10core.dll"), wine.appending(path: "dxgi.dll")] {
            let dst = dir.appending(path: src.lastPathComponent)
            guard fm.fileExists(atPath: src.path), !Self.isCopy(dst, of: src) else { continue }
            try? fm.removeItem(at: dst)
            try fm.copyItem(at: src, to: dst)
        }
    }

    /// Cheap enough to ask every second: a copy keeps the size and the date.
    private static func isCopy(_ copy: URL, of original: URL) -> Bool {
        guard let a = try? FileManager.default.attributesOfItem(atPath: original.path),
              let b = try? FileManager.default.attributesOfItem(atPath: copy.path) else { return false }
        return a[.size] as? Int == b[.size] as? Int && a[.modificationDate] as? Date == b[.modificationDate] as? Date
    }

    /// `sharp` is nil when the client is already open: it only takes the request then.
    public func runSteam(_ args: [String], sharp: Bool?, steam: SteamLibrary, log: URL) async throws -> Int32 {
        try await prepareForSteam(steam)
        if let sharp { try await setSharpText(sharp) }
        // First, because everything after "-applaunch" goes to the game.
        let all = (sharp == true ? Self.sharpArguments : []) + args
        return try await Shell.run(engine.wine.path, [steam.client.path] + all, env: environment(renderer: nil), cwd: steam.root, log: log).code
    }

    /// Steam's installer brings only a small updater. The part that draws the windows is
    /// downloaded on the first start and opens at once, black unless DXVK got there first.
    /// Runs until cancelled.
    public func keepSteamEquipped(_ steam: SteamLibrary) async {
        while !Task.isCancelled {
            try? equipSteam(steam)
            let complete = FileManager.default.fileExists(atPath: steam.root.appending(path: "bin/cef").path)
            try? await Task.sleep(for: .milliseconds(complete ? 1000 : 200))
        }
    }

    /// Waits until every Windows process in this bottle has finished.
    public func waitForServer() async {
        _ = try? await Shell.run(engine.wineserver.path, ["-w"], env: environment())
    }

    /// Force-quits everything running in this bottle.
    public func stop() async {
        _ = try? await Shell.run(engine.wineserver.path, ["-k"], env: environment())
        // Most programs quit on their own once their server is gone.
        try? await Task.sleep(for: .seconds(1))
        endLeftovers()
    }

    /// Whether Wine's server for this bottle is gone for certain. It holds a lock on a file of its
    /// own for as long as it lives; without that file nothing can be said.
    var serverIsGone: Bool {
        var info = stat()
        guard stat(url.path, &info) == 0 else { return false }
        let name = "server-" + String(UInt32(bitPattern: info.st_dev), radix: 16) + "-" + String(info.st_ino, radix: 16)
        let file = open("/tmp/.wine-\(getuid())/\(name)/lock", O_RDWR)
        guard file >= 0 else { return false }
        defer { close(file) }
        var lock = flock()
        lock.l_type = Int16(F_WRLCK)
        lock.l_whence = Int16(SEEK_SET)
        return fcntl(file, F_GETLK, &lock) == 0 && lock.l_type == Int16(F_UNLCK)
    }

    /// Ends programs that outlived their server. They hang for ever, some with a window still open,
    /// and neither Wine nor a click can close them. `age` spares those that are only just starting.
    @discardableResult
    func endLeftovers(among all: [WindowsProcess]? = nil, olderThan age: Double = 0) -> Set<pid_t> {
        guard serverIsGone else { return [] }
        let root = url.resolvingSymlinksInPath().path + "/"
        let left = (all ?? WindowsProcess.running(engine: engine)).map(\.pid).filter {
            WindowsProcess.folder(of: $0).hasPrefix(root) && WindowsProcess.age(of: $0) >= age
        }
        // Looked at again, in case a new server came up meanwhile.
        guard !left.isEmpty, serverIsGone else { return [] }
        left.forEach { kill($0, SIGKILL) }
        return Set(left)
    }
}
