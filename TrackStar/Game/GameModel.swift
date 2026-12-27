import SQLiteData
import SwiftUI

enum SettingsKey {
    static let hasSeenOnboarding = "hasLaunchedBefore" // name from 1.x, so updaters skip onboarding
    static let playbackDuration = "playbackDuration"
    static let randomStart = "randomStart"
    /// No playback, and the hidden card shows its song.
    static let devMode = "devMode"
    /// Party rules.
    static let winningScore = "winningScore"
    static let wildTracks = "wildTracks"
    /// A `MusicService` raw value.
    static let musicService = "musicService"
}

/// One round: scan a card → listen → reveal → next card.
@MainActor @Observable
final class GameModel {
    enum Phase: Equatable {
        case scanning, loading, listening, revealed
    }

    enum Problem: Identifiable {
        case unknownCode
        case missingDataset(String)
        case missingCard(Int, pack: String)
        case notFound(Track)
        /// No Apple Music access, or no Spotify account connected.
        case notAuthorized(MusicService)
        /// Spotify found no device to play on.
        case noDevice
        case message(String)

        var id: String {
            String(describing: self)
        }
    }

    private(set) var phase: Phase = .scanning
    private(set) var track: Track?
    private(set) var song: FoundSong?
    private(set) var elapsed: TimeInterval = 0
    private(set) var isPlaying = false
    /// Shown briefly when a card switched the active dataset.
    private(set) var switchedTo: String?
    var problem: Problem?

    /// A mode's own snippet length (Intro Only, Quick Draw's snippets); nil: the one from Settings.
    var limit: TimeInterval?

    var duration: TimeInterval {
        if let limit {
            return limit
        }
        let value = UserDefaults.standard.double(forKey: SettingsKey.playbackDuration)
        return value > 0 ? value : 30
    }

    /// Where in the song the snippet starts; replay jumps back here.
    @ObservationIgnored private var startOffset: TimeInterval = 0
    @ObservationIgnored private var pendingCode: CardCode?
    /// The card that couldn't play for lack of access; `retry` plays it once connected.
    @ObservationIgnored private var retryTrack: Track?
    @ObservationIgnored private var ticker: Task<Void, Never>?
    /// Counts cards; a song still loading when its card is gone must not start playing.
    @ObservationIgnored private var round = 0
    /// Replaced on the next card when the service changes in Settings.
    @ObservationIgnored private var player: any MusicPlayer = MusicService.current.makePlayer()

    // MARK: - Scan

    /// A card scanned with the Camera app (`trackstar://…`) replaces the current round.
    func open(_ url: URL) {
        if phase != .scanning {
            next()
        }
        scanned(url.absoluteString)
    }

    func scanned(_ string: String) {
        guard phase == .scanning else { return }
        guard let code = CardCode(string) else {
            problem = .unknownCode
            return
        }
        Task { await start(code) }
    }

    private func start(_ code: CardCode) async {
        @Dependency(\.defaultDatabase) var database
        let active = try? await database.read { try Dataset.where(\.isActive).fetchOne($0) }
        guard let datasetID = code.dataset ?? active?.id else {
            problem = .message(String(localized: "Choose a song pack first."))
            return
        }
        guard let dataset = try? await database.read({ try Dataset.find(datasetID).fetchOne($0) }) else {
            pendingCode = code
            problem = .missingDataset(datasetID)
            return
        }
        if !dataset.isActive {
            try? Library.activate(dataset.id)
            showSwitched(to: dataset.displayName)
        }
        guard let track = try? Library.track(dataset: dataset.id, number: code.number) else {
            problem = .missingCard(code.number, pack: dataset.displayName)
            return
        }
        await start(track)
    }

    /// Plays a card without scanning it (the no-cards mode).
    func play(_ track: Track) {
        Task { await start(track) }
    }

    private func start(_ track: Track) async {
        round += 1
        let round = round
        phase = .loading
        self.track = track
        if UserDefaults.standard.bool(forKey: SettingsKey.devMode) {
            phase = .listening
            return
        }
        if player.service != MusicService.current {
            player.stop()
            player = MusicService.current.makePlayer()
        }
        let song: FoundSong?
        do {
            try await player.authorize()
            song = try await player.find(track)
        } catch {
            guard round == self.round else { return }
            reset()
            retryTrack = track
            show(error)
            return
        }
        guard round == self.round else { return }
        guard let song else {
            phase = .revealed // nothing to play, but the card can still be shown
            problem = .notFound(track)
            return
        }
        self.song = song
        startOffset = randomOffset(in: song)
        phase = .listening
        await play(from: startOffset)
    }

    /// Plays the card again that failed for lack of access, e.g. after connecting Spotify.
    func retry() {
        guard let track = retryTrack else { return }
        retryTrack = nil
        play(track)
    }

    /// Downloads the dataset of the card that was just scanned, then plays that card.
    func download(_ datasetID: String) async {
        do {
            phase = .loading
            try await Library.install(Library.info(datasetID))
            try Library.activate(datasetID)
            phase = .scanning
            if let pendingCode {
                await start(pendingCode)
            }
        } catch {
            phase = .scanning
            problem = .message(String(localized: "Couldn't download “\(datasetID)”: \(error.localizedDescription)"))
        }
    }

    private func showSwitched(to name: String) {
        withAnimation { switchedTo = name }
        Task {
            try? await Task.sleep(for: .seconds(2.5))
            withAnimation { switchedTo = nil }
        }
    }

    // MARK: - Playback

    func togglePlayback() {
        if song == nil {
            retry()
        } else if isPlaying {
            pause()
        } else {
            // Past the snippet: play it again instead of continuing.
            let from = elapsed >= duration ? startOffset : startOffset + elapsed
            Task { await play(from: from) }
        }
    }

    func replay() {
        Task { await play(from: startOffset) }
    }

    func reveal() {
        withAnimation(.spring(response: 0.5, dampingFraction: 0.8)) { phase = .revealed }
    }

    /// Back to the scanner for the next card.
    func next() {
        player.stop()
        retryTrack = nil
        reset()
    }

    private func reset() {
        round += 1
        ticker?.cancel()
        isPlaying = false
        elapsed = 0
        track = nil
        song = nil
        withAnimation { phase = .scanning }
    }

    private func play(from offset: TimeInterval) async {
        guard let song else { return }
        let round = round
        do {
            try await player.play(song, from: offset)
        } catch {
            if round == self.round {
                show(error)
            }
            return
        }
        guard round == self.round else {
            // Left while it was starting. A next song has taken over the player already.
            if phase == .scanning {
                player.stop()
            }
            return
        }
        isPlaying = true
        elapsed = offset - startOffset
        ticker?.cancel()
        // The player has no snippet end, so poll its position and pause there.
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(200))
                guard let self, self.isPlaying else { return }
                self.elapsed = max(0, self.player.playbackTime - self.startOffset)
                if self.elapsed >= self.duration {
                    self.elapsed = self.duration
                    // The guessing is over; on the revealed card the song may keep playing.
                    if self.phase == .listening {
                        self.pause()
                    }
                }
            }
        }
    }

    private func pause() {
        player.pause()
        isPlaying = false
        ticker?.cancel()
    }

    private func show(_ error: Error) {
        switch error {
        case MusicError.notAuthorized:
            problem = .notAuthorized(player.service)
        case MusicError.noDevice:
            problem = .noDevice
        case let MusicError.failed(message) where player.service == .appleMusic:
            problem = .message(String(localized: "Couldn't play the song. Playing needs an Apple Music subscription. (\(message))"))
        case let MusicError.failed(message):
            problem = .message(String(localized: "Couldn't play the song. (\(message))"))
        default:
            problem = .message(String(localized: "Couldn't play the song. (\(error.localizedDescription))"))
        }
    }

    private func randomOffset(in song: FoundSong) -> TimeInterval {
        guard UserDefaults.standard.bool(forKey: SettingsKey.randomStart), let length = song.duration else { return 0 }
        // Keep clear of intros and fade-outs.
        let latest = length - duration - 10
        return latest > 10 ? .random(in: 10 ... latest) : 0
    }
}
