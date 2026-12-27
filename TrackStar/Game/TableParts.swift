import SwiftUI

/// A player's cards by year, laid out like a deck on a table: side by side while they fit,
/// fanned and overlapping when there are many, using the whole width. While the card is dragged
/// over them, they squeeze together and part where it would go.
struct TimelineRow: View {
    let cards: [Track]
    let cardWidth: CGFloat
    var target: Int?
    /// Set while placing.
    var onPlace: ((Int) -> Void)?
    /// The card just placed, flipped open and marked right or wrong.
    var placed: (id: Track.ID, correct: Bool)?
    /// Shown face down: the song being challenged.
    var hidden: Track.ID?

    private static let spacing: CGFloat = 12

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let layout = Self.layout(count: cards.count, width: width, cardWidth: cardWidth,
                                     open: onPlace == nil ? nil : target, reservesRoom: onPlace != nil && target != nil)
            ZStack(alignment: .topLeading) {
                if let hole = layout.hole {
                    RoundedRectangle(cornerRadius: cardWidth * 0.12, style: .continuous)
                        .strokeBorder(style: StrokeStyle(lineWidth: 3, dash: [8]))
                        .foregroundStyle(.white.opacity(0.8))
                        .frame(width: cardWidth, height: cardWidth)
                        .position(x: hole, y: Self.fanY(hole, width: width, cardWidth: cardWidth))
                        .transition(.opacity)
                }
                ForEach(Array(cards.enumerated()), id: \.element.id) { index, card in
                    let x = layout.cards[index]
                    cardView(card)
                        .shadow(color: .black.opacity(0.4), radius: 8, x: -3, y: 2)
                        .rotationEffect(Self.tilt(x, width: width))
                        .position(x: x, y: Self.fanY(x, width: width, cardWidth: cardWidth))
                        .zIndex(placed?.id == card.id ? 1 : 0)
                }
            }
            .animation(.spring(response: 0.3, dampingFraction: 0.8), value: target)
        }
        .frame(height: cardWidth * 1.1)
        .accessibilityElement(children: .contain)
        .accessibilityActions {
            if let onPlace {
                ForEach(0 ... cards.count, id: \.self) { slot in
                    Button(slot == 0 ? "Place before \(cards[0].title)" : "Place after \(cards[slot - 1].title)") { onPlace(slot) }
                }
            }
        }
    }

    @ViewBuilder
    private func cardView(_ card: Track) -> some View {
        if hidden == card.id {
            MysteryCard(width: cardWidth)
        } else if let placed, placed.id == card.id {
            FlipCard(track: card, width: cardWidth)
                .overlay {
                    RoundedRectangle(cornerRadius: cardWidth * 0.12, style: .continuous)
                        .strokeBorder(placed.correct ? .green : .red, lineWidth: 4)
                }
        } else {
            MiniCard(track: card, width: cardWidth)
        }
    }

    /// The outer cards sit a little lower, like a fanned hand.
    static func fanY(_ x: CGFloat, width: CGFloat, cardWidth: CGFloat) -> CGFloat {
        let fromCenter = (x - width / 2) / (width / 2)
        return cardWidth / 2 + fromCenter * fromCenter * cardWidth * 0.08
    }

    static func tilt(_ x: CGFloat, width: CGFloat) -> Angle {
        .degrees(width > 0 ? (x - width / 2) / width * 10 : 0)
    }

    /// Card centers and the center of the opened gap. `open`: the gap the dragged card is over.
    /// `reservesRoom`: squeezes the deck so the opened gap never pushes cards off screen.
    static func layout(count: Int, width: CGFloat, cardWidth w: CGFloat, open: Int?, reservesRoom: Bool) -> (cards: [CGFloat], hole: CGFloat?) {
        let s = spacing
        var step: CGFloat = 0
        if count > 1 {
            let fit = reservesRoom
                ? (count > 2 ? (width - 3 * w - 2 * s) / CGFloat(count - 2) : w + s)
                : (width - w) / CGFloat(count - 1)
            step = max(min(w + s, fit), 10)
        }
        let total = w + step * CGFloat(count - 1)
        var xs = (0 ..< count).map { (width - total) / 2 + w / 2 + step * CGFloat($0) }
        guard let open, count > 0 else { return (xs, nil) }
        // In the middle, neighbors end up a card and two spacings apart, however tight the deck.
        // At an end, the deck only moves over by half a card.
        let shift = open == 0 || open == count ? (w + s) / 2 : (2 * w + 2 * s - step) / 2
        for i in xs.indices {
            xs[i] += i < open ? -shift : shift
        }
        let hole = open == 0 ? xs[0] - w - s
            : open == count ? xs[count - 1] + w + s
            : (xs[open - 1] + xs[open]) / 2
        return (xs, hole)
    }
}

extension EnvironmentValues {
    /// Artist packs: each album's place in the discography. Cards show and are placed by album.
    @Entry var albumOrder: [String: Int]?
    /// Card number → track number on its album.
    @Entry var trackNumbers: [Int: Int] = [:]
    /// Blackout: the timeline's cards show no year.
    @Entry var hidesYears = false
}

/// A song card in the timeline: artist, year, title on its period's gradient.
/// In an artist pack: year, album, title, and dots for where the album is in the discography, in a color per album.
struct MiniCard: View {
    let track: Track
    let width: CGFloat
    @Environment(\.albumOrder) private var albumOrder
    @Environment(\.trackNumbers) private var trackNumbers
    @Environment(\.hidesYears) private var hidesYears

    private var byAlbum: Bool {
        albumOrder != nil
    }

    private var albumIndex: Int? {
        track.album.flatMap { albumOrder?[$0] }
    }

    /// "1963 · Track 2"; the track number once the music service found the song on this album.
    private var albumDetail: String {
        [track.year.map(String.init), trackNumbers[track.number].map { String(localized: "Track \($0)") }]
            .compactMap { $0 }
            .joined(separator: " · ")
    }

    /// A period's colors per album: the first album gets the 1950s', the next the late 50s' and so on.
    private var colorYear: Int? {
        albumIndex.map { 1950 + $0 * 5 } ?? track.year
    }

    var body: some View {
        VStack(spacing: width * 0.04) {
            Text(byAlbum ? albumDetail : track.artist)
                .font(.system(size: width * 0.1, weight: .semibold))
                .lineLimit(2)
            Spacer(minLength: 0)
            if byAlbum {
                Text(track.album ?? "?")
                    .font(.system(size: width * 0.15, weight: .black, design: .rounded))
                    .lineLimit(3)
            } else {
                Text(hidesYears ? "?" : track.year.map(String.init) ?? "?")
                    .font(.system(size: width * 0.3, weight: .black, design: .rounded))
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            Text(track.title)
                .font(.system(size: width * 0.1, weight: .bold))
                .lineLimit(2)
            if let albumOrder, let albumIndex {
                // Shrinks to fit 15+ albums in the card.
                let dot = width * min(0.045, 0.55 / CGFloat(albumOrder.count))
                HStack(spacing: dot / 2) {
                    ForEach(0 ..< albumOrder.count, id: \.self) { index in
                        Circle()
                            .fill(.white.opacity(index == albumIndex ? 1 : 0.3))
                            .frame(width: dot)
                    }
                }
                .accessibilityLabel("Album \(albumIndex + 1) of \(albumOrder.count)")
            }
        }
        .minimumScaleFactor(0.6)
        .multilineTextAlignment(.center)
        .foregroundStyle(.white)
        .padding(width * 0.08)
        .frame(width: width, height: width)
        .background(PeriodGradient.gradient(for: hidesYears ? nil : colorYear), in: RoundedRectangle(cornerRadius: width * 0.12, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// The face-down card of the song that's playing.
struct MysteryCard: View {
    let width: CGFloat
    var isPlaying = false
    /// Shown in developer mode.
    var track: Track?
    /// Rookies: the song's year, shown as its era's colors.
    var eraHint: Int?
    @AppStorage(SettingsKey.devMode) private var devMode = false

    private var showsAnswer: Bool {
        #if DEBUG
            devMode && Demo.step == nil
        #else
            devMode
        #endif
    }

    private var background: LinearGradient {
        if let eraHint {
            return PeriodGradient.gradient(for: eraHint)
        }
        // Opaque and not the tint: the card lies on others, in games with their own color.
        return LinearGradient(colors: [Color(hex: 0xFFB020), Color(hex: 0xD9730D)], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    var body: some View {
        Image(systemName: "questionmark")
            .font(.system(size: width * 0.45, weight: .black))
            .foregroundStyle(.white)
            .frame(width: width, height: width)
            .background(background, in: RoundedRectangle(cornerRadius: width * 0.12, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: width * 0.12, style: .continuous)
                    .strokeBorder(.white.opacity(0.3), lineWidth: 1)
            }
            .overlay(alignment: .bottom) {
                if showsAnswer, let track {
                    Text("\(track.artist) – \(track.title) · \(track.year.map(String.init) ?? "?")")
                        .font(.system(size: max(10, width * 0.06), weight: .semibold))
                        .multilineTextAlignment(.center)
                        .lineLimit(3)
                        .minimumScaleFactor(0.6)
                        .foregroundStyle(.white.opacity(0.9))
                        .padding(width * 0.06)
                } else {
                    Image(systemName: "waveform")
                        .font(.system(size: width * 0.12, weight: .semibold))
                        .symbolEffect(.variableColor.iterative.dimInactiveLayers, isActive: isPlaying)
                        .foregroundStyle(.white.opacity(0.8))
                        .padding(width * 0.08)
                }
            }
            .shadow(color: .black.opacity(0.4), radius: width * 0.08, y: width * 0.05)
            .overlay(alignment: .topTrailing) {
                if eraHint != nil {
                    Image(systemName: "lightbulb.fill")
                        .font(.system(size: max(10, width * 0.08)))
                        .foregroundStyle(.yellow)
                        .padding(width * 0.07)
                        .accessibilityLabel("Rookie hint: the era's color")
                }
            }
    }
}

/// Turns from the question mark to the song as soon as it appears.
struct FlipCard: View {
    let track: Track
    let width: CGFloat
    @State private var isFlipped = false

    var body: some View {
        ZStack {
            MiniCard(track: track, width: width)
                .rotation3DEffect(.degrees(isFlipped ? 0 : -180), axis: (0, 1, 0))
                .opacity(isFlipped ? 1 : 0)
            MysteryCard(width: width)
                .rotation3DEffect(.degrees(isFlipped ? 180 : 0), axis: (0, 1, 0))
                .opacity(isFlipped ? 0 : 1)
        }
        .onAppear {
            withAnimation(.spring(response: 0.7, dampingFraction: 0.8).delay(0.3)) { isFlipped = true }
        }
    }
}

extension Array {
    func inserting(_ element: Element, at index: Int) -> Self {
        var copy = self
        copy.insert(element, at: index)
        return copy
    }
}

/// A right card bursts out like a loot box: light rays in its period color, a spin from face down to the song, big.
struct LootboxReveal: View {
    let track: Track

    @State private var isOpen = false
    @State private var raysTurn = false

    private var glow: Color {
        PeriodGradient.colors(for: track.year).0
    }

    var body: some View {
        GeometryReader { geometry in
            let width = min(geometry.size.width, geometry.size.height) * 0.6
            ZStack {
                Color.black.opacity(0.7)
                AngularGradient(colors: Array(repeating: [glow.opacity(0.7), .clear], count: 8).flatMap { $0 }, center: .center)
                    .frame(width: width * 3, height: width * 3)
                    .mask(RadialGradient(colors: [.white, .clear], center: .center, startRadius: 0, endRadius: width * 1.5))
                    .rotationEffect(.degrees(raysTurn ? 360 : 0))
                    .scaleEffect(isOpen ? 1 : 0.2)
                    .opacity(isOpen ? 1 : 0)
                SpinningCard(track: track, width: width, angle: isOpen ? 0 : -720)
                    .scaleEffect(isOpen ? 1 : 0.1)
                    .shadow(color: glow.opacity(0.8), radius: isOpen ? 40 : 0)
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
        .ignoresSafeArea()
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(track.title) by \(track.artist), \(track.year.map(String.init) ?? "")")
        .onAppear {
            withAnimation(.spring(response: 2.2, dampingFraction: 0.85)) { isOpen = true }
            withAnimation(.linear(duration: 12).repeatForever(autoreverses: false)) { raysTurn = true }
        }
    }
}

/// Face down while its back points at the viewer, the song once it turns around.
private struct SpinningCard: View, Animatable {
    let track: Track
    let width: CGFloat
    var angle: Double

    nonisolated var animatableData: Double {
        get { angle }
        set { angle = newValue }
    }

    var body: some View {
        Group {
            if cos(angle * .pi / 180) >= 0 {
                MiniCard(track: track, width: width)
            } else {
                MysteryCard(width: width).scaleEffect(x: -1) // unmirror the back
            }
        }
        .rotation3DEffect(.degrees(angle), axis: (0, 1, 0), perspective: 0.4)
    }
}

/// Picks a gap in a timeline: drag the card there, tap the row, or use the arrows. The card stays in
/// its gap and can be picked up again; nothing is placed until "Lock In".
struct GapPicker: View {
    let timeline: [Track]
    let cardWidth: CGFloat
    let title: String
    var card: Track?
    var isPlaying = false
    var eraHint: Int?
    /// A gap someone else already picked.
    var taken: Int?
    let lockIn: (Int) -> Void

    @State private var selection: Int?
    /// Where the card was picked up, and how far it's been dragged since.
    @State private var dragStart: CGPoint?
    @State private var dragOffset: CGSize = .zero
    @State private var timelineFrame: CGRect = .zero
    /// The card's spot before it's in a gap.
    @State private var home: CGPoint = .zero
    @Environment(\.hidesYears) private var hidesYears
    @Environment(\.albumOrder) private var albumOrder

    private static let space = "gapPicker"
    private static let homeScale: CGFloat = 1.25

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 24) {
                if selection == nil {
                    Color.clear
                        .frame(width: cardWidth * Self.homeScale, height: cardWidth * Self.homeScale)
                        .onGeometryChange(for: CGPoint.self) {
                            let frame = $0.frame(in: .named(Self.space))
                            return CGPoint(x: frame.midX, y: frame.midY)
                        } action: { home = $0 }
                }
                VStack(alignment: selection == nil ? .leading : .center, spacing: 10) {
                    Text(title).font(.title2.bold()).lineLimit(2).minimumScaleFactor(0.6)
                    Text(gapLabel)
                        .font(.headline)
                        .foregroundStyle(selection == taken && taken != nil ? .orange : .secondary)
                        .contentTransition(.numericText())
                    HStack(spacing: 12) {
                        nudge("chevron.left", label: "Earlier", by: -1)
                        Button("Lock In", systemImage: "lock.fill") { selection.map(lockIn) }
                            .buttonStyle(StageButtonStyle())
                            .disabled(selection == nil || selection == taken || dragStart != nil)
                        nudge("chevron.right", label: "Later", by: 1)
                    }
                }
                .frame(maxWidth: 460, alignment: selection == nil ? .leading : .center)
            }
            .frame(maxHeight: .infinity)
            TimelineRow(cards: timeline, cardWidth: cardWidth, target: selection, onPlace: { pick($0) })
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.space)) } action: { timelineFrame = $0 }
                .contentShape(Rectangle())
                .onTapGesture(coordinateSpace: .named(Self.space)) { point in
                    if let slot = slot(at: point, open: selection, loose: true) {
                        pick(slot)
                    }
                }
        }
        .frame(maxWidth: .infinity)
        .overlay { floatingCard }
        .coordinateSpace(.named(Self.space))
        .sensoryFeedback(.selection, trigger: selection)
        .sensoryFeedback(.impact(weight: .medium), trigger: dragStart == nil)
    }

    /// One card for all of it: at its spot, under the finger, or in the gap.
    private var floatingCard: some View {
        let isLarge = selection == nil && dragStart == nil
        let rest = restingPoint
        return MysteryCard(width: cardWidth, isPlaying: isPlaying, track: card, eraHint: eraHint)
            .scaleEffect(isLarge ? Self.homeScale : dragStart == nil ? 1 : 1.08)
            .rotationEffect(selection == nil || dragStart != nil ? .zero : TimelineRow.tilt(rest.x - timelineFrame.minX, width: timelineFrame.width))
            .gesture(drag)
            .accessibilityHint("Drag into a gap in the timeline.")
            .position(dragStart.map { CGPoint(x: $0.x + dragOffset.width, y: $0.y + dragOffset.height) } ?? rest)
            .opacity(home == .zero ? 0 : 1)
            .animation(dragStart == nil ? .spring(response: 0.35, dampingFraction: 0.8) : nil, value: rest)
    }

    private var restingPoint: CGPoint {
        guard let selection else { return home }
        let hole = TimelineRow.layout(count: timeline.count, width: timelineFrame.width, cardWidth: cardWidth,
                                      open: selection, reservesRoom: true).hole ?? timelineFrame.width / 2
        return CGPoint(x: timelineFrame.minX + hole,
                       y: timelineFrame.minY + TimelineRow.fanY(hole, width: timelineFrame.width, cardWidth: cardWidth))
    }

    private func pick(_ slot: Int) {
        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { selection = slot }
    }

    private var gapLabel: String {
        guard let selection else { return String(localized: "Tap a gap, or drag the card there.") }
        if selection == taken {
            return String(localized: "Already taken. Pick another gap.")
        }
        if hidesYears {
            return String(localized: "Gap \(selection + 1) of \(timeline.count + 1)")
        }
        let before = selection > 0 ? label(timeline[selection - 1]) : nil
        let after = selection < timeline.count ? label(timeline[selection]) : nil
        switch (before, after) {
        case let (before?, after?): return String(localized: "Between \(before) and \(after)")
        case let (before?, nil): return String(localized: "After \(before)")
        case let (nil, after?): return String(localized: "Before \(after)")
        case (nil, nil): return String(localized: "The first card")
        }
    }

    private func label(_ track: Track) -> String {
        albumOrder == nil ? track.year.map(String.init) ?? "?" : track.album ?? "?"
    }

    private func nudge(_ systemImage: String, label: LocalizedStringKey, by step: Int) -> some View {
        Button {
            pick(min(max((selection ?? (step > 0 ? -1 : timeline.count + 1)) + step, 0), timeline.count))
        } label: {
            Image(systemName: systemImage)
                .font(.title3.weight(.bold))
                .frame(width: 48, height: 48)
                .background(.white.opacity(0.15), in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    /// The gap below the card opens while it moves; letting go leaves it in the last gap it was over.
    private var drag: some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .named(Self.space))
            .onChanged { value in
                let start = dragStart ?? restingPoint
                dragStart = start
                dragOffset = value.translation
                let center = CGPoint(x: start.x + value.translation.width, y: start.y + value.translation.height)
                if let slot = slot(at: center, open: nil, loose: false), slot != selection {
                    pick(slot)
                }
            }
            .onEnded { _ in
                withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                    dragStart = nil
                    dragOffset = .zero
                }
            }
    }

    /// While dragging, from the closed deck so the opening gap doesn't move what's under the finger.
    /// A tap goes by the deck as it's shown.
    private func slot(at point: CGPoint, open: Int?, loose: Bool) -> Int? {
        guard timelineFrame.insetBy(dx: 0, dy: -timelineFrame.height * (loose ? 0.2 : 0.5)).contains(point) else { return nil }
        let x = point.x - timelineFrame.minX
        let layout = TimelineRow.layout(count: timeline.count, width: timelineFrame.width, cardWidth: cardWidth,
                                        open: open, reservesRoom: open != nil)
        return layout.cards.filter { $0 < x }.count
    }
}

/// The white capsule button of the table.
struct TableButton: View {
    let title: LocalizedStringKey
    let systemImage: String
    var tint: Color = .white
    let action: () -> Void

    init(_ title: LocalizedStringKey, systemImage: String, tint: Color = .white, action: @escaping () -> Void) {
        self.title = title
        self.systemImage = systemImage
        self.tint = tint
        self.action = action
    }

    var body: some View {
        Button(title, systemImage: systemImage, action: action)
            .buttonStyle(StageButtonStyle(tint: tint))
    }
}

struct RoundButton: View {
    let systemImage: String
    let label: LocalizedStringKey
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.title2.weight(.semibold))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 64, height: 64)
                .background(.white.opacity(0.15), in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// The song playing: replay, the face-down card, play/pause.
struct ListeningDeck: View {
    let music: GameModel
    let cardWidth: CGFloat
    var eraHint: Int?
    var allowsReplay = true
    var onCard: (() -> Void)?

    var body: some View {
        HStack(spacing: 40) {
            RoundButton(systemImage: "gobackward", label: "Replay", action: music.replay)
                .opacity(allowsReplay ? 1 : 0.25)
                .disabled(!allowsReplay)
            Button { onCard?() } label: {
                MysteryCard(width: cardWidth, isPlaying: music.isPlaying, track: music.track, eraHint: eraHint)
            }
            .buttonStyle(.plain)
            .allowsHitTesting(onCard != nil) // not disabled: that would grey out the card
            RoundButton(systemImage: music.isPlaying ? "pause.fill" : "play.fill",
                        label: music.isPlaying ? "Pause" : "Play",
                        action: music.togglePlayback)
        }
    }
}

/// A ring running down from `seconds`, then `done`.
struct Countdown: View {
    let seconds: Int
    let done: () -> Void
    @State private var progress = 1.0
    @State private var left: Int

    init(seconds: Int, done: @escaping () -> Void) {
        self.seconds = seconds
        self.done = done
        _left = State(initialValue: seconds)
    }

    var body: some View {
        ZStack {
            Circle().stroke(.white.opacity(0.15), lineWidth: 6)
            Circle()
                .trim(from: 0, to: progress)
                .stroke(left <= 2 ? Color.red : .orange, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Text("\(left)")
                .font(.system(size: 26, weight: .black, design: .rounded))
                .monospacedDigit()
                .contentTransition(.numericText(countsDown: true))
        }
        .frame(width: 60, height: 60)
        .sensoryFeedback(.impact(weight: .light), trigger: left)
        .task {
            withAnimation(.linear(duration: Double(seconds))) { progress = 0 }
            while left > 0 {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
                withAnimation { left -= 1 }
            }
            done()
        }
    }
}

/// Names and scores along the top of the table, with a way out.
struct PlayerBar: View {
    struct Chip: Identifiable {
        var id: Int
        var name: String
        var detail: Text
        var isActive = false
    }

    let chips: [Chip]
    let close: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Button(action: close) {
                Image(systemName: "xmark")
                    .font(.headline)
                    .frame(width: 36, height: 36)
                    .background(.white.opacity(0.15), in: Circle())
            }
            .accessibilityLabel("Leave game")
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(chips) { chip in
                            HStack(spacing: 6) {
                                PlayerAvatar(name: chip.name, size: 28)
                                Text(chip.name).lineLimit(1)
                                chip.detail
                                    .monospacedDigit()
                                    .contentTransition(.numericText())
                                    .fontWeight(.black)
                            }
                            .font(.footnote.weight(.semibold))
                            .padding(.leading, 4)
                            .padding(.trailing, 12)
                            .padding(.vertical, 4)
                            .foregroundStyle(chip.isActive ? .black : .white)
                            .background(chip.isActive ? .white : .white.opacity(0.12), in: Capsule())
                            .accessibilityElement(children: .combine)
                            .accessibilityAddTraits(chip.isActive ? .isSelected : [])
                            .id(chip.id)
                        }
                    }
                }
                .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
                // Fades out instead of a hard cut where more players follow.
                .mask(LinearGradient(stops: [.init(color: .black, location: 0.95), .init(color: .clear, location: 1)], startPoint: .leading, endPoint: .trailing))
                .onChange(of: chips.first(where: \.isActive)?.id) { _, active in
                    withAnimation { proxy.scrollTo(active, anchor: .center) }
                }
            }
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 24)
        .padding(.top, 8)
    }
}

extension View {
    /// What every mode without cards does: landscape, the music's problems as alerts, and leaving stops the song.
    func partyTable(music: GameModel, landscape: Bool = true, onNotFound: @escaping () -> Void) -> some View {
        modifier(PartyTable(music: music, landscape: landscape, onNotFound: onNotFound))
    }
}

private struct PartyTable: ViewModifier {
    let music: GameModel
    let landscape: Bool
    let onNotFound: () -> Void

    func body(content: Content) -> some View {
        content
            .foregroundStyle(.white)
            .onAppear {
                if landscape {
                    AppDelegate.lockLandscape(true)
                }
            }
            .onDisappear {
                if landscape {
                    AppDelegate.lockLandscape(false)
                }
                music.next()
            }
            .musicProblems(music, onNotFound: onNotFound)
    }
}

/// Four songs to pick the one playing from; a tick or a cross right away, then `picked`.
struct SongChoices: View {
    let options: [Track]
    let answer: Track?
    var skip: LocalizedStringKey?
    let picked: (Track?) -> Void
    @State private var chosen: Track?

    var body: some View {
        VStack(spacing: 10) {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                ForEach(options) { option in
                    choice(option)
                }
            }
            .frame(maxWidth: 900)
            if let skip {
                Button(skip) { picked(nil) }
                    .font(.headline)
                    .foregroundStyle(.secondary)
                    .padding(.top, 4)
                    .disabled(chosen != nil)
            }
        }
        .sensoryFeedback(trigger: chosen) { _, chosen in
            chosen.map { $0.id == answer?.id ? .success : .error }
        }
    }

    private func choice(_ option: Track) -> some View {
        let isPicked = chosen?.id == option.id
        let isRight = option.id == answer?.id
        let fill: Color = chosen == nil ? .white.opacity(0.15)
            : isRight ? .green.opacity(0.45) : isPicked ? .red.opacity(0.45) : .white.opacity(0.06)
        return Button {
            guard chosen == nil else { return }
            withAnimation(.spring(response: 0.3)) { chosen = option }
            Task {
                try? await Task.sleep(for: .seconds(0.9))
                picked(option)
            }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: chosen == nil || !(isPicked || isRight) ? "music.note" : isRight ? "checkmark.circle.fill" : "xmark.circle.fill")
                    .font(.title2)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 32)
                VStack(alignment: .leading, spacing: 2) {
                    Text(option.title).font(.headline)
                    Text(option.artist).font(.subheadline).foregroundStyle(.secondary)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity)
            .background(fill, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}
