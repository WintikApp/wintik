import Foundation

/// Sends an answer to one of Wintik's own Google Forms.
struct FormPost {
    let form: String, fields: [(String, String)]

    var request: URLRequest {
        var r = URLRequest(url: URL(string: "https://docs.google.com/forms/d/e/\(form)/formResponse")!, timeoutInterval: 30)
        r.httpMethod = "POST"
        r.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let plain = CharacterSet(charactersIn: "a"..."z").union(.init(charactersIn: "A"..."Z")).union(.init(charactersIn: "0"..."9")).union(.init(charactersIn: "-._"))
        r.httpBody = Data(fields.map { "\($0.0)=\($0.1.addingPercentEncoding(withAllowedCharacters: plain)!)" }.joined(separator: "&").utf8)
        return r
    }

    /// No cookies and no cache: two answers from one Mac can't be tied together.
    func send() async -> Bool {
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        guard let (_, response) = try? await session.data(for: request) else { return false }
        return (response as? HTTPURLResponse)?.statusCode == 200
    }
}
