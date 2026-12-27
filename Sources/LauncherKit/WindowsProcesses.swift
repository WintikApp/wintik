import Darwin
import Foundation

/// The Windows programs that run on the engine right now. Wine shows each one to
/// macOS as an ordinary process whose arguments start with its `C:\…` path.
public struct WindowsProcess: Sendable, Equatable {
    public let pid: pid_t, command: String

    public static func running(engine: Engine) -> [WindowsProcess] {
        let root = engine.paths.engine.path + "/"
        return allPIDs().compactMap { pid in
            guard path(of: pid).hasPrefix(root), let command = command(of: pid) else { return nil }
            return WindowsProcess(pid: pid, command: command)
        }
    }

    /// Whether this process is the game, or for Steam and the stores the client itself.
    public func belongs(to game: Game, steamFolder: String?) -> Bool {
        // A program we started ourselves still shows the Mac path it was given.
        let c = command.lowercased().replacingOccurrences(of: "/", with: "\\")
        switch game.source {
        case .steam: return c.contains("(x86)\\steam\\") && !c.contains("\\steamapps\\")
        case .steamApp: return steamFolder.map { c.contains("\\steamapps\\common\\\($0.lowercased())\\") } ?? false
        case .program(let path):
            let mac = URL(filePath: path).deletingLastPathComponent().path + "/"
            return c.contains(ProgramFinder.windowsFolder(path).lowercased())
                || c.contains(mac.lowercased().replacingOccurrences(of: "/", with: "\\"))
        }
    }

    /// The Mac folder a process works in, which tells its bottle: many programs share a name.
    static func folder(of pid: pid_t) -> String {
        var info = proc_vnodepathinfo()
        let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, size) == size else { return "" }
        return withUnsafeBytes(of: &info.pvi_cdir.vip_path) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }

    /// Seconds since a process started.
    static func age(of pid: pid_t) -> Double {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return 0 }
        return Date().timeIntervalSince1970 - Double(info.pbi_start_tvsec)
    }

    private static func allPIDs() -> [pid_t] {
        var pids = [pid_t](repeating: 0, count: Int(proc_listallpids(nil, 0)) + 64)
        let n = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
        return Array(pids.prefix(max(0, Int(n))))
    }

    private static func path(of pid: pid_t) -> String {
        var buffer = [UInt8](repeating: 0, count: 4096)
        let n = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        return n > 0 ? String(decoding: buffer.prefix(Int(n)), as: UTF8.self) : ""
    }

    private static func command(of pid: pid_t) -> String? {
        var mib = [CTL_KERN, KERN_PROCARGS2, pid], size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > 4 else { return nil }
        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 3, &buffer, &size, nil, 0) == 0, size > 4 else { return nil }
        // Layout: argc, the Mac path, padding zeros, then the arguments (which Wine rewrites).
        let rest = buffer[4..<size]
        guard let end = rest.firstIndex(of: 0), let start = rest[end...].firstIndex(where: { $0 != 0 }) else { return nil }
        return rest[start...].split(separator: 0).prefix(40).map { String(decoding: $0, as: UTF8.self) }.joined(separator: " ")
    }
}

/// What the Steam client says in its output while it updates itself, before it has a window worth looking at.
public enum SteamUpdate: Equatable, Sendable {
    case downloading(Double), installing, launching

    public static func read(_ log: URL) -> SteamUpdate? {
        guard let h = try? FileHandle(forReadingFrom: log) else { return nil }
        defer { try? h.close() }
        let end = (try? h.seekToEnd()) ?? 0
        try? h.seek(toOffset: end > 4096 ? end - 4096 : 0)
        return parse(String(decoding: (try? h.readToEnd()) ?? Data(), as: UTF8.self))
    }

    static func parse(_ tail: String) -> SteamUpdate? {
        for line in tail.split(whereSeparator: \.isNewline).reversed() {
            if line.contains("launching Steam") { return .launching }
            if line.contains("Installing update") || line.contains("Extracting package") || line.contains("Cleaning up") { return .installing }
            if let r = line.range(of: #"\(([\d,]+) of ([\d,]+) KB\)"#, options: .regularExpression) {
                let n = line[r].split(separator: " ").compactMap { Double($0.filter(\.isNumber)) }
                if n.count == 2, n[1] > 0 { return .downloading(min(n[0] / n[1], 1)) }
            }
        }
        return nil
    }
}
