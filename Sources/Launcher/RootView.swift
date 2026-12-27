import LauncherKit
import SwiftUI
import UniformTypeIdentifiers

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @ViewState private var dropping = false

    var body: some View {
        ZStack {
            Theme.ink.ignoresSafeArea()
            if model.phase == .ready { LibraryView() } else { WelcomeView() }
            if let busy = model.busy { BusyOverlay(busy: busy).transition(.opacity) }
            if dropping, model.phase == .ready { DropOverlay().transition(.opacity) }
        }
        .foregroundStyle(Theme.text)
        .tint(Theme.accent)
        .id(model.language)
        .animation(.easeOut(duration: 0.2), value: dropping)
        .animation(.easeOut(duration: 0.25), value: model.busy != nil)
        .animation(.easeInOut(duration: 0.35), value: model.phase == .ready)
        .onDrop(of: [.fileURL], isTargeted: $dropping) { providers in
            guard model.phase == .ready, let first = providers.first else { return false }
            _ = first.loadObject(ofClass: URL.self) { url, _ in
                if let url { Task { @MainActor in model.add(url) } }
            }
            return true
        }
        .sheet(item: $model.choice) { ChoiceSheet(choice: $0) }
        .sheet(item: $model.editing) { GameSheet(game: $0) }
        .sheet(isPresented: $model.showSettings) { SettingsSheet() }
        .sheet(isPresented: $model.askForSupport) { SupportSheet() }
        .sheet(item: $model.askAbout) { VerdictSheet(game: $0) }
        .sheet(item: $model.reporting) { ReportSheet(report: $0) }
        .alert(L("Something went wrong"), isPresented: Binding(get: { model.failure != nil }, set: { if !$0 { model.failure = nil } }), presenting: model.failure) { failure in
            if let log = failure.log, FileManager.default.fileExists(atPath: log.path) {
                Button(L("Show Log")) { NSWorkspace.shared.activateFileViewerSelecting([log]) }
            }
            if let game = failure.game { Button(L("Report a Problem")) { model.reportProblem(PlayedGame(game)) } }
            Button(L("OK"), role: .cancel) {}
        } message: { Text($0.message) }
        .alert(L("Close Steam?"), isPresented: Binding(get: { model.askToClose != nil }, set: { if !$0 { model.askToClose = nil } }), presenting: model.askToClose) { question in
            Button(L("Close Steam"), role: .destructive) { Task { await model.close(question.game) } }
            Button(L("Cancel"), role: .cancel) {}
        } message: { Text(L("%@ will close too. Save your game first.", $0.open.joined(separator: ", "))) }
        .alert(L("Speed up this game?"), isPresented: Binding(get: { model.askToSpeedUp != nil }, set: { if !$0 { model.askToSpeedUp = nil } }), presenting: model.askToSpeedUp) { game in
            Button(L("Speed Up")) { model.answer(game, speedUp: true) }
            Button(L("Start Without It")) { model.answer(game, speedUp: false) }
            Button(L("Cancel"), role: .cancel) {}
        } message: { _ in Text(L("Without it Age of Empires II hardly moves on a Mac. Wintik uses a changed part of Wine for this. The game’s files stay as they are, but its protection could notice, so online play may put your account at risk. You can change this in the game’s settings.")) }
    }
}

struct WelcomeView: View {
    @EnvironmentObject private var model: AppModel
    @ViewState private var bob = false
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        VStack(spacing: 0) {
            Mascot(size: 150)
                .rotationEffect(.degrees(bob ? 4 : -4))
                .offset(y: bob ? -4 : 4)
                .shadow(color: .black.opacity(0.45), radius: 24, y: 16)
                .onAppear { if !still { withAnimation(.easeInOut(duration: 1.8).repeatForever()) { bob = true } } }
            Text(L("Windows games on your Mac"))
                .font(Theme.title(34)).multilineTextAlignment(.center).padding(.top, 24)
            EngineContents().padding(.top, 26)
            if case .preparing(let step) = model.phase {
                ProgressBar(value: progress(step)).frame(width: EngineContents.width).padding(.top, 28)
                Text(caption(step)).font(.system(size: 14)).foregroundStyle(Theme.muted).monospacedDigit().padding(.top, 14)
            } else {
                Button(L("Get Started")) { model.prepare() }.buttonStyle(PrimaryButton()).keyboardShortcut(.defaultAction).padding(.top, 28)
                if !Engine.hasRosetta {
                    Text(L("This also installs Apple’s Rosetta. By continuing you accept Apple’s licence for it."))
                        .font(.system(size: 12)).foregroundStyle(Theme.muted).padding(.top, 16)
                }
            }
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .topTrailing) { LanguageMenu().padding(.horizontal, 20).frame(height: 52).ignoresSafeArea() }
    }

    private func progress(_ s: Engine.Step) -> Double? {
        if case .downloading(let p) = s { return p }
        return nil
    }
    private func caption(_ s: Engine.Step) -> String {
        switch s {
        case .rosetta: return L("Installing Apple’s Rosetta…")
        case .downloading(let p):
            let total = model.engine.release.bytes
            let style = ByteCountFormatStyle(style: .file, allowedUnits: .mb, locale: L10n.locale)
            return L("Downloading the archive: %@ of %@", Int64(Double(total) * min(p, 1)).formatted(style), total.formatted(style))
        case .checking: return L("Checking that the archive arrived intact…")
        case .unpacking: return L("Unpacking Wine, DXMT and DXVK…")
        case .preparing: return L("Wine is setting up its Windows folder. This takes about a minute…")
        }
    }
}

/// Says what is about to be downloaded, or is being downloaded.
struct EngineContents: View {
    static let width: CGFloat = 480
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text(L("One download, about 480 MB")).font(.system(size: 14, weight: .semibold))
                Spacer()
                Link(L("Source on GitHub"), destination: model.engine.release.page).font(.system(size: 12)).foregroundStyle(Theme.link)
            }
            row("Wine", L("Runs Windows programs without Windows itself"))
            row("DXMT", L("Draws DirectX 10 and 11 games on the Mac’s graphics chip"))
            row("DXVK", L("A second way to draw games, also used by Steam"))
        }
        .padding(20)
        .frame(width: Self.width)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 16))
    }

    private func row(_ name: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text(name).font(.system(size: 13, weight: .semibold)).frame(width: 64, alignment: .leading)
            Text(text).font(.system(size: 13)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

/// The Mac's language is preselected; picking it again goes back to following the Mac.
struct LanguageMenu: View {
    @EnvironmentObject private var model: AppModel
    private var current: String { model.language ?? L10n.systemLanguage() }

    var body: some View {
        Menu {
            Picker("", selection: Binding(get: { current }, set: { model.language = $0 == L10n.systemLanguage() ? nil : $0 })) {
                ForEach(L10n.languages, id: \.code) { Text($0.name).tag($0.code) }
            }
            .pickerStyle(.inline).labelsHidden()
        } label: {
            HStack(spacing: 7) {
                Image(systemName: "globe")
                Text(L10n.languages.first { $0.code == current }?.name ?? "")
                Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold)).foregroundStyle(Theme.muted)
            }
        }
        .menuStyle(.button).buttonStyle(QuietButton()).menuIndicator(.hidden).fixedSize()
        .accessibilityLabel(L("Language"))
    }
}

struct ProgressBar: View {
    var value: Double?
    var body: some View {
        if let value {
            GeometryReader { g in
                Capsule().fill(.white.opacity(0.1))
                    .overlay(alignment: .leading) { Capsule().fill(Theme.accent).frame(width: max(8, g.size.width * value)) }
            }
            .frame(height: 8)
            .accessibilityElement().accessibilityValue("\(Int(value * 100))%")
        } else {
            ProgressView().progressViewStyle(.linear)
        }
    }
}

struct BusyOverlay: View {
    let busy: AppModel.Busy
    var body: some View {
        VStack(spacing: 18) {
            Mascot(size: 120)
            switch busy {
            case .adding(let name):
                Text(L("Adding “%@”", name)).font(Theme.title(22)).lineLimit(2).multilineTextAlignment(.center)
                Text(L("If an installer window opens, follow its steps. The game will appear here by itself."))
                    .font(.system(size: 14)).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
                ProgressBar(value: nil).frame(width: 260)
            case .store(let name, let p):
                Text(L("Installing %@", name)).font(Theme.title(22))
                ProgressBar(value: p).frame(width: 260)
            }
        }
        .frame(maxWidth: 440)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.ink.opacity(0.92))
        .contentShape(Rectangle())
    }
}

struct DropOverlay: View {
    var body: some View {
        VStack(spacing: 16) {
            Mascot(size: 150)
            Text(L("Drop it, I’ll take care of the rest")).font(Theme.title(24))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.accentDeep.opacity(0.9))
        .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(.white.opacity(0.7), style: StrokeStyle(lineWidth: 3, dash: [12, 10])).padding(22))
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}
