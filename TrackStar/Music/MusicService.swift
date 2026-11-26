import Foundation
import SwiftUI

/// Where the songs play. Picked in onboarding and Settings.
enum MusicService: String, CaseIterable, Identifiable {
    case appleMusic, spotify

    var id: String {
        rawValue
    }

    /// The service picked in Settings; Apple Music for everyone from before Spotify.
    static var current: MusicService {
        UserDefaults.standard.string(forKey: SettingsKey.musicService).flatMap(MusicService.init) ?? .appleMusic
    }

    var name: String {
        switch self {
        case .appleMusic: "Apple Music"
        case .spotify: "Spotify"
        }
    }

    var systemImage: String {
        switch self {
        case .appleMusic: "applelogo"
        case .spotify: "dot.radiowaves.left.and.right"
        }
    }

    var tint: Color {
        switch self {
        case .appleMusic: Color(hex: 0xFA2D48)
        case .spotify: Color(hex: 0x1DB954)
        }
    }

    var requirement: LocalizedStringKey {
        switch self {
        case .appleMusic: "Playing full songs needs a subscription."
        case .spotify: "Needs Spotify Premium and the Spotify app on this device."
        }
    }

    @MainActor
    func makePlayer() -> any MusicPlayer {
        switch self {
        case .appleMusic: AppleMusicPlayer()
        case .spotify: SpotifyPlayer()
        }
    }
}

/// A card's song as the service found it.
struct FoundSong: Equatable, Sendable {
    let id: String
    let albumTitle: String?
    let trackNumber: Int?
    let releaseYear: Int?
    let duration: TimeInterval?
    let artworkURL: URL?
    /// Opens the song in the service's app.
    let url: URL?
}

enum MusicError: LocalizedError {
    /// Apple Music access denied, or no Spotify account connected.
    case notAuthorized
    /// Spotify plays on a device of the account; none is online.
    case noDevice
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .notAuthorized: String(localized: "Not connected to the music service.")
        case .noDevice: String(localized: "Open the Spotify app to play songs.")
        case let .failed(message): message
        }
    }
}

/// Finds and plays a card's song. The game polls `playbackTime` to stop at the snippet's end.
@MainActor
protocol MusicPlayer: AnyObject {
    var service: MusicService { get }
    var playbackTime: TimeInterval { get }
    /// Asks for access if needed; throws `MusicError.notAuthorized` without it.
    func authorize() async throws
    func find(_ track: Track) async throws -> FoundSong?
    func play(_ song: FoundSong, from offset: TimeInterval) async throws
    func pause()
    func stop()
}

extension MusicPlayer {
    /// The search ranks by popularity, so prefer a result by the card's artist, on the card's album.
    func bestMatch<Candidate>(
        for track: Track, in candidates: [Candidate],
        artist: (Candidate) -> String, album: (Candidate) -> String?
    ) -> Candidate? {
        let cardArtist = track.artist.lowercased()
        let byArtist = candidates.filter { candidate in
            let name = artist(candidate).lowercased()
            return name.contains(cardArtist) || cardArtist.contains(name)
        }
        return byArtist.first { candidate in
            track.album.map { album(candidate)?.localizedCaseInsensitiveContains($0) == true } ?? false
        } ?? byArtist.first ?? candidates.first
    }
}
