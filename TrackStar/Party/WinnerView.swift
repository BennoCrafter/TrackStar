import SwiftUI

/// The end of a game: the trophy, the winner, the standings, and confetti all over.
/// Every mode uses it: `players` with their score, as the mode counts it.
struct WinnerView: View {
    struct Standing: Hashable {
        var name: String
        var score: Int
    }

    let title: String
    let subtitle: String
    let players: [Standing]
    let finish: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false
    /// One trigger per burst spot, fired one after another.
    @State private var bursts = Array(repeating: 0, count: 7)
    /// Where the bursts go, as fractions of the screen.
    @State private var spots = (0 ..< 7).map { _ in CGPoint(x: .random(in: 0.1 ... 0.9), y: .random(in: 0.15 ... 0.6)) }

    private var standings: [Standing] {
        players.sorted { $0.score > $1.score }
    }

    var body: some View {
        GeometryReader { geometry in
            let unit = min(geometry.size.height, geometry.size.width * 0.7)
            ZStack {
                Color.black.opacity(0.75)
                RadialGradient(colors: [.yellow.opacity(0.45), .clear], center: .center, startRadius: 0, endRadius: unit)
                    .scaleEffect(appeared ? 1 : 0.2)

                HStack(spacing: unit * 0.16) {
                    VStack(spacing: unit * 0.04) {
                        CardFan(years: [1965, 1985, 1960, 1970], width: unit * 0.42, spread: appeared ? 11 : 0) {
                            Image(systemName: "trophy.fill")
                                .font(.system(size: unit * 0.22))
                                .symbolEffect(.bounce.up, options: .repeat(.periodic(delay: 1.2)), isActive: appeared && !reduceMotion)
                        }
                        .scaleEffect(appeared || reduceMotion ? 1 : 0.1)
                        Text(title)
                            .font(.system(size: unit * 0.1, weight: .black, design: .rounded))
                            .lineLimit(1)
                            .minimumScaleFactor(0.5)
                        Text(subtitle)
                            .font(unit > 450 ? .title3 : .subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .offset(y: appeared || reduceMotion ? 0 : unit * 0.3)

                    // Eight players still leave room for the button.
                    let row = unit * min(0.12, 0.62 / CGFloat(max(players.count, 1)))
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(standings.enumerated()), id: \.offset) { rank, player in
                            HStack(spacing: row * 0.3) {
                                Text("\(rank + 1)")
                                    .monospacedDigit()
                                    .foregroundStyle(rank == 0 ? .yellow : .secondary)
                                    .frame(width: row * 0.6)
                                PlayerAvatar(name: player.name, size: row * 0.8)
                                Text(player.name).lineLimit(1)
                                Spacer(minLength: 16)
                                Text("\(player.score)").monospacedDigit()
                            }
                            .font(.system(size: row * 0.5, weight: .black, design: .rounded))
                            .frame(height: row)
                            .accessibilityElement(children: .combine)
                            .opacity(appeared ? 1 : 0)
                            .offset(x: appeared || reduceMotion ? 0 : 60)
                            .animation(.spring(response: 0.5, dampingFraction: 0.8).delay(0.4 + Double(rank) * 0.1), value: appeared)
                        }
                        Button("Finish", systemImage: "flag.checkered", action: finish)
                            .buttonStyle(StageButtonStyle(fillsWidth: true))
                            .padding(.top, unit * 0.04)
                            .opacity(appeared ? 1 : 0)
                            .animation(.easeOut.delay(0.9), value: appeared)
                    }
                    .frame(maxWidth: unit * 0.75)
                }
                .padding(24)
                .foregroundStyle(.white)

                ForEach(spots.indices, id: \.self) { index in
                    ConfettiBurst(trigger: bursts[index])
                        .scaleEffect(unit / 300) // the bursts are made for a small spot
                        .position(x: spots[index].x * geometry.size.width, y: spots[index].y * geometry.size.height)
                }
            }
        }
        .ignoresSafeArea()
        .sensoryFeedback(.success, trigger: appeared)
        .task {
            withAnimation(.spring(response: 0.7, dampingFraction: 0.6)) { appeared = true }
            guard !reduceMotion else { return }
            for round in 0 ..< 18 {
                bursts[round % bursts.count] += 1
                try? await Task.sleep(for: .milliseconds(280))
            }
        }
    }
}

#Preview {
    WinnerView(title: "Anna wins!", subtitle: "10 cards in the timeline",
               players: [.init(name: "Anna", score: 10), .init(name: "Ben", score: 7), .init(name: "Clara", score: 4)]) {}
}
