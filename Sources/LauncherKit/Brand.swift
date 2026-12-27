import Foundation

/// The product's name and identity live here and in `scripts/brand.env`, nowhere else.
public enum Brand {
    public static let name = "Wintik"
    public static let bundleID = "io.github.wintikapp.wintik"
    public static let repository = "WintikApp/wintik"
    public static let website = "https://github.com/\(repository)"
    /// Where the "Support" button leads. Empty hides every donation prompt.
    public static let donationURL = "https://ko-fi.com/wintik"
}
