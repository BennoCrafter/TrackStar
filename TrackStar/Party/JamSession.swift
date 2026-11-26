import SwiftUI

/// Co-op: the whole room builds one timeline. Wrong costs a life, naming the song wins one back.
@MainActor @Observable
final class JamSessionModel {
    enum Difficulty: String, CaseIterable, Identifiable {
        case chill, gig, stadium

        var id: String {
            rawValue
        }

        var title: LocalizedStringKey {
            switch self {
            case .chill: "Chill"
            case .gig: "Gig"
            case .stadium: "Stadium"
            }
        }

        var detail: LocalizedStringKey {
            switch self {
            case .chill: "5 lives, the era's color as a hint"
            case .gig: "3 lives"
            case .stadium: "3 lives, 10-second intros, no replays"
            }
        }

        var lives: Int {
            self == .chill ? 5 : 3
        }
    }

    enum Phase: Hashable {
        case ready, listening, placing
        case naming(slot: Int, correct: Bool, options: [Track])
        case revealed(slot: Int, correct: Bool, named: Bool)
        case over
    }

    static let maxLives = 5

    let players: [String]
    let deck: Deck
    private let packKey: String
    private(set) var phase: Phase = .ready
    private(set) var timeline: [Track] = []
    private(set) var lives = 3
    private(set) var dj = 0
    private(set) var card: Track?
    var difficulty = Difficulty.gig
    private(set) var best: Int
    let music = GameModel()
    private var played: Set<Track.ID> = []

    var run: Int {
        max(0, timeline.count - 1)
    }

    init(players: [String], datasetIDs: [String]) throws {
        self.players = players
        deck = try Deck(datasetIDs: datasetIDs)
        guard deck.cards.count > 5 else { throw NotEnoughSongs() }
        packKey = "jamBest." + datasetIDs.joined(separator: "+")
        best = UserDefaults.standard.integer(forKey: packKey)
    }

    /// The first card is dealt open; then the first song.
    func start() {
        lives = difficulty.lives
        played = []
        timeline = deck.draw(played: &played).map { [$0] } ?? []
        dj = 0
        draw()
    }

    func draw() {
        guard let next = deck.draw(played: &played, keep: timeline) else { return }
        card = next
        music.limit = difficulty == .stadium ? 10 : nil
        phase = .listening
        music.play(next)
    }

    func startPlacing() {
        guard phase == .listening else { return }
        phase = .placing
    }

    func place(at slot: Int) {
        guard phase == .placing, let card else { return }
        let correct = deck.fits(card, at: slot, in: timeline)
        if let options = deck.options(for: card, count: 4) {
            phase = .naming(slot: slot, correct: correct, options: options)
        } else {
            resolve(slot: slot, correct: correct, named: false)
        }
    }

    func name(_ track: Track?) {
        guard case let .naming(slot, correct, _) = phase else { return }
        resolve(slot: slot, correct: correct, named: track?.id == card?.id)
    }

    private func resolve(slot: Int, correct: Bool, named: Bool) {
        guard let card else { return }
        if correct {
            timeline.insert(card, at: slot)
        } else {
            lives -= 1
        }
        if named {
            lives = min(Self.maxLives, lives + 1)
        }
        if run > best {
            best = run
            UserDefaults.standard.set(best, forKey: packKey)
        }
        phase = .revealed(slot: slot, correct: correct, named: named)
    }

    func next() {
        music.next()
        if lives <= 0 {
            phase = .over
        } else {
            dj = (dj + 1) % players.count
            draw()
        }
    }

    func playAgain() {
        phase = .ready
    }
}

struct JamSessionView: View {
    let close: () -> Void
    @State private var jam: JamSessionModel?

    var body: some View {
        if let jam {
            JamTableView(jam: jam, close: close)
        } else {
            PartySetupView(mode: .jamSession, start: { setup in
                jam = try JamSessionModel(players: setup.players.map(\.name), datasetIDs: setup.datasetIDs)
                #if DEBUG
                    jam.map(Demo.advance)
                #endif
            }, close: close)
        }
    }
}

private struct JamTableView: View {
    @Bindable var jam: JamSessionModel
    let close: () -> Void

    private var revealedYear: Int? {
        if case .revealed = jam.phase { jam.card?.year } else { nil }
    }

    var body: some View {
        ZStack {
            TintedBackground(year: revealedYear)
            GeometryReader { geometry in
                content(geometry.size)
                    .frame(width: geometry.size.width, height: geometry.size.height)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 8)
            .transition(.blurReplace)
            .id(jam.phase)
        }
        .animation(.spring(response: 0.5, dampingFraction: 0.85), value: jam.phase)
        .safeAreaInset(edge: .top) { header }
        .environment(\.albumOrder, jam.deck.albumOrder)
        .sensoryFeedback(trigger: jam.phase) { _, phase in
            if case let .revealed(_, correct, _) = phase { return correct ? .success : .error }
            return .impact(weight: .medium)
        }
        .partyTable(music: jam.music) { jam.draw() }
    }

    private var header: some View {
        HStack(spacing: 16) {
            PlayerBar(chips: [], close: close).fixedSize()
            if jam.phase != .ready {
                Label("DJ: \(jam.players[jam.dj])", systemImage: "headphones")
                    .font(.headline)
                Spacer()
                Text("Run \(jam.run) · Best \(jam.best)")
                    .font(.headline.monospacedDigit())
                    .contentTransition(.numericText())
                HStack(spacing: 4) {
                    ForEach(0 ..< JamSessionModel.maxLives, id: \.self) { index in
                        Image(systemName: index < jam.lives ? "heart.fill" : "heart")
                            .foregroundStyle(index < jam.lives ? .red : .white.opacity(0.3))
                            .symbolEffect(.bounce, value: jam.lives)
                    }
                }
                .font(.title3)
                .accessibilityLabel("\(jam.lives) lives")
            } else {
                Spacer()
            }
        }
        .padding(.trailing, 24)
    }

    @ViewBuilder
    private func content(_ size: CGSize) -> some View {
        let unit = min(size.height, size.width * 0.7)
        let titleFont: Font = unit > 450 ? .largeTitle.bold() : .title2.bold()
        switch jam.phase {
        case .ready:
            VStack(spacing: 20) {
                Text("Jam Session").font(.system(size: 48, weight: .black, design: .rounded))
                Text("One timeline for everyone. Best run: \(jam.best)").foregroundStyle(.secondary)
                HStack(spacing: 12) {
                    ForEach(JamSessionModel.Difficulty.allCases) { level in
                        Button { jam.difficulty = level } label: {
                            VStack(spacing: 4) {
                                Text(level.title).font(.title3.bold())
                                Text(level.detail).font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
                            }
                            .padding(14)
                            .frame(width: 190, height: 90)
                            .background(.white.opacity(jam.difficulty == level ? 0.3 : 0.1), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                            .overlay {
                                RoundedRectangle(cornerRadius: 20, style: .continuous)
                                    .strokeBorder(.white.opacity(jam.difficulty == level ? 0.8 : 0), lineWidth: 2)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .sensoryFeedback(.selection, trigger: jam.difficulty)
                TableButton("Start", systemImage: "play.fill", action: jam.start)
            }
        case .listening:
            VStack(spacing: 16) {
                Text("\(jam.players[jam.dj]) is the DJ").font(titleFont)
                ListeningDeck(music: jam.music, cardWidth: unit * 0.55, eraHint: hint,
                              allowsReplay: jam.difficulty != .stadium, onCard: jam.startPlacing)
                TableButton("Place It", systemImage: "rectangle.stack.badge.plus", action: jam.startPlacing)
            }
        case .placing:
            GapPicker(timeline: jam.timeline, cardWidth: unit * 0.3, title: String(localized: "Where does it go? Decide together."),
                      card: jam.card, isPlaying: jam.music.isPlaying, eraHint: hint, lockIn: jam.place)
        case let .naming(_, _, options):
            VStack(spacing: 16) {
                Text("Name it to win a life").font(titleFont)
                SongChoices(options: options, answer: jam.card, skip: "No idea, skip", picked: jam.name)
            }
            .frame(maxHeight: .infinity)
        case let .revealed(slot, correct, named):
            if let card = jam.card {
                VStack(spacing: 16) {
                    HStack(spacing: 24) {
                        FlipCard(track: card, width: unit * 0.4)
                        VStack(alignment: .leading, spacing: 10) {
                            Label(correct ? "Right!" : "Wrong spot: −1 life", systemImage: correct ? "checkmark.circle.fill" : "heart.slash.fill")
                                .foregroundStyle(correct ? .green : .red)
                            if named {
                                Label("Named it: +1 life", systemImage: "heart.fill").font(.title3.bold()).foregroundStyle(.pink)
                            }
                            TableButton(jam.lives > 0 ? "Next Song" : "See the Result", systemImage: "forward.fill", action: jam.next)
                        }
                        .font(titleFont)
                        .frame(maxWidth: 480, alignment: .leading)
                    }
                    .frame(maxHeight: .infinity)
                    TimelineRow(cards: correct ? jam.timeline : jam.timeline.inserting(card, at: slot),
                                cardWidth: unit * 0.3, placed: (card.id, correct))
                }
            }
        case .over:
            VStack(spacing: 16) {
                Image(systemName: "music.note.house.fill").font(.system(size: 60)).foregroundStyle(.teal)
                Text("The deck wins").font(.system(size: 44, weight: .black, design: .rounded))
                Text("You built a run of \(jam.run) cards. Best: \(jam.best).").font(.title3).foregroundStyle(.secondary)
                HStack(spacing: 16) {
                    TableButton("Play Again", systemImage: "arrow.clockwise", action: jam.playAgain)
                    TableButton("Finish", systemImage: "flag.checkered", tint: .white.opacity(0.6), action: close)
                }
            }
        }
    }

    private var hint: Int? {
        jam.difficulty == .chill ? jam.card?.year : nil
    }
}
