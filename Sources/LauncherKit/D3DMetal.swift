import Foundation

/// Imports Apple's D3DMetal (DirectX 12) from the "Game Porting Toolkit" image that
/// the person downloads from Apple themselves.
/// Apple's licence does not let the launcher ship it.
public struct D3DMetal: Sendable {
    public let paths: Paths
    public init(paths: Paths) { self.paths = paths }

    public var isInstalled: Bool {
        FileManager.default.fileExists(atPath: paths.d3dmetal.appending(path: "external/D3DMetal.framework").path)
    }

    public func remove() throws { try FileManager.default.removeItem(at: paths.d3dmetal) }

    /// `consent` shows Apple's licence and returns whether the person agrees; if not, this throws `CancellationError`.
    public func importImage(_ dmg: URL, consent: @escaping @Sendable (String) async -> Bool) async throws {
        try await DiskImage.withMounted(dmg, consent: consent) { volume in
            if let lib = redistributable(in: volume) { return try copy(from: lib) }
            // Apple nests the evaluation image inside the toolkit image.
            let items = try FileManager.default.contentsOfDirectory(at: volume, includingPropertiesForKeys: nil)
            for inner in items where inner.pathExtension == "dmg" {
                let done = try await DiskImage.withMounted(inner, consent: consent) { v -> Bool in
                    guard let lib = redistributable(in: v) else { return false }
                    try copy(from: lib)
                    return true
                }
                if done { return }
            }
            throw LauncherError("This is a different file. You need the one named “Game Porting Toolkit” from Apple’s page.")
        }
    }

    /// Where Apple lists the file: a search that shows the toolkit first.
    public static let page = URL(string: "https://developer.apple.com/download/all/?q=game%20porting%20toolkit")!

    private func redistributable(in volume: URL) -> URL? {
        let lib = volume.appending(path: "redist/lib")
        return FileManager.default.fileExists(atPath: lib.appending(path: "external/D3DMetal.framework").path) ? lib : nil
    }

    private func copy(from lib: URL) throws {
        let fm = FileManager.default
        let staging = paths.root.appending(path: "d3dmetal.partial")
        try? fm.removeItem(at: staging)
        try fm.createDirectory(at: staging, withIntermediateDirectories: true)
        // `wine/x86_64-unix/*.so` are relative links into `../../external`; keep that shape.
        for name in ["external", "wine"] { try fm.copyItem(at: lib.appending(path: name), to: staging.appending(path: name)) }
        try? fm.removeItem(at: paths.d3dmetal)
        try fm.moveItem(at: staging, to: paths.d3dmetal)
    }
}
