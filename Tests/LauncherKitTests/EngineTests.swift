import Foundation
import Testing
@testable import LauncherKit

/// Runs real Windows code. Off by default because it needs the engine and a screen:
///   LAUNCHER_ENGINE_ROOT=<folder with an installed engine> LAUNCHER_PROBES=<folder with d3d11probe*.exe> swift test
private let env = ProcessInfo.processInfo.environment

@Suite(.serialized, .enabled(if: env["LAUNCHER_ENGINE_ROOT"] != nil && env["LAUNCHER_PROBES"] != nil))
struct EngineTests {
    let engine = Engine(paths: Paths(root: URL(filePath: env["LAUNCHER_ENGINE_ROOT"] ?? "/nonexistent", directoryHint: .isDirectory)))

    @Test func templateIsDetachedFromHome() async throws {
        try await Bottle.buildTemplate(engine: engine)
        let users = engine.paths.template.appending(path: "drive_c/users").path
        let r = try await Shell.run("/usr/bin/find", [users, "-type", "l"])
        #expect(r.output.isEmpty)
    }

    // Not `.wine`: Wine's own OpenGL path only reaches feature level 9_3 on a Mac.
    @Test(arguments: [Renderer.dxmt, .dxvk], ["64", "32"])
    func drawsWithDirect3D11(renderer: Renderer, bits: String) async throws {
        try await Bottle.buildTemplate(engine: engine)
        let bottle = Bottle(id: "probe", engine: engine)
        let report = bottle.driveC.appending(path: "report.txt")
        try bottle.createIfNeeded()
        try? FileManager.default.removeItem(at: report)
        let exe = env["LAUNCHER_PROBES"]! + "/d3d11probe\(bits).exe"
        let code = try await bottle.run([exe, "C:\\report.txt"], renderer: renderer, log: engine.paths.logs.appending(path: "probe-\(renderer)-\(bits).log"))
        let text = (try? String(contentsOf: report, encoding: .utf8)) ?? "no report"
        print("[\(renderer) \(bits)-bit] exit \(code)\n\(text)")
        #expect(code == 0)
        #expect(text.contains("OK"))
    }

    /// Downloads and installs the real Steam client, so it also needs LAUNCHER_STEAM=1.
    @Test(.enabled(if: env["LAUNCHER_STEAM"] != nil))
    func installsAndOpensSteam() async throws {
        let service = try GameService(paths: engine.paths)
        let steam = try await service.installSteam { _ in }
        let session = Task { try await service.play(steam.id) }
        try await Task.sleep(for: .seconds(Double(env["LAUNCHER_STEAM"]!) ?? 60))
        let ps = try await Shell.run("/bin/ps", ["-axo", "command"])
        #expect(ps.output.contains("steamwebhelper.exe"))
        await service.stop(steam.id)
        _ = try? await session.value
    }

    /// The whole path a person takes: drop an installer, play the game, delete it.
    @Test func installerToGameToDeletion() async throws {
        let service = try GameService(paths: engine.paths)
        let setup = URL(filePath: env["LAUNCHER_PROBES"]! + "/ProbeGameSetup.exe")
        guard case .added(let game) = try await service.add(setup) else { Issue.record("expected exactly one game"); return }
        #expect(game.title == "Probe Game")
        guard case .program(let path) = game.source else { return }
        #expect(path.contains("drive_c/Program Files/Probe Game/ProbeGame.exe"))
        _ = try await service.play(game.id)
        let report = URL(filePath: path).deletingLastPathComponent().appending(path: "probe.txt")
        #expect(try String(contentsOf: report, encoding: .utf8).contains("OK"))
        try await service.remove(game.id)
        #expect(!FileManager.default.fileExists(atPath: engine.paths.bottle(game.bottle).path))
    }

    /// First start with the archive already downloaded: LAUNCHER_ARCHIVE=<engine .tar.gz>.
    @Test(.enabled(if: env["LAUNCHER_ARCHIVE"] != nil))
    func firstStartUnpacksAndPrepares() async throws {
        let root = engine.paths.root.deletingLastPathComponent().appending(path: "first-start", directoryHint: .isDirectory)
        try? FileManager.default.removeItem(at: root)
        defer { try? FileManager.default.removeItem(at: root) }
        let fresh = Engine(paths: Paths(root: root))
        try fresh.paths.createFolders()
        try FileManager.default.copyItem(at: URL(filePath: env["LAUNCHER_ARCHIVE"]!), to: fresh.paths.downloads.appending(path: "engine-\(fresh.release.version).tar.gz"))
        #expect(!fresh.isReady)
        try await fresh.install { _ in }
        #expect(fresh.isReady)
        #expect(try FileManager.default.contentsOfDirectory(atPath: fresh.paths.downloads.path).isEmpty)
    }
}
