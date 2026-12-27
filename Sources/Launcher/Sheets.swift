import LauncherKit
import SwiftUI
import UniformTypeIdentifiers

struct SheetFrame<Content: View>: View {
    let title: String
    var width: CGFloat = 460
    @ViewBuilder let content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text(title).font(Theme.title(22)).lineLimit(2)
            content
        }
        .padding(28)
        .frame(width: width, alignment: .leading)
        .background(Theme.panel)
        .foregroundStyle(Theme.text)
        .tint(Theme.accent)
        .preferredColorScheme(.dark)
    }
}

struct SheetRow<Trailing: View>: View {
    let title: String
    var note: String?
    @ViewBuilder let trailing: Trailing
    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 14, weight: .medium))
                if let note { Text(note).font(.system(size: 12)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true) }
            }
            Spacer(minLength: 0)
            trailing
        }
    }
}

/// Several programs were installed; ask which one is the game.
struct ChoiceSheet: View {
    let choice: AppModel.Choice
    @EnvironmentObject private var model: AppModel
    @ViewState private var picked: URL?

    var body: some View {
        SheetFrame(title: L("Which one starts the game?")) {
            ScrollView {
                VStack(spacing: 6) {
                    ForEach(choice.programs, id: \.self) { url in
                        let on = (picked ?? choice.programs.first) == url
                        Button { picked = url } label: {
                            HStack(spacing: 12) {
                                ProgramIcon(url: url)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(ProgramFinder.title(for: url)).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                                    Text(url.lastPathComponent).font(.system(size: 12)).foregroundStyle(on ? .white.opacity(0.8) : Theme.muted).lineLimit(1)
                                }
                                Spacer()
                            }
                            .padding(10)
                            .background(on ? Theme.accentDeep : .white.opacity(0.05), in: RoundedRectangle(cornerRadius: 12))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
            }
            .frame(maxHeight: 320)
            HStack {
                Button(L("Cancel")) { model.finish(choice, with: nil) }.buttonStyle(QuietButton()).keyboardShortcut(.cancelAction)
                Spacer()
                Button(L("Add")) { model.finish(choice, with: picked ?? choice.programs.first) }.buttonStyle(PrimaryButton()).keyboardShortcut(.defaultAction)
            }
        }
        .interactiveDismissDisabled()
    }
}

struct ProgramIcon: View {
    let url: URL
    @ViewState private var image: NSImage?
    var body: some View {
        Group {
            if let image { Image(nsImage: image).resizable().interpolation(.high).scaledToFit() }
            else { Image(systemName: "macwindow").font(.system(size: 20)).foregroundStyle(Theme.muted) }
        }
        .frame(width: 36, height: 36)
        .task {
            let url = url
            image = await Task.detached { PEFile(url: url)?.icon }.value.flatMap(NSImage.init(data:))
        }
    }
}

struct GameSheet: View {
    @ViewState private var game: Game
    @ViewState private var confirming = false
    @ViewState private var speedUp: SpeedUp?
    @ViewState private var canUseD3DMetal = false
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var art: ArtStore
    @Environment(\.dismiss) private var dismiss
    init(game: Game) { _game = ViewState(initialValue: game) }

    private var isProgram: Bool { game.ownsBottle }

    var body: some View {
        SheetFrame(title: L("Game Settings")) {
            SheetRow(title: L("Name")) {
                TextField("", text: $game.title).textFieldStyle(.roundedBorder).frame(width: 230)
            }
            if isProgram, !game.isStore {
                SheetRow(title: L("Graphics"), note: L("If the picture is wrong or the game won’t start, try another one.")) {
                    Picker("", selection: $game.renderer) {
                        Text(L("Automatic")).tag(Renderer.auto)
                        Text("DXMT").tag(Renderer.dxmt)
                        Text("DXVK").tag(Renderer.dxvk)
                        if D3DMetal(paths: model.paths).isInstalled { Text("D3DMetal").tag(Renderer.d3dmetal) }
                        Text("Wine").tag(Renderer.wine)
                    }
                    .labelsHidden().fixedSize()
                }
            }
            if canUseD3DMetal {
                SheetRow(title: "DirectX 12", note: L("Try it if a new game is too dark or won’t start. Takes effect when the game starts again.")) {
                    Toggle("", isOn: $game.usesD3DMetal).labelsHidden().toggleStyle(.switch)
                }
            }
            if game.isStore {
                SheetRow(title: L("Sharp text"), note: L("Turn it off if Steam’s menus open in the wrong place. Takes effect when Steam starts again.")) {
                    Toggle("", isOn: Binding { game.sharpText ?? true } set: { game.sharpText = $0 }).labelsHidden().toggleStyle(.switch)
                }
            }
            if let speedUp {
                SheetRow(title: speedUp == .aoe2 ? L("Speed up this game") : L("Speed up an old game"),
                         note: speedUp == .aoe2 ? L("Uses a changed part of Wine. Online play may put your account at risk. Takes effect when the game starts again.")
                            : L("Try it if an old game is slow. Takes effect when the game starts again.")) {
                    Toggle("", isOn: Binding { game.isFaster } set: { game.fasterMath = $0 }).labelsHidden().toggleStyle(.switch)
                }
            }
            SheetRow(title: L("Launch options")) {
                TextField("-windowed", text: $game.arguments).textFieldStyle(.roundedBorder).frame(width: 230)
            }
            HStack(spacing: 10) {
                Button(L("Change Cover…")) { model.change(.cover, of: game) }.buttonStyle(QuietButton())
                Button(L("Change Background…")) { model.change(.background, of: game) }.buttonStyle(QuietButton())
            }
            HStack(spacing: 10) {
                if art.hasOwnPictures(game) { Button(L("Restore Pictures")) { art.restore(game) }.buttonStyle(QuietButton()) }
                if !game.isStore, case .program(let path) = game.source {
                    Button(L("Show in Finder")) { NSWorkspace.shared.activateFileViewerSelecting([URL(filePath: path)]) }.buttonStyle(QuietButton())
                }
            }
            Divider().overlay(Theme.line)
            HStack {
                if game.steamAppID == nil {
                    Button(L("Delete…")) { confirming = true }.buttonStyle(QuietButton(tint: Theme.danger))
                }
                Spacer()
                Button(L("Done")) { model.save(game); dismiss() }.buttonStyle(PrimaryButton()).keyboardShortcut(.defaultAction)
            }
        }
        .task {
            speedUp = await model.service.speedUp(for: game)
            canUseD3DMetal = await model.service.canUseD3DMetal(game)
        }
        .confirmationDialog(L("Delete “%@”?", game.title), isPresented: $confirming) {
            Button(L("Delete"), role: .destructive) { dismiss(); model.remove(game) }
        } message: {
            Text(game.isStore
                ? L("%@, all games installed through it and their local saves will be deleted.", game.title)
                : L("The game’s Windows files and saves will be deleted. Files you keep elsewhere on your Mac stay."))
        }
    }
}

struct SettingsSheet: View {
    @ViewState private var microphone = UserDefaults.standard.bool(forKey: "microphone")
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @ViewState private var size: String = "…"
    @ViewState private var confirming = false
    @ViewState private var hasD3DMetal = false
    @ViewState private var importing = false
    @ViewState private var license: License?

    var body: some View {
        SheetFrame(title: L("Settings"), width: 520) {
            SheetRow(title: L("Language")) {
                Picker("", selection: $model.language) {
                    Text(L("Same as Mac")).tag(String?.none)
                    ForEach(L10n.languages, id: \.code) { Text($0.name).tag(String?.some($0.code)) }
                }
                .labelsHidden().fixedSize()
            }
            SheetRow(title: L("Update automatically"), note: L("Restarts only when no game is running.")) {
                Toggle("", isOn: $model.autoUpdate).labelsHidden().toggleStyle(.switch)
            }
            SheetRow(title: L("Microphone for voice chat"), note: L("While it’s off, games get no microphone. Takes effect when the game or Steam starts again.")) {
                Toggle("", isOn: $microphone).labelsHidden().toggleStyle(.switch)
                    .onChange(of: microphone) { Task { await model.useMicrophone(microphone) } }
            }
            SheetRow(title: L("Ask whether games work"), note: L("Once for each game. The answers help others choose.")) {
                Toggle("", isOn: $model.asksAboutGames).labelsHidden().toggleStyle(.switch)
            }
            if hasD3DMetal {
                SheetRow(title: "DirectX 12", note: L("Apple’s D3DMetal is added.")) {
                    Button(L("Remove")) { removeD3DMetal() }.buttonStyle(QuietButton())
                }
            } else { directX12 }
            SheetRow(title: L("Space used"), note: L("Engine, games and saves")) { Text(size).font(.system(size: 14)).monospacedDigit().foregroundStyle(Theme.muted) }
            Divider().overlay(Theme.line)
            SheetRow(title: L("Remove %@", Brand.name), note: L("Deletes the app, all installed games and every file it created.")) {
                Button(L("Delete Everything…")) { confirming = true }.buttonStyle(QuietButton(tint: Theme.danger))
            }
            HStack {
                Text("\(Brand.name) \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")").font(.system(size: 12)).foregroundStyle(Theme.muted)
                Spacer()
                Button(L("Done")) { dismiss() }.buttonStyle(PrimaryButton()).keyboardShortcut(.defaultAction)
            }
        }
        .task {
            if ProcessInfo.processInfo.environment["LAUNCHER_SHOW"] == "license" {
                _ = await withCheckedContinuation { license = License(text: String(repeating: "ENGLISH\n\nSample terms, only to look at this window. ", count: 30), answer: $0) }
            }
            hasD3DMetal = D3DMetal(paths: model.paths).isInstalled
            let u = Uninstaller(paths: model.paths)
            let bytes = await Task.detached { u.bytesOnDisk }.value
            size = bytes.formatted(.byteCount(style: .file).locale(L10n.locale))
        }
        .confirmationDialog(L("Remove %@ and everything in it?", Brand.name), isPresented: $confirming) {
            Button(L("Delete Everything"), role: .destructive) { model.uninstall() }
        } message: { Text(L("Installed games and their saves will be gone for good.")) }
        .sheet(item: $license) { LicenseSheet(license: $0) { license = nil } }
    }

    /// Apple lets nobody else hand this file out, so the person fetches it; say exactly which one.
    private var directX12: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text("DirectX 12").font(.system(size: 14, weight: .medium))
                Text(L("Only for newer games that ask for DirectX 12. Experimental.")).font(.system(size: 12)).foregroundStyle(Theme.muted)
            }
            step(1, L("Open Apple’s page and sign in with your Apple Account. It’s free.")) {
                Button(L("Open Page")) { NSWorkspace.shared.open(D3DMetal.page) }.buttonStyle(QuietButton())
            }
            step(2, L("Download “Game Porting Toolkit 4”. You don’t need “Metal Developer Tools for Windows”.")) { EmptyView() }
            step(3, L("Add the downloaded .dmg file here. No need to open it.")) {
                if importing { ProgressView().controlSize(.small) }
                else { Button(L("Add File…")) { addD3DMetal() }.buttonStyle(QuietButton()) }
            }
        }
    }
    private func step(_ n: Int, _ text: String, @ViewBuilder button: () -> some View) -> some View {
        HStack(spacing: 12) {
            Text("\(n)").font(.system(size: 12, weight: .bold)).frame(width: 22, height: 22).background(Theme.accentDeep, in: Circle())
            Text(text).font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            button()
        }
        .frame(minHeight: 30)
    }

    private func addD3DMetal() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.diskImage]
        panel.message = L("Choose the Game Porting Toolkit file, usually in Downloads.")
        panel.directoryURL = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
        guard panel.runModal() == .OK, let url = panel.url else { return }
        importing = true
        Task {
            do {
                try await D3DMetal(paths: model.paths).importImage(url) { text in
                    await withCheckedContinuation { answer in Task { @MainActor in license = License(text: text, answer: answer) } }
                }
            } catch is CancellationError {
            } catch { model.showSettings = false; model.fail(error) }
            hasD3DMetal = D3DMetal(paths: model.paths).isInstalled
            importing = false
        }
    }
    private func removeD3DMetal() {
        do { try D3DMetal(paths: model.paths).remove(); hasD3DMetal = false } catch { model.showSettings = false; model.fail(error) }
    }
}

struct License: Identifiable {
    let id = UUID()
    let text: String
    let answer: CheckedContinuation<Bool, Never>
}

/// Someone else's licence, word for word; agreeing is up to the person.
struct LicenseSheet: View {
    let license: License
    let close: () -> Void
    var body: some View {
        SheetFrame(title: L("Apple’s licence"), width: 560) {
            Text(L("Apple asks you to agree to its terms before the file can be added.")).font(.system(size: 13)).foregroundStyle(Theme.muted)
            ScrollView {
                Text(license.text).font(.system(size: 12)).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(14)
            }
            .frame(height: 320)
            .background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 12))
            HStack {
                Button(L("Cancel")) { reply(false) }.buttonStyle(QuietButton()).keyboardShortcut(.cancelAction)
                Spacer()
                Button(L("Agree")) { reply(true) }.buttonStyle(PrimaryButton())
            }
        }
        .interactiveDismissDisabled()
    }
    private func reply(_ yes: Bool) { close(); license.answer.resume(returning: yes) }
}

/// Shown once after a game has ended; "Doesn't work" goes on to the problem report.
struct VerdictSheet: View {
    let game: PlayedGame
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @ViewState private var answered = false
    @ViewState private var broken = false

    var body: some View {
        Group {
            if broken { ReportView(games: [game]) } else { question }
        }
        .padding(32).frame(width: 440)
        .background(Theme.panel).foregroundStyle(Theme.text).preferredColorScheme(.dark)
        .onDisappear { if !answered { model.answer(game, works: nil) } }
    }

    private var question: some View {
        VStack(spacing: 0) {
            Text(L("Did “%@” work?", game.title)).font(Theme.title(24)).multilineTextAlignment(.center).lineLimit(3)
            Text(L("Your answer goes to the list of tested games. We receive the game’s name, the versions of Wintik and macOS, your Mac’s model and memory. Nothing about you."))
                .font(.system(size: 14)).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true).padding(.top, 12)
            HStack(spacing: 12) {
                Button { answer(true); dismiss() } label: { Label(L("Works"), systemImage: "hand.thumbsup.fill") }.buttonStyle(PrimaryButton())
                Button { answer(false); broken = true } label: { Label(L("Doesn’t work"), systemImage: "hand.thumbsdown.fill") }.buttonStyle(QuietButton())
            }
            .padding(.top, 24)
            HStack(spacing: 24) {
                Button(L("Skip")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(L("Don’t ask about games")) { model.asksAboutGames = false; dismiss() }
            }
            .buttonStyle(.plain).foregroundStyle(Theme.muted).font(.system(size: 13)).padding(.top, 18)
        }
    }

    private func answer(_ works: Bool) {
        answered = true
        model.answer(game, works: works)
    }
}

struct ReportSheet: View {
    let report: AppModel.Report
    var body: some View {
        ReportView(games: report.games, crashed: report.crashed)
            .padding(32).frame(width: 440)
            .background(Theme.panel).foregroundStyle(Theme.text).preferredColorScheme(.dark)
    }
}

/// A problem report: the log goes along only when the person presses the button that says so.
struct ReportView: View {
    let games: [PlayedGame]
    /// The window opened by itself, because the game broke down.
    var crashed = false
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @ViewState private var picked: String?
    @ViewState private var log: GameLog?
    @ViewState private var loading = true
    @ViewState private var sending = false
    @ViewState private var failed = false
    @ViewState private var reading = false

    private var game: PlayedGame? { games.first { $0.id == picked } ?? games.first }

    var body: some View {
        VStack(spacing: 0) {
            Text(crashed ? L("“%@” crashed", games.first?.title ?? "") : L("What went wrong?")).font(Theme.title(24)).multilineTextAlignment(.center).lineLimit(3)
            Text(crashed ? L("Something in the game broke, and it closed. Send us the log and we’ll see why. No account needed.")
                : L("A few words in a short form help us fix it. No account needed."))
                .font(.system(size: 14)).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true).padding(.top, 12)
            if games.count > 1 {
                Picker("", selection: Binding { game?.id ?? "" } set: { picked = $0 }) {
                    ForEach(games) { Text($0.title).tag($0.id) }
                }
                .labelsHidden().fixedSize().disabled(sending).padding(.top, 18)
            }
            if log != nil {
                Text(failed ? L("The log could not be sent. Check the connection and try again.")
                    : L("The log shows what the game was doing when it stopped working. Your name, folders and Steam account are removed from it."))
                    .font(.system(size: 13)).foregroundStyle(failed ? Theme.danger : Theme.muted).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true).padding(.top, 18)
                Button(L("Read the log")) { reading = true }
                    .buttonStyle(.plain).foregroundStyle(Theme.accent).font(.system(size: 13, weight: .medium)).padding(.top, 8)
            }
            HStack(spacing: 12) {
                if loading || sending {
                    ProgressView().controlSize(.small).frame(height: 40)
                } else if let log {
                    Button(L("Send Log and Open Form")) { send(log) }.buttonStyle(PrimaryButton()).keyboardShortcut(.defaultAction)
                } else {
                    Button(L("Open the Form")) { model.openForm(game); dismiss() }.buttonStyle(PrimaryButton()).keyboardShortcut(.defaultAction)
                }
            }
            .padding(.top, 24)
            HStack(spacing: 24) {
                Button(L("Not now")) { dismiss() }.keyboardShortcut(.cancelAction)
                if log != nil { Button(L("Form without the log")) { model.openForm(game); dismiss() } }
            }
            .buttonStyle(.plain).foregroundStyle(Theme.muted).font(.system(size: 13)).padding(.top, 18)
        }
        .task(id: game?.id) {
            loading = true
            failed = false
            log = nil
            if let game { log = await model.gameLog(game) }
            loading = false
        }
        .sheet(isPresented: $reading) { if let log { LogSheet(log: log) } }
    }

    private func send(_ log: GameLog) {
        sending = true
        Task {
            let sent = await log.send()
            sending = false
            failed = !sent
            guard sent else { return }
            model.openForm(game, log: log)
            dismiss()
        }
    }
}

/// The whole log, exactly as it would be sent.
struct LogSheet: View {
    let log: GameLog
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        SheetFrame(title: log.game.title, width: 640) {
            ScrollView {
                Text(log.text).font(.system(size: 11, design: .monospaced)).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(14)
            }
            .frame(height: 400)
            .background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 12))
            HStack {
                Button(L("Save to File…")) { save() }.buttonStyle(QuietButton())
                Spacer()
                Button(L("Done")) { dismiss() }.buttonStyle(PrimaryButton()).keyboardShortcut(.defaultAction)
            }
        }
    }
    private func save() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.plainText]
        panel.nameFieldStringValue = "\(Brand.name) \(log.code).txt"
        if panel.runModal() == .OK, let url = panel.url { try? log.text.write(to: url, atomically: true, encoding: .utf8) }
    }
}

struct SupportSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(spacing: 0) {
            Mascot(size: 130)
            Text(L("Enjoying %@?", Brand.name)).font(Theme.title(24)).padding(.top, 18)
            Text(L("It’s free and has no ads. If it helped you play, you can support its development."))
                .font(.system(size: 14)).foregroundStyle(Theme.muted).multilineTextAlignment(.center).padding(.top, 10)
            Button { model.openSupport(); dismiss() } label: { Label(L("Support on Ko-fi"), systemImage: "heart.fill") }
                .buttonStyle(PrimaryButton()).keyboardShortcut(.defaultAction).padding(.top, 24)
            Button(L("Not now")) { dismiss() }.buttonStyle(.plain).foregroundStyle(Theme.muted).font(.system(size: 13)).padding(.top, 14).keyboardShortcut(.cancelAction)
        }
        .padding(32).frame(width: 400)
        .background(Theme.panel).foregroundStyle(Theme.text).preferredColorScheme(.dark)
    }
}
