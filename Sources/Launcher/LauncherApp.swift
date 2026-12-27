import LauncherKit
import SwiftUI

@main
struct LauncherApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model: AppModel

    init() {
        do {
            let model = try AppModel()
            _model = StateObject(wrappedValue: model)
        } catch {
            // A damaged library file: say so instead of silently starting empty over it.
            let alert = NSAlert()
            alert.messageText = L("The game library could not be read.")
            alert.informativeText = "\(Paths.current.library.path)\n\n\(error.localizedDescription)"
            alert.runModal()
            exit(1)
        }
    }

    var body: some Scene {
        Window(Brand.name, id: "main") {
            RootView()
                .environmentObject(model)
                .environmentObject(model.art)
                .frame(minWidth: 860, minHeight: 600)
                .preferredColorScheme(.dark)
                .onAppear { model.start() }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1120, height: 740)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button(L("Add Game…")) { model.chooseFile() }.keyboardShortcut("o").disabled(model.phase != .ready)
            }
            CommandGroup(replacing: .appSettings) {
                Button(L("Settings…")) { model.showSettings = true }.keyboardShortcut(",")
            }
            CommandGroup(replacing: .help) {
                Link(L("%@ on GitHub", Brand.name), destination: URL(string: Brand.website)!)
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSWindow.allowsAutomaticWindowTabbing = false
        // An open question must not keep the app from quitting or updating.
        NotificationCenter.default.addObserver(forName: NSWindow.willBeginSheetNotification, object: nil, queue: .main) { _ in
            Task { @MainActor in
                for w in NSApp.windows { w.attachedSheet?.preventsApplicationTerminationWhenModal = false }
            }
        }
        guard ProcessInfo.processInfo.environment["LAUNCHER_SHOW"] != nil else { return NSApp.activate() }
        // A check on a Mac that someone is using: no Dock icon, and the window stays off the screen.
        NSApp.setActivationPolicy(.accessory)
        for w in NSApp.windows { w.setFrame(NSRect(x: -6000, y: 0, width: 1120, height: 740), display: true); w.orderBack(nil) }
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
