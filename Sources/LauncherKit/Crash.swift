import Foundation

/// Tells a crash from a game that was quit.
enum Crash {
    static func ended(_ record: RunRecord, steam: SteamLibrary) -> Bool {
        guard let app = record.steamID else { return isIn(log: record.logFile) }
        // The client's log is shared by all games, but Steam notes how each one ended.
        return GameLog.steamLines(app: app, steam: steam, since: record.started, margin: 0).split(separator: "\n").contains { line in
            guard let r = line.range(of: "exit code ") else { return false }
            return Int64(line[r.upperBound...].prefix { $0 == "-" || $0.isNumber }).map(isCrash) ?? false
        }
    }

    /// Where Wine's debugger describes the latest crash, on the bottle's C: drive.
    static let file = "wintik-crash.txt"

    /// That description, if it was written since the run began, without the part that shows raw memory.
    static func text(bottle: URL?, since: Date) -> String? {
        guard let url = bottle?.appending(path: "drive_c/\(file)"),
              let written = try? FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date, written >= since,
              let data = try? Data(contentsOf: url) else { return nil }
        return GameLog.tidy(String(decoding: data.prefix(100_000), as: UTF8.self).split(whereSeparator: \.isNewline)
            .filter { $0.range(of: "^0x[0-9a-f]+:  ", options: .regularExpression) == nil }.joined(separator: "\n"))
    }

    /// Wine writes this when a program breaks. The log is started anew with every run.
    static func isIn(log: URL) -> Bool {
        guard let data = try? Data(contentsOf: log, options: .mappedIfSafe) else { return false }
        return data.range(of: Data("wine: Unhandled ".utf8)) != nil
    }

    /// Windows ends a broken program with the number of the error: 0xC… for the system's own ones,
    /// and two that C++ and .NET use. 0xC000013A only means that it was asked to close.
    static func isCrash(_ code: Int64) -> Bool {
        let n = UInt32(truncatingIfNeeded: code)
        return (n >> 28 == 0xC && n != 0xC000_013A) || n == 0xE06D_7363 || n == 0xE043_4352
    }
}
