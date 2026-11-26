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

    var snippet: TimeInterval {
        (wild == .introOnly ? Self.introSnippets : Self.snippets)[stage]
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
            guard new.winner == nil, let card = deck.draw(played: &played, keep: new.players.flatMap(\.timeline)) else { return }
            new.card = card
            new.options = deck.options(for: card, count: 4) ?? [card]
            new.stage = 0
            new.lockedOut = []
            new.wild = WildTrack.roll(from: WildTrack.quickDraw)
            new.round += 1
            new.phase = .playing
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
            try? await Task.sleep(for: .seconds(state.snippet - (stage > 0 ? QuickDrawState.snippets[stage - 1] : 0) + QuickDrawState.pause))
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

/// One phone for all: everyone's buzzer on screen. Online: just yours.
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

    private func isMine(_ player: Int) -> Bool {
        game.me == nil || game.me == player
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
            .id(state.phase)
        }
        .animation(.spring(response: 0.45, dampingFraction: 0.85), value: state.phase)
        .safeAreaInset(edge: .top) {
            PlayerBar(chips: state.players.indices.map { index in
                .init(id: index, name: state.players[index].name + (game.me == index ? " (You)" : ""),
                      detail: Text("\(state.players[index].points)"), isActive: activePlayer == index)
            }, close: close)
        }
        .overlay(alignment: .bottom) {
            if let wild = state.wild, state.phase == .playing {
                WildTrackBadge(wild: wild, quickDraw: true).padding(.bottom, 12)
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
        .partyTable(music: game.music) { game.send(.next) }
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
            VStack(spacing: 20) {
                Text("Quick Draw").font(.system(size: 52, weight: .black, design: .rounded))
                Text("Buzz early for more points. First to \(QuickDrawState.winningScore) wins.").font(.title3).foregroundStyle(.secondary)
                if game.isHost {
                    TableButton("Start", systemImage: "bolt.fill", tint: .orange) { game.send(.next) }
                } else {
                    ProgressView("Waiting for the host…")
                }
            }
        case .playing:
            playing(unit: unit)
        case let .buzzed(player):
            VStack(spacing: 16) {
                Label("\(state.players[player].name) buzzed!", systemImage: "bolt.fill")
                    .font(.largeTitle.bold())
                    .foregroundStyle(.orange)
                if isMine(player) {
                    SongChoices(options: state.options, answer: state.card) { track in
                        game.send(.answer(player: player, track: track?.id ?? -1))
                    }
                } else {
                    ProgressView("Answering…").controlSize(.large)
                }
            }
            .frame(maxHeight: .infinity)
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
                HStack(spacing: 32) {
                    FlipCard(track: card, width: unit * 0.6)
                    VStack(alignment: .leading, spacing: 12) {
                        if let winner {
                            Label("\(state.players[winner].name) +\(points)", systemImage: "bolt.fill").foregroundStyle(.orange)
                        } else if blindCorrect == true {
                            Label("Placed right: +1", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                        } else {
                            Label("Nobody scores", systemImage: "xmark.circle.fill").foregroundStyle(.red)
                        }
                        if state.winner != nil {
                            TableButton("Finish", systemImage: "trophy.fill") { withAnimation { showingWinner = true } }
                        } else if game.isHost {
                            TableButton("Next Song", systemImage: "forward.fill") { game.send(.next) }
                        }
                    }
                    .font(.largeTitle.bold())
                    .frame(maxWidth: 460, alignment: .leading)
                }
            }
        }
    }

    private func playing(unit: CGFloat) -> some View {
        VStack(spacing: 16) {
            HStack(spacing: 24) {
                MysteryCard(width: unit * 0.38, isPlaying: game.music.isPlaying, track: state.card)
                VStack(alignment: .leading, spacing: 8) {
                    Text("Snippet \(state.stage + 1) of 4 · \(Int(state.snippet)) s").font(.title2.bold())
                    Text("Worth \(QuickDrawState.points(stage: state.stage) * (state.wild == .doubleStars ? 2 : 1)) points")
                        .font(.title3)
                        .foregroundStyle(.orange)
                    HStack(spacing: 6) {
                        ForEach(0 ..< 4, id: \.self) { stage in
                            Capsule()
                                .fill(stage <= state.stage ? Color.orange : .white.opacity(0.2))
                                .frame(width: 44, height: 8)
                        }
                    }
                }
            }
            .frame(maxHeight: .infinity)
            let buzzers = state.players.indices.filter(isMine)
            HStack(spacing: 12) {
                ForEach(buzzers, id: \.self) { index in
                    let locked = state.lockedOut.contains(index)
                    Button { game.send(.buzz(player: index)) } label: {
                        VStack(spacing: 4) {
                            Image(systemName: locked ? "lock.fill" : "bolt.fill").font(.title2)
                            Text(game.me == nil ? state.players[index].name : String(localized: "BUZZ"))
                                .font(.title3.bold())
                                .lineLimit(1)
                                .minimumScaleFactor(0.5)
                        }
                        .foregroundStyle(locked ? .white.opacity(0.4) : .black)
                        .frame(maxWidth: .infinity)
                        .frame(height: buzzers.count == 1 ? unit * 0.35 : unit * 0.22)
                        .background(locked ? AnyShapeStyle(.white.opacity(0.1)) : AnyShapeStyle(Color.orange.gradient),
                                    in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(locked)
                }
            }
        }
    }
}
