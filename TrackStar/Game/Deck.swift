import SQLiteData
import SwiftUI

struct NotEnoughSongs: LocalizedError {
    var errorDescription: String? {
        String(localized: "These song packs have too few songs with a release year for this game.")
    }
}

/// The songs of one or more packs, drawn without cards. Shared by every mode without printed cards.
struct Deck {
    let cards: [Track]
    /// A single artist pack: each album's place in the discography, from the order of the song list.
    /// Nil: cards are placed by year.
    let albumOrder: [String: Int]?

    /// Songs without a year (an album in artist packs) can't be placed.
    /// Several packs are placed by year, even artist packs: their album orders don't mix.
    init(datasetIDs: [String]) throws {
        @Dependency(\.defaultDatabase) var database
        let (tracks, artistPacks) = try database.read { db in
            try (Track.where { $0.datasetID.in(datasetIDs) }.order(by: \.number).fetchAll(db),
                 Dataset.where { $0.id.in(datasetIDs) && $0.isArtist }.fetchCount(db))
        }
        guard datasetIDs.count == 1, artistPacks == 1 else {
            cards = tracks.filter { $0.year != nil }
            albumOrder = nil
            return
        }
        // Not the year: re-recordings (Taylor's Version) came out later but belong to their era.
        var order: [String: Int] = [:]
        for album in tracks.compactMap(\.album) where order[album] == nil {
            order[album] = order.count
        }
        cards = tracks.filter { $0.album != nil }
        albumOrder = order
    }

    /// Where a card goes in a timeline: its year, or its album's place in an artist pack.
    func position(_ track: Track) -> Int? {
        guard let albumOrder else { return track.year }
        return track.album.flatMap { albumOrder[$0] }
    }

    /// A random card not in `played`; once every song came, all but those in `keep` come back.
    func draw(played: inout Set<Track.ID>, keep: [Track] = []) -> Track? {
        var unplayed = cards.filter { !played.contains($0.id) }
        if unplayed.isEmpty {
            played = Set(keep.map(\.id))
            unplayed = cards.filter { !played.contains($0.id) }
        }
        guard let card = unplayed.randomElement() else { return nil }
        played.insert(card.id)
        return card
    }

    /// The card and `count - 1` other titles, shuffled; not two versions of one song.
    func options(for card: Track, count: Int) -> [Track]? {
        var titles: Set<String> = [card.title.lowercased()]
        let others = cards.shuffled().filter { titles.insert($0.title.lowercased()).inserted }.prefix(count - 1)
        return others.count == count - 1 ? ([card] + others).shuffled() : nil
    }

    /// Where a card belongs in a sorted timeline: after every card at or before its position.
    func slot(for card: Track, in timeline: [Track]) -> Int {
        let position = position(card) ?? 0
        return timeline.filter { (self.position($0) ?? 0) <= position }.count
    }

    func fits(_ card: Track, at slot: Int, in timeline: [Track]) -> Bool {
        guard let position = position(card) else { return false }
        return Self.fits(position, at: slot, in: timeline.compactMap(self.position))
    }

    /// Equal years (or albums) fit on either side.
    static func fits(_ year: Int, at slot: Int, in years: [Int]) -> Bool {
        guard slot >= 0, slot <= years.count else { return false }
        return (slot == 0 || years[slot - 1] <= year) && (slot == years.count || year <= years[slot])
    }
}
