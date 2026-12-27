import Foundation

/// Text lookup with a language that can be switched while the app runs.
/// English strings are the keys; add a language by adding `Resources/<code>.lproj`.
public enum L10n {
    public static let defaultsKey = "language"
    public static let languages: [(code: String, name: String)] = [("en", "English"), ("ru", "Русский")]

    private static let lock = NSLock()
    nonisolated(unsafe) private static var bundle: Bundle = resolve(UserDefaults.standard.string(forKey: defaultsKey))

    /// `nil` follows the Mac's language.
    public static func use(_ code: String?) {
        let defaults = UserDefaults.standard
        defaults.set(code, forKey: defaultsKey)
        // Menus and dialogs drawn by macOS follow this from the next start on.
        defaults.set(code.map { [$0] }, forKey: "AppleLanguages")
        let next = resolve(code)
        lock.withLock { bundle = next }
    }

    /// The best match for the Mac's own language list; English when nothing matches.
    public static func systemLanguage(_ preferred: [String]? = nil) -> String {
        let global = CFPreferencesCopyValue("AppleLanguages" as CFString, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) as? [String]
        return Bundle.preferredLocalizations(from: languages.map(\.code), forPreferences: preferred ?? global ?? Locale.preferredLanguages).first ?? "en"
    }

    private static func resolve(_ code: String?) -> Bundle {
        let pick = code ?? systemLanguage()
        return Bundle.main.path(forResource: pick, ofType: "lproj").flatMap(Bundle.init(path:)) ?? .main
    }

    public static func text(_ key: String, _ args: [CVarArg] = []) -> String {
        let format = lock.withLock { bundle }.localizedString(forKey: key, value: key, table: nil)
        return args.isEmpty ? format : String(format: format, arguments: args)
    }
    public static var locale: Locale { Locale(identifier: lock.withLock { bundle }.bundleURL.deletingPathExtension().lastPathComponent) }
}

public func L(_ key: String, _ args: CVarArg...) -> String { L10n.text(key, args) }
