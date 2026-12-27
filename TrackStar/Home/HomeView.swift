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

/// One big card per game, swiped sideways; the strip below shows them all and jumps to one.
struct HomeView: View {
    @Binding var mode: GameMode?
    @AppStorage(PartyModel.saveKey) private var savedGame: Data?
    @State private var showingSettings = false
    @State private var showingLibrary = false
    @State private var selection: GameMode?

    private var modes: [GameMode] {
        (savedGame == nil ? [] : [.resumeClassic]) + [
            .party(.classic), .party(.quickDraw), .party(.jamSession), .party(.yearBet), .party(.higherLower), .cardGame, .online,
        ]
    }

    private var current: GameMode {
        selection ?? modes[0]
    }

    var body: some View {
        NavigationStack {
            ZStack {
                TintedBackground(year: current.year)
                VStack(spacing: 16) {
                    GeometryReader { geometry in
                        // Next to each other's edges on a phone, a row of cards on an iPad.
                        let width = min(geometry.size.width - 56, 400)
                        ScrollView(.horizontal, showsIndicators: false) {
                            LazyHStack(spacing: 14) {
                                ForEach(modes, id: \.self) { mode in
                                    ModeCard(mode: mode, savedGame: savedGame) { self.mode = mode }
                                        .frame(width: width, height: min(geometry.size.height, 640))
                                        .scrollTransition { content, phase in
                                            content
                                                .scaleEffect(phase.isIdentity ? 1 : 0.92)
                                                .rotationEffect(.degrees(phase.value * 3))
                                        }
                                }
                            }
                            .scrollTargetLayout()
                            .frame(height: geometry.size.height)
                        }
                        .contentMargins(.horizontal, (geometry.size.width - width) / 2, for: .scrollContent)
                        .scrollTargetBehavior(.viewAligned)
                        .scrollPosition(id: $selection, anchor: .center)
                        .scrollClipDisabled()
                    }
                    strip
                }
                .padding(.vertical, 8)
            }
            .sensoryFeedback(.selection, trigger: current)
            .navigationTitle("TrackStar")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { showingLibrary = true } label: {
                        Label("Song Packs", systemImage: "square.stack.fill")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showingSettings = true } label: {
                        Label("Settings", systemImage: "gearshape.fill")
                    }
                }
            }
            .toolbarBackground(.hidden, for: .navigationBar)
            .sheet(isPresented: $showingSettings) { SettingsView() }
            .sheet(isPresented: $showingLibrary) { DatasetLibrarySheet() }
            #if DEBUG
                .task {
                    showingLibrary = Demo.opens("store")
                    showingSettings = Demo.opens("settings")
                }
            #endif
        }
    }

    private var strip: some View {
        HStack(spacing: 4) {
            ForEach(modes, id: \.self) { mode in
                let isCurrent = mode == current
                Button {
                    withAnimation(.snappy) { selection = mode }
                } label: {
                    Image(systemName: mode.systemImage)
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(isCurrent ? .black : .white.opacity(0.7))
                        .frame(maxWidth: 44, minHeight: 44)
                        .background(isCurrent ? .white : .clear, in: Circle())
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressableStyle())
                .accessibilityLabel(Text(mode.title))
                .accessibilityAddTraits(isCurrent ? .isSelected : [])
            }
        }
        .padding(4)
        .background(.white.opacity(0.1), in: Capsule())
        .padding(.horizontal, 16)
    }
}

private struct ModeCard: View {
    let mode: GameMode
    let savedGame: Data?
    let play: () -> Void

    /// "Anna 3 · Ben 2" for the game to continue.
    private var standings: String? {
        guard mode == .resumeClassic, let savedGame, let game = try? JSONDecoder().decode(PartySave.self, from: savedGame) else { return nil }
        return game.players.map { "\($0.name) \($0.score)" }.joined(separator: " · ")
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 36, style: .continuous)
        Button(action: play) {
            GeometryReader { geometry in
                // Lying down (a phone in landscape) the art goes beside the text.
                let isWide = geometry.size.height < 380
                let layout = isWide ? AnyLayout(HStackLayout(spacing: 20)) : AnyLayout(VStackLayout(spacing: 12))
                layout {
                    ModeArt(mode: mode, size: isWide ? geometry.size.height * 0.62 : min(geometry.size.width * 0.74, geometry.size.height * 0.44))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    VStack(alignment: .leading, spacing: 8) {
                        Text(mode.title)
                            .font(.system(size: 34, weight: .black, design: .rounded))
                            .minimumScaleFactor(0.6)
                            .lineLimit(2)
                        Group {
                            if let standings {
                                Text(standings)
                            } else {
                                Text(mode.tagline)
                            }
                        }
                        .font(.body.weight(.medium))
                        .foregroundStyle(.white.opacity(0.85))
                        .lineLimit(2)
                        Text(mode.meta)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.85))
                        Label(mode == .resumeClassic ? String(localized: "Continue")
                            : String(localized: "game.play", defaultValue: "Play", comment: "Play a game, not music"), systemImage: "play.fill")
                            .font(.title3.bold())
                            .foregroundStyle(.black)
                            .frame(maxWidth: .infinity, minHeight: 54)
                            .background(.white, in: Capsule())
                            .padding(.top, 6)
                    }
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(24)
            }
            .foregroundStyle(.white)
            .background {
                ZStack {
                    PeriodGradient.gradient(for: mode.year)
                    ForEach(1 ..< 8) { ring in
                        Circle()
                            .stroke(.white.opacity(0.07), lineWidth: 2)
                            .frame(width: CGFloat(ring) * 110)
                            .offset(y: -90)
                    }
                }
            }
            .clipShape(shape)
            .overlay { shape.strokeBorder(.white.opacity(0.14)) }
            .contentShape(shape)
        }
        .buttonStyle(PressableStyle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

extension GameMode {
    var title: LocalizedStringKey {
        switch self {
        case let .party(party): party.title
        case .resumeClassic: "Continue Classic"
        case .cardGame: "Card Game"
        case .online: "Play Online"
        }
    }

    var tagline: LocalizedStringKey {
        switch self {
        case let .party(party): party.tagline
        case .resumeClassic: PartyMode.classic.tagline
        case .cardGame: "Printed cards on the table. Any group."
        case .online: "Quick Draw, everyone on their own phone."
        }
    }

    var meta: LocalizedStringKey {
        switch self {
        case .party(.higherLower): "1 player · Daily Mix"
        case let .party(party): "\(Text(party.playerLabel)) · \(Text(party.length))"
        case .resumeClassic: "Saved after every turn"
        case .cardGame: "Scan, listen, place"
        case .online: "Game Center · 2–6 players"
        }
    }

    var systemImage: String {
        switch self {
        case let .party(party): party.systemImage
        case .resumeClassic: "play.fill"
        case .cardGame: "qrcode.viewfinder"
        case .online: "globe"
        }
    }

    /// The card period whose colors the game wears.
    var year: Int {
        switch self {
        case .party(.classic): 1985
        case .party(.quickDraw): 1960
        case .party(.jamSession): 1990
        case .party(.yearBet): 1980
        case .party(.higherLower): 2010
        case .resumeClassic: 2000
        case .cardGame: 1950
        case .online: 2015
        }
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
