import Foundation

/// Decides what a dropped file is, and which `.exe` in a folder is the actual game.
public enum ProgramFinder {
    public enum Dropped: Equatable, Sendable {
        case installer(URL), program(URL), folder(URL), archive(URL), unsupported(URL)
    }

    public static func classify(_ url: URL) -> Dropped {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) else { return .unsupported(url) }
        if isDir.boolValue { return .folder(url) }
        switch url.pathExtension.lowercased() {
        case "msi": return .installer(url)
        case "zip": return .archive(url)
        case "exe": return isInstaller(url) ? .installer(url) : .program(url)
        default: return .unsupported(url)
        }
    }

    static func isInstaller(_ url: URL) -> Bool {
        let name = url.deletingPathExtension().lastPathComponent.lowercased()
        if name.contains("setup") || name.contains("install") { return true }
        guard let pe = PEFile(url: url) else { return false }
        if let d = pe.versionString("FileDescription")?.lowercased(), d.contains("setup") || d.contains("installer") { return true }
        return pe.looksLikeInstaller
    }

    private static let noise = [
        "unins", "uninst", "setup", "install", "crash", "report", "redist", "vcredist", "vc_redist", "dxsetup",
        "dxwebsetup", "dotnet", "oalinst", "physx", "helper", "updater", "update", "bugsplat", "senddmp",
        "prerequisite", "cefprocess", "subprocess", "touchup", "cleanup", "activation", "7z", "steamservice",
    ]
    private static let skippedFolders: Set<String> = [
        "_commonredist", "redist", "redistributables", "directx", "support", "__installer", "windows",
        "internet explorer", "windows media player", "windows nt", "common files", "$recycle.bin", "programdata", "users",
    ]

    /// Candidate game programs under `folder`, best first.
    public static func candidates(in folder: URL, newerThan date: Date? = nil, limit: Int = 12) -> [URL] {
        let keys: [URLResourceKey] = [.isDirectoryKey, .isSymbolicLinkKey, .fileSizeKey, .creationDateKey]
        guard let walker = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles]) else { return [] }
        let name = simplify(folder.lastPathComponent)
        var found: [(url: URL, score: Double)] = []
        for case let url as URL in walker {
            let v = try? url.resourceValues(forKeys: Set(keys))
            if v?.isSymbolicLink == true { walker.skipDescendants(); continue }
            if v?.isDirectory == true {
                if skippedFolders.contains(url.lastPathComponent.lowercased()) || walker.level > 7 { walker.skipDescendants() }
                continue
            }
            guard url.pathExtension.lowercased() == "exe" else { continue }
            if let date, let created = v?.creationDate, created < date { continue }
            let base = url.deletingPathExtension().lastPathComponent.lowercased()
            if noise.contains(where: base.contains) { continue }
            let parent = simplify(url.deletingLastPathComponent().lastPathComponent)
            let me = simplify(base)
            var score = -Double(walker.level) * 1.5
            score += min(log2(Double(max(v?.fileSize ?? 1, 1))), 27) / 4
            if !me.isEmpty, me == parent || me == name { score += 5 }
            else if me.count > 2, parent.contains(me) || name.contains(me) { score += 3 }
            if base.hasSuffix("-win64-shipping") { score += 1 }   // Unreal: the stub next to the root still wins
            if base.contains("launcher") { score -= 1.5 }
            if base.contains("server") || base.contains("editor") { score -= 4 }
            found.append((url, score))
        }
        return found.sorted { $0.score == $1.score ? $0.url.path < $1.url.path : $0.score > $1.score }.prefix(limit).map(\.url)
    }

    /// The folder of a program the way Windows sees it: `C:\…` inside a bottle, `Z:\…` elsewhere on the Mac.
    static func windowsFolder(_ path: String) -> String {
        let dir = URL(filePath: path).deletingLastPathComponent().path
        let inside = dir.range(of: "/drive_c").map { "C:" + dir[$0.upperBound...] } ?? "Z:" + dir
        return inside.replacingOccurrences(of: "/", with: "\\") + (inside.hasSuffix("/") ? "" : "\\")
    }

    private static func simplify(_ s: String) -> String {
        String(s.lowercased().unicodeScalars.filter(CharacterSet.alphanumerics.contains))
    }

    /// A readable title: the product name if the developer filled it in, otherwise the folder or file name.
    public static func title(for url: URL) -> String {
        let generic = ["unity", "unreal", "ue4", "ue5", "bootstrap", "game", "application", "electron", "launcher", "app", "nw.js"]
        if let pe = PEFile(url: url) {
            for key in ["ProductName", "FileDescription"] {
                if let s = pe.versionString(key), s.count > 1, s.count < 60, !generic.contains(where: { s.lowercased().hasPrefix($0) }) { return s }
            }
        }
        var base = url.deletingPathExtension().lastPathComponent
        if generic.contains(base.lowercased()) || ["x64", "x86", "win64", "win32", "bin"].contains(base.lowercased()) {
            base = url.deletingLastPathComponent().lastPathComponent
        }
        return base.replacingOccurrences(of: "_", with: " ")
            .replacingOccurrences(of: "(?<=[a-z])(?=[A-Z])", with: " ", options: .regularExpression)
    }
}
