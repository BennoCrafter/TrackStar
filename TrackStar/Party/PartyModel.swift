import SQLiteData
import SwiftUI

struct PartyPlayer: Codable, Hashable, Identifiable {
    var name: String
    /// Earned by naming songs, up to 5. Spent on challenges, or three on a free card.
    var stars = 0
    /// Sees the era's color of the song as a hint.
    var isRookie = false
    /// Sorted by year (by album in an artist pack). Starts with one card.
    var timeline: [Track]

    var id: String {
        name
    }

    /// The first card is dealt, the rest is won.
    var score: Int {
        timeline.count - 1
    }
}

/// One turn of Classic, filled in as it goes.
struct ClassicTurn: Codable, Hashable {
    var player: Int
    /// The gap in the player's timeline, 0 = before the first card.
    var slot: Int?
    var challenger: Int?
    var challengerSlot: Int?
    /// Nil: not named (yet). Stars go to the player who placed it.
    var namedRight: Bool?
}

/// A game in progress, saved after every turn so it survives closing the app.
struct PartySave: Codable {
    var datasetIDs: [String]
    var players: [PartyPlayer] = []
    /// Tracks already drawn, so no song comes twice.
    var played: Set<Track.ID> = []
    /// Whose turn it is; goes round in seat order.
    var turn = 0
    var wild: WildTrack?
    /// Card number → its track number on the album, from the music service.
    var trackNumbers: [Int: Int]?
}

/// TrackStar Classic, without cards: the phone draws the songs and keeps everyone's timeline.
/// On your turn you place the song; the others may spend a star to challenge with another gap.
/// Name it for a star. Right: you keep it. Wrong, but the challenger was right: they steal it.
@MainActor @Observable
final class PartyModel {
    static let saveKey = "classicGame"
    static let defaultWinningScore = 10
    static let maxStars = 5
    static let cardPrice = 3
    static let challengeSeconds = 5

    static var winningScore: Int {
        let score = UserDefaults.standard.integer(forKey: SettingsKey.winningScore)
        return score > 0 ? score : defaultWinningScore
    }

    enum Phase: Hashable {
        case ready
        case listening(ClassicTurn)
        case placing(ClassicTurn)
        /// The others have a few seconds to challenge.
        case challenge(ClassicTurn)
        /// A challenger picks another gap.
        case challenging(ClassicTurn)
        case naming(ClassicTurn, options: [Track])
        case revealed(ClassicTurn)
        /// A card bought with stars, already in the timeline.
        case bought(player: Int, card: Track)
    }

    private(set) var game: PartySave
    private(set) var phase: Phase = .ready
    private(set) var card: Track?
    let music = GameModel()
    @ObservationIgnored let deck: Deck

    var albumOrder: [String: Int]? {
        deck.albumOrder
    }

    var winner: PartyPlayer? {
        game.players.first { $0.score >= Self.winningScore }
    }

    var current: PartyPlayer {
        game.players[game.turn]
    }

    private init(game: PartySave, deck: Deck) {
        self.game = game
        self.deck = deck
    }

    /// Deals every player a first card. `players` in seat order.
    static func start(players: [PartyPlayer], datasetIDs: [String]) throws -> PartyModel {
        let model = try PartyModel(game: PartySave(datasetIDs: datasetIDs), deck: Deck(datasetIDs: datasetIDs))
        for var player in players {
            guard let card = model.deck.draw(played: &model.game.played) else { throw NotEnoughSongs() }
            player.timeline = [card]
            model.game.players.append(player)
        }
        guard model.deck.cards.count > players.count * 2 else { throw NotEnoughSongs() }
        model.persist()
        return model
    }

    /// The saved game; nil if there is none or its packs were deleted.
    static func resume() -> PartyModel? {
        guard let data = UserDefaults.standard.data(forKey: saveKey),
              let game = try? JSONDecoder().decode(PartySave.self, from: data),
              let deck = try? Deck(datasetIDs: game.datasetIDs), !deck.cards.isEmpty
        else { return nil }
        return PartyModel(game: game, deck: deck)
    }

    // MARK: - Turn

    /// The next player's song.
    func draw() {
        guard let next = drawCard() else { return }
        card = next
        game.wild = WildTrack.roll()
        music.limit = game.wild == .introOnly ? 10 : nil
        phase = .listening(ClassicTurn(player: game.turn))
        music.play(next)
        persist()
    }

    func startPlacing() {
        guard case let .listening(turn) = phase else { return }
        phase = .placing(turn)
    }

    /// Back to the song from the timeline.
    func keepListening() {
        guard case let .placing(turn) = phase else { return }
        phase = .listening(turn)
    }

    /// Locks in the gap, then the others may challenge.
    func place(at slot: Int) {
        guard case var .placing(turn) = phase, slot <= game.players[turn.player].timeline.count else { return }
        turn.slot = slot
        phase = canAnyoneChallenge(turn) ? .challenge(turn) : naming(turn)
    }

    func canChallenge(_ player: Int, in turn: ClassicTurn) -> Bool {
        player != turn.player && (game.wild == .freeChallenges || game.players[player].stars > 0)
    }

    private func canAnyoneChallenge(_ turn: ClassicTurn) -> Bool {
        game.players.indices.contains { canChallenge($0, in: turn) }
    }

    /// Spends the star now: a challenge can't be taken back.
    func challenge(by player: Int) {
        guard case var .challenge(turn) = phase, canChallenge(player, in: turn) else { return }
        if game.wild != .freeChallenges {
            game.players[player].stars -= 1
        }
        turn.challenger = player
        phase = .challenging(turn)
    }

    /// Time's up, or nobody wants to.
    func noChallenge() {
        guard case let .challenge(turn) = phase else { return }
        phase = naming(turn)
    }

    /// The challenger's gap, which must differ from the player's.
    func challenge(at slot: Int) {
        guard case var .challenging(turn) = phase, slot != turn.slot,
              slot <= game.players[turn.player].timeline.count else { return }
        turn.challengerSlot = slot
        phase = naming(turn)
    }

    private func naming(_ turn: ClassicTurn) -> Phase {
        guard let card, let options = deck.options(for: card, count: 4) else { return resolve(turn) }
        return .naming(turn, options: options)
    }

    /// `track` nil: the player didn't try.
    func name(_ track: Track?) {
        guard case var .naming(turn, _) = phase else { return }
        if let track {
            turn.namedRight = track.id == card?.id
        }
        phase = resolve(turn)
        persist()
    }

    /// Hands out the card and the stars.
    private func resolve(_ turn: ClassicTurn) -> Phase {
        guard let card, let slot = turn.slot else { return .revealed(turn) }
        let player = turn.player
        rememberTrackNumber(of: card)
        if turn.namedRight == true {
            addStars(game.wild == .doubleStars ? 2 : 1, to: player)
        }
        if deck.fits(card, at: slot, in: game.players[player].timeline) {
            game.players[player].timeline.insert(card, at: slot)
            switch game.wild {
            case .bonusCard: giveFreeCard(to: player)
            case .deepCut: addStars(1, to: player)
            case .duet:
                let partner = (player + 1) % game.players.count
                if partner != player {
                    insert(card, into: partner)
                }
            default: break
            }
        } else if let challenger = turn.challenger, let challengerSlot = turn.challengerSlot,
                  deck.fits(card, at: challengerSlot, in: game.players[player].timeline) {
            insert(card, into: challenger)
        }
        return .revealed(turn)
    }

    func stealsCard(_ turn: ClassicTurn) -> Bool {
        guard let card, let challenger = turn.challenger else { return false }
        return game.players[challenger].timeline.contains(card) && !game.players[turn.player].timeline.contains(card)
    }

    /// Three stars buy a card that goes straight into the timeline.
    func buyCard() {
        guard case .ready = phase, current.stars >= Self.cardPrice, let bought = giveFreeCard(to: game.turn) else { return }
        game.players[game.turn].stars -= Self.cardPrice
        phase = .bought(player: game.turn, card: bought)
        persist()
    }

    @discardableResult
    private func giveFreeCard(to player: Int) -> Track? {
        guard let free = drawCard() else { return nil }
        insert(free, into: player)
        return free
    }

    private func insert(_ card: Track, into player: Int) {
        game.players[player].timeline.insert(card, at: deck.slot(for: card, in: game.players[player].timeline))
    }

    private func addStars(_ count: Int, to player: Int) {
        game.players[player].stars = min(Self.maxStars, game.players[player].stars + count)
    }

    /// After the reveal, or after buying a card: on to whoever's next.
    func endTurn() {
        switch phase {
        case .revealed:
            game.turn = (game.turn + 1) % game.players.count
            phase = .ready
        case .bought:
            phase = .ready
        default: return
        }
        music.next()
        game.wild = nil
        persist()
    }

    /// Only from the card's album: a compilation's track number would mislead.
    private func rememberTrackNumber(of card: Track) {
        guard let song = music.song, music.track?.id == card.id, let number = song.trackNumber,
              let album = card.album, song.albumTitle?.localizedCaseInsensitiveContains(album) == true
        else { return }
        var numbers = game.trackNumbers ?? [:]
        numbers[card.number] = number
        game.trackNumbers = numbers
    }

    private func drawCard() -> Track? {
        deck.draw(played: &game.played, keep: game.players.flatMap(\.timeline))
    }

    /// A finished game is nothing to continue.
    private func persist() {
        if winner == nil, let data = try? JSONEncoder().encode(game) {
            UserDefaults.standard.set(data, forKey: Self.saveKey)
        } else {
            UserDefaults.standard.removeObject(forKey: Self.saveKey)
        }
    }
}

#if DEBUG
    /// Runs once at launch in debug builds; there is no test target.
    func checkPlacement() {
        let years = [1970, 1985, 1985, 2001]
        assert(Deck.fits(1960, at: 0, in: years))
        assert(!Deck.fits(1990, at: 0, in: years))
        assert(Deck.fits(1985, at: 1, in: years))
        assert(Deck.fits(1985, at: 2, in: years))
        assert(Deck.fits(1985, at: 3, in: years))
        assert(!Deck.fits(1990, at: 2, in: years))
        assert(Deck.fits(2020, at: 4, in: years))
        assert(!Deck.fits(2000, at: 4, in: years))
        assert(!Deck.fits(2000, at: 5, in: years))
        assert(Deck.fits(1999, at: 0, in: []))

        // A deck too long for the row: opening any gap keeps every card on screen.
        for open in 0 ... 12 {
            let layout = TimelineRow.layout(count: 12, width: 700, cardWidth: 100, open: open, reservesRoom: true)
            assert(layout.cards.allSatisfy { $0 >= 49.9 && $0 <= 650.1 })
            assert(layout.hole! >= 49.9 && layout.hole! <= 650.1)
            assert(open == 0 || open == 12 || (layout.cards[open - 1] ..< layout.cards[open]).contains(layout.hole!))
        }
    }
#endif
