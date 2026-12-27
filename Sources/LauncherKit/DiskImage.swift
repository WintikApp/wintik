import Foundation

enum DiskImage {
    /// Shows a licence to the person and returns whether they agree to it.
    typealias Consent = @Sendable (String) async -> Bool

    /// Mounts an image out of sight, runs `body` with its folder, and always unmounts it.
    /// An image can carry a licence that has to be accepted first. Only the person can do
    /// that, so without `consent` such an image is refused.
    static func withMounted<T>(_ dmg: URL, consent: Consent? = nil, _ body: (URL) async throws -> T) async throws -> T {
        let point = FileManager.default.temporaryDirectory.appending(path: "\(Brand.bundleID)-\(UUID().uuidString)")
        var answer: String?
        if try await hasLicense(dmg) {
            guard let consent else { throw LauncherError("This image comes with a licence that has to be accepted first.") }
            guard await consent(try await license(dmg, at: point)) else { throw CancellationError() }
            answer = "Y\n"
        }
        let r = try await attach(dmg, at: point, answer: answer)
        guard r.code == 0 else { throw LauncherError(toolOutput: r.output) }
        do {
            let value = try await body(point)
            _ = try? await Shell.run("/usr/bin/hdiutil", ["detach", point.path, "-force"])
            return value
        } catch {
            _ = try? await Shell.run("/usr/bin/hdiutil", ["detach", point.path, "-force"])
            throw error
        }
    }

    private static func attach(_ dmg: URL, at point: URL, answer: String?) async throws -> (code: Int32, output: String) {
        // `hdiutil` pipes a licence through a pager and then asks for Y or N.
        var env = ProcessInfo.processInfo.environment
        env["PAGER"] = "/bin/cat"
        return try await Shell.run("/usr/bin/hdiutil", ["attach", "-nobrowse", "-readonly", "-mountpoint", point.path, dmg.path], env: env, input: answer)
    }

    private static func hasLicense(_ dmg: URL) async throws -> Bool {
        let r = try await Shell.run("/usr/bin/hdiutil", ["imageinfo", dmg.path])
        guard r.code == 0 else { throw LauncherError("This file is damaged or is not a disk image. Download it again.") }
        return r.output.range(of: #"Software License Agreement: true"#) != nil
    }

    /// The text as the image has it: `hdiutil` prints it before asking, and "N" leaves the image closed.
    private static func license(_ dmg: URL, at point: URL) async throws -> String {
        let r = try await attach(dmg, at: point, answer: "N\n")
        if r.code == 0 { _ = try? await Shell.run("/usr/bin/hdiutil", ["detach", point.path, "-force"]) }
        return licenseText(r.output)
    }

    /// Drops the question and the messages of `hdiutil` itself that follow the licence.
    static func licenseText(_ output: String) -> String {
        var lines = output.components(separatedBy: .newlines)
        if let i = lines.lastIndex(where: { $0.contains("Y/N") }) { lines.removeSubrange(i...) }
        return lines.filter { !$0.hasPrefix("hdiutil:") }.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
