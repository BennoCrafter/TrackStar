import GameKit
import UIKit
import SwiftUI

/// Sign-in, leaderboards and the local player. Online matches are in `OnlineMatch`.
@MainActor @Observable
final class GameCenter {
    static let shared = GameCenter()

    /// Set up in App Store Connect under Game Center with these ids.
    enum Leaderboard: String {
        case streak = "com.bennowo.trackstar.streak"
        case dailyMix = "com.bennowo.trackstar.dailymix"
    }

    private(set) var isAuthenticated = false
    /// Game Center's own sign-in sheet, when it asks for one.
    var signInController: UIViewController?

    var playerName: String {
        GKLocalPlayer.local.displayName
    }

    /// Once at launch; Game Center shows its banner or asks to sign in.
    func authenticate() {
        GKLocalPlayer.local.authenticateHandler = { [weak self] controller, error in
            Task { @MainActor in
                guard let self else { return }
                if let error {
                    logger.info("Game Center: \(error.localizedDescription)")
                }
                self.signInController = controller
                self.isAuthenticated = GKLocalPlayer.local.isAuthenticated
            }
        }
    }

    func submit(_ score: Int, to leaderboard: Leaderboard) {
        guard isAuthenticated, score > 0 else { return }
        Task {
            do {
                try await GKLeaderboard.submitScore(score, context: 0, player: GKLocalPlayer.local,
                                                    leaderboardIDs: [leaderboard.rawValue])
            } catch {
                logger.error("Submitting to \(leaderboard.rawValue) failed: \(error)")
            }
        }
    }

    func showLeaderboard(_ leaderboard: Leaderboard) {
        guard isAuthenticated else { return }
        GKAccessPoint.shared.trigger(leaderboardID: leaderboard.rawValue, playerScope: .global, timeScope: .allTime) {}
    }
}
