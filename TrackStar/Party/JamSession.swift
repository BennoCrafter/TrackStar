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
        guard let next = deck.draw(played: &played, keep: timeline) else {
            phase = .over // every song is in the timeline
            return
        }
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
            TintedBackground(year: revealedYear ?? GameMode.party(.jamSession).year)
            VStack(spacing: 0) {
                header.zIndex(-1) // the light falls behind the cards and buttons
                GeometryReader { geometry in
                    content(geometry.size)
                        .frame(width: geometry.size.width, height: geometry.size.height)
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 8)
                .transition(.blurReplace)
                .id(jam.phase)
            }
        }
        .animation(.spring(response: 0.5, dampingFraction: 0.85), value: jam.phase)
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
            if jam.phase != .ready, jam.phase != .over {
                HStack(spacing: 8) {
                    PlayerAvatar(name: jam.players[jam.dj], size: 32)
                    Text("DJ: \(jam.players[jam.dj])").font(.headline).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                StageLights(lives: jam.lives)
                Text("Run \(jam.run) · Best \(jam.best)")
                    .font(.headline.monospacedDigit())
                    .contentTransition(.numericText())
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(maxWidth: .infinity, alignment: .trailing)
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
            difficulty(unit: unit)
        case .listening:
            HStack(spacing: unit * 0.14) {
                Button(action: jam.startPlacing) {
                    // The record sticks out of its sleeve.
                    VinylRecord(size: unit * 0.74, year: hint, isSpinning: jam.music.isPlaying)
                        .padding(.leading, unit * 0.4)
                        .overlay(alignment: .leading) {
                            MysteryCard(width: unit * 0.66, isPlaying: jam.music.isPlaying, track: jam.music.track, eraHint: hint)
                        }
                }
                .buttonStyle(PressableStyle())
                .accessibilityLabel("Place It")
                VStack(alignment: .leading, spacing: unit * 0.07) {
                    Text("\(jam.players[jam.dj]) is the DJ").font(titleFont).lineLimit(2).minimumScaleFactor(0.6)
                    HStack(spacing: 16) {
                        RoundButton(systemImage: jam.music.isPlaying ? "pause.fill" : "play.fill",
                                    label: jam.music.isPlaying ? "Pause" : "Play", action: jam.music.togglePlayback)
                        if jam.difficulty != .stadium {
                            RoundButton(systemImage: "gobackward", label: "Replay", action: jam.music.replay)
                        }
                    }
                    TableButton("Place It", systemImage: "rectangle.stack.badge.plus", action: jam.startPlacing)
                }
                .frame(maxWidth: 340, alignment: .leading)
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
                        FlipCard(track: card, width: unit * 0.42)
                        VStack(alignment: .leading, spacing: 10) {
                            Label(correct ? "Right!" : "Wrong spot: −1 life", systemImage: correct ? "checkmark.circle.fill" : "lightbulb.slash.fill")
                                .foregroundStyle(correct ? .green : .red)
                            if named {
                                Label("Named it: +1 life", systemImage: "lightbulb.fill").font(.title3.bold()).foregroundStyle(.yellow)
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
            HStack(spacing: unit * 0.12) {
                VinylRecord(size: unit * 0.85, year: jam.timeline.last?.year, isSpinning: jam.lives > 0)
                VStack(alignment: .leading, spacing: unit * 0.04) {
                    Text(jam.lives > 0 ? "You beat the deck!" : "The deck wins")
                        .font(.system(size: unit * 0.13, weight: .black, design: .rounded))
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                    Text("You built a run of \(jam.run) cards. Best: \(jam.best).").font(.title3).foregroundStyle(.secondary)
                    HStack(spacing: 16) {
                        TableButton("Play Again", systemImage: "arrow.clockwise", action: jam.playAgain)
                        TableButton("Finish", systemImage: "flag.checkered", tint: .white.opacity(0.6), action: close)
                    }
                }
            }
        }
    }

    // MARK: - Difficulty

    private func difficulty(unit: CGFloat) -> some View {
        VStack(spacing: unit * 0.05) {
            VStack(spacing: 2) {
                Text("How big is the stage?").font(.system(size: unit * 0.11, weight: .black, design: .rounded))
                Text("One timeline for everyone. Best run: \(jam.best)").font(.subheadline).foregroundStyle(.secondary)
            }
            HStack(spacing: 14) {
                ForEach(JamSessionModel.Difficulty.allCases) { level in
                    let isPicked = jam.difficulty == level
                    let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
                    Button {
                        withAnimation(.snappy) { jam.difficulty = level }
                    } label: {
                        VStack(spacing: 8) {
                            StageLights(lives: level.lives, count: level.lives, lamp: 18, beam: unit * 0.4)
                            Spacer(minLength: 0)
                            Text(level.title).font(.system(.title2, design: .rounded, weight: .black))
                            Text(level.detail)
                                .font(.footnote.weight(.medium))
                                .multilineTextAlignment(.center)
                                .lineLimit(3)
                                .minimumScaleFactor(0.7)
                        }
                        .padding(14)
                        .frame(maxWidth: 230)
                        .frame(height: unit * 0.5)
                        .background(PeriodGradient.gradient(for: [.chill: 1965, .gig: 1985, .stadium: 1960][level]), in: shape)
                        .clipShape(shape)
                        .overlay { shape.strokeBorder(.white, lineWidth: isPicked ? 4 : 0) }
                        .opacity(isPicked ? 1 : 0.55)
                        .scaleEffect(isPicked ? 1 : 0.94)
                    }
                    .buttonStyle(PressableStyle())
                    .accessibilityAddTraits(isPicked ? .isSelected : [])
                }
            }
            .sensoryFeedback(.selection, trigger: jam.difficulty)
            TableButton("Start", systemImage: "play.fill", action: jam.start)
        }
    }

    private var hint: Int? {
        jam.difficulty == .chill ? jam.card?.year : nil
    }
}

/// The lives: spotlights over the stage. Each one lost goes dark.
private struct StageLights: View {
    let lives: Int
    var count = JamSessionModel.maxLives
    var lamp: CGFloat = 24
    /// How far the light falls.
    var beam: CGFloat = 300

    var body: some View {
        HStack(spacing: lamp * 0.5) {
            ForEach(0 ..< count, id: \.self) { index in
                let isOn = index < lives
                UnevenRoundedRectangle(topLeadingRadius: lamp * 0.45, bottomLeadingRadius: lamp * 0.1,
                                       bottomTrailingRadius: lamp * 0.1, topTrailingRadius: lamp * 0.45)
                    .fill(isOn ? AnyShapeStyle(Color.yellow.gradient) : AnyShapeStyle(.white.opacity(0.18)))
                    .frame(width: lamp, height: lamp)
                    .background(alignment: .top) {
                        Beam()
                            .fill(LinearGradient(colors: [.yellow.opacity(0.35), .clear], startPoint: .top, endPoint: .bottom))
                            .frame(width: beam * 0.4, height: beam)
                            .offset(y: lamp)
                            .opacity(isOn ? 1 : 0)
                            .allowsHitTesting(false)
                    }
                    // Fanned out, the middle one straight down.
                    .rotationEffect(.degrees(Double(count - 1) / 2 * 9 - Double(index) * 9), anchor: .top)
            }
        }
        .animation(.easeOut(duration: 0.5), value: lives)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(lives) lives")
    }
}

/// A cone of light, narrow at the lamp.
private struct Beam: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.midX - rect.width * 0.08, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.midX + rect.width * 0.08, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
            path.closeSubpath()
        }
    }
}
