import SwiftUI

/// The rules for a game with printed cards, picked before the first scan. The phone only plays
/// the songs; the counter on screen saves pen and paper.
enum CardRules: String, CaseIterable, Identifiable {
    case classic, jamSession, yearBet

    var id: String {
        rawValue
    }

    var title: LocalizedStringKey {
        switch self {
        case .classic: "Classic"
        case .jamSession: "Jam Session"
        case .yearBet: "Year Bet"
        }
    }

    var systemImage: String {
        switch self {
        case .classic: PartyMode.classic.systemImage
        case .jamSession: PartyMode.jamSession.systemImage
        case .yearBet: PartyMode.yearBet.systemImage
        }
    }

    /// Classic counts stars, Jam Session lives; Year Bet is scored on paper.
    var counterSymbol: String? {
        switch self {
        case .classic: "star.fill"
        case .jamSession: "heart.fill"
        case .yearBet: nil
        }
    }

    var counterStart: Int {
        self == .jamSession ? 3 : 0
    }

    var counterMax: Int {
        5
    }
}
