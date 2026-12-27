import LauncherKit
import SwiftUI

struct LibraryView: View {
    @EnvironmentObject private var model: AppModel
    @ViewState private var search = ""

    private var shown: [Game] {
        let sorted = model.games.sorted { ($0.lastPlayed ?? $0.added) > ($1.lastPlayed ?? $1.added) }
        return search.isEmpty ? sorted : sorted.filter { $0.title.localizedCaseInsensitiveContains(search) }
    }

    var body: some View {
        ZStack(alignment: .top) {
            if model.games.isEmpty {
                EmptyLibrary()
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        if let game = model.featured { Hero(game: game) }
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 148, maximum: 190), spacing: 20)], alignment: .leading, spacing: 26) {
                            ForEach(shown) { GameCard(game: $0) }
                            if search.isEmpty { AddCard() }
                        }
                        .padding(.horizontal, 36).padding(.top, 26).padding(.bottom, 40)
                    }
                }
                .scrollIndicators(.hidden)
                .ignoresSafeArea()
            }
            topBar
        }
        .onReceive(Timer.publish(every: 15, on: .main, in: .common).autoconnect()) { _ in
            // Games that Steam installs show up without a restart.
            if model.hasSteam { Task { await model.refresh() } }
        }
    }

    private var topBar: some View {
        HStack(spacing: 10) {
            Spacer()
            if model.updateReady != nil, model.running.isEmpty {
                Button { model.installUpdate() } label: { Label(L("Update and Restart"), systemImage: "arrow.down.circle.fill") }
                    .buttonStyle(QuietButton())
            }
            if model.games.count > 8 {
                TextField(L("Search"), text: $search)
                    .textFieldStyle(.plain).font(.system(size: 13))
                    .padding(.horizontal, 14).frame(width: 190, height: 34)
                    .background(.black.opacity(0.35), in: Capsule())
                    .overlay(Capsule().strokeBorder(Theme.line))
            }
            Button { model.reportProblem() } label: { Label(L("Report a Problem"), systemImage: "exclamationmark.bubble.fill") }
                .buttonStyle(CommunityButton(fill: .white, ink: Theme.accentDeep)).help(L("A short form in your browser, no account needed"))
            if !Brand.donationURL.isEmpty {
                Button { model.askForSupport = true } label: { Label(L("Support"), systemImage: "heart.fill") }
                    .buttonStyle(CommunityButton(fill: Theme.warm, ink: Theme.ink)).help(L("Support %@", Brand.name))
            }
            IconButton(symbol: "gearshape.fill", help: L("Settings")) { model.showSettings = true }
            if !model.games.isEmpty {
                IconButton(symbol: "plus", help: L("Add Game…")) { model.chooseFile() }
            }
        }
        .padding(.horizontal, 20)
        .frame(height: 52)
        .ignoresSafeArea()
    }
}

struct EmptyLibrary: View {
    @EnvironmentObject private var model: AppModel
    var body: some View {
        VStack(spacing: 0) {
            Spacer()
            Text(L("Drop a game here")).font(Theme.title(32))
            Text(L("An installer, an .exe file, a .zip archive or a whole folder"))
                .font(.system(size: 16)).foregroundStyle(Theme.muted).padding(.top, 10)
            HStack(spacing: 12) {
                Button(L("Install %@", "Steam")) { model.installSteam() }.buttonStyle(PrimaryButton())
                Button(L("Choose File…")) { model.chooseFile() }.buttonStyle(QuietButton())
            }
            .padding(.top, 30)
        }
        .padding(.bottom, 92)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(alignment: .top) {
            if let scene = Artwork.empty {
                // The laptop fills the upper half; the rest melts into the window behind the text.
                Image(nsImage: scene).resizable().scaledToFill()
                    .mask(LinearGradient(stops: [.init(color: .black.opacity(0.9), location: 0.45), .init(color: .black.opacity(0.12), location: 0.8)], startPoint: .top, endPoint: .bottom))
                    .accessibilityHidden(true)
            }
        }
        .clipped()
        .background(Theme.ink)
        .overlay {
            RoundedRectangle(cornerRadius: 24).strokeBorder(.white.opacity(0.13), style: StrokeStyle(lineWidth: 2, dash: [10, 9]))
                .padding(EdgeInsets(top: 64, leading: 32, bottom: 32, trailing: 32)).allowsHitTesting(false)
        }
        .ignoresSafeArea()
    }
}

struct Hero: View {
    let game: Game
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var store: ArtStore
    @ViewState private var speedUp: SpeedUp?

    private var art: ArtStore.Art? { store.art[game.id] }
    private var isRunning: Bool { model.running.contains(game.id) }
    private var isClosing: Bool { model.closing.contains(game.id) }
    private var launch: AppModel.Launch? { isClosing ? nil : model.launching[game.id] }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Spacer()
            Text(game.title).font(Theme.title(42)).lineLimit(2).minimumScaleFactor(0.6)
                .shadow(color: .black.opacity(0.4), radius: 12, y: 2)
            Text(status).font(.system(size: 14, weight: .medium)).foregroundStyle(.white.opacity(0.75)).padding(.top, 8)
            if case .updating(.downloading(let p)) = launch { ProgressBar(value: p).frame(width: 300).padding(.top, 12) }
            HStack(spacing: 12) {
                if isClosing {
                    waiting(L("Closing…"))
                } else if isRunning {
                    if launch == nil {
                        Button { model.bringForward(game) } label: { Label(L("Show Window"), systemImage: "macwindow.on.rectangle") }
                            .buttonStyle(PrimaryButton()).keyboardShortcut(.defaultAction)
                    } else {
                        waiting(L("Starting…"))
                    }
                    Button { model.stop(game) } label: { Label(game.isStore ? L("Close") : L("Stop"), systemImage: game.isStore ? "xmark" : "stop.fill") }
                        .buttonStyle(QuietButton())
                } else {
                    Button { model.play(game) } label: { Label(game.isStore ? L("Open") : L("Play"), systemImage: "play.fill") }
                        .buttonStyle(PrimaryButton())
                        .keyboardShortcut(.defaultAction)
                }
                if let speedUp {
                    SpeedUpButton(isOn: game.isFaster) { model.toggle(speedUp, for: game) }
                }
                IconButton(symbol: "slider.horizontal.3", help: L("Game Settings")) { model.editing = game }
            }
            .padding(.top, 20)
        }
        .padding(.horizontal, 36).padding(.bottom, 18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: 350)
        .background { backdrop }
        .animation(.easeInOut(duration: 0.3), value: game.id)
        .task(id: game.id) {
            speedUp = nil
            let found = await model.service.speedUp(for: game)
            if !Task.isCancelled { speedUp = found }
        }
    }

    private func waiting(_ text: String) -> some View {
        HStack(spacing: 10) {
            ProgressView().controlSize(.small).tint(.white)
            Text(text)
        }
        .font(.system(size: 15, weight: .semibold)).padding(.horizontal, 22).frame(height: 44)
        .background(Theme.accentDeep, in: Capsule())
    }

    private var backdrop: some View {
        ZStack {
            Color(nsColor: art?.tint ?? .darkGray)
            if let image = art?.hero {
                Image(nsImage: image).resizable().scaledToFill()
            } else if let image = art?.cover ?? art?.icon {
                // Too small or too tall to fill the width: a soft enlarged copy behind, the picture itself beside the title.
                Image(nsImage: image).resizable().scaledToFill().frame(height: 350).blur(radius: 28, opaque: true).overlay(Color.black.opacity(0.3))
                    .overlay(alignment: .trailing) {
                        Image(nsImage: image).resizable().interpolation(.high).scaledToFit().frame(maxWidth: 380, maxHeight: 224)
                            .clipShape(RoundedRectangle(cornerRadius: 14)).shadow(color: .black.opacity(0.45), radius: 20, y: 10)
                            .padding(.trailing, 72).padding(.top, 20)
                    }
            }
            LinearGradient(colors: [Theme.ink.opacity(0.75), .clear], startPoint: .leading, endPoint: .trailing)
            LinearGradient(stops: [.init(color: .clear, location: 0.3), .init(color: Theme.ink, location: 1)], startPoint: .top, endPoint: .bottom)
        }
        .frame(height: 350, alignment: .top)
        .clipped()
        .allowsHitTesting(false)
        .id(game.id)
        .transition(.opacity)
    }

    private var status: String {
        switch launch {
        case .starting: return L("The window will open by itself in a moment")
        case .throughSteam: return L("Steam is starting the game")
        case .updating(.downloading(let p)): return L("Steam is downloading its own update: %d%%", Int(p * 100))
        case .updating: return L("Steam is installing its own update")
        case nil: break
        }
        if isClosing, game.isStore { return L("Steam is saving its settings") }
        if isRunning { return game.isStore ? L("Steam is open") : L("Running") }
        guard let last = game.lastPlayed else {
            return game.source == .steam ? L("Sign in, download your games and they’ll appear here") : L("Not played yet")
        }
        let f = RelativeDateTimeFormatter()
        f.locale = L10n.locale
        let when = f.localizedString(for: min(last, Date(timeIntervalSinceNow: -1)), relativeTo: Date())
        guard game.playSeconds >= 60 else { return L("Last played %@", when) }
        let d = DateComponentsFormatter()
        d.allowedUnits = game.playSeconds >= 3600 ? [.hour] : [.minute]
        d.unitsStyle = .short
        var calendar = Calendar.current
        calendar.locale = L10n.locale
        d.calendar = calendar
        return L("Last played %@", when) + "  ·  " + L("%@ in total", d.string(from: game.playSeconds) ?? "")
    }
}

/// The switch for old games beside Play: bright while on, so its state is seen at a glance.
struct SpeedUpButton: View {
    let isOn: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Label(isOn ? L("Speed-up: on") : L("Speed-up: off"), systemImage: isOn ? "bolt.fill" : "bolt.slash")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(isOn ? Theme.warm : Theme.text)
                .padding(.horizontal, 16).frame(height: 36)
                .background(isOn ? Theme.warm.opacity(0.18) : .white.opacity(0.09), in: Capsule())
                .overlay(Capsule().strokeBorder(isOn ? Theme.warm.opacity(0.6) : .clear))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help(L("Try it if an old game is slow. Takes effect when the game starts again."))
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

struct GameCard: View {
    let game: Game
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var store: ArtStore
    @ViewState private var hovering = false

    private var isRunning: Bool { model.running.contains(game.id) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button { model.featuredID = game.id } label: {
                CoverView(game: game, art: store.art[game.id])
                    .overlay(alignment: .bottomTrailing) {
                        if hovering, !isRunning {
                            Button { model.play(game) } label: {
                                Image(systemName: "play.fill").font(.system(size: 16, weight: .bold)).foregroundStyle(.white)
                                    .frame(width: 44, height: 44).background(Theme.accent, in: Circle())
                                    .shadow(color: .black.opacity(0.4), radius: 8, y: 3)
                            }
                            .buttonStyle(.plain).padding(10).transition(.scale.combined(with: .opacity))
                            .accessibilityLabel(L("Play"))
                        }
                    }
                    .overlay {
                        if model.launching[game.id] != nil {
                            ZStack {
                                Color.black.opacity(0.55)
                                ProgressView().controlSize(.large).tint(.white)
                            }
                            .clipShape(RoundedRectangle(cornerRadius: 14))
                        }
                    }
                    .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(isRunning ? Theme.accent : .white.opacity(hovering ? 0.35 : 0.08), lineWidth: isRunning ? 3 : 1))
            }
            .buttonStyle(.plain)
            .scaleEffect(hovering ? 1.025 : 1)
            .shadow(color: .black.opacity(hovering ? 0.5 : 0.25), radius: hovering ? 18 : 8, y: hovering ? 10 : 4)
            Text(game.title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
        }
        .animation(.spring(response: 0.28, dampingFraction: 0.75), value: hovering)
        .onHover { hovering = $0 }
        .help(game.title)
        .contextMenu {
            if isRunning {
                Button(game.isStore ? L("Close") : L("Stop")) { model.stop(game) }.disabled(model.closing.contains(game.id))
            } else {
                Button(game.isStore ? L("Open") : L("Play")) { model.play(game) }
            }
            Button(L("Change Cover…")) { model.change(.cover, of: game) }
            Button(L("Change Background…")) { model.change(.background, of: game) }
            if store.hasOwnPictures(game) { Button(L("Restore Pictures")) { store.restore(game) } }
            Button(L("Game Settings")) { model.editing = game }
            Button(L("Report a Problem")) { model.reportProblem(PlayedGame(game)) }
        }
    }
}

struct CoverView: View {
    let game: Game
    let art: ArtStore.Art?

    var body: some View {
        Color.clear.aspectRatio(2 / 3, contentMode: .fit).overlay {
            if let cover = art?.cover {
                Image(nsImage: cover).resizable().scaledToFill()
            } else {
                PlainCover(icon: art?.icon, title: game.title)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .contentShape(RoundedRectangle(cornerRadius: 14))
    }
}

/// The program's own icon on a calm blue; its name already stands under the card.
private struct PlainCover: View {
    let icon: NSImage?, title: String
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(hex: 0x14417F), Color(hex: 0x08162B)], startPoint: .top, endPoint: .bottom)
            RadialGradient(colors: [Color(hex: 0x2A78E0).opacity(0.5), .clear], center: .center, startRadius: 0, endRadius: 120)
            if let icon {
                Image(nsImage: icon).resizable().interpolation(.high).scaledToFit().frame(width: 96, height: 96)
                    .shadow(color: .black.opacity(0.4), radius: 14, y: 6)
            } else {
                Text(title).font(Theme.title(17)).multilineTextAlignment(.center).lineLimit(5).minimumScaleFactor(0.7).padding(14)
            }
        }
    }
}

struct AddCard: View {
    @EnvironmentObject private var model: AppModel
    @ViewState private var hovering = false
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Menu {
                Button(L("Choose File…")) { model.chooseFile() }
                if !model.hasSteam { Button(L("Install %@", "Steam")) { model.installSteam() } }
            } label: {
                Color.clear.aspectRatio(2 / 3, contentMode: .fit)
                    .overlay {
                        VStack(spacing: 10) {
                            Image(systemName: "plus").font(.system(size: 26, weight: .medium))
                            Text(L("Drop or choose")).font(.system(size: 12, weight: .medium))
                        }
                        .foregroundStyle(hovering ? Theme.text : Theme.muted)
                    }
                    .background(.white.opacity(hovering ? 0.07 : 0.03), in: RoundedRectangle(cornerRadius: 14))
                    .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.white.opacity(0.16), style: StrokeStyle(lineWidth: 1.5, dash: [7, 6])))
                    .contentShape(RoundedRectangle(cornerRadius: 14))
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
            .onHover { hovering = $0 }
            Text(L("Add Game")).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.muted)
        }
    }
}
