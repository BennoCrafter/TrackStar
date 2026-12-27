import SwiftUI

struct QuickDrawPlayer: Codable, Hashable {
    var name: String
    var points = 0
    var timeline: [Track] = []
}

/// Everything a phone needs to show Quick Draw. The host owns it and, online, sends it to the others.
struct QuickDrawState: Codable, Hashable {
    enum Phase: Codable, Hashable {
        case ready, playing
        /// A player buzzed and picks out of four.
        case buzzed(Int)
        /// Nobody knew: the player with the fewest cards places it without help.
        case blind(Int)
        /// `winner`: who named it; `blindCorrect`: how the blind placement went.
        case revealed(winner: Int?, points: Int, blindCorrect: Bool?)
    }

    static let snippets: [TimeInterval] = [2, 8, 20, 30]
    static let introSnippets: [TimeInterval] = [1, 3, 6, 10]
    static let winningScore = 15
    /// Silence between snippets: time to buzz.
    static let pause: TimeInterval = 3

    var players: [QuickDrawPlayer]
    var phase = Phase.ready
    var card: Track?
    var options: [Track] = []
    var stage = 0
    var lockedOut: Set<Int> = []
    var wild: WildTrack?
    /// Counts songs, so every phone notices a new one even if the same card came twice.
    var round = 0
    var albumOrder: [String: Int]?

    private var lengths: [TimeInterval] {
        wild == .introOnly ? Self.introSnippets : Self.snippets
    }

    /// Where the song pauses in this stage, from its start.
    var snippet: TimeInterval {
        lengths[stage]
    }

    /// Where the last stage paused, so where this one carries on.
    var snippetStart: TimeInterval {
        stage > 0 ? lengths[stage - 1] : 0
    }

    var winner: Int? {
        players.firstIndex { $0.points >= Self.winningScore }
    }

    static func points(stage: Int) -> Int {
        4 - stage
    }
}

enum QuickDrawAction: Codable, Hashable {
    case next
    /// The round's song isn't on a player's music service. With the round, so it's skipped once
    /// even when several phones miss it.
    case skip(round: Int)
    case buzz(player: Int)
    case answer(player: Int, track: Track.ID)
    case place(player: Int, slot: Int)
}

/// Quick Draw: a song in snippets of 2, 8, 20 and 30 seconds; buzz and name it out of four.
/// The earlier, the more points; a wrong guess locks you out. First to 15.
@MainActor @Observable
final class QuickDrawModel {
    private(set) var state: QuickDrawState
    let music = GameModel()
    /// Online: this phone's player. Nil: one phone for everyone.
    let me: Int?
    /// Only the host has the deck and decides; the others send it actions.
    private let deck: Deck?
    @ObservationIgnored private var played: Set<Track.ID> = []
    @ObservationIgnored private var clock: Task<Void, Never>?
    /// Online: actions to the host, or the state to everyone.
    @ObservationIgnored var sendAction: ((QuickDrawAction) -> Void)?
    @ObservationIgnored var broadcast: ((QuickDrawState) -> Void)?

    var isHost: Bool {
        deck != nil
    }

    init(players: [String], datasetIDs: [String], me: Int? = nil) throws {
        let deck = try Deck(datasetIDs: datasetIDs)
        guard deck.cards.count > players.count * 3 else { throw NotEnoughSongs() }
        self.deck = deck
        self.me = me
        state = QuickDrawState(players: players.map { QuickDrawPlayer(name: $0) }, albumOrder: deck.albumOrder)
    }

    /// A phone that follows the host.
    init(following state: QuickDrawState, me: Int) {
        deck = nil
        self.me = me
        self.state = state
    }

    func send(_ action: QuickDrawAction) {
        if isHost {
            apply(action)
        } else {
            sendAction?(action)
        }
    }

    /// Online: the host's new state.
    func receive(_ new: QuickDrawState) {
        guard !isHost else { return }
        update(new)
    }

    // MARK: - Host

    private func apply(_ action: QuickDrawAction) {
        guard let deck else { return }
        var new = state
        switch (action, state.phase) {
        case (.next, .ready), (.next, .revealed):
            guard new.winner == nil, drawSong(&new, from: deck) else { return }
        case let (.skip(round), .playing), let (.skip(round), .blind):
            guard round == new.round, drawSong(&new, from: deck) else { return }
        case let (.buzz(player), .playing) where !new.lockedOut.contains(player):
            new.phase = .buzzed(player)
        case let (.answer(player, id), .buzzed(buzzer)) where player == buzzer:
            guard let card = new.card else { return }
            if id == card.id {
                let points = QuickDrawState.points(stage: new.stage) * (new.wild == .doubleStars ? 2 : 1)
                new.players[player].points += points
                new.players[player].timeline.insert(card, at: deck.slot(for: card, in: new.players[player].timeline))
                new.phase = .revealed(winner: player, points: points, blindCorrect: nil)
            } else {
                new.lockedOut.insert(player)
                advance(&new)
            }
        case let (.place(player, slot), .blind(placer)) where player == placer:
            guard let card = new.card else { return }
            let correct = deck.fits(card, at: slot, in: new.players[player].timeline)
            if correct {
                new.players[player].points += 1
                new.players[player].timeline.insert(card, at: slot)
            }
            new.phase = .revealed(winner: nil, points: correct ? 1 : 0, blindCorrect: correct)
        default:
            return
        }
        update(new)
    }

    private func drawSong(_ new: inout QuickDrawState, from deck: Deck) -> Bool {
        guard let card = deck.draw(played: &played, keep: new.players.flatMap(\.timeline)) else { return false }
        new.card = card
        new.options = deck.options(for: card, count: 4) ?? [card]
        new.stage = 0
        new.lockedOut = []
        new.wild = WildTrack.roll(from: WildTrack.quickDraw)
        new.round += 1
        new.phase = .playing
        return true
    }

    /// The next snippet, or the blind placement once everyone's out or the song's done.
    private func advance(_ new: inout QuickDrawState) {
        if new.lockedOut.count < new.players.count, new.stage + 1 < QuickDrawState.snippets.count {
            new.stage += 1
            new.phase = .playing
        } else {
            let fewest = new.players.indices.min { new.players[$0].timeline.count < new.players[$1].timeline.count } ?? 0
            new.phase = .blind(fewest)
        }
    }

    /// Each snippet plus a pause to buzz, then the next one.
    private func runClock() {
        clock?.cancel()
        guard isHost, state.phase == .playing else { return }
        let (round, stage) = (state.round, state.stage)
        clock = Task { [weak self] in
            guard let self else { return }
            // The clock waits for the song to load, or a slow connection eats the first snippet.
            // At most 10 seconds: online, the others may already hear it.
            for _ in 0 ..< 50 where music.track?.id != state.card?.id || music.phase == .loading {
                try? await Task.sleep(for: .milliseconds(200))
                guard !Task.isCancelled else { return }
            }
            assert(state.snippet > state.snippetStart)
            try? await Task.sleep(for: .seconds(state.snippet - state.snippetStart + QuickDrawState.pause))
            guard !Task.isCancelled, state.phase == .playing, state.round == round, state.stage == stage else { return }
            var new = state
            advance(&new)
            update(new)
        }
    }

    // MARK: - Every phone

    private func update(_ new: QuickDrawState) {
        let old = state
        state = new
        if isHost {
            broadcast?(new)
            runClock()
        }
        playback(from: old)
    }

    /// Each phone plays the song itself: a new song from the start, a longer snippet carries on.
    private func playback(from old: QuickDrawState) {
        guard let card = state.card else { return }
        music.limit = state.snippet
        switch state.phase {
        case .playing where state.round != old.round:
            music.play(card)
        case .playing where !music.isPlaying:
            music.togglePlayback()
        case .buzzed, .blind:
            if music.isPlaying {
                music.togglePlayback()
            }
        case .revealed:
            // The whole song plays on with the answer.
            music.limit = nil
            if !music.isPlaying {
                music.togglePlayback()
            }
        default:
            break
        }
    }

    func stop() {
        clock?.cancel()
        music.next()
    }
}

struct QuickDrawView: View {
    let close: () -> Void
    @State private var game: QuickDrawModel?

    var body: some View {
        if let game {
            QuickDrawTable(game: game, close: close)
        } else {
            PartySetupView(mode: .quickDraw, start: { setup in
                game = try QuickDrawModel(players: setup.players.map(\.name), datasetIDs: setup.datasetIDs)
                #if DEBUG
                    game.map(Demo.advance)
                #endif
            }, close: close)
        }
    }
}

/// One phone for all, flat on the table: everyone's buzzer along its edges. Online: just yours.
struct QuickDrawTable: View {
    let game: QuickDrawModel
    let close: () -> Void
    @State private var showingWinner = false

    private var state: QuickDrawState {
        game.state
    }

    private var revealedYear: Int? {
        if case .revealed = state.phase { state.card?.year } else { nil }
    }

    /// The buzzers have the edges to themselves; the scores are on them.
    private var showsBar: Bool {
        game.me != nil || state.phase != .playing
    }

    private func isMine(_ player: Int) -> Bool {
        game.me == nil || game.me == player
    }

    /// The first half of the players sits across the table.
    private func sitsAcross(_ player: Int) -> Bool {
        game.me == nil && player < state.players.count / 2
    }

    var body: some View {
        ZStack {
            TintedBackground(year: revealedYear ?? GameMode.party(.quickDraw).year)
            GeometryReader { geometry in
                content(geometry.size)
                    .frame(width: geometry.size.width, height: geometry.size.height)
            }
            .padding(.horizontal, showsBar ? 24 : 8)
            .padding(.vertical, 8)
            .transition(.blurReplace)
            .id(state.phase)
        }
        .animation(.spring(response: 0.45, dampingFraction: 0.85), value: state.phase)
        .safeAreaInset(edge: .top) {
            if showsBar {
                PlayerBar(chips: state.players.indices.map { index in
                    .init(id: index, name: game.me == index ? String(localized: "\(state.players[index].name) (You)") : state.players[index].name,
                          detail: Text("\(state.players[index].points)"), isActive: activePlayer == index)
                }, close: close)
            }
        }
        .overlay {
            if showingWinner, let winner = state.winner {
                WinnerView(title: String(localized: "\(state.players[winner].name) wins!"),
                           subtitle: String(localized: "\(state.players[winner].points) points"),
                           players: state.players.map { .init(name: $0.name, score: $0.points) },
                           finish: close)
                    .transition(.opacity)
            }
        }
        .environment(\.albumOrder, state.albumOrder)
        .sensoryFeedback(.impact(weight: .heavy), trigger: state.phase)
        .partyTable(music: game.music) { game.send(.skip(round: state.round)) }
        .onDisappear(perform: game.stop)
    }

    private var activePlayer: Int? {
        switch state.phase {
        case let .buzzed(player), let .blind(player): player
        case let .revealed(winner, _, _): winner
        default: nil
        }
    }

    @ViewBuilder
    private func content(_ size: CGSize) -> some View {
        let unit = min(size.height, size.width * 0.7)
        switch state.phase {
        case .ready:
            ready(unit: unit)
        case .playing:
            playing(size, unit: unit)
        case let .buzzed(player):
            VStack(spacing: unit * 0.05) {
                HStack(spacing: 16) {
                    PlayerAvatar(name: state.players[player].name, size: unit * 0.2)
                    Text("\(state.players[player].name) buzzed!")
                        .font(.system(size: unit * 0.12, weight: .black, design: .rounded))
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                }
                if isMine(player) {
                    SongChoices(options: state.options, answer: state.card) { track in
                        game.send(.answer(player: player, track: track?.id ?? -1))
                    }
                } else {
                    ProgressView("Answering…").controlSize(.large)
                }
            }
            .frame(maxHeight: .infinity)
            .rotationEffect(.degrees(sitsAcross(player) ? 180 : 0))
        case let .blind(player):
            if isMine(player) {
                GapPicker(timeline: state.players[player].timeline, cardWidth: unit * 0.3,
                          title: String(localized: "Nobody knew it. \(state.players[player].name), place it blind!"),
                          card: state.card) { slot in
                    game.send(.place(player: player, slot: slot))
                }
            } else {
                ProgressView("\(state.players[player].name) places it blind…").controlSize(.large)
            }
        case let .revealed(winner, points, blindCorrect):
            if let card = state.card {
                HStack(spacing: unit * 0.12) {
                    FlipCard(track: card, width: unit * 0.72)
                    VStack(alignment: .leading, spacing: unit * 0.06) {
                        result(winner: winner, points: points, blindCorrect: blindCorrect, unit: unit)
                        if state.winner != nil {
                            TableButton("Finish", systemImage: "trophy.fill", tint: .yellow) { withAnimation { showingWinner = true } }
                        } else if game.isHost {
                            TableButton("Next Song", systemImage: "forward.fill") { game.send(.next) }
                        }
                    }
                    .frame(maxWidth: unit * 1.1, alignment: .leading)
                }
            }
        }
    }

    private func ready(unit: CGFloat) -> some View {
        HStack(spacing: unit * 0.1) {
            ModeArt(mode: .party(.quickDraw), size: unit * 0.75)
            VStack(alignment: .leading, spacing: unit * 0.05) {
                Text("Quick Draw")
                    .font(.system(size: unit * 0.17, weight: .black, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                if game.me == nil {
                    Text("Lay the phone flat in the middle. Everyone gets a buzzer on their side.")
                }
                Text("Buzz early for more points. First to \(QuickDrawState.winningScore) wins.")
                    .foregroundStyle(.secondary)
                if game.isHost {
                    TableButton("Start", systemImage: "bolt.fill", tint: .orange) { game.send(.next) }
                } else {
                    ProgressView("Waiting for the host…")
                }
            }
            .font(.headline)
            .frame(maxWidth: unit * 1.2, alignment: .leading)
        }
    }

    @ViewBuilder
    private func result(winner: Int?, points: Int, blindCorrect: Bool?, unit: CGFloat) -> some View {
        let big = Font.system(size: unit * 0.2, weight: .black, design: .rounded)
        if let winner {
            HStack(spacing: 14) {
                PlayerAvatar(name: state.players[winner].name, size: unit * 0.2)
                Text(state.players[winner].name).font(.largeTitle.bold()).lineLimit(1).minimumScaleFactor(0.5)
            }
            Label("+\(points)", systemImage: "bolt.fill").font(big).foregroundStyle(.orange)
        } else if blindCorrect == true {
            Text("Placed right").font(.largeTitle.bold())
            Text("+\(points)").font(big).foregroundStyle(.green)
        } else {
            Label("Nobody scores", systemImage: "xmark.circle.fill").font(.largeTitle.bold()).foregroundStyle(.red)
        }
    }

    // MARK: - Playing

    @ViewBuilder
    private func playing(_ size: CGSize, unit: CGFloat) -> some View {
        if let me = game.me {
            VStack(spacing: 12) {
                middle(height: size.height * 0.36)
                buzzer(me)
            }
        } else {
            VStack(spacing: 10) {
                row(state.players.indices.filter(sitsAcross))
                middle(height: size.height * 0.28)
                row(state.players.indices.filter { !sitsAcross($0) })
            }
        }
    }

    private func row(_ players: [Int]) -> some View {
        HStack(spacing: 10) {
            ForEach(players, id: \.self) { player in
                buzzer(player).rotationEffect(.degrees(sitsAcross(player) ? 180 : 0))
            }
        }
    }

    private func buzzer(_ player: Int) -> some View {
        Buzzer(name: game.me == nil ? state.players[player].name : String(localized: "BUZZ"),
               points: state.players[player].points, isLocked: state.lockedOut.contains(player)) {
            game.send(.buzz(player: player))
        }
    }

    private func middle(height: CGFloat) -> some View {
        HStack(spacing: 20) {
            if game.me == nil {
                RoundButton(systemImage: "xmark", label: "Leave game", action: close)
            }
            MysteryCard(width: height * 0.85, isPlaying: game.music.isPlaying, track: state.card)
            MeltingPoints(points: QuickDrawState.points(stage: state.stage) * (state.wild == .doubleStars ? 2 : 1),
                          level: pointsLeft, size: height)
            VStack(alignment: .leading, spacing: 6) {
                Text("Snippet \(state.stage + 1) of 4 · \(Int(state.snippet)) s").font(.headline.monospacedDigit())
                HStack(spacing: 5) {
                    ForEach(0 ..< 4, id: \.self) { stage in
                        Capsule()
                            .fill(stage <= state.stage ? Color.orange : .white.opacity(0.2))
                            .frame(maxWidth: 44)
                            .frame(height: 8)
                    }
                }
                .accessibilityHidden(true)
                if let wild = state.wild {
                    Label(wild.title, systemImage: wild.systemImage).font(.subheadline.bold()).foregroundStyle(wild.tint)
                    Text(wild.quickDrawDetail).font(.caption).lineLimit(2)
                }
            }
            .minimumScaleFactor(0.7)
            .frame(maxWidth: 260, alignment: .leading)
        }
        .frame(height: height)
    }

    /// 1 at the start of the song, down a quarter with every snippet, evenly while it plays.
    private var pointsLeft: Double {
        let played = game.music.phase == .listening
            ? (game.music.elapsed - state.snippetStart) / (state.snippet - state.snippetStart) : 0
        return 1 - (Double(state.stage) + min(max(played, 0), 1)) / 4
    }
}

/// A big dome that fires when the finger lands, not when it lifts. Several can be held at once;
/// the first to reach the model wins.
private struct Buzzer: View {
    let name: String
    let points: Int
    let isLocked: Bool
    let press: () -> Void
    @GestureState private var isPressed = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 28, style: .continuous)
        VStack(spacing: 2) {
            HStack(spacing: 8) {
                Image(systemName: isLocked ? "lock.fill" : "bolt.fill")
                Text(name).lineLimit(1).minimumScaleFactor(0.4)
            }
            .font(.system(.title, design: .rounded, weight: .black))
            Text(isLocked ? "Out for this song" : "\(points) points")
                .font(.subheadline.bold())
                .opacity(0.75)
        }
        .foregroundStyle(isLocked ? Color.white.opacity(0.5) : .black)
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(isLocked ? AnyShapeStyle(.white.opacity(0.08)) : AnyShapeStyle(Color.orange.gradient), in: shape)
        .offset(y: isPressed || isLocked ? 0 : -8)
        // The rim the dome is pressed into.
        .background(isLocked ? Color.clear : Color(hex: 0x9A3412), in: shape)
        .padding(.top, 8)
        .contentShape(shape)
        .animation(.snappy(duration: 0.12), value: isPressed)
        .gesture(
            DragGesture(minimumDistance: 0)
                .updating($isPressed) { _, pressed, _ in pressed = true }
                .onChanged { if $0.translation == .zero { press() } },
            isEnabled: !isLocked
        )
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { if !isLocked { press() } }
    }
}

/// What a right answer is worth right now, melting out of its glass while the song plays.
private struct MeltingPoints: View {
    let points: Int
    let level: Double
    let size: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Circle().fill(.white.opacity(0.1))
            TimelineView(.animation(paused: reduceMotion)) { context in
                Melt(level: level, phase: reduceMotion ? 0 : context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 2) * .pi)
                    .fill(Color.orange.gradient)
            }
            .animation(.linear(duration: 0.2), value: level)
            .clipShape(Circle())
            VStack(spacing: -2) {
                Text("\(points)")
                    .font(.system(size: size * 0.5, weight: .black, design: .rounded))
                    .contentTransition(.numericText(countsDown: true))
                Text("points").font(.system(size: size * 0.13, weight: .bold))
            }
            .shadow(color: .black.opacity(0.5), radius: 3, y: 1)
        }
        .frame(width: size, height: size)
        .animation(.snappy, value: points)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Worth \(points) points")
    }
}

/// Liquid up to `level` with a wave on top.
private struct Melt: Shape {
    var level: Double
    let phase: Double

    var animatableData: Double {
        get { level }
        set { level = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let top = rect.maxY - rect.height * level
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        for step in 0 ... 24 {
            let x = Double(step) / 24
            path.addLine(to: CGPoint(x: rect.minX + rect.width * x, y: top + sin(x * 3 * .pi + phase) * rect.height * 0.03))
        }
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}
