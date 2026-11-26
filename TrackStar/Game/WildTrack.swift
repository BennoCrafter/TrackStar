import SwiftUI

/// About every sixth song in Classic and Quick Draw shakes up the round. Off in Settings.
enum WildTrack: String, Codable, CaseIterable, Hashable {
    case bonusCard, freeChallenges, duet, introOnly, deepCut, blackout, doubleStars

    static let chance = 1.0 / 6

    /// The ones that mean something in Quick Draw, where nobody challenges or places by year.
    static let quickDraw: [WildTrack] = [.introOnly, .doubleStars]

    /// Nil most of the time, or when turned off.
    static func roll(from pool: [WildTrack] = allCases) -> WildTrack? {
        guard UserDefaults.standard.object(forKey: SettingsKey.wildTracks) as? Bool ?? true,
              Double.random(in: 0 ..< 1) < chance else { return nil }
        return pool.randomElement()
    }

    var title: LocalizedStringKey {
        switch self {
        case .bonusCard: "Bonus Card"
        case .freeChallenges: "Free Challenges"
        case .duet: "Duet"
        case .introOnly: "Intro Only"
        case .deepCut: "Deep Cut"
        case .blackout: "Blackout"
        case .doubleStars: "Double Stars"
        }
    }

    var detail: LocalizedStringKey {
        switch self {
        case .bonusCard: "Place it right and get a second card for free."
        case .freeChallenges: "Challenging costs no star this round."
        case .duet: "The next player teams up: right, and you both keep the card."
        case .introOnly: "Only the first 10 seconds play."
        case .deepCut: "No replays. Right earns a star on top."
        case .blackout: "The years in your timeline are hidden."
        case .doubleStars: "Naming the song earns two stars."
        }
    }

    /// Quick Draw reads some differently.
    var quickDrawDetail: LocalizedStringKey {
        switch self {
        case .doubleStars: "Double points for the right name."
        case .introOnly: "Shorter snippets: 1, 3, 6 and 10 seconds."
        default: detail
        }
    }

    var systemImage: String {
        switch self {
        case .bonusCard: "plus.rectangle.on.rectangle"
        case .freeChallenges: "hand.raised.fill"
        case .duet: "person.2.fill"
        case .introOnly: "timer"
        case .deepCut: "waveform.path.ecg"
        case .blackout: "eye.slash.fill"
        case .doubleStars: "star.leadinghalf.filled"
        }
    }

    var tint: Color {
        switch self {
        case .bonusCard: .mint
        case .freeChallenges: .orange
        case .duet: .pink
        case .introOnly: .cyan
        case .deepCut: .purple
        case .blackout: .gray
        case .doubleStars: .yellow
        }
    }
}

/// The banner announcing a wild track.
struct WildTrackBadge: View {
    let wild: WildTrack
    var quickDraw = false

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: wild.systemImage)
                .font(.title3.weight(.bold))
                .symbolEffect(.bounce, options: .repeat(.periodic(delay: 2)))
            VStack(alignment: .leading, spacing: 0) {
                Text("Wild Track · \(Text(wild.title))").font(.headline)
                Text(quickDraw ? wild.quickDrawDetail : wild.detail).font(.caption).opacity(0.85)
            }
        }
        .foregroundStyle(.black)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(wild.tint.gradient, in: Capsule())
        .shadow(color: wild.tint.opacity(0.6), radius: 12)
        .accessibilityElement(children: .combine)
    }
}
