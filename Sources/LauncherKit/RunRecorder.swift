import Darwin
import Foundation

/// What one run of a game left behind, kept so that a crash or a hang can be explained later.
public struct RunRecord: Codable, Sendable {
    public let game: String, steamID: Int?
    /// Links the log to the problem report it was sent with.
    public let code: String
    let started: Date, settings: String
    let logFile: URL
    /// Where this run begins in the log; Steam's games write to the client's.
    var logStart: UInt64
    var seconds: Double = 0
    var ended = false, stopped = false
    var peakMemory: UInt64 = 0
    /// Processor time of the thread that runs the game.
    var mainThread: Double = 0
    /// How long that thread had done nothing when `threads` was taken.
    var waited: Double?
    var threads: String?
    /// Wine's output, copied when the game ended because the next start overwrites the log.
    var output: String?
    var bottle: URL?
    /// How Wine's debugger described the crash.
    var crash: String?

    public var played: PlayedGame { PlayedGame(title: game, steamID: steamID) }

    init(game: PlayedGame, settings: String, logFile: URL, logStart: UInt64, started: Date = Date()) {
        (self.game, steamID, self.settings, self.logFile, self.logStart, self.started) = (game.title, game.steamID, settings, logFile, logStart, started)
        // No signs that are easy to mix up; letters first, or a table may take it for a number.
        code = String((0..<6).map { ($0 < 3 ? "ACDFHJKLMNPQRTUVWXY" : "ACDFHJKLMNPQRTUVWXY3479").randomElement()! })
    }
}

/// Watches running games from outside, a glance every few seconds, so the games don't notice.
/// When a game's main thread falls silent it notes once what every thread is waiting for:
/// after a force-quit that would be lost.
public actor RunRecorder {
    public struct Running: Sendable {
        let pids: [pid_t], settings: String, log: URL
        var bottle: URL?
    }
    private struct Pulse { var time: Double, since: Date }

    static let kept = 20, silence: TimeInterval = 20, logLimit: UInt64 = 30 << 20
    private let folder: URL, steam: SteamLibrary
    private var sessions = GameSessions()
    private var records: [String: RunRecord] = [:]
    private var pulses: [pid_t: Pulse] = [:]
    private var processes: [String: [pid_t]] = [:]

    public init(paths: Paths) {
        folder = paths.logs.appending(path: "runs", directoryHint: .isDirectory)
        steam = SteamLibrary(bottle: paths.bottle(GameService.steamBottle))
    }

    // MARK: Watching

    /// Takes one look and returns the games that have ended since.
    public func look(at running: [PlayedGame: Running], now: Date = Date()) async -> [GameSessions.Ended] {
        for (game, run) in running {
            if processes[game.id] == nil {
                let size = Self.size(of: run.log)
                // The first look comes a little after the start; a game with its own log has all of it.
                records[game.id] = RunRecord(game: game, settings: run.settings, logFile: run.log, logStart: game.steamID == nil || size < 4096 ? 0 : size - 4096, started: now)
                records[game.id]?.bottle = run.bottle
            }
            processes[game.id] = run.pids
            await check(game.id, now: now)
            if Self.size(of: run.log) > Self.logLimit { truncate(run.log.path, 0) }
        }
        var ended = sessions.update(Set(running.keys), now: now)
        for i in ended.indices { ended[i].crashed = finish(ended[i]) }
        let alive = Set(processes.values.joined())
        pulses = pulses.filter { alive.contains($0.key) }
        return ended
    }
    public var isEmpty: Bool { sessions.isEmpty }

    private func check(_ id: String, now: Date) async {
        guard var record = records[id] else { return }
        record.seconds = now.timeIntervalSince(record.started)
        var busiest: (pid: pid_t, time: Double)?
        for pid in processes[id] ?? [] {
            record.peakMemory = max(record.peakMemory, ProcessGlance.memory(pid))
            guard let time = ProcessGlance.mainThreadTime(pid) else { continue }
            // Less than a hundredth of a second between two looks is as good as nothing.
            if let p = pulses[pid], time - p.time < 0.01 {} else { pulses[pid] = Pulse(time: time, since: now) }
            if time > busiest?.time ?? 0 { busiest = (pid, time) }
        }
        record.mainThread = busiest?.time ?? record.mainThread
        records[id] = record
        guard let busiest, busiest.time > 3, let pulse = pulses[busiest.pid] else { return }
        let silent = now.timeIntervalSince(pulse.since)
        if silent < Self.silence {
            // It went on: that was a pause, not a hang.
            if silent == 0 { records[id]?.waited = nil; records[id]?.threads = nil }
        } else if record.threads == nil {
            await note(id, pid: busiest.pid, waited: silent)
        }
    }

    private func note(_ id: String, pid: pid_t, waited: Double?) async {
        guard let threads = await ThreadSample.take(pid) else { return }
        records[id]?.threads = threads
        records[id]?.waited = waited
        if let record = records[id] { save(record) }
    }

    /// Call before force-quitting a game: a stuck one gets noted first.
    public func willStop(_ game: PlayedGame, now: Date = Date()) async {
        guard records[game.id] != nil, let pids = processes[game.id] else { return }
        records[game.id]?.stopped = true
        guard records[game.id]?.threads == nil,
              let silent = pids.compactMap({ pid in pulses[pid].flatMap { $0.time > 3 ? now.timeIntervalSince($0.since) : nil } }).max(), silent > 5,
              let pid = pids.max(by: { pulses[$0]?.time ?? 0 < pulses[$1]?.time ?? 0 }) else { return }
        await note(game.id, pid: pid, waited: silent)
    }

    /// Saves what is known about the run and tells whether it ended in a crash.
    private func finish(_ end: GameSessions.Ended) -> Bool {
        processes[end.game.id] = nil
        guard var record = records.removeValue(forKey: end.game.id) else { return false }
        record.seconds = end.seconds
        record.ended = true
        record.output = GameLog.output(of: record)
        record.crash = Crash.text(bottle: record.bottle, since: record.started)
        save(record)
        return !record.stopped && Crash.ended(record, steam: steam)
    }

    /// Notes a run that was over before anyone looked.
    func add(_ game: PlayedGame, _ run: Running, started: Date) {
        guard records[game.id] == nil, !recent().contains(where: { $0.played.id == game.id && $0.started >= started }) else { return }
        var record = RunRecord(game: game, settings: run.settings, logFile: run.log, logStart: 0, started: started)
        record.seconds = Date().timeIntervalSince(started)
        record.ended = true
        record.output = GameLog.output(of: record)
        record.crash = Crash.text(bottle: run.bottle, since: started)
        save(record)
    }

    // MARK: Keeping

    private func save(_ record: RunRecord) {
        let fm = FileManager.default
        try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
        try? JSONEncoder().encode(record).write(to: file(record.played), options: .atomic)
        for old in files().dropFirst(Self.kept) { try? fm.removeItem(at: old) }
    }
    private func file(_ game: PlayedGame) -> URL {
        folder.appending(path: game.id.map { $0.isLetter || $0.isNumber ? String($0) : "-" }.joined().prefix(80) + ".json")
    }
    private func files() -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [])
            .map { ($0, (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast) }
            .sorted { $0.1 > $1.1 }.map(\.0)
    }

    /// The last run of each game, the latest first.
    public func recent() -> [RunRecord] {
        let live = records.values.sorted { $0.started > $1.started }
        let saved = files().compactMap { try? JSONDecoder().decode(RunRecord.self, from: Data(contentsOf: $0)) }
        return live + saved.filter { old in !live.contains { $0.played.id == old.played.id } }
    }

    /// The last run of this game. If it is running and looks fine, its threads are noted now:
    /// someone who reports a problem in the middle of a game is probably looking at a frozen one.
    public func record(of game: PlayedGame) async -> RunRecord? {
        if records[game.id] != nil, records[game.id]?.threads == nil,
           let pid = processes[game.id]?.max(by: { pulses[$0]?.time ?? 0 < pulses[$1]?.time ?? 0 }) {
            await note(game.id, pid: pid, waited: nil)
        }
        return recent().first { $0.played.id == game.id }
    }

    public func forget(_ game: PlayedGame) { try? FileManager.default.removeItem(at: file(game)) }

    private static func size(of file: URL) -> UInt64 {
        (try? FileManager.default.attributesOfItem(atPath: file.path)[.size] as? UInt64) ?? 0
    }
}

/// Reads another process's counters without touching the process.
enum ProcessGlance {
    static func memory(_ pid: pid_t) -> UInt64 {
        var info = rusage_info_v4()
        let ok = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V4, $0) }
        }
        return ok == 0 ? info.ri_phys_footprint : 0
    }

    /// Seconds the Windows program's own first thread has worked. macOS lists threads in the
    /// order they were made: the Mac side of Wine, Rosetta's helper, then that one.
    static func mainThreadTime(_ pid: pid_t) -> Double? {
        var ids = [UInt64](repeating: 0, count: 512)
        let bytes = proc_pidinfo(pid, PROC_PIDLISTTHREADS, 0, &ids, Int32(ids.count * 8))
        for id in ids.prefix(Int(max(0, bytes)) / 8).dropFirst() {
            var t = proc_threadinfo()
            guard proc_pidinfo(pid, PROC_PIDTHREADINFO, id, &t, Int32(MemoryLayout<proc_threadinfo>.size)) > 0 else { return nil }
            let name = withUnsafeBytes(of: t.pth_name) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
            if name.hasPrefix("com.apple.") { continue }
            return Double(t.pth_user_time + t.pth_system_time) / 1e9
        }
        return nil
    }
}

/// What each thread of a program is doing, from the `sample` tool that comes with macOS.
enum ThreadSample {
    static func take(_ pid: pid_t) async -> String? {
        let file = FileManager.default.temporaryDirectory.appending(path: "\(Brand.bundleID)-\(pid).txt")
        defer { try? FileManager.default.removeItem(at: file) }
        guard let r = try? await Shell.run("/usr/bin/sample", [String(pid), "1", "20", "-file", file.path]), r.code == 0,
              let text = try? String(contentsOf: file, encoding: .utf8) else { return nil }
        return condense(text)
    }

    /// Megabytes of call graph come down to a line per thread: where it is now, innermost call first.
    static func condense(_ text: String) -> String {
        struct Thread { var name: String, samples: Int, calls: [String] = [] }
        var threads: [Thread] = [], modules: [Substring] = [], inModules = false
        for line in text.split(separator: "\n") {
            if line.hasPrefix("Total number") || line.hasPrefix("Sort by top") { inModules = true }
            if inModules {
                // Wintik's engine and the game's own parts are marked with a plus.
                if let plus = line.firstIndex(of: "+"), line.hasPrefix("  "), line.contains("<") { modules.append(line[line.index(after: plus)...].prefix { $0 != " " }) }
                continue
            }
            if line.hasPrefix("    "), let r = line.range(of: #"^ {4}\d+ Thread_"#, options: .regularExpression) {
                let samples = Int(line[r].split(separator: " ")[0]) ?? 0
                let name = line[r.upperBound...].drop { $0.isHexDigit }.split(whereSeparator: \.isWhitespace).joined(separator: " ")
                threads.append(Thread(name: String(name.drop { $0 == ":" || $0 == " " }), samples: samples))
                continue
            }
            guard !threads.isEmpty else { continue }
            let body = line.drop { " +!:|".contains($0) }
            guard let space = body.firstIndex(of: " "), let n = Int(body[..<space]), n * 2 >= threads[threads.count - 1].samples else { continue }
            let call = body[space...].trimmingCharacters(in: .whitespaces)
            if call.hasPrefix("???") || call.hasPrefix("0x") || call.hasPrefix("__wine_unix_call_dispatcher") || call.hasPrefix("__wine_syscall_dispatcher") { continue }
            let name = call.replacingOccurrences(of: #"  \(in (.+?)\).*$"#, with: " ($1)", options: .regularExpression)
            threads[threads.count - 1].calls.append(name)
        }
        var lines: [(text: String, count: Int)] = []
        for (i, t) in threads.enumerated() {
            let main = threads.prefix(i).contains { $0.name.contains("rosetta.exceptionserver") } && !threads.prefix(i).contains { $0.name.isEmpty }
            let name = main && t.name.isEmpty ? "GAME'S MAIN THREAD" : t.name.isEmpty ? "thread" : t.name
            let line = "\(name): " + (t.calls.isEmpty ? "(only Windows code)" : t.calls.suffix(8).reversed().joined(separator: " < "))
            if let same = lines.firstIndex(where: { $0.text == line }) { lines[same].count += 1 } else { lines.append((line, 1)) }
        }
        let list = lines.map { $0.count > 1 ? "\($0.text)  [\($0.count) alike]" : $0.text }
        return (list + ["Loaded: " + modules.joined(separator: " ")]).joined(separator: "\n")
    }
}
