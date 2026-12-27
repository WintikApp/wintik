import Foundation
import os

public struct LauncherError: LocalizedError, Sendable {
    public let message: String
    /// `key` is looked up in the current language; text that isn't a key passes through.
    public init(_ key: String, _ args: CVarArg...) { message = L10n.text(key, args) }
    /// A system tool failed. Its English output goes to the Mac's log, the person sees a plain sentence.
    init(toolOutput: String) {
        Logger(subsystem: Brand.bundleID, category: "tools").error("\(toolOutput, privacy: .public)")
        self.init("macOS could not finish this step. Please try again.")
    }
    public var errorDescription: String? { message }
}

public enum Shell {
    /// Runs a tool to completion off the main thread and returns its exit code and merged output.
    @discardableResult
    public static func run(_ tool: String, _ args: [String], env: [String: String]? = nil, cwd: URL? = nil, log: URL? = nil, input: String? = nil) async throws -> (code: Int32, output: String) {
        try await withCheckedThrowingContinuation { cont in
            DispatchQueue.global(qos: .userInitiated).async {
                let p = Process()
                p.executableURL = URL(filePath: tool)
                p.arguments = args
                if let env { p.environment = env }
                if let cwd { p.currentDirectoryURL = cwd }
                if let input {
                    // A few bytes fit the pipe's buffer, so this never blocks.
                    let stdin = Pipe()
                    stdin.fileHandleForWriting.write(Data(input.utf8))
                    try? stdin.fileHandleForWriting.close()
                    p.standardInput = stdin
                } else { p.standardInput = FileHandle.nullDevice }
                do {
                    if let log {
                        let h = try openLog(log)
                        p.standardOutput = h; p.standardError = h
                        try p.run()
                        p.waitUntilExit()
                        try? h.close()
                        cont.resume(returning: (p.terminationStatus, ""))
                    } else {
                        let pipe = Pipe()
                        p.standardOutput = pipe; p.standardError = pipe
                        try p.run()
                        let data = pipe.fileHandleForReading.readDataToEndOfFile()
                        p.waitUntilExit()
                        cont.resume(returning: (p.terminationStatus, String(decoding: data, as: UTF8.self)))
                    }
                } catch { cont.resume(throwing: error) }
            }
        }
    }

    static func openLog(_ url: URL) throws -> FileHandle {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        // Appending, so that cutting a log that has grown too long doesn't leave a hole in it.
        let fd = open(url.path, O_WRONLY | O_CREAT | O_TRUNC | O_APPEND | O_CLOEXEC, 0o644)
        guard fd >= 0 else { throw POSIXError(.init(rawValue: errno) ?? .EIO) }
        return FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    }

    /// Splits an argument line the way people expect: spaces separate, quotes group.
    public static func split(_ line: String) -> [String] {
        var out: [String] = [], cur = "", quoted = false, any = false
        for c in line {
            if c == "\"" { quoted.toggle(); any = true }
            else if c.isWhitespace && !quoted { if any || !cur.isEmpty { out.append(cur) }; cur = ""; any = false }
            else { cur.append(c) }
        }
        if any || !cur.isEmpty { out.append(cur) }
        return out
    }
}
