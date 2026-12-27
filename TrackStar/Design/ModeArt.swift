import SwiftUI

/// The illustration of a game, drawn from its own pieces. On the home screen and in onboarding.
struct ModeArt: View {
    let mode: GameMode
    /// Everything scales with it; the art is about `size` wide and high.
    let size: CGFloat

    var body: some View {
        Group {
            switch mode {
            case .party(.classic), .resumeClassic: classic
            case .party(.quickDraw): quickDraw
            case .party(.jamSession): VinylRecord(size: size * 0.86, year: 1965)
            case .party(.yearBet): yearBet
            case .party(.higherLower): higherLower
            case .cardGame: cardGame
            case .online: online
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private func year(_ year: Int, _ width: CGFloat) -> some View {
        CardBlank(year: year, width: width) {
            Text(String(year)).font(.system(size: width * 0.3, weight: .black, design: .rounded))
        }
    }

    private var classic: some View {
        ZStack {
            year(1974, size * 0.42).rotationEffect(.degrees(-14)).offset(x: -size * 0.29, y: size * 0.16)
            year(2003, size * 0.42).rotationEffect(.degrees(14)).offset(x: size * 0.29, y: size * 0.16)
            MysteryCard(width: size * 0.46).rotationEffect(.degrees(-3)).offset(y: -size * 0.14)
        }
    }

    private var quickDraw: some View {
        ZStack {
            Circle().fill(.black.opacity(0.35)).frame(width: size * 0.84).offset(y: size * 0.05)
            Circle().fill(Color(hex: 0x9A3412)).frame(width: size * 0.68).offset(y: size * 0.05)
            Circle().fill(Color.orange.gradient).frame(width: size * 0.68).offset(y: -size * 0.02)
            Image(systemName: "bolt.fill").font(.system(size: size * 0.32, weight: .black)).foregroundStyle(.white)
        }
    }

    private var yearBet: some View {
        ZStack {
            ForEach(0 ..< 36) { tick in
                Capsule()
                    .fill(.white.opacity(tick % 3 == 0 ? 0.9 : 0.4))
                    .frame(width: size * 0.012, height: size * (tick % 3 == 0 ? 0.07 : 0.04))
                    .offset(y: -size * 0.43)
                    .rotationEffect(.degrees(Double(tick) * 10))
            }
            Circle().fill(PeriodGradient.gradient(for: 1995)).frame(width: size * 0.7)
            Text(String(1992)).font(.system(size: size * 0.21, weight: .black, design: .rounded)).foregroundStyle(.white)
            Image(systemName: "arrowtriangle.down.fill").font(.system(size: size * 0.09)).foregroundStyle(.yellow).offset(y: -size * 0.46)
        }
    }

    private var higherLower: some View {
        ZStack {
            year(1988, size * 0.46).rotationEffect(.degrees(-5)).offset(x: -size * 0.15, y: -size * 0.2)
            MysteryCard(width: size * 0.46).rotationEffect(.degrees(6)).offset(x: size * 0.1, y: size * 0.18)
            VStack(spacing: size * 0.03) {
                Image(systemName: "arrow.up").foregroundStyle(.orange)
                Image(systemName: "arrow.down").foregroundStyle(.cyan)
            }
            .font(.system(size: size * 0.14, weight: .black))
            .offset(x: size * 0.42, y: size * 0.02)
        }
    }

    private var cardGame: some View {
        ZStack {
            year(1981, size * 0.5).rotationEffect(.degrees(12)).offset(x: size * 0.16, y: size * 0.1)
            Image(systemName: "qrcode")
                .font(.system(size: size * 0.34))
                .foregroundStyle(Color(hex: 0x1F1B2E))
                .frame(width: size * 0.5, height: size * 0.5)
                .background(.white, in: RoundedRectangle(cornerRadius: size * 0.06, style: .continuous))
                .shadow(color: .black.opacity(0.35), radius: size * 0.03, y: size * 0.02)
                .rotationEffect(.degrees(-8))
                .offset(x: -size * 0.14, y: -size * 0.08)
        }
    }

    private var online: some View {
        ZStack {
            ForEach(0 ..< 3) { index in
                RoundedRectangle(cornerRadius: size * 0.06, style: .continuous)
                    .fill(PeriodGradient.gradient(for: [1985, 2015, 1965][index]))
                    .overlay {
                        RoundedRectangle(cornerRadius: size * 0.06, style: .continuous).strokeBorder(.white.opacity(0.7), lineWidth: size * 0.012)
                    }
                    .overlay { Image(systemName: "bolt.fill").font(.system(size: size * 0.13, weight: .black)).foregroundStyle(.white) }
                    .frame(width: size * 0.3, height: size * 0.58)
                    .rotationEffect(.degrees(Double(index - 1) * 12))
                    .offset(x: CGFloat(index - 1) * size * 0.3, y: index == 1 ? -size * 0.05 : size * 0.03)
            }
        }
    }
}

/// A record with a card's colors as its label. Turns while `isSpinning`.
struct VinylRecord: View {
    let size: CGFloat
    let year: Int?
    var isSpinning = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(paused: !isSpinning || reduceMotion)) { context in
            ZStack {
                Circle().fill(Color(white: 0.07))
                ForEach(0 ..< 9) { groove in
                    Circle()
                        .stroke(.white.opacity(groove % 3 == 0 ? 0.13 : 0.06), lineWidth: 1)
                        .padding(size * (0.02 + 0.032 * CGFloat(groove)))
                }
                // The light on the grooves stays put on a real record, but turning it shows the motion.
                Circle()
                    .fill(AngularGradient(colors: [.clear, .white.opacity(0.16), .clear, .clear, .white.opacity(0.16), .clear], center: .center))
                Circle().fill(PeriodGradient.gradient(for: year)).frame(width: size * 0.36)
                Image(systemName: "star.fill").font(.system(size: size * 0.1)).foregroundStyle(.white).offset(y: -size * 0.09)
                Circle().fill(.black).frame(width: size * 0.035)
            }
            .rotationEffect(.degrees(context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 6) * 60))
        }
        .frame(width: size, height: size)
        .shadow(color: .black.opacity(0.5), radius: size * 0.06, y: size * 0.04)
        .accessibilityHidden(true)
    }
}
