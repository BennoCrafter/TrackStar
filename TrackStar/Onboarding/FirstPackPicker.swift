import SQLiteData
import SwiftUI

/// The repo's song packs as covers; a tap downloads one.
struct FirstPackPicker: View {
    @FetchAll private var installed: [Dataset]
    @State private var catalog: [RemoteDataset] = []
    @State private var downloading: Set<String> = []
    @State private var catalogFailed = false
    @State private var error: String?

    var body: some View {
        Group {
            if !catalog.isEmpty {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 16, alignment: .top)], spacing: 24) {
                    ForEach(catalog, content: tile)
                }
            } else if catalogFailed {
                ContentUnavailableView {
                    Label("Couldn't Load the Song Packs", systemImage: "wifi.exclamationmark")
                } description: {
                    Text("Check your connection. You can also get song packs later.")
                } actions: {
                    Button("Try Again") { Task { await load() } }
                        .buttonStyle(StageButtonStyle())
                }
            } else {
                ProgressView()
                    .controlSize(.large)
                    .frame(maxWidth: .infinity, minHeight: 240)
            }
        }
        .task { await load() }
        .alert("Couldn't Download the Song Pack", isPresented: Binding(get: { error != nil }, set: {
            if !$0 {
                error = nil
            }
        })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(error ?? "")
        }
    }

    private func tile(_ pack: RemoteDataset) -> some View {
        let isInstalled = installed.contains { $0.id == pack.id }
        let isDownloading = downloading.contains(pack.id)
        return Button { Task { await download(pack) } } label: {
            VStack(spacing: 10) {
                PackCover(name: pack.title, icon: pack.icon, width: 68)
                    .padding(.top, 10)
                Text(pack.title)
                    .font(.subheadline.bold())
                    .lineLimit(2, reservesSpace: true)
                Group {
                    if isDownloading {
                        ProgressView()
                    } else if isInstalled {
                        Image(systemName: "checkmark.circle.fill").font(.title3).foregroundStyle(.green)
                    } else {
                        Text("Get")
                            .font(.subheadline.bold())
                            .padding(.horizontal, 16)
                            .padding(.vertical, 5)
                            .background(.white.opacity(0.15), in: Capsule())
                    }
                }
                .frame(height: 30)
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .disabled(isInstalled || isDownloading)
        .accessibilityLabel(pack.title)
        .accessibilityValue(isDownloading ? Text("Downloading") : isInstalled ? Text("Downloaded") : Text("Not downloaded"))
    }

    private func load() async {
        guard catalog.isEmpty else { return }
        catalogFailed = false
        do {
            let all = try await Library.catalog()
            // Mixed packs first: placing by year is the easier start.
            catalog = all.filter { !$0.isArtist } + all.filter(\.isArtist)
            catalogFailed = all.isEmpty
        } catch is CancellationError {
        } catch {
            catalogFailed = !Task.isCancelled
        }
    }

    private func download(_ pack: RemoteDataset) async {
        guard downloading.insert(pack.id).inserted else { return }
        defer { downloading.remove(pack.id) }
        do {
            try await Library.install(pack)
        } catch {
            self.error = error.localizedDescription
        }
    }
}
