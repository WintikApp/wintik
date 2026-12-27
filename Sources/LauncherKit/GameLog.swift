import Foundation

/// The readable log of one run. It is shown to the person word for word before it goes anywhere,
/// and everything that could point to them is taken out first.
public struct GameLog: Sendable, Identifiable {
    public let game: PlayedGame, code: String, text: String
    public var id: String { code }
    let version: String

    /// Google's form took 30,000 characters and refused 42,000.
    static let limit = 30_000

    public init(_ record: RunRecord, version: String, engine: String, steam: SteamLibrary) {
        game = record.played
        code = record.code
        self.version = version
        let end = record.stopped ? "stopped with Wintik’s button" : record.ended ? "closed by itself or was quit" : "was still running"
        var parts = ["""
            Wintik log \(record.code)
            Game: \(record.game)\(record.steamID.map { " (Steam \($0))" } ?? "")
            Wintik \(version), engine \(engine), macOS \(MacInfo.system), \(MacInfo.model), \(MacInfo.memory)
            Ran for \(Int(record.seconds)) s, \(end)
            \(record.settings)
            Memory at most \(record.peakMemory >> 20) MB, main thread worked \(Int(record.mainThread)) s
            """]
        if let threads = record.threads {
            let why = record.waited.map { "The main thread had done nothing for \(Int($0)) s. All threads then:" } ?? "All threads when the log was made:"
            parts.append("== \(why)\n" + Self.clip(LogPrivacy.clean(threads, names: LogPrivacy.macNames), to: 10_000))
        }
        let names = LogPrivacy.macNames + LogPrivacy.steamNames(steam)
        if let app = record.steamID {
            let lines = Self.steamLines(app: app, steam: steam, since: record.started)
            if !lines.isEmpty { parts.append("== Steam about the game\n" + LogPrivacy.clean(lines, names: names)) }
        }
        if let crash = record.crash ?? Crash.text(bottle: record.bottle, since: record.started) {
            parts.append("== Crash\n" + Self.clip(LogPrivacy.clean(crash, names: names, secrets: true), to: 8_000))
        }
        let output = record.output ?? Self.output(of: record)
        parts.append("== Output\n" + (output.isEmpty ? "(nothing)" : LogPrivacy.clean(output, names: names, secrets: true)))
        text = Self.clip(parts.joined(separator: "\n\n"), to: Self.limit)
    }

    /// The part of the log that belongs to the run, without noise and repeats.
    static func output(of record: RunRecord) -> String {
        guard let h = try? FileHandle(forReadingFrom: record.logFile) else { return "" }
        defer { try? h.close() }
        let size = (try? h.seekToEnd()) ?? 0
        // Shorter than before: Steam was started anew and began a new log.
        let start = size < record.logStart ? 0 : record.logStart, half: UInt64 = 200 << 10
        func read(_ from: UInt64, _ count: UInt64) -> String {
            try? h.seek(toOffset: from)
            return String(decoding: (try? h.read(upToCount: Int(count))) ?? Data(), as: UTF8.self)
        }
        let raw = size - start <= 2 * half ? read(start, size - start) : read(start, half) + "\n[…]\n" + read(size - half, half)
        return clip(tidy(raw), to: 18_000)
    }

    static func tidy(_ raw: String) -> String {
        var lines: [(text: String, count: Int)] = [], index: [String: Int] = [:]
        for line in raw.split(whereSeparator: \.isNewline) {
            // MoltenVK lists the graphics card at length on every start; Steam counts its own updates.
            if line.hasPrefix("\t") || line.hasPrefix("[mvk-info]") || line.contains("Downloading update (") || line.allSatisfy(\.isWhitespace) { continue }
            let text = String(line.filter { $0 != "\0" }.prefix(400))
            // Process and thread numbers differ in lines that say the same.
            let key = text.replacingOccurrences(of: #"^([0-9a-f]{4}:)+"#, with: "", options: .regularExpression)
            if let i = index[key] { lines[i].count += 1 } else { index[key] = lines.count; lines.append((text, 1)) }
        }
        return lines.map { $0.count > 1 ? "\($0.text)  [×\($0.count)]" : $0.text }.joined(separator: "\n")
    }

    /// Steam notes when it starts a game and with which code the game quits.
    static func steamLines(app: Int, steam: SteamLibrary, since: Date, margin: TimeInterval = 60) -> String {
        guard let log = try? String(decoding: Data(contentsOf: steam.root.appending(path: "logs/gameprocess_log.txt")).suffix(100_000), as: UTF8.self) else { return "" }
        let stamp = DateFormatter()
        stamp.locale = Locale(identifier: "en_US_POSIX")
        stamp.dateFormat = "yyyy-MM-dd HH:mm:ss"
        let from = "[" + stamp.string(from: since.addingTimeInterval(-margin))
        return log.split(whereSeparator: \.isNewline).filter { $0.prefix(from.count) >= from && $0.contains("AppID \(app) ") }.suffix(30).joined(separator: "\n")
    }

    /// Keeps the beginning and, mostly, the end.
    static func clip(_ text: String, to limit: Int) -> String {
        guard text.utf16.count > limit else { return text }
        let head = String(text.utf16.prefix(limit / 4)) ?? "", tail = String(text.utf16.suffix(limit * 3 / 4 - 8)) ?? ""
        return head + "\n[…]\n" + tail
    }

    // MARK: Sending

    var post: FormPost {
        FormPost(form: "1FAIpQLSepM1UU6JhAe_4IcFZDT_BlgjgxYmhmAU4bChLUQf_WIervZQ", fields: [
            ("entry.1723581346", code), ("entry.1122326279", game.title), ("entry.1501290939", version), ("entry.1970827425", text),
        ])
    }
    public func send() async -> Bool { await post.send() }
}

/// Takes names, folders, addresses and keys out of a log.
enum LogPrivacy {
    static var macNames: [String] { [NSUserName(), NSFullUserName(), ProcessInfo.processInfo.hostName, Host.current().localizedName ?? ""] }

    /// The person's Steam login and nickname, as the client remembers them.
    static func steamNames(_ steam: SteamLibrary) -> [String] {
        let text = (try? String(contentsOf: steam.root.appending(path: "config/loginusers.vdf"), encoding: .utf8)) ?? ""
        return names(inLoginUsers: text)
    }
    static func names(inLoginUsers text: String) -> [String] {
        text.split(separator: "\n").compactMap { line in
            let parts = line.split(separator: "\"", omittingEmptySubsequences: false)
            return parts.count >= 4 && ["AccountName", "PersonaName"].contains(parts[1]) ? String(parts[3]) : nil
        }
    }

    static func clean(_ text: String, names: [String], secrets: Bool = false) -> String {
        var s = text
        func cut(_ pattern: String, _ with: String) {
            s = s.replacingOccurrences(of: pattern, with: with, options: [.regularExpression, .caseInsensitive])
        }
        cut(#"(/Users/|\\Users\\)(?!crossover\b|Public\b|Shared\b)[^/\\\s"']+"#, "$1<user>")
        // The longest first, or "Ann Lee" would leave "<name> Lee".
        for name in Set(names).filter({ $0.count > 2 }).sorted(by: { $0.count > $1.count }) {
            cut(#"(?<![\p{L}\p{N}])"# + NSRegularExpression.escapedPattern(for: name) + #"(?![\p{L}\p{N}])"#, "<name>")
        }
        cut(#"\b7656\d{13}\b|\[?U:1:\d+\]?|STEAM_[01]:[01]:\d+"#, "<steam id>")
        cut(#"(userdata[/\\]+)\d+"#, "$1<steam id>")
        cut(#"[\w.+-]+@[\w-]+\.[\w.-]+"#, "<email>")
        cut(#"\b(?:\d{1,3}\.){3}\d{1,3}\b"#, "<address>")
        cut(#"\b(?:[0-9a-f]{2}[:-]){5}[0-9a-f]{2}\b"#, "<address>")
        cut(#"(https?://[^\s?"']+)\?[^\s"']+"#, "$1?<…>")
        cut(#"(password|passwd|token|ticket|secret|api_?key|session_?id|auth|-login)(["']?\s*[:= ]\s*["']?)(?!<)\S+"#, "$1$2<removed>")
        if secrets { cut(#"(?<![\w-])(?=[\w-]*\d)[\w-]{32,}(?![\w-])"#, "<removed>") }
        return s
    }
}
