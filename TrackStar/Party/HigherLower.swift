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
    private(set) var bestStreak: Int
    /// Songs guessed so far, and how each went (the Daily Mix's share text).
    private(set) var results: [Bool] = []
    private(set) var wonLife = false
    let music = GameModel()
    private var queue: [Track] = []
    private var played: Set<Track.ID> = []

    var isGolden: Bool {
        (results.count + 1) % Self.goldenEvery == 0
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
            queue = Array(deck.cards.shuffled(using: &generator).prefix(Self.dailyLength + 1))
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
        results = []
        played = []
        table = nextCard()
        draw()
    }

    private func nextCard() -> Track? {
        if isDaily {
            return queue.isEmpty ? nil : queue.removeFirst()
        }
        return deck.draw(played: &played)
    }

    private func draw() {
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
        if results.count % Self.goldenEvery == 0, let year = card?.year, deck.albumOrder == nil {
            let decade = year / 10 * 10
            let others = [decade - 20, decade - 10, decade + 10, decade + 20].filter { $0 >= 1950 && $0 <= 2020 }.shuffled().prefix(3)
            phase = .decade(options: ([decade] + others).sorted())
        } else {
            advance()
        }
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
        if lives <= 0 && !isDaily {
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

/// A pack, and endless or the Daily Mix.
private struct HigherLowerSetup: View {
    let close: () -> Void
    let start: (Dataset, Bool) throws -> Void
    @FetchAll(Dataset.order(by: \.displayName)) private var datasets: [Dataset]
    @State private var error: String?
    @State private var showingLibrary = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(PartyMode.higherLower.rules.indices, id: \.self) { index in
                        Label(PartyMode.higherLower.rules[index], systemImage: ["arrow.up.arrow.down", "heart.fill", "calendar"][index])
                            .font(.subheadline)
                    }
                }
                ForEach(datasets) { dataset in
                    Section(dataset.displayName) {
                        Button { begin(dataset, daily: false) } label: {
                            Label("Endless · best \(UserDefaults.standard.integer(forKey: "higherLowerBest.\(dataset.id)"))", systemImage: "infinity")
                        }
                        if let result = HigherLowerModel.dailyResult(dataset.id) {
                            Label("Daily Mix done: \(result.count(where: { $0 }))/\(result.count)", systemImage: "checkmark.seal.fill")
                                .foregroundStyle(.secondary)
                        } else {
                            Button { begin(dataset, daily: true) } label: {
                                Label("Daily Mix", systemImage: "calendar.badge.clock")
                            }
                        }
                    }
                }
                Section {
                    Button("Get Song Packs") { showingLibrary = true }
                    if GameCenter.shared.isAuthenticated {
                        Button("Leaderboards", systemImage: "list.number") { GameCenter.shared.showLeaderboard(.streak) }
                    }
                }
            }
            .navigationTitle("Higher or Lower")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel", action: close) }
            }
            .sheet(isPresented: $showingLibrary) { DatasetLibrarySheet() }
            #if DEBUG
            .task {
                if Demo.step != nil, let dataset = datasets.first(where: { $0.id == "80s-hits" }) {
                    begin(dataset, daily: Demo.step == "daily")
                }
            }
            #endif
            .alert("Can't Start", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(error ?? "")
            }
        }
        .tint(PartyMode.higherLower.tint)
    }

    private func begin(_ dataset: Dataset, daily: Bool) {
        do {
            try start(dataset, daily)
        } catch {
            self.error = error.localizedDescription
        }
    }
}

private struct HigherLowerTable: View {
    let game: HigherLowerModel
    let packName: String
    let close: () -> Void

    private var revealedYear: Int? {
        if case .revealed = game.phase { game.card?.year } else { nil }
    }

    var body: some View {
        ZStack {
            TintedBackground(year: revealedYear ?? game.table?.year)
            VStack(spacing: 20) {
                header
                Spacer(minLength: 0)
                content
                    .transition(.blurReplace)
                    .id(game.phase)
                Spacer(minLength: 0)
            }
            .padding(24)
        }
        .animation(.spring(response: 0.5, dampingFraction: 0.85), value: game.phase)
        .environment(\.albumOrder, game.deck.albumOrder)
        .sensoryFeedback(trigger: game.phase) { _, phase in
            if case let .revealed(_, correct) = phase { return correct ? .success : .error }
            return nil
        }
        .partyTable(music: game.music, landscape: false) {}
    }

    private var header: some View {
        HStack {
            PlayerBar(chips: [], close: close).fixedSize()
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(game.isDaily ? "Daily Mix \(game.results.count)/\(HigherLowerModel.dailyLength)" : "Streak \(game.streak)")
                    .font(.title3.bold().monospacedDigit())
                    .contentTransition(.numericText())
                HStack(spacing: 3) {
                    ForEach(0 ..< max(game.lives, 0), id: \.self) { _ in
                        Image(systemName: "heart.fill").foregroundStyle(.red)
                    }
                }
                .font(.footnote)
                .symbolEffect(.bounce, value: game.lives)
                .opacity(game.isDaily ? 0 : 1)
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch game.phase {
        case .ready:
            ProgressView()
        case .listening:
            VStack(spacing: 24) {
                if let table = game.table {
                    MiniCard(track: table, width: 170)
                        .shadow(radius: 12)
                }
                Text(game.deck.albumOrder == nil ? "Is this song older or newer?" : "Is this song from an earlier or later album?")
                    .font(.title3.bold())
                    .multilineTextAlignment(.center)
                ZStack(alignment: .topTrailing) {
                    ListeningDeck(music: game.music, cardWidth: 150)
                    if game.isGolden {
                        Label("Golden", systemImage: "sparkles")
                            .font(.caption.bold())
                            .foregroundStyle(.black)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(.yellow.gradient, in: Capsule())
                            .offset(x: -70, y: -10)
                    }
                }
                HStack(spacing: 16) {
                    guessButton("Older", systemImage: "arrow.down", guess: .older, tint: .cyan)
                    guessButton("Newer", systemImage: "arrow.up", guess: .newer, tint: .orange)
                }
            }
        case let .revealed(_, correct):
            VStack(spacing: 20) {
                HStack(spacing: 16) {
                    if let table = game.table {
                        MiniCard(track: table, width: 140).opacity(0.7)
                    }
                    if let card = game.card {
                        FlipCard(track: card, width: 170)
                    }
                }
                Label(correct ? "Right!" : "Nope", systemImage: correct ? "checkmark.circle.fill" : "xmark.circle.fill")
                    .font(.largeTitle.bold())
                    .foregroundStyle(correct ? .green : .red)
                TableButton("Next", systemImage: "forward.fill", action: game.next)
            }
        case let .decade(options):
            VStack(spacing: 16) {
                Label("Golden song!", systemImage: "sparkles").font(.largeTitle.bold()).foregroundStyle(.yellow)
                Text("Which decade? Right wins a life.").font(.title3)
                ForEach(options, id: \.self) { decade in
                    Button { game.pickDecade(decade) } label: {
                        Text("\(String(decade))s")
                            .font(.title2.bold())
                            .frame(maxWidth: 260)
                            .padding(.vertical, 12)
                            .background(.white.opacity(0.15), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        case .over:
            VStack(spacing: 16) {
                Image(systemName: game.isDaily ? "calendar.badge.checkmark" : "flame.fill")
                    .font(.system(size: 64))
                    .foregroundStyle(game.isDaily ? .green : .orange)
                Text(game.isDaily ? "\(game.score)/\(game.results.count)" : "Streak over")
                    .font(.system(size: 48, weight: .black, design: .rounded))
                Text(game.isDaily ? "Come back tomorrow for a new mix." : "Best streak: \(game.bestStreak)")
                    .font(.title3)
                    .foregroundStyle(.secondary)
                if game.isDaily {
                    Text(game.results.map { $0 ? "🟩" : "🟥" }.joined()).font(.title)
                    ShareLink(item: game.shareText(packName: packName)) {
                        Label("Share", systemImage: "square.and.arrow.up").font(.headline)
                    }
                    .buttonStyle(.borderedProminent)
                    .buttonBorderShape(.capsule)
                } else {
                    TableButton("Again", systemImage: "arrow.clockwise", action: game.start)
                }
                Button("Done", action: close).font(.headline).padding(.top, 8)
            }
        }
    }

    private func guessButton(_ title: LocalizedStringKey, systemImage: String, guess: HigherLowerModel.Guess, tint: Color) -> some View {
        Button { game.guess(guess) } label: {
            Label(title, systemImage: systemImage)
                .font(.title2.bold())
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.roundedRectangle(radius: 20))
        .tint(tint)
        .foregroundStyle(.black)
    }
}
