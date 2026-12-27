import SwiftUI

/// The big capsule button of every stage screen: white unless a game brings its own color.
struct StageButtonStyle: ButtonStyle {
    var tint: Color = .white
    var fillsWidth = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .labelStyle(.titleAndIcon)
            .font(.title3.bold())
            .foregroundStyle(.black)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.horizontal, 28)
            .frame(maxWidth: fillsWidth ? .infinity : nil, minHeight: 54)
            .background(tint, in: Capsule())
            .opacity(isEnabled ? 1 : 0.35)
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .animation(.snappy(duration: 0.2), value: configuration.isPressed)
    }
}

/// Anything tappable that isn't a capsule: cards, avatars, tiles.
struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .animation(.snappy(duration: 0.2), value: configuration.isPressed)
    }
}

/// The back of a printed card as a blank: its period's gradient with the record grooves.
/// `content` gets drawn on top.
struct CardBlank<Content: View>: View {
    let year: Int?
    let width: CGFloat
    @ViewBuilder var content: Content

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: width * 0.12, style: .continuous)
        // A stack, so a card without content is still a card.
        ZStack { content }
            .foregroundStyle(.white)
            .frame(width: width, height: width)
            .background {
                ZStack {
                    PeriodGradient.gradient(for: year)
                    ForEach(1 ..< 6) { ring in
                        Circle()
                            .stroke(.white.opacity(0.09), lineWidth: max(1, width * 0.008))
                            .frame(width: width * 0.3 * CGFloat(ring))
                            .offset(x: width * 0.4, y: width * 0.4)
                    }
                }
            }
            .clipShape(shape)
            .shadow(color: .black.opacity(0.35), radius: width * 0.06, y: width * 0.04)
    }
}

/// Cards fanned like a hand, the last one in front. `front` is drawn on that one.
struct CardFan<Front: View>: View {
    let years: [Int]
    let width: CGFloat
    /// Degrees between two cards.
    var spread: Double = 9
    @ViewBuilder var front: Front

    var body: some View {
        ZStack {
            ForEach(Array(years.enumerated()), id: \.offset) { index, year in
                let behind = Double(years.count - 1 - index)
                CardBlank(year: year, width: width) {
                    if behind == 0 {
                        front
                    }
                }
                .rotationEffect(.degrees(behind * spread), anchor: .bottomLeading)
                .offset(x: behind * width * 0.05)
            }
        }
        .accessibilityHidden(true)
    }
}

/// A song pack's cover: its icon on top of its own fanned cards. The colors come from the name, so they stay the same.
struct PackCover: View {
    let name: String
    let icon: String?
    var width: CGFloat = 110

    /// Where the pack's colors start; the cards behind take the next periods.
    static func year(for name: String) -> Int {
        1950 + name.unicodeScalars.reduce(0) { $0 &+ Int($1.value) } % 16 * 5
    }

    var body: some View {
        let year = Self.year(for: name)
        CardFan(years: [year + 10, year + 5, year].map { 1950 + ($0 - 1950) % 80 }, width: width) {
            PackSymbol(name: name, icon: icon)
                .font(.system(size: width * 0.42, weight: .bold, design: .rounded))
        }
    }
}

/// `info.json`'s icon: an SF Symbol or an emoji; the first letter of the name without one.
struct PackSymbol: View {
    let name: String
    let icon: String?

    var body: some View {
        if let icon, UIImage(systemName: icon) != nil {
            Image(systemName: icon)
        } else {
            Text(icon ?? name.prefix(1).uppercased())
        }
    }
}

/// A player: their initial on a color from their name.
struct PlayerAvatar: View {
    let name: String
    var size: CGFloat = 56

    /// Every seventh period, so names whose sums are close still look different.
    private var year: Int {
        1950 + name.unicodeScalars.reduce(0) { $0 &+ Int($1.value) } % 16 * 7 % 16 * 5
    }

    var body: some View {
        Text(name.prefix(1).uppercased())
            .font(.system(size: size * 0.45, weight: .black, design: .rounded))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(PeriodGradient.gradient(for: year), in: Circle())
            .overlay { Circle().strokeBorder(.white.opacity(0.35), lineWidth: max(1, size * 0.035)) }
            .accessibilityHidden(true)
    }
}
