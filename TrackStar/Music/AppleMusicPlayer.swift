import Foundation
import MusicKit

/// Plays through MusicKit's app player; a subscription plays full songs.
@MainActor
final class AppleMusicPlayer: MusicPlayer {
    let service = MusicService.appleMusic

    private let player = ApplicationMusicPlayer.shared
    /// The catalog songs `find` returned, so `play` doesn't look them up again.
    private var songs: [String: Song] = [:]
    private var queuedSong: String?

    var playbackTime: TimeInterval {
        player.playbackTime
    }

    func authorize() async throws {
        guard await MusicAuthorization.request() == .authorized else { throw MusicError.notAuthorized }
    }

    func find(_ track: Track) async throws -> FoundSong? {
        var request = MusicCatalogSearchRequest(term: "\(track.title) \(track.artist)", types: [Song.self])
        request.limit = 5
        guard let results = try? await request.response().songs,
              let song = bestMatch(for: track, in: Array(results), artist: \.artistName, album: \.albumTitle)
        else { return nil }
        songs[song.id.rawValue] = song
        return FoundSong(
            id: song.id.rawValue,
            albumTitle: song.albumTitle,
            trackNumber: song.trackNumber,
            releaseYear: song.releaseDate.map { Calendar.current.component(.year, from: $0) },
            duration: song.duration,
            artworkURL: song.artwork?.url(width: 112, height: 112),
            url: song.url
        )
    }

    func play(_ found: FoundSong, from offset: TimeInterval) async throws {
        guard let song = songs[found.id] else { throw MusicError.failed("Unknown song") }
        do {
            if queuedSong != found.id {
                player.queue = [song]
                queuedSong = found.id
            }
            try await player.prepareToPlay()
            player.playbackTime = offset
            try await player.play()
        } catch {
            throw MusicError.failed(error.localizedDescription)
        }
    }

    func pause() {
        player.pause()
    }

    func stop() {
        player.stop()
        queuedSong = nil
        songs = [:]
    }
}
