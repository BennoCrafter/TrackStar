import SwiftUI

/// Everyone guesses the exact year in turn; taken years are gone. Exact 3, closest 2, near 1.
/// Artist packs guess the album instead.
@MainActor @Observable
final class YearBetModel {
    struct Guess: Hashable {
        var player: Int
        /// A year, or an album's place in the discography.
        var position: Int
    }

    enum Phase: Hashable {
        case ready
        /// `guessing` indexes the round's order.
        case guessing(Int)
        case revealed
    }

    static let winningScore = 20

    let players: [String]
    let deck: Deck
    private(set) var scores: [Int]
    private(set) var phase: Phase = .ready
    private(set) var card: Track?
    private(set) var guesses: [Guess] = []
    /// Who starts goes round, so nobody always gets the pick of the years.
    private(set) var starter = 0
    let music = GameModel()
    private var played: Set<Track.ID> = []

    /// The wheel's range: the deck's years, or its albums.
    let positions: ClosedRange<Int>
    let albums: [String]

    var winner: Int? {
        scores.firstIndex { $0 >= Self.winningScore }
    }

    /// "Within 3 years", or the next album either side.
    var window: Int {
        deck.albumOrder == nil ? 3 : 1
    }

    init(players: [String], datasetIDs: [String]) throws {
        self.players = players
        deck = try Deck(datasetIDs: datasetIDs)
        guard deck.cards.count > 5 else { throw NotEnoughSongs() }
        scores = players.map { _ in 0 }
        let all = deck.cards.compactMap(deck.position)
        positions = (all.min() ?? 1950) ... (all.max() ?? 2025)
        albums = deck.albumOrder.map { order in order.sorted { $0.value < $1.value }.map(\.key) } ?? []
    }

    var guessingPlayer: Int? {
        guard case let .guessing(index) = phase else { return nil }
        return (starter + index) % players.count
    }

    func label(_ position: Int) -> String {
        albums.isEmpty ? String(position) : albums.indices.contains(position) ? albums[position] : "?"
    }

    func isTaken(_ position: Int) -> Bool {
        guesses.contains { $0.position == position }
    }

    func draw() {
        guard let next = deck.draw(played: &played) else { return }
        card = next
        guesses = []
        phase = .guessing(0)
        music.play(next)
    }

    func bet(_ position: Int) {
        guard case let .guessing(index) = phase, let player = guessingPlayer, !isTaken(position) else { return }
        guesses.append(Guess(player: player, position: position))
        if index + 1 < players.count {
            phase = .guessing(index + 1)
        } else {
            reveal()
        }
    }

    private func reveal() {
        guard let card, let actual = deck.position(card) else { return }
        let misses = guesses.map { abs($0.position - actual) }.filter { $0 > 0 }
        let closest = misses.min() ?? 0
        for guess in guesses {
            scores[guess.player] += Self.points(guess: guess.position, actual: actual, closest: closest, window: window)
        }
        phase = .revealed
    }

    func points(for guess: Guess) -> Int {
        guard let card, let actual = deck.position(card) else { return 0 }
        let closest = guesses.map { abs($0.position - actual) }.filter { $0 > 0 }.min() ?? 0
        return Self.points(guess: guess.position, actual: actual, closest: closest, window: window)
    }

    /// `closest`: the smallest miss of the round, as a distance.
    nonisolated static func points(guess: Int, actual: Int, closest: Int, window: Int = 3) -> Int {
        let distance = abs(guess - actual)
        if distance == 0 { return 3 }
        if distance == closest { return 2 }
        return distance <= window ? 1 : 0
    }

    func next() {
        music.next()
        starter = (starter + 1) % players.count
        phase = .ready
        draw()
    }
}

struct YearBetView: View {
    let close: () -> Void
    @State private var bet: YearBetModel?

    var body: some View {
        if let bet {
            YearBetTable(bet: bet, close: close)
        } else {
            PartySetupView(mode: .yearBet, start: { setup in
                bet = try YearBetModel(players: setup.players.map(\.name), datasetIDs: setup.datasetIDs)
                #if DEBUG
                    bet.map(Demo.advance)
                #endif
            }, close: close)
        }
    }
}

private struct YearBetTable: View {
    let bet: YearBetModel
    let close: () -> Void
    @State private var pick = 1990
    @State private var showingWinner = false

    var body: some View {
        ZStack {
            TintedBackground(year: bet.phase == .revealed ? bet.card?.year : nil)
            GeometryReader { geometry in
                content(geometry.size)
                    .frame(width: geometry.size.width, height: geometry.size.height)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 8)
            .transition(.blurReplace)
            .id(bet.phase)
        }
        .animation(.spring(response: 0.5, dampingFraction: 0.85), value: bet.phase)
        .safeAreaInset(edge: .top) {
            PlayerBar(chips: bet.players.indices.map {
                .init(id: $0, name: bet.players[$0], detail: Text("\(bet.scores[$0])"), isActive: $0 == bet.guessingPlayer)
            }, close: close)
        }
        .overlay {
            if showingWinner, let winner = bet.winner {
                WinnerView(title: String(localized: "\(bet.players[winner]) wins!"),
                           subtitle: String(localized: "\(bet.scores[winner]) points"),
                           players: bet.players.indices.map { .init(name: bet.players[$0], score: bet.scores[$0]) },
                           finish: close)
                    .transition(.opacity)
            }
        }
        .environment(\.albumOrder, bet.deck.albumOrder)
        .sensoryFeedback(.impact(weight: .medium), trigger: bet.phase)
        .partyTable(music: bet.music) { bet.draw() }
    }

    @ViewBuilder
    private func content(_ size: CGSize) -> some View {
        let unit = min(size.height, size.width * 0.7)
        switch bet.phase {
        case .ready:
            VStack(spacing: 20) {
                Text("Year Bet").font(.system(size: 52, weight: .black, design: .rounded))
                Text("First to \(YearBetModel.winningScore) points wins.").font(.title3).foregroundStyle(.secondary)
                TableButton("Start", systemImage: "play.fill", action: bet.draw)
            }
        case .guessing:
            if let player = bet.guessingPlayer {
                HStack(spacing: 32) {
                    VStack(spacing: 16) {
                        ListeningDeck(music: bet.music, cardWidth: unit * 0.4)
                        takenList
                    }
                    VStack(spacing: 12) {
                        Text("\(bet.players[player]), your bet").font(.title.bold())
                        Picker("Year", selection: $pick) {
                            ForEach(Array(bet.positions), id: \.self) { position in
                                Text(bet.label(position))
                                    .font(.system(size: 28, weight: .bold, design: .rounded))
                                    .strikethrough(bet.isTaken(position))
                                    .foregroundStyle(bet.isTaken(position) ? .secondary : .primary)
                                    .tag(position)
                            }
                        }
                        .pickerStyle(.wheel)
                        .frame(width: 280, height: unit * 0.45)
                        .clipped()
                        .sensoryFeedback(.selection, trigger: pick)
                        TableButton(bet.isTaken(pick) ? "Taken" : "Bet \(bet.label(pick))", systemImage: "hand.point.up.left.fill") {
                            bet.bet(pick)
                        }
                        .disabled(bet.isTaken(pick))
                    }
                }
                .onAppear {
                    if !bet.positions.contains(pick) {
                        pick = (bet.positions.lowerBound + bet.positions.upperBound) / 2
                    }
                }
            }
        case .revealed:
            if let card = bet.card {
                HStack(spacing: 32) {
                    FlipCard(track: card, width: unit * 0.55)
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(bet.guesses.sorted { bet.points(for: $0) > bet.points(for: $1) }, id: \.player) { guess in
                            let points = bet.points(for: guess)
                            HStack {
                                Text(bet.players[guess.player]).font(.title3.bold())
                                Spacer()
                                Text(bet.label(guess.position)).font(.title3.monospacedDigit())
                                Text(points > 0 ? "+\(points)" : "–")
                                    .font(.title3.bold())
                                    .foregroundStyle(points == 3 ? .yellow : points > 0 ? .green : .secondary)
                                    .frame(width: 44, alignment: .trailing)
                            }
                        }
                        if bet.winner != nil {
                            TableButton("Finish", systemImage: "trophy.fill") { withAnimation { showingWinner = true } }
                        } else {
                            TableButton("Next Song", systemImage: "forward.fill", action: bet.next)
                        }
                    }
                    .frame(maxWidth: 420)
                }
            }
        }
    }

    private var takenList: some View {
        HStack(spacing: 8) {
            ForEach(bet.guesses, id: \.player) { guess in
                Text("\(bet.players[guess.player]): ?")
                    .font(.caption.bold())
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(.white.opacity(0.12), in: Capsule())
            }
        }
    }
}
