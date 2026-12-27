import Foundation

/// Small libraries that are loaded into every Windows program: `capture` refuses the microphone
/// while it is off, `glsl` helps the shaders of older OpenGL games, `x87` starts chosen old games
/// under `x87sidecar`, which speeds up their arithmetic, and Age of Empires II under `softfault`.
/// Their code is in Shim/.
/// They lie beside the engine, because an update replaces the app while Steam may still be
/// starting programs.
public struct Shims: Sendable {
    static let capture = "capture.dylib", glsl = "glsl.dylib", x87 = "x87.dylib", sidecar = "x87sidecar", softfault = "softfault"
    static let aoe2List = "aoe2.txt"
    let paths: Paths
    public init(paths: Paths) { self.paths = paths }

    func file(_ name: String) -> URL { paths.root.appending(path: name) }

    func apply(to env: inout [String: String], microphone: Bool) {
        let wanted = (microphone ? [] : [Self.capture]) + [Self.glsl, Self.x87]
        // A missing library would keep every program from starting.
        let present = wanted.map(file).filter { FileManager.default.fileExists(atPath: $0.path) }
        guard !present.isEmpty else { return }
        env["DYLD_INSERT_LIBRARIES"] = present.map(\.path).joined(separator: ":")
    }

    /// Copies them out of the app. Written anew, they carry no download mark.
    public func install(from folder: URL) throws {
        for name in [Self.capture, Self.glsl, Self.x87, Self.sidecar, Self.softfault] {
            let data = try Data(contentsOf: folder.appending(path: name))
            guard (try? Data(contentsOf: file(name))) != data else { continue }
            try FileManager.default.createDirectory(at: paths.root, withIntermediateDirectories: true)
            try data.write(to: file(name), options: .atomic)
            if name == Self.sidecar || name == Self.softfault { try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file(name).path) }
        }
    }

    /// The folders whose 32-bit programs get faster arithmetic. Read whenever a program starts,
    /// because a game can also be started from inside a Steam that has long been open.
    func speedUp(_ folders: [URL]) throws { try note(folders, in: "x87.txt") }

    /// The folder of Age of Empires II, if the person wants its fix.
    func helpAoE2(_ folders: [URL]) throws { try note(folders, in: Self.aoe2List) }

    /// The folders of Steam's games that use Apple's DirectX 12.
    func useD3DMetal(_ folders: [URL]) throws { try note(folders, in: "d3dmetal.txt") }

    /// Whether this macOS has a Rosetta that `softfault` knows. With any other it would not start the game at all.
    var canHelpAoE2: Bool {
        let p = Process()
        p.executableURL = file(Self.softfault)
        p.arguments = ["--probe"]
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return false }
        p.waitUntilExit()
        return p.terminationStatus == 0
    }

    private func note(_ folders: [URL], in name: String) throws {
        let list = file(name)
        if folders.isEmpty { try? FileManager.default.removeItem(at: list); return }
        try Data(folders.map { $0.path + "\n" }.joined().utf8).write(to: list, options: .atomic)
    }
}
