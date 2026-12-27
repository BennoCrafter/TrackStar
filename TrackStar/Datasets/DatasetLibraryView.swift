import SQLiteData
import SwiftUI

/// The library as a sheet, from the dataset button on the game screen.
struct DatasetLibrarySheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            DatasetLibraryView()
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                    }
                }
        }
    }
}

/// A pack in the store: downloaded, in the repo's catalog, or both.
struct StorePack: Identifiable {
    var dataset: Dataset?
    var remote: RemoteDataset?

    var id: String {
        dataset?.id ?? remote?.id ?? ""
    }

    var name: String {
        dataset?.displayName ?? remote?.title ?? ""
    }

    var icon: String? {
        dataset?.icon ?? remote?.icon
    }
}

/// The song pack store: a featured pack, shelves of what's here and what's in the repo, search, and ways to make a pack.
struct DatasetLibraryView: View {
    @FetchAll(Dataset.order(by: \.displayName)) private var installed: [Dataset]

    @State private var catalog: [RemoteDataset] = []
    /// Fixed once the catalog is there, so downloading the featured pack doesn't swap it for another.
    @State private var featuredID: String?
    @State private var catalogError: String?
    @State private var isLoading = false
    @State private var error: String?
    @State private var search = ""
    @State private var deleting: Dataset?

    @State private var showingImporter = false
    @State private var importURL: URL?
    @State private var importName = ""

    private var installedPacks: [StorePack] {
        installed.map { dataset in StorePack(dataset: dataset, remote: catalog.first { $0.id == dataset.id }) }
    }

    private var available: [StorePack] {
        catalog.filter { remote in !installed.contains { $0.id == remote.id } }.map { StorePack(remote: $0) }
    }

    private var featured: StorePack? {
        (available + installedPacks).first { $0.id == featuredID }
    }

    private var found: [StorePack] {
        (installedPacks + available).filter { $0.name.localizedStandardContains(search) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                if search.isEmpty {
                    store
                } else {
                    results
                }
            }
            .padding(.vertical, 16)
            .animation(.snappy, value: installed)
        }
        .background { TintedBackground() }
        .overlay {
            if !search.isEmpty, found.isEmpty {
                ContentUnavailableView.search(text: search)
            }
        }
        .environment(\.colorScheme, .dark)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .navigationTitle("Song Packs")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search song packs")
        .refreshable { await loadCatalog() }
        .task {
            if catalog.isEmpty {
                await loadCatalog()
            }
        }
        .fileImporter(isPresented: $showingImporter, allowedContentTypes: [.json]) { result in
            if case let .success(url) = result {
                importName = url.deletingPathExtension().lastPathComponent
                importURL = url
            }
        }
        .alert("Name the Song Pack", isPresented: Binding(get: { importURL != nil }, set: {
            if !$0 {
                importURL = nil
            }
        })) {
            TextField("Name", text: $importName)
            Button("Import") {
                guard let url = importURL else { return }
                run { try Library.importFile(url, displayName: importName.isEmpty ? String(localized: "My Songs") : importName) }
            }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("Delete \(deleting?.displayName ?? "")?", isPresented: Binding(get: { deleting != nil }, set: {
            if !$0 {
                deleting = nil
            }
        }), titleVisibility: .visible, presenting: deleting) { dataset in
            Button("Delete", role: .destructive) { run { try Library.delete(dataset.id) } }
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

    // MARK: - Store

    @ViewBuilder
    private var store: some View {
        if let featured {
            featuredCard(featured)
        }
        shelf("On This Device", installedPacks.filter { $0.dataset?.isRemote == true })
        shelf("Your Own", installedPacks.filter { $0.dataset?.isRemote == false })
        catalogState
        shelf("Decades & Hits", available.filter { $0.remote?.isArtist == false })
        shelf("Artists", available.filter { $0.remote?.isArtist == true },
              detail: "One artist's songs. In the games you place them by album instead of year.")
        makeYourOwn
    }

    private func featuredCard(_ pack: StorePack) -> some View {
        VStack(spacing: 18) {
            NavigationLink { detail(pack) } label: {
                VStack(spacing: 18) {
                    PackCover(name: pack.name, icon: pack.icon, width: 170)
                        .padding(.top, 16)
                        .padding(.bottom, 28) // the tilted cards behind
                    Text(pack.name)
                        .font(.system(.largeTitle, design: .rounded, weight: .black))
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressableStyle())
            PackButton(pack: pack)
        }
        .padding(24)
        .background(PeriodGradient.gradient(for: PackCover.year(for: pack.name)).opacity(0.45), in: RoundedRectangle(cornerRadius: 32, style: .continuous))
        .padding(.horizontal, 20)
    }

    /// Hidden when empty.
    @ViewBuilder
    private func shelf(_ title: LocalizedStringKey, _ packs: [StorePack], detail: LocalizedStringKey? = nil) -> some View {
        if !packs.isEmpty {
            VStack(alignment: .leading, spacing: 14) {
                heading(title, detail: detail)
                ScrollView(.horizontal, showsIndicators: false) {
                    // Not lazy: a tile scrolled away would forget its running download.
                    HStack(alignment: .top, spacing: 20) {
                        ForEach(packs) { tile($0) }
                    }
                    .scrollTargetLayout()
                    .padding(.vertical, 8)
                }
                .contentMargins(.horizontal, 20, for: .scrollContent)
                .scrollTargetBehavior(.viewAligned)
                .scrollClipDisabled()
            }
        }
    }

    private func heading(_ title: LocalizedStringKey, detail: LocalizedStringKey? = nil) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(.title2, design: .rounded, weight: .heavy))
                .accessibilityAddTraits(.isHeader)
            if let detail {
                Text(detail).font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 20)
    }

    private func tile(_ pack: StorePack) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            NavigationLink { detail(pack) } label: {
                VStack(alignment: .leading, spacing: 10) {
                    PackCover(name: pack.name, icon: pack.icon, width: 112)
                        .frame(width: 150, height: 142, alignment: .bottomLeading)
                    Text(pack.name)
                        .font(.headline)
                        .multilineTextAlignment(.leading)
                        .lineLimit(2, reservesSpace: true)
                    if let dataset = pack.dataset {
                        Text("\(dataset.songCount) songs").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .buttonStyle(PressableStyle())
            .contextMenu { menu(pack) }
            PackButton(pack: pack)
        }
        .frame(width: 150, alignment: .leading)
    }

    @ViewBuilder
    private func menu(_ pack: StorePack) -> some View {
        if let dataset = pack.dataset {
            if !dataset.isActive {
                Button("Play", systemImage: "play.fill") { run { try Library.activate(dataset.id) } }
            }
            Button("Delete", systemImage: "trash", role: .destructive) { deleting = dataset }
        }
    }

    private func detail(_ pack: StorePack) -> some View {
        DatasetDetailView(id: pack.id, remote: pack.remote)
    }

    /// What stands in for the shelves of the catalog: loading, offline, or nothing left to get.
    @ViewBuilder
    private var catalogState: some View {
        if isLoading, catalog.isEmpty {
            ProgressView("Loading song packs…").frame(maxWidth: .infinity)
        } else if let catalogError {
            VStack(spacing: 12) {
                Label(catalogError, systemImage: "wifi.exclamationmark")
                    .foregroundStyle(.secondary)
                Button("Try Again") { Task { await loadCatalog() } }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 20)
        } else if !catalog.isEmpty, available.isEmpty {
            Text("You've got every song pack.")
                .foregroundStyle(.secondary)
                .padding(.horizontal, 20)
        }
    }

    private var results: some View {
        VStack(spacing: 20) {
            ForEach(found) { pack in
                HStack(spacing: 14) {
                    NavigationLink { detail(pack) } label: {
                        HStack(spacing: 14) {
                            DatasetIcon(name: pack.name, icon: pack.icon, size: 56)
                            Text(pack.name).font(.headline).multilineTextAlignment(.leading)
                            Spacer(minLength: 0)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(PressableStyle())
                    .contextMenu { menu(pack) }
                    PackButton(pack: pack)
                }
            }
        }
        .padding(.horizontal, 20)
    }

    // MARK: - Your own

    private var makeYourOwn: some View {
        VStack(alignment: .leading, spacing: 14) {
            heading("Make Your Own").padding(.horizontal, -20)
            NavigationLink { AppleMusicImportView() } label: {
                HStack(spacing: 20) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Make a Pack").font(.system(.title, design: .rounded, weight: .black))
                        Text("Build a deck from your Apple Music playlists and songs. It stays on this device, with cards to print.")
                            .font(.subheadline)
                            .opacity(0.9)
                    }
                    .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    CardFan(years: [1965, 1985, 2015], width: 78) {
                        Image(systemName: "plus").font(.system(size: 36, weight: .black))
                    }
                    .padding(.trailing, 22)
                }
                .foregroundStyle(.white)
                .padding(22)
                .background(PeriodGradient.gradient(for: 2020), in: RoundedRectangle(cornerRadius: 28, style: .continuous))
            }
            .buttonStyle(PressableStyle())

            Button { showingImporter = true } label: {
                row("Import songs.json", detail: "Already have a song list as a file? Its entries need an id, title, artist and year.") {
                    Image(systemName: "square.and.arrow.down").font(.title3.weight(.semibold))
                }
            }
            .buttonStyle(PressableStyle())

            Link(destination: Library.repositoryURL.appending(path: "tree/main/backend")) {
                row("Publish a Pack on GitHub", detail: "Opens GitHub. For people who want to build a pack themselves and share it with everyone.", opensOutside: true) {
                    Image("GitHubMark").resizable().scaledToFit().frame(width: 26, height: 26)
                }
            }
            .buttonStyle(PressableStyle())
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 24)
    }

    private func row(_ title: LocalizedStringKey, detail: LocalizedStringKey, opensOutside: Bool = false,
                     @ViewBuilder icon: () -> some View) -> some View {
        HStack(spacing: 14) {
            icon().frame(width: 32)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline)
                Text(detail).font(.footnote).foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            if opensOutside {
                Image(systemName: "arrow.up.right").font(.headline).foregroundStyle(.secondary)
            }
        }
        .foregroundStyle(.white)
        .padding(16)
        .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    // MARK: - Actions

    private func loadCatalog() async {
        isLoading = true
        defer { isLoading = false }
        do {
            catalog = try await Library.catalog()
            catalogError = nil
        } catch {
            // Leaving the screen cancels the download; that's no connection problem.
            guard !Task.isCancelled else { return }
            catalogError = String(localized: "Couldn't load the song packs. Check your connection and pull to refresh.")
        }
        if featuredID == nil {
            // Another one every day, from what isn't here yet.
            let day = Calendar.current.ordinality(of: .day, in: .era, for: .now) ?? 0
            let choices = available.isEmpty ? installedPacks : available
            featuredID = choices.isEmpty ? nil : choices[day % choices.count].id
        }
        // Launch isn't the only time to update: pull to refresh should pick up a version pushed since.
        await Library.updateAll()
    }

    private func run(_ action: () throws -> Void) {
        do { try action() } catch { self.error = error.localizedDescription }
    }
}

/// Get, its progress, Play, or Playing: whatever is next for a pack. Shows its own error.
struct PackButton: View {
    let pack: StorePack

    @State private var isDownloading = false
    @State private var error: String?

    var body: some View {
        Group {
            if let dataset = pack.dataset {
                if dataset.isActive {
                    Label("Playing", systemImage: "checkmark")
                        .font(.subheadline.bold())
                        .foregroundStyle(Color.accentColor)
                        .frame(minHeight: 34)
                } else {
                    button("Play", systemImage: "play.fill") {
                        do { try Library.activate(dataset.id) } catch { self.error = error.localizedDescription }
                    }
                }
            } else if let remote = pack.remote {
                button("Get", systemImage: "arrow.down") {
                    isDownloading = true
                    Task {
                        do { try await Library.install(remote) } catch { self.error = error.localizedDescription }
                        isDownloading = false
                    }
                }
                .opacity(isDownloading ? 0 : 1)
                .overlay {
                    if isDownloading {
                        ProgressView()
                    }
                }
                .disabled(isDownloading)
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

    private func button(_ title: LocalizedStringKey, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .labelStyle(.titleAndIcon)
                .font(.subheadline.bold())
                .padding(.horizontal, 16)
                .frame(minHeight: 34)
                .background(.white.opacity(0.18), in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel("\(Text(title)) \(pack.name)")
    }
}

/// A rounded square with the dataset's initial, colored by its name so it stays the same.
struct DatasetIcon: View {
    let name: String
    /// An SF Symbol name or an emoji; the first letter of the name without one.
    var icon: String?
    var size: CGFloat = 36

    var body: some View {
        PackSymbol(name: name, icon: icon)
        .font(.system(size: size * 0.45, weight: .bold, design: .rounded))
        .foregroundStyle(.white)
        .frame(width: size, height: size)
        .background(
            PeriodGradient.gradient(for: PackCover.year(for: name)),
            in: RoundedRectangle(cornerRadius: size * 0.25, style: .continuous)
        )
        .accessibilityHidden(true)
    }
}

#Preview {
    let _ = prepareDependencies { $0.defaultDatabase = try! Schema.appDatabase() }
    DatasetLibrarySheet()
}
