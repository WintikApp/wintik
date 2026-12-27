import AppKit
import LauncherKit

/// Finds the windows of Windows programs and brings them to the front. macOS leaves
/// them behind the launcher, because each is an app of its own that nobody clicked.
@MainActor
enum GameWindows {
    /// Processes that show a real window, not a tooltip or an invisible helper.
    static func visible() -> Set<pid_t> {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return Set(list.compactMap { w in
            guard w[kCGWindowLayer as String] as? Int == 0, let pid = w[kCGWindowOwnerPID as String] as? pid_t,
                  (w[kCGWindowAlpha as String] as? Double ?? 1) > 0.05,
                  let b = (w[kCGWindowBounds as String] as? NSDictionary).flatMap({ CGRect(dictionaryRepresentation: $0) }),
                  b.width >= 200, b.height >= 80 else { return nil }
            return pid
        })
    }

    /// Whether the person is still with us or in a game, rather than in some other app.
    static func mayComeForward(engine: Engine) -> Bool {
        guard let front = NSWorkspace.shared.frontmostApplication else { return true }
        return front == .current || front.executableURL?.path.hasPrefix(engine.paths.engine.path + "/") == true
    }

    static func raise(_ pid: pid_t) {
        guard let app = NSRunningApplication(processIdentifier: pid) else { return }
        if NSApp.isActive { NSApp.yieldActivation(to: app) }
        app.activate(from: .current, options: [.activateAllWindows])
    }
}
