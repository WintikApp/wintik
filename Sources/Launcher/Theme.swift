import SwiftUI

/// `@State` is a macro in current SDKs and its plug-in ships only with full Xcode.
/// The alias picks the plain property wrapper, so the Command Line Tools are enough.
typealias ViewState = SwiftUI.State

enum Theme {
    static let ink = Color(hex: 0x0B0D12)
    static let panel = Color(hex: 0x151922)
    static let raised = Color(hex: 0x212736)
    static let line = Color.white.opacity(0.08)
    static let text = Color(hex: 0xF2F5FA)
    static let muted = Color(hex: 0x99A3B5)
    static let accent = Color(hex: 0x3858E9)
    static let accentDeep = Color(hex: 0x2D49D6)
    static let link = Color(hex: 0x7EA2FF)
    static let warm = Color(hex: 0xFFA33C)
    static let danger = Color(hex: 0xFF5D6C)

    static func title(_ size: CGFloat) -> Font { .custom("Rubik-ExtraBold", fixedSize: size) }
}

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

struct PrimaryButton: ButtonStyle {
    var tint = Theme.accent
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 24).frame(height: 44)
            .background(tint, in: Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(0.18)))
            .brightness(configuration.isPressed ? -0.08 : 0)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(enabled ? 1 : 0.45)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
            .contentShape(Capsule())
    }
}

struct QuietButton: ButtonStyle {
    var tint = Theme.text
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 14, weight: .medium))
            .foregroundStyle(tint)
            .padding(.horizontal, 18).frame(height: 36)
            .background(.white.opacity(configuration.isPressed ? 0.16 : 0.09), in: Capsule())
            .contentShape(Capsule())
    }
}

/// Small, but solid, so it is seen over any artwork.
struct CommunityButton: ButtonStyle {
    let fill: Color, ink: Color
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .bold))
            .foregroundStyle(ink)
            .padding(.horizontal, 14).frame(height: 34)
            .background(fill, in: Capsule())
            .shadow(color: .black.opacity(0.25), radius: 6, y: 2)
            .brightness(configuration.isPressed ? -0.08 : 0)
            .contentShape(Capsule())
    }
}

struct IconButton: View {
    let symbol: String, help: String
    var tint = Theme.text
    let action: () -> Void
    @ViewState private var hovering = false
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 34, height: 34)
                .background(.white.opacity(hovering ? 0.16 : 0.08), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(help)
        .accessibilityLabel(help)
    }
}

struct Mascot: View {
    var size: CGFloat
    var body: some View {
        if let url = Bundle.main.url(forResource: "mascot", withExtension: "png"), let image = NSImage(contentsOf: url) {
            Image(nsImage: image).resizable().interpolation(.high).scaledToFit().frame(height: size).accessibilityHidden(true)
        }
    }
}
