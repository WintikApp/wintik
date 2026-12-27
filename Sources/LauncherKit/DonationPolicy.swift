import Foundation

/// When to ask for a donation: only after the app has proved useful, and rarely.
public struct DonationPolicy: Codable, Equatable, Sendable {
    public var sessions = 0
    public var lastAsked: Date?
    public var supported = false
    public init() {}

    public static let firstAskAfter = 3
    public static let quietPeriod: TimeInterval = 45 * 24 * 3600

    /// A session counts once the game really ran, not when it crashed at launch.
    public mutating func finishedSession(seconds: Double) { if seconds >= 300 { sessions += 1 } }

    public func shouldAsk(now: Date = Date()) -> Bool {
        guard !supported, sessions >= Self.firstAskAfter else { return false }
        guard let lastAsked else { return true }
        return now.timeIntervalSince(lastAsked) > Self.quietPeriod
    }
}
