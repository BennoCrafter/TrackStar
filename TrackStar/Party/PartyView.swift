import SwiftUI

/// Classic without cards: setup, then the table.
struct PartyView: View {
    let close: () -> Void
    @State private var party: PartyModel?

    init(resume: Bool, close: @escaping () -> Void) {
        self.close = close
        _party = State(initialValue: resume ? PartyModel.resume() : nil)
    }

    var body: some View {
        if let party {
            PartyTableView(party: party, close: close)
        } else {
            PartySetupView(mode: .classic, start: { setup in
                party = try PartyModel.start(players: setup.players, datasetIDs: setup.datasetIDs)
                #if DEBUG
                    party.map(Demo.advance)
                #endif
            }, close: close)
        }
    }
}

/// Played in landscape. Everything scales with the screen, from iPhone to iPad.
struct PartyTableView: View {
    let party: PartyModel
    let close: () -> Void

    @State private var showingWinner = false
    /// The card bursting out big after a right placement.
    @State private var lootbox: Track?

    private var revealedYear: Int? {
        switch party.phase {
        case .revealed: party.card?.year
        case let .bought(_, card): card.year
        default: nil
        }
    }

    private var activePlayer: Int {
        switch party.phase {
        case let .challenging(turn): turn.challenger ?? party.game.turn
        default: party.game.turn
        }
    }

    var body: some View {
        ZStack {
            TintedBackground(year: revealedYear ?? GameMode.party(.classic).year)
            GeometryReader { geometry in
                content(geometry.size)
                    .frame(width: geometry.size.width, height: geometry.size.height)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 8)
            .transition(.blurReplace)
            .id(party.phase)
        }
        .animation(.spring(response: 0.5, dampingFraction: 0.85), value: party.phase)
        .safeAreaInset(edge: .top) {
            PlayerBar(chips: party.game.players.enumerated().map { index, player in
                .init(id: index, name: player.name,
                      detail: Text("\(player.score) · \(player.stars)\(Image(systemName: "star.fill"))"),
                      isActive: index == activePlayer)
            }, close: close)
        }
        .overlay(alignment: .bottom) {
            if let wild = party.game.wild, party.phase.showsWild {
                WildTrackBadge(wild: wild)
                    .padding(.bottom, 12)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .overlay {
            if let lootbox {
                LootboxReveal(track: lootbox)
                    .onTapGesture(perform: closeLootbox)
                    .transition(.opacity)
            }
        }
        .overlay {
            if showingWinner, let winner = party.winner {
                WinnerView(title: String(localized: "\(winner.name) wins!"),
                           subtitle: String(localized: "\(winner.score) cards won"),
                           players: party.game.players.map { .init(name: $0.name, score: $0.score) },
                           finish: close)
                    .transition(.opacity)
            }
        }
        .task(id: party.phase) {
            // A won card bursts out, then the table, or straight the party for the winning card.
            let won: Track? = switch party.phase {
            case let .revealed(turn) where party.card.map { party.game.players[turn.player].timeline.contains($0) } == true: party.card
            case let .bought(_, card): card
            default: nil
            }
            guard let won else { return }
            lootbox = won
            try? await Task.sleep(for: .seconds(3.5))
            closeLootbox()
        }
        .environment(\.albumOrder, party.albumOrder)
        .environment(\.trackNumbers, party.game.trackNumbers ?? [:])
        .sensoryFeedback(.impact(weight: .medium), trigger: party.phase)
        .partyTable(music: party.music) { party.draw() }
    }

    private func closeLootbox() {
        withAnimation(.easeOut(duration: 0.4)) {
            lootbox = nil
            showingWinner = party.winner != nil
        }
    }

    // MARK: - Phases

    @ViewBuilder
    private func content(_ size: CGSize) -> some View {
        // Card sizes from the height, which a timeline and the card above it share.
        let unit = min(size.height, size.width * 0.7)
        let titleFont: Font = unit > 450 ? .largeTitle.bold() : .title2.bold()
        switch party.phase {
        case .ready:
            ready(unit: unit)
        case let .listening(turn):
            VStack(spacing: 16) {
                Text("\(party.game.players[turn.player].name)'s song").font(titleFont)
                ListeningDeck(music: party.music, cardWidth: unit * 0.55, eraHint: hint(for: turn.player),
                              allowsReplay: party.game.wild != .deepCut, onCard: party.startPlacing)
                TableButton("Place It", systemImage: "rectangle.stack.badge.plus", action: party.startPlacing)
            }
        case let .placing(turn):
            GapPicker(timeline: party.game.players[turn.player].timeline, cardWidth: unit * 0.3,
                      title: String(localized: "\(party.game.players[turn.player].name), where does it go?"),
                      card: party.card, isPlaying: party.music.isPlaying, eraHint: hint(for: turn.player),
                      lockIn: party.place)
                .environment(\.hidesYears, party.game.wild == .blackout)
                .overlay(alignment: .topLeading) {
                    Button(action: party.keepListening) {
                        Image(systemName: "chevron.backward")
                            .font(.headline)
                            .frame(width: 44, height: 44)
                            .background(.white.opacity(0.15), in: Circle())
                    }
                    .buttonStyle(PressableStyle())
                    .accessibilityLabel("Back to the song")
                }
        case let .challenge(turn):
            challenge(turn, unit: unit, titleFont: titleFont)
        case let .challenging(turn):
            GapPicker(timeline: party.game.players[turn.player].timeline, cardWidth: unit * 0.3,
                      title: String(localized: "\(party.game.players[turn.challenger ?? 0].name), where does it really go?"),
                      card: party.card, isPlaying: party.music.isPlaying, taken: turn.slot,
                      lockIn: party.challenge(at:))
                .environment(\.hidesYears, party.game.wild == .blackout)
        case let .naming(turn, options):
            VStack(spacing: 16) {
                Text("\(party.game.players[turn.player].name), name it for a star").font(titleFont)
                Text("Say title and artist out loud, then tap your guess.")
                    .font(.headline)
                    .foregroundStyle(.secondary)
                SongChoices(options: options, answer: party.card, skip: "No idea, skip", picked: party.name)
            }
            .frame(maxHeight: .infinity)
        case let .revealed(turn):
            revealed(turn, unit: unit, titleFont: titleFont)
        case let .bought(player, card):
            VStack(spacing: 20) {
                Label("\(party.game.players[player].name) bought a card", systemImage: "star.circle.fill")
                    .font(titleFont)
                    .foregroundStyle(.yellow)
                TimelineRow(cards: party.game.players[player].timeline, cardWidth: unit * 0.3, placed: (card.id, true))
                TableButton("Continue", systemImage: "forward.fill", action: party.endTurn)
            }
        }
    }

    private func hint(for player: Int) -> Int? {
        party.game.players[player].isRookie ? party.card?.year : nil
    }

    private func ready(unit: CGFloat) -> some View {
        let player = party.current
        return VStack(spacing: 14) {
            HStack(spacing: 20) {
                PlayerAvatar(name: player.name, size: unit * 0.26)
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(player.name)'s turn")
                        .font(.system(size: unit * 0.16, weight: .black, design: .rounded))
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                    Text("Pass the phone. First to \(PartyModel.winningScore) cards wins.")
                        .font(.headline)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxHeight: .infinity)
            TimelineRow(cards: player.timeline, cardWidth: unit * 0.28)
            HStack(spacing: 16) {
                TableButton(party.game.played.count > party.game.players.count ? "Next Song" : "Start",
                            systemImage: "play.fill", action: party.draw)
                if player.stars >= PartyModel.cardPrice {
                    TableButton("Buy a Card · 3★", systemImage: "star.fill", tint: .yellow, action: party.buyCard)
                }
            }
        }
    }

    private func challenge(_ turn: ClassicTurn, unit: CGFloat, titleFont: Font) -> some View {
        let timeline = party.game.players[turn.player].timeline
        let challengers = party.game.players.indices.filter { party.canChallenge($0, in: turn) }
        return VStack(spacing: 10) {
            HStack(spacing: 20) {
                Countdown(seconds: PartyModel.challengeSeconds, done: party.noChallenge)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Challenge?").font(titleFont)
                    Text(party.game.wild == .freeChallenges ? "Free this round. Tap your name." : "Think it goes elsewhere? Spend a star.")
                        .font(.headline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
                Spacer(minLength: 0)
                Button("No Challenge", action: party.noChallenge)
                    .font(.headline)
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                    .tint(.white)
            }
            HStack(spacing: 12) {
                ForEach(challengers, id: \.self) { index in
                    Button { party.challenge(by: index) } label: {
                        VStack(spacing: 4) {
                            PlayerAvatar(name: party.game.players[index].name, size: unit * 0.12)
                            Text(party.game.players[index].name).font(.title3.bold()).lineLimit(1)
                            Text(String(repeating: "★", count: party.game.players[index].stars))
                                .font(.caption)
                                .foregroundStyle(.yellow)
                        }
                        .padding(.horizontal, 20)
                        .padding(.vertical, 8)
                        .frame(minWidth: 110)
                        .background(.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                    }
                    .buttonStyle(PressableStyle())
                }
            }
            .frame(maxHeight: .infinity)
            if let card = party.card, let slot = turn.slot {
                TimelineRow(cards: timeline.inserting(card, at: slot), cardWidth: unit * 0.27, hidden: card.id)
                    .environment(\.hidesYears, party.game.wild == .blackout)
            }
        }
    }

    @ViewBuilder
    private func revealed(_ turn: ClassicTurn, unit: CGFloat, titleFont: Font) -> some View {
        if let card = party.card {
            let player = party.game.players[turn.player]
            let kept = player.timeline.contains(card)
            let stolen = party.stealsCard(turn)
            VStack(spacing: 16) {
                HStack(spacing: 24) {
                    FlipCard(track: card, width: unit * 0.4)
                    VStack(alignment: .leading, spacing: 10) {
                        if kept {
                            Label("Right! \(player.name) keeps it", systemImage: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                        } else if stolen, let challenger = turn.challenger {
                            Label("Stolen by \(party.game.players[challenger].name)!", systemImage: "hand.raised.fill")
                                .foregroundStyle(.orange)
                        } else {
                            Label("Wrong spot, \(player.name)", systemImage: "xmark.circle.fill")
                                .foregroundStyle(.red)
                        }
                        if turn.namedRight == true {
                            Label(party.game.wild == .doubleStars ? "Named it: +2 stars" : "Named it: +1 star", systemImage: "star.fill")
                                .font(.title3.bold())
                                .foregroundStyle(.yellow)
                        }
                        if let winner = party.winner {
                            Label("\(winner.name) wins!", systemImage: "trophy.fill")
                                .font(.largeTitle.bold())
                                .foregroundStyle(.yellow)
                            TableButton("Finish", systemImage: "flag.checkered", action: close)
                        } else {
                            TableButton("Next Turn", systemImage: "forward.fill", action: party.endTurn)
                        }
                    }
                    .font(titleFont)
                    .frame(maxWidth: 480, alignment: .leading)
                }
                .frame(maxHeight: .infinity)
                if let slot = turn.slot {
                    // A wrong card is shown where it was put, then gone with the next turn.
                    TimelineRow(
                        cards: kept ? player.timeline : player.timeline.inserting(card, at: slot),
                        cardWidth: unit * 0.3,
                        placed: (card.id, kept)
                    )
                }
            }
        }
    }
}

private extension PartyModel.Phase {
    var showsWild: Bool {
        switch self {
        case .listening, .placing, .challenge, .challenging, .naming: true
        default: false
        }
    }
}
