import SwiftUI

/// The app icon with song cards from every decade slowly circling it.
struct OrbitingCards: View {
    let size: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let years = [1964, 1977, 1985, 1998, 2006, 2019]

    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { context in
            let time = reduceMotion ? 0 : context.date.timeIntervalSinceReferenceDate
            ZStack {
                ForEach(Array(years.enumerated()), id: \.offset) { index, year in
                    let angle = time / 32 * 2 * .pi + Double(index) / Double(years.count) * 2 * .pi
                    let width = size * 0.23
                    CardBlank(year: year, width: width) {
                        Text(String(year)).font(.system(size: width * 0.3, weight: .black, design: .rounded))
                    }
                    .rotationEffect(.degrees(sin(time * 0.8 + Double(index)) * 8))
                    .offset(x: cos(angle) * size * 0.37, y: sin(angle) * size * 0.37)
                }
                AppIconImage(size: size * 0.34)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}
