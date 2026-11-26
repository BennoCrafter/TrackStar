import SwiftUI

enum GameMode: Hashable {
    case cardGame, resumeClassic, online
    case party(PartyMode)
}

/// Home or one of the modes. Also shows what comes once per launch: release notes, new datasets.
struct RootView: View {
    @State private var mode: GameMode?
    @State private var openedURL: URL?
    @State private var showingReleaseNotes = false
    @State private var newDatasets: [RemoteDataset] = []
    @State private var showingNewDatasets = false
    @AppStorage(seenReleaseNotesVersionKey) private var seenReleaseNotesVersion = ""

    var body: some View {
        ZStack {
            switch mode {
            case .cardGame: ContentView(openedURL: $openedURL) { mode = nil }
            case .resumeClassic: PartyView(resume: true) { mode = nil }
            case .party(.classic): PartyView(resume: false) { mode = nil }
            case .party(.quickDraw): QuickDrawView { mode = nil }
            case .party(.jamSession): JamSessionView { mode = nil }
            case .party(.yearBet): YearBetView { mode = nil }
            case .party(.higherLower): HigherLowerView { mode = nil }
            case .online: OnlineView { mode = nil }
            case nil: HomeView(mode: $mode)
            }
        }
        .animation(.default, value: mode)
        .onOpenURL { url in
            // A card has no place in a game without cards.
            guard mode == nil || mode == .cardGame else { return }
            openedURL = url
            mode = .cardGame
        }
        .preferredColorScheme(.dark)
        .sheet(isPresented: $showingReleaseNotes, onDismiss: showNewDatasetsIfNeeded) { ReleaseNotesSheet() }
        // The capture list reads newDatasets in body; without it the sheet keeps the initial empty array.
        .sheet(isPresented: $showingNewDatasets) { [newDatasets] in NewDatasetsSheet(datasets: newDatasets) }
        .task {
            GameCenter.shared.authenticate()
            #if DEBUG
                if let demo = await Demo.start() {
                    mode = demo
                    return
                }
            #endif
            showReleaseNotesIfNeeded()
            newDatasets = await NewDatasetsSheet.check()
            showNewDatasetsIfNeeded()
            await Library.updateAll()
        }
    }

    /// Waits for the release notes: one sheet at a time.
    private func showNewDatasetsIfNeeded() {
        guard !newDatasets.isEmpty, !showingReleaseNotes else { return }
        showingNewDatasets = true
    }

    private func showReleaseNotesIfNeeded() {
        guard seenReleaseNotesVersion != ReleaseNotes.version, ReleaseNotes.hasNotesForCurrentVersion else { return }
        seenReleaseNotesVersion = ReleaseNotes.version
        showingReleaseNotes = true
    }
}

struct HomeView: View {
    @Binding var mode: GameMode?
    @AppStorage(PartyModel.saveKey) private var savedGame: Data?
    @State private var showingSettings = false

    var body: some View {
        NavigationStack {
            ZStack {
                TintedBackground()
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("TrackStar").font(.system(size: 44, weight: .black, design: .rounded))
                            Text("Guess the release year. Build the timeline.").foregroundStyle(.secondary)
                        }
                        .padding(.bottom, 8)
                        if savedGame != nil {
                            Button { mode = .resumeClassic } label: {
                                Label("Continue Classic", systemImage: "play.fill")
                                    .font(.headline)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 8)
                            }
                            .buttonStyle(.borderedProminent)
                            .buttonBorderShape(.capsule)
                            .controlSize(.large)
                            .tint(.white)
                            .foregroundStyle(.black)
                        }
                        side("Side A · Party", detail: "One phone, passed around the room.")
                        ForEach([PartyMode.classic, .quickDraw, .jamSession, .yearBet]) { party in
                            modeCard(party.title, tagline: party.tagline, meta: "\(Text(party.playerLabel)) · \(Text(party.length))",
                                     systemImage: party.systemImage, tint: party.tint, mode: .party(party))
                        }
                        side("Side B · Solo, Cards & Online", detail: nil)
                        modeCard(PartyMode.higherLower.title, tagline: PartyMode.higherLower.tagline, meta: "1 player · Daily Mix",
                                 systemImage: PartyMode.higherLower.systemImage, tint: PartyMode.higherLower.tint, mode: .party(.higherLower))
                        modeCard("Card Game", tagline: "Printed cards on the table. Any group.", meta: "Scan, listen, place",
                                 systemImage: "qrcode.viewfinder", tint: .purple, mode: .cardGame)
                        modeCard("Play Online", tagline: "Quick Draw, everyone on their own phone.", meta: "Game Center · 2–6 players",
                                 systemImage: "globe", tint: .blue, mode: .online)
                    }
                    .padding(24)
                    .frame(maxWidth: 560)
                    .frame(maxWidth: .infinity)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showingSettings = true } label: {
                        Label("Settings", systemImage: "gearshape.fill")
                    }
                }
            }
            .toolbarBackground(.hidden, for: .navigationBar)
            .sheet(isPresented: $showingSettings) { SettingsView() }
        }
    }

    private func side(_ title: LocalizedStringKey, detail: LocalizedStringKey?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.footnote.weight(.heavy)).textCase(.uppercase).kerning(1.2).foregroundStyle(.secondary)
            if let detail {
                Text(detail).font(.footnote).foregroundStyle(.tertiary)
            }
        }
        .padding(.top, 14)
    }

    private func modeCard(_ title: LocalizedStringKey, tagline: LocalizedStringKey, meta: LocalizedStringKey,
                          systemImage: String, tint: Color, mode: GameMode) -> some View {
        Button { self.mode = mode } label: {
            HStack(spacing: 16) {
                Image(systemName: systemImage)
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: 54, height: 54)
                    .background(tint.gradient, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                    .shadow(color: tint.opacity(0.5), radius: 10, y: 4)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.title3.bold())
                    Text(tagline).font(.subheadline).foregroundStyle(.secondary)
                    Text(meta).font(.caption.weight(.medium)).foregroundStyle(tint)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(.tertiary)
            }
            .multilineTextAlignment(.leading)
            .padding(16)
            .frame(maxWidth: .infinity)
            .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(.white.opacity(0.08))
            }
            .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

/// The no-cards mode is played in landscape; the rest of the app turns freely.
final class AppDelegate: NSObject, UIApplicationDelegate {
    static var landscapeOnly = false

    func application(_: UIApplication, supportedInterfaceOrientationsFor _: UIWindow?) -> UIInterfaceOrientationMask {
        if Self.landscapeOnly {
            return .landscape
        }
        return UIDevice.current.userInterfaceIdiom == .pad ? .all : .allButUpsideDown
    }

    @MainActor static func lockLandscape(_ locked: Bool) {
        landscapeOnly = locked
        guard let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene else { return }
        scene.keyWindow?.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
        // An iPad stays as it's held after the game.
        guard locked || UIDevice.current.userInterfaceIdiom == .phone else { return }
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: locked ? .landscape : .portrait)) { _ in }
    }
}
