import AVFoundation
import Foundation

/// The microphone for voice chat. Off unless the person turns it on: until then games are told
/// that it isn't allowed, and macOS has nothing to ask in the middle of a game.
public struct Capture: Sendable {
    static let key = "microphone"
    public init() {}

    public var isWanted: Bool { UserDefaults.standard.bool(forKey: Self.key) }
    /// macOS can only be asked again in System Settings.
    public var isBlocked: Bool { [.denied, .restricted].contains(AVCaptureDevice.authorizationStatus(for: .audio)) }
    var isAllowed: Bool { isWanted && AVCaptureDevice.authorizationStatus(for: .audio) == .authorized }

    public func want(_ on: Bool) { UserDefaults.standard.set(on, forKey: Self.key) }

    /// Asks now, while Wintik's window is in front, and not later over a game.
    public func askIfNeeded() async {
        guard isWanted, AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined else { return }
        _ = await AVCaptureDevice.requestAccess(for: .audio)
    }

    public static let privacySettings = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")!
}
