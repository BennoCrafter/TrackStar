import SQLiteData
import SwiftUI

/// Solo: is the next song older or newer than the one on the table? Three lives;
/// every fifth song is golden, and naming its decade wins a life.
/// The Daily Mix: the same 10 songs for everyone, once a day per pack.
@MainActor @Observable
final class HigherLowerModel {
    enum Guess: Hashable {
        case older, newer
    }

    enum Phase: Hashable {
        case ready, listening
        case revealed(guess: Guess, correct: Bool)
        /// A golden song: its decade out of four.
        case decade(options: [Int])
        case over
    }

    static let lives = 3
    static let dailyLength = 10
    static let goldenEvery = 5

    let deck: Deck
    let isDaily: Bool
    private let packID: String
    private(set) var phase: Phase = .ready
    private(set) var table: Track?
    private(set) var card: Track?
    private(set) var lives = lives
    private(set) var streak = 0
    /// This run's longest; `streak` is 0 again after a miss.
    private(set) var longest = 0
    private(set) var bestStreak: Int
    /// Songs guessed so far, and how each went (the Daily Mix's share text).
    private(set) var results: [Bool] = []
    private(set) var wonLife = false
    let music = GameModel()
    private var queue: [Track] = []
    private var played: Set<Track.ID> = []

    /// The Daily Mix has no lives to win, and artist packs go by album.
    private var hasGolden: Bool {
        !isDaily && deck.albumOrder == nil
    }

    var isGolden: Bool {
        hasGolden && (results.count + 1) % Self.goldenEvery == 0
    }

    var score: Int {
        isDaily ? results.count(where: { $0 }) : streak
    }

    init(datasetID: String, daily: Bool) throws {
        deck = try Deck(datasetIDs: [datasetID])
        guard deck.cards.count > Self.dailyLength else { throw NotEnoughSongs() }
        isDaily = daily
        packID = datasetID
        bestStreak = UserDefaults.standard.integer(forKey: "higherLowerBest.\(datasetID)")
        if daily {
            // The same songs on every phone: shuffled by the date and the pack.
            var generator = SeededGenerator(seed: Self.seed(datasetID))
            // All of them: a song the service doesn't have is replaced by the next, still the same for everyone.
            queue = deck.cards.shuffled(using: &generator)
        }
    }

    static func today() -> String {
        Date.now.formatted(.iso8601.year().month().day())
    }

    private static func seed(_ datasetID: String) -> UInt64 {
        // FNV-1a: Hasher is seeded per launch, this isn't.
        (today() + datasetID).utf8.reduce(14_695_981_039_346_656_037) { ($0 ^ UInt64($1)) &* 1_099_511_628_211 }
    }

    static func dailyKey(_ datasetID: String) -> String {
        "dailyMix.\(datasetID).\(today())"
    }

    /// Today's result, if the Daily Mix of this pack was played.
    static func dailyResult(_ datasetID: String) -> [Bool]? {
        UserDefaults.standard.array(forKey: dailyKey(datasetID)) as? [Bool]
    }

    func start() {
        lives = Self.lives
        streak = 0
        longest = 0
        results = []
        played = []
        table = nextCard()
        draw()
    }

    private func nextCard() -> Track? {
        if isDaily {
            return queue.isEmpty ? nil : queue.removeFirst()
        }
        return deck.draw(played: &played, keep: [table].compactMap { $0 })
    }

    /// The next song; also when the music service doesn't have the last one.
    func draw() {
        guard let next = nextCard() else {
            finish()
            return
        }
        card = next
        wonLife = false
        phase = .listening
        music.play(next)
    }

    func guess(_ guess: Guess) {
        guard phase == .listening, let card, let table, let new = deck.position(card), let old = deck.position(table) else { return }
        // The same year counts either way.
        let correct = guess == .older ? new <= old : new >= old
        results.append(correct)
        if correct {
            streak += 1
            longest = max(longest, streak)
            if streak > bestStreak {
                bestStreak = streak
                UserDefaults.standard.set(streak, forKey: "higherLowerBest.\(packID)")
            }
        } else {
            lives -= 1
            if !isDaily {
                streak = 0
            }
        }
        phase = .revealed(guess: guess, correct: correct)
    }

    /// After the reveal: the golden decade question, or on.
    func next() {
        guard case .revealed = phase else { return }
        if hasGolden, results.count % Self.goldenEvery == 0, let year = card?.year {
            phase = .decade(options: Self.decades(around: year, before: .random(in: 0 ... 3)))
        } else {
            advance()
        }
    }

    /// Four decades in a row with the year's own in it, `before` of them earlier, none in the future.
    static func decades(around year: Int, before: Int) -> [Int] {
        let decade = year / 10 * 10
        let first = min(max(decade - before * 10, min(1950, decade)), max(1990, decade - 30))
        return (0 ..< 4).map { first + $0 * 10 }
    }

    func pickDecade(_ decade: Int) {
        guard case .decade = phase, let year = card?.year else { return }
        if decade == year / 10 * 10 {
            lives += 1
            wonLife = true
        }
        advance()
    }

    private func advance() {
        music.next()
        table = card
        if isDaily ? results.count >= Self.dailyLength : lives <= 0 {
            finish()
        } else {
            draw()
        }
    }

    private func finish() {
        music.next()
        phase = .over
        if isDaily {
            UserDefaults.standard.set(results, forKey: Self.dailyKey(packID))
            GameCenter.shared.submit(score, to: .dailyMix)
        } else {
            GameCenter.shared.submit(bestStreak, to: .streak)
        }
    }

    func shareText(packName: String) -> String {
        let squares = results.map { $0 ? "🟩" : "🟥" }.joined()
        return "TrackStar Daily Mix · \(packName) · \(Self.today())\n\(squares) \(score)/\(results.count)"
    }
}

/// SplitMix64: a fixed sequence per seed, for the Daily Mix.
struct SeededGenerator: RandomNumberGenerator {
    var seed: UInt64

    mutating func next() -> UInt64 {
        seed &+= 0x9E37_79B9_7F4A_7C15
        var z = seed
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

struct HigherLowerView: View {
    let close: () -> Void
    @State private var game: HigherLowerModel?
    @State private var packName = ""

    var body: some View {
        if let game {
            HigherLowerTable(game: game, packName: packName, close: close)
        } else {
            HigherLowerSetup(close: close) { dataset, daily in
                packName = dataset.displayName
                let model = try HigherLowerModel(datasetID: dataset.id, daily: daily)
                model.start()
                game = model
            }
        }
    }
}

#if DEBUG
    /// Runs once at launch in debug builds; there is no test target.
    @MainActor func checkDecades() {
        for year in [1938, 1950, 1964, 1999, 2024] {
            for before in 0 ... 3 {
                let options = HigherLowerModel.decades(around: year, before: before)
                assert(options.contains(year / 10 * 10) && options.last! <= 2020)
            }
        }
    }
#endif

/// A pack, and endless or the Daily Mix.
private struct HigherLowerSetup: View {
    let close: () -> Void
    let start: (Dataset, Bool) throws -> Void
    @FetchAll(Dataset.order(by: \.displayName)) private var datasets: [Dataset]
    @State private var picked: Set<String> = []
    @State private var error: String?
    @State private var showingLibrary = false
    @State private var showingRules = false

    private var dataset: Dataset? {
        datasets.first { picked.contains($0.id) }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    if datasets.isEmpty {
                        NoPacks()
                    } else {
                        PackGrid(datasets: datasets, picked: $picked, allowsSeveral: false)
                    }
                    Button("Get Song Packs", systemImage: "plus") { showingLibrary = true }
                        .font(.headline)
                }
                .padding(20)
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
            }
            .background { TintedBackground(year: GameMode.party(.higherLower).year) }
            .safeAreaInset(edge: .bottom) {
                if let dataset {
                    startButtons(dataset)
                }
            }
            .navigationTitle("Higher or Lower")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.hidden, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel", action: close) }
                if GameCenter.shared.isAuthenticated {
                    ToolbarItem(placement: .primaryAction) {
                        Button("Leaderboards", systemImage: "trophy.fill") { GameCenter.shared.showLeaderboard(.streak) }
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button { showingRules = true } label: { Label("Rules", systemImage: "questionmark") }
                }
            }
            .sheet(isPresented: $showingLibrary) { DatasetLibrarySheet() }
            .sheet(isPresented: $showingRules) { RulesSheet(mode: .higherLower) }
            .onChange(of: datasets, initial: true) {
                if dataset == nil, let active = datasets.first(where: \.isActive) ?? datasets.first {
                    picked = [active.id]
                }
                #if DEBUG
                    if Demo.step != nil, let dataset = datasets.first(where: { $0.id == "80s-hits" }) {
                        begin(dataset, daily: Demo.step == "daily")
                    }
                #endif
            }
            .alert("Can't Start", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(error ?? "")
            }
        }
        .tint(.white)
    }

    private func startButtons(_ dataset: Dataset) -> some View {
        let best = UserDefaults.standard.integer(forKey: "higherLowerBest.\(dataset.id)")
        return HStack(alignment: .top, spacing: 12) {
            VStack(spacing: 6) {
                if let result = HigherLowerModel.dailyResult(dataset.id) {
                    Button("Daily Mix", systemImage: "checkmark") {}
                        .buttonStyle(StageButtonStyle(tint: .yellow, fillsWidth: true))
                        .disabled(true)
                    Text("Today: \(result.count(where: { $0 })) of \(result.count)")
                } else {
                    Button("Daily Mix", systemImage: "calendar") { begin(dataset, daily: true) }
                        .buttonStyle(StageButtonStyle(tint: .yellow, fillsWidth: true))
                    Text("10 songs, same for everyone")
                }
            }
            VStack(spacing: 6) {
                Button("Endless", systemImage: "infinity") { begin(dataset, daily: false) }
                    .buttonStyle(StageButtonStyle(fillsWidth: true))
                Text("Best streak: \(best)")
            }
        }
        .font(.caption)
        .foregroundStyle(.white.opacity(0.8))
        .frame(maxWidth: 520)
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity)
        .background {
            LinearGradient(colors: [.clear, .black.opacity(0.85)], startPoint: .top, endPoint: .center).ignoresSafeArea()
        }
    }

    private func begin(_ dataset: Dataset, daily: Bool) {
        do {
            try start(dataset, daily)
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// Two huge cards: the one to beat and the one playing. Swipe that one up for newer, down for older.
/// Once it's answered it moves up and becomes the one to beat.
private struct HigherLowerTable: View {
    let game: HigherLowerModel
    let packName: String
    let close: () -> Void

    @State private var drag: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// How far the card has to go to count as an answer.
    private static let swipe: CGFloat = 90

    private var verdict: Bool? {
        if case let .revealed(_, correct) = game.phase { correct } else { nil }
    }

    /// The answer a release would give now.
    private var leaning: HigherLowerModel.Guess? {
        abs(drag) < Self.swipe ? nil : drag < 0 ? .newer : .older
    }

    var body: some View {
        ZStack {
            TintedBackground(year: game.table?.year)
            VStack(spacing: 12) {
                header
                switch game.phase {
                case .ready: Spacer()
                case .listening, .revealed: board
                case let .decade(options): decades(options).frame(maxHeight: .infinity)
                case .over: over.frame(maxHeight: .infinity)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
        }
        .animation(.spring(response: 0.5, dampingFraction: 0.82), value: game.phase)
        .environment(\.albumOrder, game.deck.albumOrder)
        .sensoryFeedback(trigger: game.phase) { _, phase in
            if case let .revealed(_, correct) = phase { return correct ? .success : .error }
            return nil
        }
        .sensoryFeedback(.selection, trigger: leaning)
        .partyTable(music: game.music, landscape: false) { game.draw() }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Button(action: close) {
                Image(systemName: "xmark").font(.headline).frame(width: 44, height: 44).background(.white.opacity(0.15), in: Circle())
            }
            .buttonStyle(PressableStyle())
            .accessibilityLabel("Leave game")
            Spacer()
            if game.isDaily {
                HStack(spacing: 5) {
                    ForEach(0 ..< HigherLowerModel.dailyLength, id: \.self) { index in
                        Circle()
                            .fill(index < game.results.count ? (game.results[index] ? Color.green : .red) : .white.opacity(0.2))
                            .frame(width: 11, height: 11)
                    }
                }
                .accessibilityElement()
                .accessibilityLabel("Daily Mix \(game.results.count)/\(HigherLowerModel.dailyLength)")
            } else {
                HStack(spacing: 4) {
                    // More than three with lives won from golden songs.
                    ForEach(0 ..< max(HigherLowerModel.lives, game.lives), id: \.self) { index in
                        Image(systemName: index < game.lives ? "heart.fill" : "heart")
                            .foregroundStyle(index < game.lives ? .red : .white.opacity(0.3))
                    }
                }
                .symbolEffect(.bounce, value: game.lives)
                .accessibilityElement()
                .accessibilityLabel("\(game.lives) lives")
                Label("\(game.streak)", systemImage: "flame.fill")
                    .font(.title3.weight(.black).monospacedDigit())
                    .foregroundStyle(game.streak > 0 ? .orange : .white.opacity(0.5))
                    .contentTransition(.numericText())
                    .padding(.leading, 8)
                    .accessibilityLabel("Streak \(game.streak)")
            }
        }
    }

    // MARK: - Board

    private var board: some View {
        GeometryReader { geometry in
            // Side by side when the phone lies down.
            let isWide = geometry.size.width > geometry.size.height
            let layout = isWide ? AnyLayout(HStackLayout(spacing: 12)) : AnyLayout(VStackLayout(spacing: 12))
            VStack(spacing: 12) {
                layout {
                    ForEach([game.table, game.card].compactMap { $0 }) { track in
                        let isNew = track.id == game.card?.id
                        bigCard(track, isNew: isNew)
                            .transition(.asymmetric(insertion: .move(edge: isWide ? .trailing : .bottom),
                                                    removal: .move(edge: isWide ? .leading : .top)).combined(with: .opacity))
                    }
                }
                .overlay { badge }
                controls
            }
        }
    }

    private func bigCard(_ track: Track, isNew: Bool) -> some View {
        let isHidden = isNew && verdict == nil
        return BigSongCard(track: track, isHidden: isHidden, isGolden: isNew && game.isGolden && isHidden, countsFrom: game.table?.year, music: isHidden ? game.music : nil)
            .overlay {
                if isHidden, let leaning {
                    Label(leaning == .newer ? "Newer" : "Older", systemImage: leaning == .newer ? "arrow.up" : "arrow.down")
                        .font(.system(size: 34, weight: .black, design: .rounded))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 24)
                        .padding(.vertical, 12)
                        .background(leaning == .newer ? .orange : .cyan, in: Capsule())
                        .transition(.scale.combined(with: .opacity))
                }
            }
            .offset(y: isHidden ? drag : 0)
            .rotationEffect(.degrees(isHidden && !reduceMotion ? drag / 40 : 0))
            .zIndex(isNew ? 1 : 0)
            .gesture(swipe, isEnabled: isHidden)
            .animation(.snappy(duration: 0.2), value: leaning)
    }

    private var swipe: some Gesture {
        DragGesture()
            .onChanged { drag = $0.translation.height }
            .onEnded { _ in
                let answer = leaning
                withAnimation(.spring(response: 0.4, dampingFraction: 0.7)) { drag = 0 }
                if let answer {
                    game.guess(answer)
                }
            }
    }

    /// Between the cards once it's answered.
    @ViewBuilder
    private var badge: some View {
        if let verdict {
            Image(systemName: verdict ? "checkmark" : "xmark")
                .font(.system(size: 30, weight: .black))
                .foregroundStyle(.white)
                .frame(width: 68, height: 68)
                .background(verdict ? .green : .red, in: Circle())
                .overlay { Circle().strokeBorder(.white, lineWidth: 4) }
                .shadow(color: .black.opacity(0.4), radius: 10, y: 4)
                .transition(.scale.combined(with: .opacity))
                .accessibilityLabel(verdict ? "Right!" : "Nope")
        }
    }

    @ViewBuilder
    private var controls: some View {
        if verdict != nil {
            Button("Next", systemImage: "forward.fill", action: game.next)
                .buttonStyle(StageButtonStyle(fillsWidth: true))
        } else {
            HStack(spacing: 12) {
                Button("Older", systemImage: "arrow.down") { game.guess(.older) }
                    .buttonStyle(StageButtonStyle(tint: .cyan, fillsWidth: true))
                Button("Newer", systemImage: "arrow.up") { game.guess(.newer) }
                    .buttonStyle(StageButtonStyle(tint: .orange, fillsWidth: true))
            }
        }
    }

    // MARK: - Golden song and the end

    private func decades(_ options: [Int]) -> some View {
        VStack(spacing: 20) {
            Image(systemName: "sparkles").font(.system(size: 54, weight: .black)).foregroundStyle(.yellow)
            Text("Golden song!").font(.system(size: 38, weight: .black, design: .rounded))
            Text("Which decade? Right wins a life.").font(.title3).foregroundStyle(.secondary)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible())], spacing: 12) {
                ForEach(options, id: \.self) { decade in
                    Button { game.pickDecade(decade) } label: {
                        Text("\(String(decade))s")
                            .font(.system(size: 30, weight: .black, design: .rounded))
                            .frame(maxWidth: .infinity, minHeight: 84)
                            .background(PeriodGradient.gradient(for: decade), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                    }
                    .buttonStyle(PressableStyle())
                }
            }
            .frame(maxWidth: 440)
        }
    }

    private var over: some View {
        VStack(spacing: 16) {
            CardFan(years: [1965, 1980, 1995], width: 130) {
                Text("\(game.isDaily ? game.score : game.longest)").font(.system(size: 64, weight: .black, design: .rounded))
            }
            .padding(.bottom, 12)
            Text(game.isDaily ? "\(game.score) of \(game.results.count) right" : "\(game.longest) in a row")
                .font(.system(size: 38, weight: .black, design: .rounded))
            Text(game.isDaily ? "Come back tomorrow for a new mix." : "Best streak: \(game.bestStreak)")
                .font(.title3)
                .foregroundStyle(.secondary)
            Group {
                if game.isDaily {
                    ShareLink(item: game.shareText(packName: packName)) { Label("Share", systemImage: "square.and.arrow.up") }
                } else {
                    Button("Again", systemImage: "arrow.clockwise", action: game.start)
                }
            }
            .buttonStyle(StageButtonStyle())
            Button("Done", action: close).font(.headline).frame(minWidth: 88, minHeight: 44)
        }
    }
}

/// A song card filling half the screen. Hidden, it has the playback controls; revealed, its year
/// counts from the other card's to its own.
private struct BigSongCard: View {
    let track: Track
    let isHidden: Bool
    let isGolden: Bool
    let countsFrom: Int?
    let music: GameModel?

    @State private var shownYear: Int?
    @Environment(\.albumOrder) private var albumOrder

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 32, style: .continuous)
        GeometryReader { geometry in
            let unit = min(geometry.size.height, geometry.size.width)
            Group {
                if isHidden {
                    hidden(unit)
                } else {
                    revealed(unit)
                }
            }
            .padding(18)
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
        .background {
            ZStack {
                if isHidden {
                    LinearGradient(colors: isGolden ? [.yellow, .orange] : [Color(white: 0.22), Color(white: 0.12)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                } else {
                    PeriodGradient.gradient(for: track.year)
                }
                ForEach(1 ..< 7) { ring in
                    Circle().stroke(.white.opacity(0.07), lineWidth: 2).frame(width: CGFloat(ring) * 120)
                }
            }
        }
        .clipShape(shape)
        .overlay { shape.strokeBorder(.white.opacity(0.15)) }
        .contentShape(shape)
        .onChange(of: isHidden, initial: true) {
            guard !isHidden else { return }
            shownYear = shownYear ?? countsFrom ?? track.year
            withAnimation(.easeOut(duration: 0.9).delay(0.15)) { shownYear = track.year }
        }
    }

    private func revealed(_ unit: CGFloat) -> some View {
        VStack(spacing: unit * 0.02) {
            Text(track.artist).font(.title3.weight(.semibold)).lineLimit(1)
            if albumOrder != nil {
                Text(track.album ?? "?")
                    .font(.system(size: unit * 0.18, weight: .black, design: .rounded))
                    .lineLimit(2)
            } else {
                Text(shownYear.map(String.init) ?? "?")
                    .font(.system(size: unit * 0.38, weight: .black, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                    .contentTransition(.numericText(value: Double(shownYear ?? 0)))
            }
            Text(track.title).font(.title3.bold()).lineLimit(2)
        }
        .minimumScaleFactor(0.6)
        .multilineTextAlignment(.center)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func hidden(_ unit: CGFloat) -> some View {
        if let music {
            VStack(spacing: unit * 0.05) {
                if isGolden {
                    Label("Golden", systemImage: "sparkles").font(.headline.weight(.black))
                }
                HStack(spacing: 24) {
                    RoundButton(systemImage: "gobackward", label: "Replay", action: music.replay)
                    Image(systemName: "waveform")
                        .font(.system(size: unit * 0.26, weight: .black))
                        .symbolEffect(.variableColor.iterative.dimInactiveLayers, isActive: music.isPlaying)
                        .frame(maxWidth: unit * 0.45)
                    RoundButton(systemImage: music.isPlaying ? "pause.fill" : "play.fill", label: music.isPlaying ? "Pause" : "Play", action: music.togglePlayback)
                }
                Label(albumOrder == nil ? "Swipe up if it's newer, down if it's older" : "Swipe up for a later album, down for an earlier one",
                      systemImage: "arrow.up.and.down")
                    .font(.subheadline.weight(.semibold))
                    .multilineTextAlignment(.center)
                    .opacity(0.8)
            }
            .foregroundStyle(isGolden ? .black : .white)
        }
    }
}
