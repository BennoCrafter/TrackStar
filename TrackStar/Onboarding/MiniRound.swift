import SwiftUI

/// One round to try: drag the song into a timeline of two cards, lock it in, see if it's right.
/// Made-up tracks, no database and no music.
struct MiniRound: View {
    private static let timeline = [
        Track(id: -1, datasetID: "", number: 1, title: "Bohemian Rhapsody", artist: "Queen", year: 1975),
        Track(id: -2, datasetID: "", number: 2, title: "Wonderwall", artist: "Oasis", year: 1995),
    ]
    private static let song = Track(id: -3, datasetID: "", number: 3, title: "Like a Prayer", artist: "Madonna", year: 1989)
    private static let labels: [LocalizedStringKey] = ["Before 1975", "Between 1975 and 1995", "After 1995"]
    private static let space = "miniRound"

    /// The gap the card is over or lies in.
    @State private var slot: Int?
    @State private var dragLocation: CGPoint?
    /// Nil until locked in.
    @State private var isRight: Bool?
    @State private var confetti = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 20) {
            GeometryReader { geometry in
                table(Layout(width: geometry.size.width, open: slot))
            }
            .frame(height: Layout.height)
            .coordinateSpace(.named(Self.space))

            feedback
                .font(.headline)
                .multilineTextAlignment(.center)
                .frame(minHeight: 44)

            if isRight == false {
                Button("Try Again", systemImage: "arrow.counterclockwise") {
                    animate { slot = nil; isRight = nil }
                }
                .buttonStyle(StageButtonStyle())
            } else {
                Button("Lock In", systemImage: "lock.fill", action: lockIn)
                    .buttonStyle(StageButtonStyle(tint: .yellow))
                    .disabled(slot == nil || dragLocation != nil)
                    .opacity(isRight == true ? 0 : 1)
                    .accessibilityHidden(isRight == true)
            }
        }
        .sensoryFeedback(.selection, trigger: slot)
        .sensoryFeedback(trigger: isRight) { _, isRight in isRight.map { $0 ? .success : .error } }
    }

    @ViewBuilder
    private var feedback: some View {
        switch isRight {
        case nil: Text(slot == nil ? "Drag the card into a gap, or tap one." : "Changed your mind? Just move it.").foregroundStyle(.secondary)
        case true?: Label("Right! It's from 1989.", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
        case false?: Label("Not quite. Think late 80s.", systemImage: "xmark.circle.fill").foregroundStyle(.red)
        }
    }

    private func table(_ layout: Layout) -> some View {
        ZStack {
            ForEach(0 ..< 3) { index in
                Button { animate { slot = index } } label: {
                    RoundedRectangle(cornerRadius: layout.card * 0.12, style: .continuous)
                        .strokeBorder(.white.opacity(slot == index ? 0.8 : 0.35), style: StrokeStyle(lineWidth: 2, dash: [6]))
                        .overlay { Image(systemName: "plus").font(.headline).opacity(slot == index ? 0 : 0.7) }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .frame(width: slot == index ? layout.card : Layout.gap, height: layout.card)
                .position(x: layout.gaps[index], y: layout.rowY)
                .disabled(isRight != nil)
                .accessibilityLabel(Self.labels[index])
                .accessibilityAddTraits(slot == index ? .isSelected : [])
            }
            ForEach(Array(Self.timeline.enumerated()), id: \.offset) { index, track in
                MiniCard(track: track, width: layout.card)
                    .position(x: layout.cards[index], y: layout.rowY)
            }
            // One card all the way, positioned: swapping views between hand and gap would end the drag.
            Group {
                if isRight == true {
                    FlipCard(track: Self.song, width: layout.card)
                } else {
                    MysteryCard(width: layout.card)
                }
            }
            .overlay {
                if let isRight {
                    RoundedRectangle(cornerRadius: layout.card * 0.12, style: .continuous)
                        .strokeBorder(isRight ? .green : .red, lineWidth: 3)
                }
            }
            .overlay { ConfettiBurst(trigger: confetti) }
            .scaleEffect(slot == nil || dragLocation != nil ? Layout.handScale : 1)
            .position(dragLocation ?? slot.map { CGPoint(x: layout.gaps[$0], y: layout.rowY) } ?? layout.hand)
            .highPriorityGesture(drag(layout), isEnabled: isRight == nil)
            .accessibilityHidden(true) // the gaps are buttons
        }
    }

    private func drag(_ layout: Layout) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named(Self.space))
            .onChanged { value in
                // A tap must not move the card under the finger.
                guard dragLocation != nil || hypot(value.translation.width, value.translation.height) > 4 else { return }
                dragLocation = value.location
                let over = layout.slot(at: value.location)
                if over != slot {
                    animate { slot = over }
                }
            }
            .onEnded { _ in animate { dragLocation = nil } }
    }

    private func lockIn() {
        guard let slot, let year = Self.song.year else { return }
        animate { isRight = Deck.fits(year, at: slot, in: Self.timeline.compactMap(\.year)) }
        if isRight == true, !reduceMotion {
            confetti += 1
        }
    }

    private func animate(_ change: () -> Void) {
        withAnimation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.8), change)
    }

    /// Gap, card, gap, card, gap; the open gap is as wide as a card. The hand is above.
    private struct Layout {
        static let height: CGFloat = 250
        static let gap: CGFloat = 38
        static let handScale: CGFloat = 1.25
        private static let spacing: CGFloat = 6

        let width: CGFloat
        let card: CGFloat
        let gaps: [CGFloat]
        let cards: [CGFloat]

        var rowY: CGFloat { Self.height - card / 2 }
        var hand: CGPoint { CGPoint(x: width / 2, y: card * Self.handScale / 2) }

        init(width: CGFloat, open: Int?) {
            self.width = width
            card = min(104, max(40, (width - 2 * Self.gap - 4 * Self.spacing) / 3))
            let card = card
            let widths = (0 ..< 5).map { $0 % 2 == 1 || $0 / 2 == open ? card : Self.gap }
            var x = (width - widths.reduce(0, +) - 4 * Self.spacing) / 2
            let centers = widths.map { width in
                defer { x += width + Self.spacing }
                return x + width / 2
            }
            gaps = [centers[0], centers[2], centers[4]]
            cards = [centers[1], centers[3]]
        }

        /// By thirds, so the opening gap doesn't change what's under the finger.
        func slot(at point: CGPoint) -> Int? {
            guard point.y > rowY - card * 0.9 else { return nil }
            return min(2, max(0, Int(point.x / width * 3)))
        }
    }
}

#Preview {
    MiniRound().padding().preferredColorScheme(.dark)
}
