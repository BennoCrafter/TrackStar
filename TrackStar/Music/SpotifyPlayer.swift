import UIKit

/// Plays through the Spotify Web API on one of the account's devices, usually the Spotify app on
/// this phone. Spotify doesn't report the position continuously, so the player keeps its own clock.
@MainActor
final class SpotifyPlayer: MusicPlayer {
    let service = MusicService.spotify

    private let account = SpotifyAccount.shared
    private let api = URL(string: "https://api.spotify.com/v1")!
    private var deviceID: String?

    /// Where the song was when it last started, and when that was.
    private var startedAt: Date?
    private var offset: TimeInterval = 0

    var playbackTime: TimeInterval {
        offset + (startedAt.map { Date.now.timeIntervalSince($0) } ?? 0)
    }

    func authorize() async throws {
        _ = try await account.validAccessToken()
    }

    // MARK: - Search

    private struct SearchResponse: Decodable {
        let tracks: Page
        struct Page: Decodable {
            let items: [SpotifyTrack]
        }
    }

    private struct SpotifyTrack: Decodable {
        let id: String
        let duration_ms: Double
        let track_number: Int?
        let artists: [Artist]
        let album: Album
        let external_urls: [String: URL]?

        struct Artist: Decodable {
            let name: String
        }

        struct Album: Decodable {
            let name: String
            let release_date: String?
            let images: [Image]
        }

        struct Image: Decodable {
            let url: URL
            let width: Int?
        }

        var artistNames: String {
            artists.map(\.name).joined(separator: ", ")
        }
    }

    func find(_ track: Track) async throws -> FoundSong? {
        // Field filters find the exact song; the plain search catches spelling differences.
        let candidates = try await search("track:\(track.title) artist:\(track.artist)")
        let results = candidates.isEmpty ? try await search("\(track.title) \(track.artist)") : candidates
        guard let song = bestMatch(for: track, in: results, artist: \.artistNames, album: \.album.name) else { return nil }
        // Widest first; the smallest that's still sharp at 56 pt.
        let artwork = song.album.images.last { ($0.width ?? 0) >= 112 } ?? song.album.images.first
        return FoundSong(
            id: song.id,
            albumTitle: song.album.name,
            trackNumber: song.track_number,
            releaseYear: song.album.release_date.flatMap { Int($0.prefix(4)) },
            duration: song.duration_ms / 1000,
            artworkURL: artwork?.url,
            url: song.external_urls?["spotify"]
        )
    }

    private func search(_ query: String) async throws -> [SpotifyTrack] {
        var components = URLComponents(url: api.appending(path: "search"), resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "type", value: "track"),
            URLQueryItem(name: "limit", value: "5"),
            URLQueryItem(name: "market", value: "from_token"),
        ]
        let data = try await send("GET", components.url!)
        return try JSONDecoder().decode(SearchResponse.self, from: data).tracks.items
    }

    // MARK: - Playback

    private struct DevicesResponse: Decodable {
        let devices: [Device]
        struct Device: Decodable {
            let id: String?
            let is_active: Bool
            let is_restricted: Bool
            let type: String
        }
    }

    func play(_ song: FoundSong, from offset: TimeInterval) async throws {
        var device = deviceID
        if device == nil {
            device = try await findDevice()
        }
        var components = URLComponents(url: api.appending(path: "me/player/play"), resolvingAgainstBaseURL: false)!
        components.queryItems = [URLQueryItem(name: "device_id", value: device)]
        let body: [String: Any] = ["uris": ["spotify:track:\(song.id)"], "position_ms": Int(offset * 1000)]
        do {
            _ = try await send("PUT", components.url!, json: body)
        } catch MusicError.noDevice {
            // The device went offline since; look again once.
            deviceID = nil
            components.queryItems = try [URLQueryItem(name: "device_id", value: await findDevice())]
            _ = try await send("PUT", components.url!, json: body)
        }
        self.offset = offset
        startedAt = .now
    }

    /// A device to play on. Without any, opens the Spotify app, which shows up as one a moment later.
    private func findDevice() async throws -> String {
        if let id = try await availableDevice() {
            return id
        }
        guard await UIApplication.shared.open(SpotifyAccount.appURL) else { throw MusicError.noDevice }
        // TrackStar suspends while Spotify is in front; the loop carries on once the user comes back.
        for _ in 0 ..< 10 {
            try await Task.sleep(for: .seconds(1))
            if let id = try await availableDevice() {
                return id
            }
        }
        throw MusicError.noDevice
    }

    /// The active device, else a phone or tablet: most likely this one.
    private func availableDevice() async throws -> String? {
        let data = try await send("GET", api.appending(path: "me/player/devices"))
        let devices = try JSONDecoder().decode(DevicesResponse.self, from: data).devices.filter { !$0.is_restricted }
        let device = devices.first(where: \.is_active)
            ?? devices.first { $0.type == "Smartphone" || $0.type == "Tablet" }
            ?? devices.first
        deviceID = device?.id
        return deviceID
    }

    func pause() {
        offset = playbackTime
        startedAt = nil
        Task { _ = try? await send("PUT", api.appending(path: "me/player/pause")) }
    }

    func stop() {
        if startedAt != nil {
            pause()
        }
        offset = 0
    }

    // MARK: - Requests

    private struct APIError: Decodable {
        let error: Detail
        struct Detail: Decodable {
            let message: String
            let reason: String?
        }
    }

    @discardableResult
    private func send(_ method: String, _ url: URL, json: [String: Any]? = nil, isRetry: Bool = false) async throws -> Data {
        var request = URLRequest(url: url)
        request.httpMethod = method
        try request.setValue("Bearer \(await account.validAccessToken())", forHTTPHeaderField: "Authorization")
        if let json {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: json)
        }
        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw MusicError.failed(error.localizedDescription)
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard !(200 ..< 300).contains(status) else { return data }

        let detail = try? JSONDecoder().decode(APIError.self, from: data).error
        switch status {
        case 401 where !isRetry:
            // Revoked before its expiry; a fresh token from the refresh token usually works.
            account.invalidateAccessToken()
            return try await send(method, url, json: json, isRetry: true)
        case 401:
            throw MusicError.notAuthorized
        case 404 where url.path().contains("/me/player"):
            // NO_ACTIVE_DEVICE, or the device ID went stale.
            throw MusicError.noDevice
        case 403 where detail?.reason == "PREMIUM_REQUIRED":
            throw MusicError.failed(String(localized: "Playing songs with Spotify needs Spotify Premium."))
        default:
            throw MusicError.failed(detail?.message ?? "HTTP \(status)")
        }
    }
}
