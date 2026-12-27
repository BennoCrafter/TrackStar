import AuthenticationServices
import SwiftUI

extension View {
    /// What went wrong with a card or its song, with the way out. `onNotFound`: the game draws another
    /// song when the service doesn't have this one; nil for printed cards, which show theirs anyway.
    func musicProblems(_ game: GameModel, onNotFound: (() -> Void)? = nil) -> some View {
        modifier(MusicProblems(game: game, onNotFound: onNotFound))
    }
}

private struct MusicProblems: ViewModifier {
    let game: GameModel
    let onNotFound: (() -> Void)?
    @Environment(\.openURL) private var openURL
    @Environment(\.webAuthenticationSession) private var webAuthenticationSession

    func body(content: Content) -> some View {
        content.alert(title, isPresented: isPresented, presenting: game.problem, actions: actions) { Text(message($0)) }
    }

    private var isPresented: Binding<Bool> {
        Binding(get: { game.problem != nil }, set: {
            if !$0 {
                game.problem = nil
            }
        })
    }

    private var title: LocalizedStringKey {
        switch game.problem {
        case .unknownCode: "Not a TrackStar Card"
        case .missingDataset: "Song Pack Not Downloaded"
        case .missingCard: "Card Not Found"
        case .notFound: "Song Not Found"
        case .notAuthorized(.appleMusic): "No Access to Apple Music"
        case .notAuthorized(.spotify): "Spotify Not Connected"
        case .noDevice: "Open Spotify"
        case .message, nil: "Something Went Wrong"
        }
    }

    private func message(_ problem: GameModel.Problem) -> String {
        switch problem {
        case .unknownCode:
            String(localized: "This QR code doesn't belong to a TrackStar or German Hitster card.")
        case let .missingDataset(name):
            String(localized: "This card belongs to the song pack “\(name)”. Download it to play the card.")
        case let .missingCard(number, pack):
            String(localized: "\(pack) has no card number \(number).")
        case let .notFound(track) where onNotFound != nil:
            String(localized: "“\(track.title)” by \(track.artist) isn't on \(MusicService.current.name). Here comes another song.")
        case let .notFound(track):
            String(localized: "“\(track.title)” by \(track.artist) couldn't be found on \(MusicService.current.name). Here's the card anyway.")
        case .notAuthorized(.appleMusic):
            String(localized: "TrackStar needs access to Apple Music to play songs. Allow it in the Settings app.")
        case .notAuthorized(.spotify):
            String(localized: "Connect your Spotify account to play songs.")
        case .noDevice:
            String(localized: "Spotify plays the songs in its app. Open Spotify, come back and tap play.")
        case let .message(text):
            text
        }
    }

    @ViewBuilder
    private func actions(_ problem: GameModel.Problem) -> some View {
        switch problem {
        case let .missingDataset(name):
            Button("Download") { Task { await game.download(name) } }
            Button("Cancel", role: .cancel) {}
        case .notAuthorized(.spotify):
            Button("Connect Spotify") {
                Task {
                    // Retrying after a canceled login would only show this alert again.
                    guard (try? await SpotifyAccount.shared.connect(using: webAuthenticationSession)) != nil else { return }
                    game.retry()
                }
            }
            Button("Cancel", role: .cancel) {}
        case .noDevice:
            Button("Open Spotify") { openURL(SpotifyAccount.appURL) }
            Button("Cancel", role: .cancel) {}
        case .notFound:
            Button("OK", role: .cancel) { onNotFound?() }
        default:
            Button("OK", role: .cancel) {}
        }
    }
}
