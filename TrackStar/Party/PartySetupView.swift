import SQLiteData
import SwiftUI

/// What a new game starts with.
struct PartySetup {
    /// In seat order.
    var players: [PartyPlayer]
    var datasetIDs: [String]
}

/// A new game without cards: who plays, in which order, then which song packs.
struct PartySetupView: View {
    let mode: PartyMode
    let start: (PartySetup) throws -> Void
    let close: () -> Void

    @FetchAll(Player.order(by: \.name)) private var saved: [Player]
    /// In the order they were picked; reordered as seats.
    @State private var selected: [String] = []
    @State private var rookies: Set<String> = []
    @State private var newName = ""
    @FocusState private var isAdding: Bool

    var body: some View {
        NavigationStack {
            List {
                rulesSection
                Section {
                    TextField("Add a player", text: $newName)
                        .focused($isAdding)
                        .submitLabel(.done)
                        .onSubmit(add)
                    ForEach(saved) { player in
                        Button { toggle(player.name) } label: {
                            HStack {
                                Text(player.name)
                                Spacer()
                                if selected.contains(player.name) {
                                    Image(systemName: "checkmark.circle.fill").foregroundStyle(mode.tint)
                                }
                            }
                        }
                        .foregroundStyle(.primary)
                    }
                    .onDelete(perform: forget)
                } header: {
                    Text("Players")
                } footer: {
                    Text("\(Text(mode.playerLabel)). Players are remembered for the next game. Swipe left to forget one.")
                }
            }
            .navigationTitle(mode.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", action: close)
                }
                ToolbarItem(placement: .confirmationAction) {
                    NavigationLink("Next") {
                        if mode.hasTurns {
                            seats
                        } else {
                            PackPicker(mode: mode) { try start(PartySetup(players: players, datasetIDs: $0)) }
                        }
                    }
                    .disabled(!mode.players.contains(selected.count))
                }
            }
        }
        .tint(mode.tint)
        #if DEBUG
            .task {
                if let setup = Demo.setup {
                    try? start(setup)
                }
            }
        #endif
    }

    private var players: [PartyPlayer] {
        selected.map { PartyPlayer(name: $0, isRookie: rookies.contains($0), timeline: []) }
    }

    private var rulesSection: some View {
        Section {
            ForEach(Array(mode.rules.enumerated()), id: \.offset) { index, rule in
                Label { Text(rule) } icon: {
                    Text("\(index + 1)")
                        .font(.caption.bold())
                        .foregroundStyle(.white)
                        .frame(width: 22, height: 22)
                        .background(mode.tint, in: Circle())
                }
                .font(.subheadline)
            }
        } header: {
            Label { Text(mode.tagline) } icon: { Image(systemName: mode.systemImage) }
        }
    }

    /// Issue #10: everyone sits in the order the phone goes round, so whose turn it is is plain.
    private var seats: some View {
        List {
            Section {
                ForEach(selected, id: \.self) { name in
                    HStack(spacing: 12) {
                        Text("\((selected.firstIndex(of: name) ?? 0) + 1)")
                            .font(.headline.monospacedDigit())
                            .foregroundStyle(.white)
                            .frame(width: 28, height: 28)
                            .background(mode.tint, in: Circle())
                        Text(name)
                        Spacer()
                        if mode.hasLevels {
                            Button {
                                rookies.formSymmetricDifference([name])
                            } label: {
                                Text(rookies.contains(name) ? "Rookie" : "Pro")
                                    .font(.caption.bold())
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 4)
                                    .background((rookies.contains(name) ? Color.yellow : .secondary).opacity(0.25), in: Capsule())
                            }
                            .buttonStyle(.plain)
                            .accessibilityHint("Rookies see the era's color as a hint.")
                        }
                    }
                }
                .onMove { selected.move(fromOffsets: $0, toOffset: $1) }
            } header: {
                Text("Seat Order")
            } footer: {
                Text(mode.hasLevels
                    ? "Sit around the table in this order; the phone goes round. Drag to reorder. Tap Pro or Rookie: rookies see the era's color as a hint."
                    : "Sit around the table in this order; the phone goes round. Drag to reorder.")
            }
            Section {
                Button("Shuffle Seats", systemImage: "shuffle") {
                    withAnimation { selected.shuffle() }
                }
            }
        }
        .environment(\.editMode, .constant(.active))
        .navigationTitle("Who Sits Where?")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                NavigationLink("Next") {
                    PackPicker(mode: mode) { try start(PartySetup(players: players, datasetIDs: $0)) }
                }
            }
        }
    }

    private func add() {
        let name = newName.trimmingCharacters(in: .whitespaces)
        newName = ""
        guard !name.isEmpty else { return }
        // The names are unique ignoring case, like in the database.
        if let existing = saved.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) {
            if !selected.contains(existing.name) {
                selected.append(existing.name)
            }
        } else {
            @Dependency(\.defaultDatabase) var database
            do {
                try database.write { db in try Player.insert { Player.Draft(name: name) }.execute(db) }
                selected.append(name)
            } catch {
                logger.error("Saving player \(name) failed: \(error)")
            }
        }
        isAdding = true // the next name
    }

    private func toggle(_ name: String) {
        if let index = selected.firstIndex(of: name) {
            selected.remove(at: index)
        } else if mode.players.upperBound == 1 {
            selected = [name]
        } else {
            selected.append(name)
        }
    }

    private func forget(_ offsets: IndexSet) {
        @Dependency(\.defaultDatabase) var database
        for index in offsets {
            let player = saved[index]
            selected.removeAll { $0 == player.name }
            try? database.write { db in try Player.find(player.id).delete().execute(db) }
        }
    }
}

/// One or more song packs, mixed into one deck (issue #6).
struct PackPicker: View {
    let mode: PartyMode
    let start: ([String]) throws -> Void

    @FetchAll(Dataset.order(by: \.displayName)) private var datasets: [Dataset]
    @State private var picked: Set<String> = []
    @State private var showingLibrary = false
    @State private var error: String?

    var body: some View {
        List {
            Section {
                ForEach(datasets) { dataset in
                    Button {
                        picked.formSymmetricDifference([dataset.id])
                    } label: {
                        HStack(spacing: 12) {
                            DatasetIcon(name: dataset.displayName, icon: dataset.icon)
                            VStack(alignment: .leading) {
                                Text(dataset.displayName)
                                Text("\(dataset.songCount) songs").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: picked.contains(dataset.id) ? "checkmark.circle.fill" : "circle")
                                .font(.title3)
                                .foregroundStyle(picked.contains(dataset.id) ? mode.tint : .secondary)
                                .contentTransition(.symbolEffect(.replace))
                        }
                    }
                    .foregroundStyle(.primary)
                }
            } footer: {
                if datasets.isEmpty {
                    Text("Download a song pack to play.")
                } else {
                    Text("Pick several to mix them into one deck. Mixed artist packs are placed by year.")
                }
            }
            Section {
                Button("Get Song Packs") { showingLibrary = true }
            }
        }
        .navigationTitle("Which Songs?")
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            Button(action: begin) {
                Text(picked.count > 1 ? "Start with \(picked.count) Packs" : "Start")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            .controlSize(.large)
            .disabled(picked.isEmpty)
            .padding()
        }
        .sheet(isPresented: $showingLibrary) { DatasetLibrarySheet() }
        .onAppear {
            if picked.isEmpty, let active = datasets.first(where: \.isActive) ?? datasets.first {
                picked = [active.id]
            }
        }
        .alert("Can't Start", isPresented: Binding(get: { error != nil }, set: {
            if !$0 {
                error = nil
            }
        })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(error ?? "")
        }
    }

    private func begin() {
        do {
            // The order of the list, so a saved game finds the same deck.
            try start(datasets.map(\.id).filter(picked.contains))
        } catch {
            self.error = error.localizedDescription
        }
    }
}
