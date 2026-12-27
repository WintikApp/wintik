import Foundation

/// "This game works" or "it doesn't", sent only when the person presses the button. The answers
/// make the public list of tested games, so nothing in them says who sent them.
public struct GameResult: Sendable {
    let game: PlayedGame, works: Bool, version: String
    public init(_ game: PlayedGame, works: Bool, version: String) { (self.game, self.works, self.version) = (game, works, version) }

    var fields: [(String, String)] {
        [
            ("entry.1970827425", works ? "works" : "does not work"),
            ("entry.1723581346", game.title),
            ("entry.1501290939", version),
            ("entry.528991891", MacInfo.system),
            ("entry.359443763", MacInfo.model),
            ("entry.350597353", MacInfo.memory),
        ] + (game.steamID.map { [("entry.1122326279", String($0))] } ?? [])
    }

    var post: FormPost { FormPost(form: "1FAIpQLSf1wKsb75RO5_gHoDK-gDQmEiuPDUXf2g0W-JmDBvIGQS-nVg", fields: fields) }
    public func send() async -> Bool { await post.send() }
}
