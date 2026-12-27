import MusicKit
import SwiftUI

/// A song picked for a new pack.
struct DeckSong: Identifiable {
    /// The same song from a playlist, the library and the catalog has three ids, so go by what's on the card.
    let id: String
    let title: String
    let artist: String
    var year: Int?
    let album: String?
    let artwork: Artwork?

    init(title: String, artist: String, releaseDate: Date?, album: String?, artwork: Artwork?) {
        id = "\(title)|\(artist)".lowercased()
        self.title = title
        self.artist = artist
        year = releaseDate.map { Calendar.current.component(.year, from: $0) }
        self.album = album
        self.artwork = artwork
    }

    init(_ song: Song) {
        self.init(title: song.title, artist: song.artistName, releaseDate: song.releaseDate, album: song.albumTitle, artwork: song.artwork)
    }
}

/// Builds a pack from Apple Music: tap playlists and songs, and they land in the deck at the bottom.
/// The review names it and fixes years; the app prints its cards.
struct AppleMusicImportView: View {
    @State private var playlists: MusicItemCollection<Playlist> = []
    @State private var recent: [DeckSong] = []
    @State private var libraryResults: [DeckSong] = []
    @State private var catalogResults: [DeckSong] = []
    @State private var search = ""

    @State private var deck: [DeckSong] = []
    /// The songs each picked playlist brought in, so a second tap takes them out again.
    @State private var pickedPlaylists: [Playlist.ID: Set<DeckSong.ID>] = [:]
    @State private var loadingPlaylist: Playlist.ID?

    @State private var isDenied = false
    @State private var isLoading = true
    @State private var confirmingDiscard = false
    @State private var error: String?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var foundPlaylists: [Playlist] {
        search.isEmpty ? Array(playlists) : playlists.filter { $0.name.localizedStandardContains(search) }
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                if !foundPlaylists.isEmpty {
                    heading("Playlists")
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 16)], spacing: 20) {
                        ForEach(foundPlaylists) { playlistTile($0) }
                    }
                    .padding(.bottom, 18)
                }
                if search.isEmpty {
                    songs("Recently Added", recent)
                } else {
                    songs("In Your Library", libraryResults)
                    songs("On Apple Music", catalogResults.filter { song in !libraryResults.contains { $0.id == song.id } })
                }
            }
            .padding(20)
        }
        .background { TintedBackground() }
        .overlay { emptyState }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !deck.isEmpty {
                deckBar.transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .environment(\.colorScheme, .dark)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .navigationTitle("Make a Pack")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Playlists, songs or artists")
        // Going back would throw the deck away without asking.
        .navigationBarBackButtonHidden(!deck.isEmpty)
        .toolbar {
            if !deck.isEmpty {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { confirmingDiscard = true }
                }
            }
        }
        .confirmationDialog("Discard this pack?", isPresented: $confirmingDiscard, titleVisibility: .visible) {
            Button("Discard \(deck.count) Songs", role: .destructive) { dismiss() }
        }
        .alert("Something Went Wrong", isPresented: Binding(get: { error != nil }, set: {
            if !$0 {
                error = nil
            }
        })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(error ?? "")
        }
        .sensoryFeedback(.impact(weight: .light), trigger: deck.count)
        // Restarts on every keystroke; the sleep debounces typing.
        .task(id: search) {
            if !search.isEmpty {
                try? await Task.sleep(for: .milliseconds(300))
            }
            guard !Task.isCancelled else { return }
            await load()
        }
    }

    // MARK: - Choices

    @ViewBuilder
    private var emptyState: some View {
        if isDenied {
            ContentUnavailableView {
                Label("No Access to Apple Music", systemImage: "music.note")
            } description: {
                Text("Allow TrackStar to access Apple Music in the Settings app.")
            } actions: {
                Button("Open Settings") { openURL(URL(string: UIApplication.openSettingsURLString)!) }
                    .buttonStyle(StageButtonStyle())
            }
        } else if foundPlaylists.isEmpty, search.isEmpty ? recent.isEmpty : libraryResults.isEmpty && catalogResults.isEmpty {
            if isLoading {
                ProgressView().controlSize(.large)
            } else if search.isEmpty {
                ContentUnavailableView("Your Library Is Empty", systemImage: "music.note.list", description: Text("Search for songs on Apple Music instead."))
            } else {
                ContentUnavailableView.search(text: search)
            }
        }
    }

    private func heading(_ title: LocalizedStringKey) -> some View {
        Text(title)
            .font(.system(.title2, design: .rounded, weight: .heavy))
            .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder
    private func songs(_ title: LocalizedStringKey, _ songs: [DeckSong]) -> some View {
        if !songs.isEmpty {
            heading(title)
            ForEach(songs) { songRow($0) }
        }
    }

    private func playlistTile(_ playlist: Playlist) -> some View {
        let isPicked = pickedPlaylists[playlist.id] != nil
        return Button { Task { await toggle(playlist) } } label: {
            VStack(alignment: .leading, spacing: 8) {
                Color.white.opacity(0.1)
                    .aspectRatio(1, contentMode: .fit)
                    .overlay {
                        if let artwork = playlist.artwork {
                            GeometryReader { ArtworkImage(artwork, width: $0.size.width, height: $0.size.width) }
                        } else {
                            Image(systemName: "music.note.list").font(.largeTitle).foregroundStyle(.secondary)
                        }
                    }
                    .overlay {
                        if loadingPlaylist == playlist.id {
                            Color.black.opacity(0.5)
                            ProgressView().controlSize(.large)
                        } else if isPicked {
                            Color.black.opacity(0.45)
                            Image(systemName: "checkmark.circle.fill").font(.system(size: 44)).foregroundStyle(.white, Color.accentColor)
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                Text(playlist.name).font(.subheadline.weight(.semibold)).lineLimit(1)
            }
        }
        .buttonStyle(PressableStyle())
        .disabled(loadingPlaylist != nil)
        .accessibilityAddTraits(isPicked ? .isSelected : [])
    }

    private func songRow(_ song: DeckSong) -> some View {
        let isPicked = deck.contains { $0.id == song.id }
        return Button {
            change {
                if isPicked {
                    deck.removeAll { $0.id == song.id }
                } else {
                    deck.append(song)
                }
            }
        } label: {
            HStack(spacing: 12) {
                cover(song, size: 48)
                VStack(alignment: .leading, spacing: 2) {
                    Text(song.title).font(.headline)
                    Text([song.artist, song.year.map(String.init)].compactMap(\.self).joined(separator: " · "))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .lineLimit(1)
                Spacer(minLength: 0)
                Image(systemName: isPicked ? "checkmark.circle.fill" : "plus.circle")
                    .font(.title2)
                    .foregroundStyle(isPicked ? Color.accentColor : .secondary)
                    .contentTransition(.symbolEffect(.replace))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityAddTraits(isPicked ? .isSelected : [])
    }

    private func cover(_ song: DeckSong, size: CGFloat) -> some View {
        CardBlank(year: song.year, width: size) {
            if let artwork = song.artwork {
                ArtworkImage(artwork, width: size, height: size)
            } else {
                Image(systemName: "music.note").font(.system(size: size * 0.4, weight: .bold))
            }
        }
        .accessibilityHidden(true)
    }

    // MARK: - Deck

    private var deckBar: some View {
        HStack(spacing: 16) {
            ZStack {
                ForEach(deck.suffix(4)) { song in
                    let behind = deck.last.map { $0.id == song.id } == true ? 0 : Double(deck.count - 1 - (deck.firstIndex { $0.id == song.id } ?? 0))
                    cover(song, size: 58)
                        .rotationEffect(.degrees(behind * -9), anchor: .bottomTrailing)
                        // New cards drop from the list onto the stack.
                        .transition(.asymmetric(
                            insertion: reduceMotion ? .opacity : .offset(y: -280).combined(with: .scale(scale: 1.8)).combined(with: .opacity),
                            removal: .opacity
                        ))
                }
            }
            .frame(width: 84, height: 66, alignment: .trailing)
            Text("\(deck.count) songs")
                .font(.headline.monospacedDigit())
                .contentTransition(.numericText())
            Spacer(minLength: 0)
            NavigationLink("Review") {
                PackReviewView(songs: $deck) { dismiss() }
            }
            .buttonStyle(StageButtonStyle())
            .disabled(loadingPlaylist != nil)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .background(Color(white: 0.14), in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
    }

    private func change(_ action: () -> Void) {
        withAnimation(.spring(response: 0.5, dampingFraction: 0.75), action)
    }

    private func toggle(_ playlist: Playlist) async {
        if let songs = pickedPlaylists[playlist.id] {
            // Songs another picked playlist also has stay in.
            let kept = pickedPlaylists.filter { $0.key != playlist.id }.values.reduce(into: Set()) { $0.formUnion($1) }
            change {
                pickedPlaylists[playlist.id] = nil
                deck.removeAll { songs.contains($0.id) && !kept.contains($0.id) }
            }
            return
        }
        loadingPlaylist = playlist.id
        defer { loadingPlaylist = nil }
        do {
            var tracks = try await playlist.with([.tracks]).tracks ?? []
            while tracks.hasNextBatch, let next = try await tracks.nextBatch() {
                tracks += next
            }
            let songs = tracks.map { DeckSong(title: $0.title, artist: $0.artistName, releaseDate: $0.releaseDate, album: $0.albumTitle, artwork: $0.artwork) }
            guard !songs.isEmpty else {
                error = String(localized: "“\(playlist.name)” has no songs.")
                return
            }
            change {
                var inDeck = Set(deck.map(\.id))
                pickedPlaylists[playlist.id] = Set(songs.map(\.id)).subtracting(
                    // Picked one by one before: they stay when the playlist goes.
                    inDeck.subtracting(pickedPlaylists.values.reduce(into: Set()) { $0.formUnion($1) })
                )
                deck += songs.filter { inDeck.insert($0.id).inserted }
            }
        } catch {
            self.error = error.localizedDescription
        }
    }

    // MARK: - Apple Music

    private func load() async {
        guard await MusicAuthorization.request() == .authorized else {
            isDenied = true
            isLoading = false
            return
        }
        isDenied = false
        isLoading = true
        do {
            if search.isEmpty {
                libraryResults = []
                catalogResults = []
                guard playlists.isEmpty, recent.isEmpty else {
                    isLoading = false
                    return
                }
                var playlistRequest = MusicLibraryRequest<Playlist>()
                playlistRequest.sort(by: \.name, ascending: true)
                var songRequest = MusicLibraryRequest<Song>()
                songRequest.sort(by: \.libraryAddedDate, ascending: false)
                songRequest.limit = 50
                playlists = try await playlistRequest.response().items
                recent = unique(try await songRequest.response().items)
            } else {
                var request = MusicLibraryRequest<Song>()
                request.filter(text: search)
                request.limit = 50
                let library = unique(try await request.response().items)
                guard !Task.isCancelled else { return }
                libraryResults = library
                var catalogRequest = MusicCatalogSearchRequest(term: search, types: [Song.self])
                catalogRequest.limit = 25
                let catalog = unique(try await catalogRequest.response().songs)
                guard !Task.isCancelled else { return }
                catalogResults = catalog
            }
        } catch {
            // The next keystroke canceled it.
            guard !Task.isCancelled else { return }
            catalogResults = []
            self.error = error.localizedDescription
        }
        isLoading = false
    }

    private func unique(_ songs: MusicItemCollection<Song>) -> [DeckSong] {
        var seen: Set<DeckSong.ID> = []
        return songs.map(DeckSong.init).filter { seen.insert($0.id).inserted }
    }
}

/// The last step: name, icon, and a look at every card, because Apple Music often has a remaster's year.
private struct PackReviewView: View {
    @Binding var songs: [DeckSong]
    let onCreated: () -> Void

    @State private var name = ""
    /// Nil: the first letter of the name.
    @State private var icon: String? = "music.note"
    @State private var editing: DeckSong?
    @State private var error: String?

    private static let icons: [String?] = [
        "music.note", "guitars.fill", "headphones", "radio.fill", "opticaldisc.fill", "music.mic", "pianokeys",
        "star.fill", "heart.fill", "flame.fill", "sun.max.fill", "snowflake", "car.fill", "party.popper.fill", "crown.fill", "bolt.fill", nil,
    ]

    private var title: String {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? String(localized: "My Songs") : trimmed
    }

    private var missingYears: Int {
        songs.count { $0.year == nil }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                PackCover(name: title, icon: icon, width: 150)
                    .padding(.top, 40)
                TextField("My Songs", text: $name)
                    .font(.system(.title, design: .rounded, weight: .black))
                    .multilineTextAlignment(.center)
                    .submitLabel(.done)
                    .padding(.vertical, 12)
                    .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .padding(.horizontal, 20)
                    .accessibilityLabel("Name")
                iconPicker
                VStack(spacing: 6) {
                    Text("Check the Years").font(.system(.title2, design: .rounded, weight: .heavy))
                    Text("Apple Music sometimes has the date of a remaster or compilation. Tap a card to fix its year or remove it.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    if missingYears > 0 {
                        Label("Cards without a year: \(missingYears)", systemImage: "exclamationmark.triangle.fill")
                            .font(.subheadline.bold())
                            .foregroundStyle(.yellow)
                    }
                }
                .multilineTextAlignment(.center)
                .padding(.horizontal, 20)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 12)], spacing: 12) {
                    ForEach(Array(songs.enumerated()), id: \.element.id) { index, song in
                        Button { editing = song } label: {
                            MiniCard(track: Track(id: index, datasetID: "", number: index + 1, title: song.title, artist: song.artist, year: song.year, album: song.album), width: 104)
                        }
                        .buttonStyle(PressableStyle())
                        .accessibilityHint("Fix the year or remove the card.")
                    }
                }
                .padding(.horizontal, 20)
            }
            .padding(.bottom, 24)
        }
        .scrollDismissesKeyboard(.immediately)
        .background { TintedBackground(year: PackCover.year(for: title)) }
        .safeAreaInset(edge: .bottom) {
            Button("Create Pack with \(songs.count) Songs", systemImage: "checkmark", action: create)
                .buttonStyle(StageButtonStyle(fillsWidth: true))
                .disabled(songs.isEmpty)
                .padding(.horizontal, 20)
                .padding(.bottom, 8)
        }
        .environment(\.colorScheme, .dark)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .navigationTitle("Review")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editing) { song in
            YearSheet(song: song) { year in
                guard let index = songs.firstIndex(where: { $0.id == song.id }) else { return }
                withAnimation { songs[index].year = year }
            } remove: {
                withAnimation { songs.removeAll { $0.id == song.id } }
            }
        }
        .alert("Something Went Wrong", isPresented: Binding(get: { error != nil }, set: {
            if !$0 {
                error = nil
            }
        })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(error ?? "")
        }
    }

    private var iconPicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(Self.icons, id: \.self) { choice in
                    Button { withAnimation(.snappy) { icon = choice } } label: {
                        PackSymbol(name: title, icon: choice)
                            .font(.title2.bold())
                            .foregroundStyle(icon == choice ? .black : .white)
                            .frame(width: 52, height: 52)
                            .background(.white.opacity(icon == choice ? 1 : 0.12), in: Circle())
                    }
                    .buttonStyle(PressableStyle())
                    .accessibilityAddTraits(icon == choice ? .isSelected : [])
                }
            }
        }
        .contentMargins(.horizontal, 20, for: .scrollContent)
        .sensoryFeedback(.selection, trigger: icon)
    }

    private func create() {
        do {
            try Library.createLocal(displayName: title, icon: icon, songs: songs.enumerated().map { index, song in
                SongEntry(id: index + 1, title: song.title, artist: song.artist, year: song.year, album: song.album)
            })
            onCreated()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// The year wheel for one card.
private struct YearSheet: View {
    let song: DeckSong
    let save: (Int) -> Void
    let remove: () -> Void

    @State private var year: Int
    @Environment(\.dismiss) private var dismiss

    private static let currentYear = Calendar.current.component(.year, from: .now)

    init(song: DeckSong, save: @escaping (Int) -> Void, remove: @escaping () -> Void) {
        self.song = song
        self.save = save
        self.remove = remove
        _year = State(initialValue: song.year ?? 2000)
    }

    var body: some View {
        VStack(spacing: 16) {
            VStack(spacing: 4) {
                Text(song.title).font(.title3.bold())
                Text(song.artist).foregroundStyle(.secondary)
            }
            .lineLimit(2)
            .multilineTextAlignment(.center)
            Picker("Year", selection: $year) {
                ForEach(min(1900, year) ... max(Self.currentYear, year), id: \.self) { year in
                    Text(String(year)).font(.system(.title, design: .rounded, weight: .bold)).tag(year)
                }
            }
            .pickerStyle(.wheel)
            Button("Save Year", systemImage: "checkmark") {
                save(year)
                dismiss()
            }
            .buttonStyle(StageButtonStyle(fillsWidth: true))
            Button("Remove Card", systemImage: "trash", role: .destructive) {
                remove()
                dismiss()
            }
            .font(.headline)
            .frame(minHeight: 44)
        }
        .padding(24)
        .presentationDetents([.height(440)])
        .preferredColorScheme(.dark)
    }
}
