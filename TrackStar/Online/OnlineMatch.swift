import GameKit
import SQLiteData
import SwiftUI

/// Quick Draw over Game Center, each player on their own phone. The player with the lowest
/// Game Center id hosts: they draw the songs and decide; the rest send buzzes and answers.
/// Every phone plays the song itself.
@MainActor @Observable
final class OnlineMatch: NSObject, GKMatchDelegate {
    enum Message: Codable {
        case state(QuickDrawState)
        case action(QuickDrawAction)
        /// The host's packs aren't on every phone, so the clients only get tracks in the state.
        case hello
    }

    private(set) var game: QuickDrawModel?
    private(set) var ended: String?
    @ObservationIgnored private var match: GKMatch?
    @ObservationIgnored private var hostID = ""

    var isHost: Bool {
        hostID == GKLocalPlayer.local.gamePlayerID
    }

    /// Everyone in the order of their ids: the same seats on every phone.
    private func seats(_ match: GKMatch) -> [GKPlayer] {
        (match.players + [GKLocalPlayer.local]).sorted { $0.gamePlayerID < $1.gamePlayerID }
    }

    func begin(_ match: GKMatch, datasetIDs: [String]) {
        self.match = match
        match.delegate = self
        let seats = seats(match)
        hostID = seats.first?.gamePlayerID ?? ""
        let me = seats.firstIndex { $0.gamePlayerID == GKLocalPlayer.local.gamePlayerID } ?? 0
        if isHost {
            do {
                let game = try QuickDrawModel(players: seats.map(\.displayName), datasetIDs: datasetIDs, me: me)
                game.broadcast = { [weak self] state in self?.send(.state(state), to: nil) }
                self.game = game
                send(.state(game.state), to: nil)
            } catch {
                end(error.localizedDescription)
            }
        } else {
            let game = QuickDrawModel(following: QuickDrawState(players: seats.map { QuickDrawPlayer(name: $0.displayName) }), me: me)
            game.sendAction = { [weak self] action in self?.send(.action(action), toHost: true) }
            self.game = game
            send(.hello, toHost: true)
        }
    }

    func leave() {
        game?.stop()
        match?.disconnect()
        match = nil
    }

    private func end(_ reason: String) {
        ended = reason
        leave()
    }

    private func send(_ message: Message, toHost: Bool) {
        let host = match?.players.first { $0.gamePlayerID == hostID }
        send(message, to: toHost ? host.map { [$0] } : nil)
    }

    /// `players` nil: everyone.
    private func send(_ message: Message, to players: [GKPlayer]?) {
        guard let match, let data = try? JSONEncoder().encode(message) else { return }
        do {
            if let players {
                try match.send(data, to: players, dataMode: .reliable)
            } else {
                try match.sendData(toAllPlayers: data, with: .reliable)
            }
        } catch {
            logger.error("Sending to the match failed: \(error)")
        }
    }

    // MARK: - GKMatchDelegate

    nonisolated func match(_: GKMatch, didReceive data: Data, fromRemotePlayer player: GKPlayer) {
        let playerID = player.gamePlayerID
        Task { @MainActor in
            guard let message = try? JSONDecoder().decode(Message.self, from: data), let game else { return }
            switch message {
            case let .state(state) where playerID == hostID:
                game.receive(state)
            case let .action(action) where isHost:
                game.send(action)
            case .hello where isHost:
                send(.state(game.state), to: nil)
            default:
                break
            }
        }
    }

    nonisolated func match(_: GKMatch, player: GKPlayer, didChange state: GKPlayerConnectionState) {
        guard state == .disconnected else { return }
        let name = player.displayName
        Task { @MainActor in
            end(String(localized: "\(name) left the game."))
        }
    }
}

/// Find players with Game Center, then play Quick Draw online.
struct OnlineView: View {
    let close: () -> Void
    @State private var online = OnlineMatch()
    @State private var datasetIDs: [String]?
    @State private var showingMatchmaker = false
    private var gameCenter = GameCenter.shared

    init(close: @escaping () -> Void) {
        self.close = close
    }

    var body: some View {
        if let game = online.game {
            QuickDrawTable(game: game) {
                online.leave()
                close()
            }
            .alert("Game Over", isPresented: Binding(get: { online.ended != nil }, set: { _ in })) {
                Button("OK", action: close)
            } message: {
                Text(online.ended ?? "")
            }
        } else {
            NavigationStack {
                List {
                    Section {
                        Label("Everyone plays on their own phone, each with their own music service.", systemImage: "iphone.gen3.radiowaves.left.and.right")
                        Label("The host picks the song packs. The others just need TrackStar.", systemImage: "crown.fill")
                        Label("Quick Draw rules: buzz first, name it out of four.", systemImage: "bolt.fill")
                    } header: {
                        Text("Online Quick Draw")
                    }
                    .font(.subheadline)
                    if gameCenter.isAuthenticated {
                        Section {
                            NavigationLink("Find Players") {
                                PackPicker(mode: .quickDraw) { ids in
                                    datasetIDs = ids
                                    showingMatchmaker = true
                                }
                            }
                        } footer: {
                            Text("Signed in as \(gameCenter.playerName). If you join someone else's game, their packs are used.")
                        }
                    } else {
                        Section {
                            Text("Sign in to Game Center in the Settings app to play online.")
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .navigationTitle("Play Online")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel", action: close) }
                }
                .fullScreenCover(isPresented: $showingMatchmaker) {
                    Matchmaker(players: PartyMode.quickDraw.players) { match in
                        showingMatchmaker = false
                        if let match {
                            online.begin(match, datasetIDs: datasetIDs ?? [])
                        }
                    }
                    .ignoresSafeArea()
                }
            }
            .tint(PartyMode.quickDraw.tint)
        }
    }
}

/// Game Center's own screen for inviting friends or finding players.
private struct Matchmaker: UIViewControllerRepresentable {
    // shortcut: online play needs 2+, not Quick Draw's local minimum of 3; raise if 2 feels thin.
    let players: ClosedRange<Int>
    let done: (GKMatch?) -> Void

    func makeUIViewController(context: Context) -> UIViewController {
        let request = GKMatchRequest()
        request.minPlayers = 2
        request.maxPlayers = players.upperBound
        let controller = GKMatchmakerViewController(matchRequest: request) ?? GKMatchmakerViewController()
        controller.matchmakerDelegate = context.coordinator
        return controller
    }

    func updateUIViewController(_: UIViewController, context _: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(done: done)
    }

    final class Coordinator: NSObject, GKMatchmakerViewControllerDelegate {
        let done: (GKMatch?) -> Void

        init(done: @escaping (GKMatch?) -> Void) {
            self.done = done
        }

        func matchmakerViewControllerWasCancelled(_: GKMatchmakerViewController) {
            done(nil)
        }

        func matchmakerViewController(_: GKMatchmakerViewController, didFailWithError error: Error) {
            logger.error("Matchmaking failed: \(error)")
            done(nil)
        }

        func matchmakerViewController(_: GKMatchmakerViewController, didFind match: GKMatch) {
            done(match)
        }
    }
}
