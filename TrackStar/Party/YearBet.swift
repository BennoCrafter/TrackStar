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

    /// Several can pass the mark in one round: the highest score wins, not the first seat.
    var winner: Int? {
        scores.max().flatMap { $0 >= Self.winningScore ? scores.firstIndex(of: $0) : nil }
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
            TintedBackground(year: bet.phase == .revealed ? bet.card?.year : GameMode.party(.yearBet).year)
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
            HStack(spacing: unit * 0.1) {
                ModeArt(mode: .party(.yearBet), size: unit * 0.75)
                VStack(alignment: .leading, spacing: unit * 0.05) {
                    Text("Year Bet")
                        .font(.system(size: unit * 0.17, weight: .black, design: .rounded))
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                    Text("First to \(YearBetModel.winningScore) points wins.").font(.headline).foregroundStyle(.secondary)
                    TableButton("Start", systemImage: "play.fill", action: bet.draw)
                }
            }
        case .guessing:
            if let player = bet.guessingPlayer {
                guessing(player, unit: unit)
            }
        case .revealed:
            if let card = bet.card, let actual = bet.deck.position(card) {
                revealed(card, actual: actual, unit: unit)
            }
        }
    }

    private func guessing(_ player: Int, unit: CGFloat) -> some View {
        VStack(spacing: unit * 0.03) {
            HStack(spacing: 24) {
                HStack(spacing: 12) {
                    PlayerAvatar(name: bet.players[player], size: unit * 0.17)
                    Text("\(bet.players[player]), your bet")
                        .font(.title2.bold())
                        .lineLimit(2)
                        .minimumScaleFactor(0.6)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                ListeningDeck(music: bet.music, cardWidth: unit * 0.24)
            }
            Spacer(minLength: 0)
            RadioDial(bet: bet, pick: $pick, start: pick, height: unit * 0.44)
            Spacer(minLength: 0)
            HStack(spacing: 16) {
                step(-1, systemImage: "chevron.left", label: "Earlier")
                TableButton(bet.isTaken(pick) ? "Taken" : "Bet \(bet.label(pick))", systemImage: "pin.fill", tint: .yellow) {
                    bet.bet(pick)
                }
                .disabled(bet.isTaken(pick))
                .frame(maxWidth: 420)
                step(1, systemImage: "chevron.right", label: "Later")
            }
        }
        .onAppear {
            // The middle, or the free year next to it.
            let middle = (bet.positions.lowerBound + bet.positions.upperBound) / 2
            pick = bet.positions.filter { !bet.isTaken($0) }.min { abs($0 - middle) < abs($1 - middle) } ?? middle
        }
    }

    private func step(_ step: Int, systemImage: String, label: LocalizedStringKey) -> some View {
        Button { pick += step } label: {
            Image(systemName: systemImage)
                .font(.title3.weight(.bold))
                .frame(width: 52, height: 52)
                .background(.white.opacity(0.15), in: Circle())
        }
        .buttonStyle(PressableStyle())
        .disabled(!bet.positions.contains(pick + step))
        .accessibilityLabel(label)
    }

    private func revealed(_ card: Track, actual: Int, unit: CGFloat) -> some View {
        VStack(spacing: unit * 0.03) {
            HStack(spacing: 28) {
                FlipCard(track: card, width: unit * 0.46)
                VStack(alignment: .leading, spacing: 10) {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 24), GridItem(.flexible())], spacing: 4) {
                        ForEach(bet.guesses.sorted { bet.points(for: $0) > bet.points(for: $1) }, id: \.player) { guess in
                            result(guess)
                        }
                    }
                    if bet.winner != nil {
                        TableButton("Finish", systemImage: "trophy.fill", tint: .yellow) { withAnimation { showingWinner = true } }
                    } else {
                        TableButton("Next Song", systemImage: "forward.fill", action: bet.next)
                    }
                }
                .frame(maxWidth: 480)
            }
            Spacer(minLength: 0)
            RadioDial(bet: bet, pick: .constant(actual), start: bet.guesses.last?.position ?? actual, height: unit * 0.44, answer: actual)
        }
    }

    private func result(_ guess: YearBetModel.Guess) -> some View {
        let points = bet.points(for: guess)
        return HStack(spacing: 6) {
            Text(bet.players[guess.player]).fontWeight(.bold)
            Spacer(minLength: 0)
            Text(bet.label(guess.position)).monospacedDigit().foregroundStyle(.secondary)
            Text(points > 0 ? "+\(points)" : "–")
                .fontWeight(.black)
                .foregroundStyle(points == 3 ? .yellow : points > 0 ? .green : .secondary)
                .frame(width: 28, alignment: .trailing)
        }
        .font(.subheadline)
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .accessibilityElement(children: .combine)
    }
}

/// A radio's tuning scale: the years (or albums) slide under a fixed needle, and every bet is
/// pinned to its year. With an `answer` it only shows: it tunes in from `start`, zoomed so all bets fit.
private struct RadioDial: View {
    let bet: YearBetModel
    @Binding var pick: Int
    let height: CGFloat
    var answer: Int?
    /// What's under the needle, between two years while it moves.
    @State private var center: Double
    @State private var dragStart: Double?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(bet: YearBetModel, pick: Binding<Int>, start: Int, height: CGFloat, answer: Int? = nil) {
        self.bet = bet
        _pick = pick
        self.height = height
        self.answer = answer
        _center = State(initialValue: Double(start))
    }

    private var byAlbum: Bool {
        !bet.albums.isEmpty
    }

    private func spacing(_ width: CGFloat) -> CGFloat {
        // A pack of one decade spreads over the dial.
        let normal: CGFloat = byAlbum ? 150 : max(24, min(64, (width - 120) / CGFloat(bet.positions.count)))
        guard let answer, let farthest = bet.guesses.map({ abs($0.position - answer) }).max(), farthest > 0 else { return normal }
        return min(normal, (width / 2 - 50) / CGFloat(farthest))
    }

    private func clamped(_ value: Double) -> Double {
        min(max(value, Double(bet.positions.lowerBound)), Double(bet.positions.upperBound))
    }

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width, spacing = spacing(width)
            ZStack {
                RoundedRectangle(cornerRadius: height * 0.16, style: .continuous)
                    .fill(.black.opacity(0.45))
                    .overlay {
                        RoundedRectangle(cornerRadius: height * 0.16, style: .continuous).strokeBorder(.white.opacity(0.15))
                    }
                needle
                ZStack {
                    ForEach(Array(bet.positions), id: \.self) { position in
                        mark(position, spacing: spacing)
                            .position(x: width / 2 + (Double(position) - center) * spacing, y: height * 0.76)
                    }
                    ForEach(Array(bet.guesses.enumerated()), id: \.element.player) { index, guess in
                        pin(guess, row: index % 3)
                            .position(x: width / 2 + (Double(guess.position) - center) * spacing, y: height * 0.31)
                    }
                }
                .mask(LinearGradient(stops: [.init(color: .clear, location: 0.01), .init(color: .black, location: 0.1),
                                             .init(color: .black, location: 0.9), .init(color: .clear, location: 0.99)],
                                     startPoint: .leading, endPoint: .trailing))
            }
            .contentShape(Rectangle())
            .gesture(drag(spacing: spacing), isEnabled: answer == nil)
        }
        .frame(height: height)
        .sensoryFeedback(.selection, trigger: pick)
        .onChange(of: pick) {
            // From the arrows; a drag has already moved the scale.
            if dragStart == nil, center != Double(pick) {
                withAnimation(.snappy) { center = Double(pick) }
            }
        }
        .task {
            guard let answer else { return }
            // After the card has flipped open.
            try? await Task.sleep(for: .seconds(0.6))
            withAnimation(reduceMotion ? nil : .spring(response: 1.1, dampingFraction: 0.75)) { center = Double(answer) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(byAlbum ? "Album" : "Year")
        .accessibilityValue(answer == nil && bet.isTaken(pick) ? String(localized: "\(bet.label(pick)), taken") : bet.label(pick))
        .accessibilityAdjustableAction { direction in
            guard answer == nil else { return }
            pick = Int(clamped(Double(pick + (direction == .increment ? 1 : -1))))
        }
    }

    private func drag(spacing: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 2)
            .onChanged { value in
                let start = dragStart ?? center
                dragStart = start
                center = clamped(start - value.translation.width / spacing)
                pick = Int(center.rounded())
            }
            .onEnded { value in
                // Rolls on with the swing, then snaps to a year.
                let target = clamped((dragStart ?? center) - value.predictedEndTranslation.width / spacing).rounded()
                withAnimation(.spring(response: 0.5, dampingFraction: 0.85)) { center = target }
                pick = Int(target)
                dragStart = nil
            }
    }

    @ViewBuilder
    private func mark(_ position: Int, spacing: CGFloat) -> some View {
        // Like the cards: a period's colors per album.
        let color = PeriodGradient.colors(for: byAlbum ? 1950 + position * 5 : position).1
        let isLong = byAlbum || position % 5 == 0
        VStack(spacing: 5) {
            Capsule()
                .fill(isLong ? .white : .white.opacity(0.45))
                .frame(width: isLong ? 4 : 2, height: height * (isLong ? 0.17 : 0.1))
                .frame(height: height * 0.17, alignment: .top)
                .shadow(color: color, radius: 5)
            // Zoomed far out, every fifth year is too many: then only the decades.
            Text(isLong && (byAlbum || spacing > 9 || position % 10 == 0) ? bet.label(position) : " ")
                .font(.system(size: height * (byAlbum ? 0.1 : 0.12), weight: .bold, design: .rounded))
                .strikethrough(answer == nil && bet.isTaken(position))
                .multilineTextAlignment(.center)
                .lineLimit(byAlbum ? 2 : 1)
                .minimumScaleFactor(0.7)
                .frame(width: byAlbum ? max(spacing - 10, 60) : 60, height: height * 0.24, alignment: .top)
        }
        .frame(width: 1)
    }

    /// The avatar on a stem down to its year; higher and lower ones so neighbors don't cover each other.
    private func pin(_ guess: YearBetModel.Guess, row: Int) -> some View {
        let points = bet.points(for: guess)
        return VStack(spacing: 0) {
            PlayerAvatar(name: bet.players[guess.player], size: height * 0.22)
                .overlay(alignment: .topTrailing) {
                    if answer != nil, points > 0 {
                        Text("+\(points)")
                            .font(.system(size: height * 0.1, weight: .black, design: .rounded))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 5)
                            .background(points == 3 ? .yellow : .green, in: Capsule())
                            .offset(x: height * 0.1, y: -2)
                    }
                }
            Rectangle().fill(.white.opacity(0.6)).frame(width: 2)
        }
        .padding(.top, height * 0.12 * CGFloat(row))
        .frame(height: height * 0.54)
    }

    private var needle: some View {
        VStack(spacing: 0) {
            Image(systemName: "arrowtriangle.down.fill").font(.system(size: height * 0.12))
            Capsule().frame(width: 3)
        }
        .foregroundStyle(.yellow)
        .shadow(color: .black.opacity(0.6), radius: 3, y: 1)
        .padding(.bottom, height * 0.28)
        .allowsHitTesting(false)
    }
}
