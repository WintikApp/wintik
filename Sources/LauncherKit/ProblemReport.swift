import Foundation

/// The form behind "Report a Problem". It opens in the browser with these fields filled in,
/// so the person sees everything before sending it; the app itself sends nothing.
public enum ProblemReport {
    private static let forms = [
        "ru": "1FAIpQLSeionuhaJLDPrzxF7wu4szXbL81Cla8swRx1PzjM8gPNBS6oQ",
        "en": "1FAIpQLSeG0TjnK33iIFJumfnLEB7dr2ecZZHVikY5TwZ7kv_WIftmIQ",
    ]

    public static func url(language: String, version: String, game: String? = nil, log: String? = nil) -> URL {
        let code = forms[language] == nil ? "en" : language
        var c = URLComponents(string: "https://docs.google.com/forms/d/e/\(forms[code]!)/viewform")!
        c.queryItems = [
            // Without `hl` Google picks its own language by location.
            .init(name: "usp", value: "pp_url"), .init(name: "hl", value: code),
            .init(name: "entry.1501290939", value: version + (log.map { ", log \($0)" } ?? "")),
            .init(name: "entry.528991891", value: MacInfo.system),
            .init(name: "entry.359443763", value: MacInfo.model),
        ]
        if let game { c.queryItems?.append(.init(name: "entry.1723581346", value: game)) }
        // `URLComponents` leaves "+" as it is, and forms read it as a space.
        c.percentEncodedQuery = c.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return c.url!
    }
}
