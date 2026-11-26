import SwiftUI

/// The games without printed cards: one phone, passed around (or solo).
enum PartyMode: String, CaseIterable, Identifiable, Hashable {
    case classic, quickDraw, jamSession, yearBet, higherLower

    var id: String {
        rawValue
    }

    var title: LocalizedStringKey {
        switch self {
        case .classic: "TrackStar Classic"
        case .quickDraw: "Quick Draw"
        case .jamSession: "Jam Session"
        case .yearBet: "Year Bet"
        case .higherLower: "Higher or Lower"
        }
    }

    var tagline: LocalizedStringKey {
        switch self {
        case .classic: "Take turns. Challenge. Steal."
        case .quickDraw: "A buzzer race, one snippet at a time."
        case .jamSession: "Everyone together, one timeline."
        case .yearBet: "Guess the exact year."
        case .higherLower: "Solo. How long can you go?"
        }
    }

    var systemImage: String {
        switch self {
        case .classic: "rectangle.stack.fill"
        case .quickDraw: "bolt.fill"
        case .jamSession: "guitars.fill"
        case .yearBet: "dial.medium.fill"
        case .higherLower: "arrow.up.arrow.down"
        }
    }

    var tint: Color {
        switch self {
        case .classic: .indigo
        case .quickDraw: .orange
        case .jamSession: .teal
        case .yearBet: .pink
        case .higherLower: .green
        }
    }

    var players: ClosedRange<Int> {
        switch self {
        case .classic: 2 ... 8
        case .quickDraw: 3 ... 6
        case .jamSession: 2 ... 10
        case .yearBet: 2 ... 8
        case .higherLower: 1 ... 1
        }
    }

    var length: LocalizedStringKey {
        switch self {
        case .classic: "≈ 30 min"
        case .quickDraw: "≈ 20 min"
        case .jamSession: "15–25 min"
        case .yearBet: "≈ 20 min"
        case .higherLower: "3–10 min"
        }
    }

    var playerLabel: LocalizedStringKey {
        players.count == 1 ? "1 player" : "\(players.lowerBound)–\(players.upperBound) players"
    }

    /// Shown before the game starts.
    var rules: [LocalizedStringKey] {
        switch self {
        case .classic: [
                "On your turn the phone plays a song and you place it in your timeline.",
                "Everyone else gets 5 seconds to challenge: spend a star and pick a different gap.",
                "Name the song to earn a star, up to 5. Three stars buy a card that slots in for free.",
                "Right spot: you keep the card. Wrong, but a challenger got it right: they steal it.",
            ]
        case .quickDraw: [
                "The song plays in snippets: 2, 8, 20, then 30 seconds.",
                "Buzz in and name it out of four. The earlier you buzz, the more points (4, 3, 2, 1).",
                "Wrong guess? You're locked out for that song and the music keeps going.",
                "Nobody buzzes? The player with the fewest cards places it blind. First to 15 points wins.",
            ]
        case .jamSession: [
                "The whole room builds one shared timeline. The DJ role rotates.",
                "Place it wrong and you lose a life. Name the song and you win one back, up to 5.",
                "Run out of lives and the deck wins. Your best run per pack is saved.",
            ]
        case .yearBet: [
                "Spin the year wheel in turns. Years someone already picked are taken.",
                "Exact year: 3 points. Closest guess: 2. Within 3 years: 1.",
                "Artist packs swap years for albums. First to 20 points wins.",
            ]
        case .higherLower: [
                "Is the next song older or newer than the one on the table? Keep the streak going.",
                "Three lives. Every 5th song is golden: guess its decade for an extra one.",
                "Daily Mix: the same 10 songs for everyone, once a day per pack.",
            ]
        }
    }

    /// Turns go round the table, so the seat order matters.
    var hasTurns: Bool {
        self == .classic || self == .jamSession || self == .yearBet
    }

    /// Classic shows the era's color to rookies.
    var hasLevels: Bool {
        self == .classic
    }
}
