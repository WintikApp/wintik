import AppKit
import Darwin
import LauncherKit

// Three ways in:
//   --purge <pid>    the app asked for a full removal; wait for it to quit, then delete.
//   --update <pid> <app>  the app has a newer copy of itself ready; wait, swap, reopen.
//   --watch <app>    launchd noticed a change at the app's path; if the app is gone, offer to clean up.

let args = CommandLine.arguments
let paths = Paths.current
let uninstaller = Uninstaller(paths: paths)

func removeAgentFromLaunchd() {
    // Last step on purpose: launchd ends this process as soon as the job is booted out.
    let p = Process()
    p.executableURL = URL(filePath: "/bin/launchctl")
    p.arguments = ["bootout", "gui/\(getuid())/\(Paths.agentLabel)"]
    try? p.run()
    p.waitUntilExit()
}

func purgeEverything() {
    // Stop Windows programs that still run from our folder.
    let kill = Process()
    kill.executableURL = URL(filePath: "/usr/bin/pkill")
    kill.arguments = ["-f", paths.engine.path]
    try? kill.run()
    kill.waitUntilExit()
    // Windows programs show their C: path instead, so `pkill` misses them.
    for program in WindowsProcess.running(engine: Engine(paths: paths)) { Darwin.kill(program.pid, SIGKILL) }
    Thread.sleep(forTimeInterval: 1)
    let domain = Paths.bundleID as CFString
    if let keys = CFPreferencesCopyKeyList(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) {
        CFPreferencesSetMultiple(nil, keys, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
    }
    // macOS writes the emptied settings file back some seconds later, and the
    // window state once the app has quit, so stay until nothing reappears.
    for _ in 0..<20 {
        uninstaller.purge()
        Thread.sleep(forTimeInterval: 1)
    }
    uninstaller.purge()
    let me = URL(filePath: CommandLine.arguments[0])
    if me.lastPathComponent == "\(Brand.bundleID)-cleaner" { try? FileManager.default.removeItem(at: me) }
    removeAgentFromLaunchd()
}

func waitForExit(_ pid: String?) {
    guard let pid = pid.flatMap(Int32.init) else { return }
    while kill(pid, 0) == 0 { Thread.sleep(forTimeInterval: 0.2) }
}

func isGone(_ app: String) -> Bool {
    if FileManager.default.fileExists(atPath: app) { return false }
    // Moved to another folder rather than deleted? Then leave everything alone.
    // A downloaded update waiting in our own folder is not such a copy.
    let others = NSWorkspace.shared.urlsForApplications(withBundleIdentifier: Paths.bundleID)
    return !others.contains { url in
        FileManager.default.fileExists(atPath: url.path) && !url.path.contains("/.Trash") && !url.path.hasPrefix("/Volumes/") && !url.path.hasPrefix(paths.root.path + "/")
    }
}

switch args.dropFirst().first {
case "--purge":
    waitForExit(args.dropFirst(2).first)
    purgeEverything()

case "--update":
    guard args.count > 3 else { exit(64) }
    let app = URL(filePath: args[3], directoryHint: .isDirectory)
    waitForExit(args[2])
    let updater = Updater(paths: paths)
    // On failure the old version is back in place and simply opens again.
    try? updater.swap(into: app)
    updater.cleanUp()
    let open = Process()
    open.executableURL = URL(filePath: "/usr/bin/open")
    // `open` starts the app with a clean environment; hand development overrides on.
    let overrides = ProcessInfo.processInfo.environment.filter { $0.key.hasPrefix("LAUNCHER_") }
    open.arguments = overrides.flatMap { ["--env", "\($0.key)=\($0.value)"] } + [app.path]
    try? open.run()
    open.waitUntilExit()

case "--watch":
    guard let app = args.dropFirst(2).first, isGone(app) else { exit(0) }
    // An update replaces the bundle: it disappears for a moment and comes back.
    Thread.sleep(forTimeInterval: 8)
    guard isGone(app) else { exit(0) }
    let chosen = CFPreferencesCopyAppValue(L10n.defaultsKey as CFString, Paths.bundleID as CFString) as? String
    let russian = (chosen ?? L10n.systemLanguage()) == "ru"
    let size = uninstaller.bytesOnDisk.formatted(.byteCount(style: .file).locale(Locale(identifier: russian ? "ru" : "en")))
    var response: CFOptionFlags = 0
    CFUserNotificationDisplayAlert(
        0, kCFUserNotificationPlainAlertLevel, nil, nil, nil,
        (russian ? "Удалить и файлы \(Brand.name)?" : "Remove \(Brand.name)’s files too?") as CFString,
        (russian
            ? "Приложение удалено. Остались установленные игры, их сохранения и служебные файлы: \(size). Удалить их навсегда?"
            : "The app was deleted. Installed games, their saves and support files are still here: \(size). Delete them for good?") as CFString,
        (russian ? "Удалить всё" : "Delete Everything") as CFString,
        (russian ? "Оставить" : "Keep") as CFString,
        nil, &response
    )
    if response & 0x3 == kCFUserNotificationDefaultResponse {
        purgeEverything()
    } else {
        // Keep the games for a reinstall, but stop watching.
        try? FileManager.default.removeItem(at: paths.agentPlist)
        removeAgentFromLaunchd()
    }

default:
    FileHandle.standardError.write(Data("usage: cleaner --purge <pid> | --update <pid> <app> | --watch <app>\n".utf8))
    exit(64)
}
