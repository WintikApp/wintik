import Foundation

/// Repaired parts of the engine that come with the app, see Vendor/engine-fixes/ORIGIN.md.
public struct EngineFixes: Sendable {
    let engine: Engine
    let source: URL

    public init(engine: Engine, source: URL = Bundle.main.bundleURL.appending(path: "Contents/Resources/engine-fixes", directoryHint: .isDirectory)) {
        self.engine = engine
        self.source = source
    }

    /// DirectX 11 for every game. `Bottle.apply` takes it to the games from here.
    public func apply() throws {
        let fm = FileManager.default
        for arch in ["x64", "x32"] {
            try replace(engine.libraries.appending(path: "DXMT/\(arch)/d3d11.dll"), with: "\(arch)/d3d11.dll")
        }
        if fm.fileExists(atPath: Shims(paths: engine.paths).file(Shims.aoe2List).path) { try prepareAoE2() }
    }

    /// A second engine for Age of Empires II alone, so that no other game runs on the changed Wine.
    /// On APFS the copy takes no space. It lies in the engine's folder: a new engine replaces both.
    func prepareAoE2() throws {
        let fm = FileManager.default, copy = engine.paths.engine.appending(path: "aoe2/Wine")
        guard fm.fileExists(atPath: engine.wineRoot.path), fm.fileExists(atPath: source.path) else { return }
        if !fm.fileExists(atPath: copy.path) {
            let partial = engine.paths.engine.appending(path: "aoe2.partial", directoryHint: .isDirectory)
            try? fm.removeItem(at: partial)
            try fm.createDirectory(at: partial, withIntermediateDirectories: true)
            try fm.copyItem(at: engine.wineRoot, to: partial.appending(path: "Wine"))
            try? fm.removeItem(at: copy.deletingLastPathComponent())
            try fm.moveItem(at: partial, to: copy.deletingLastPathComponent())
        }
        try replace(copy.appending(path: "lib/wine/x86_64-unix/ntdll.so"), with: "ntdll.so")
        try replace(copy.appending(path: "lib/wine/x86_64-windows/ntdll.dll"), with: "ntdll.dll")
    }

    /// A running game keeps the file it has open: the old one is replaced, never written into.
    private func replace(_ file: URL, with name: String) throws {
        guard let new = try? Data(contentsOf: source.appending(path: name)),
              let old = try? Data(contentsOf: file), old != new else { return }
        try new.write(to: file, options: .atomic)
    }
}
