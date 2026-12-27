import SQLiteData
import SwiftUI

/// What a new game starts with.
struct PartySetup {
    /// In seat order.
    var players: [PartyPlayer]
    var datasetIDs: [String]
}

/// A new game without cards: everyone around one table, then the song packs.
struct PartySetupView: View {
    let mode: PartyMode
    let start: (PartySetup) throws -> Void
    let close: () -> Void

    @FetchAll(Player.order(by: \.name)) private var saved: [Player]
    /// In seat order, clockwise from the top.
    @State private var seated: [String] = []
    @State private var rookies: Set<String> = []
    @State private var newName = ""
    @State private var showingRules = false
    @FocusState private var isAdding: Bool

    private var missing: Int {
        max(0, mode.players.lowerBound - seated.count)
    }

    private var isFull: Bool {
        seated.count >= mode.players.upperBound
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    SeatingTable(mode: mode, seated: $seated, rookies: $rookies)
                    Text(hint)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    people
                }
                .padding(20)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .background { TintedBackground(year: GameMode.party(mode).year) }
            .safeAreaInset(edge: .bottom) {
                NavigationLink {
                    PackPicker(mode: mode) { try start(PartySetup(players: players, datasetIDs: $0)) }
                } label: {
                    if missing > 0 {
                        Text("\(missing) more to go")
                    } else {
                        Label("Choose Songs", systemImage: "square.stack.fill")
                    }
                }
                .buttonStyle(StageButtonStyle(fillsWidth: true))
                .disabled(missing > 0)
                .frame(maxWidth: 520)
                .padding(.horizontal, 20)
                .padding(.bottom, 8)
            }
            .navigationTitle(mode.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.hidden, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", action: close)
                }
                ToolbarItem(placement: .primaryAction) {
                    Button { showingRules = true } label: { Label("Rules", systemImage: "questionmark") }
                }
            }
            .sheet(isPresented: $showingRules) { RulesSheet(mode: mode) }
        }
        .tint(.white)
        #if DEBUG
            .task {
                if let setup = Demo.setup {
                    try? start(setup)
                } else if Demo.opens(mode.rawValue) {
                    seated = Demo.players
                    rookies = ["Ben"]
                }
            }
        #endif
    }

    private var players: [PartyPlayer] {
        seated.map { PartyPlayer(name: $0, isRookie: mode.hasLevels && rookies.contains($0), timeline: []) }
    }

    private var hint: LocalizedStringKey {
        if seated.isEmpty {
            return "Tap everyone who's playing. They're remembered for next time."
        }
        return mode.hasLevels
            ? "The phone goes round clockwise. Drag to swap seats. Tap a player for Rookie: they see the era's color as a hint."
            : "The phone goes round clockwise. Drag to swap seats."
    }

    // MARK: - People

    private var people: some View {
        VStack(spacing: 16) {
            HStack(spacing: 10) {
                Image(systemName: "person.badge.plus").foregroundStyle(.secondary)
                TextField("Add a player", text: $newName)
                    .focused($isAdding)
                    .submitLabel(.done)
                    .textInputAutocapitalization(.words)
                    .onSubmit(add)
                if !newName.isEmpty {
                    Button("Add", action: add).font(.headline)
                }
            }
            .padding(.horizontal, 18)
            .frame(minHeight: 50)
            .background(.white.opacity(0.12), in: Capsule())

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 74), spacing: 8)], spacing: 14) {
                ForEach(saved) { player in
                    let isSeated = seated.contains(player.name)
                    Button { toggle(player.name) } label: {
                        VStack(spacing: 6) {
                            PlayerAvatar(name: player.name, size: 56)
                                .opacity(isSeated ? 1 : 0.55)
                                .overlay(alignment: .bottomTrailing) {
                                    if isSeated {
                                        Image(systemName: "checkmark.circle.fill")
                                            .font(.title3)
                                            .foregroundStyle(.black, .white)
                                            .transition(.scale)
                                    }
                                }
                            Text(player.name).font(.footnote.weight(.semibold)).lineLimit(1)
                        }
                        .frame(maxWidth: .infinity)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(PressableStyle())
                    .disabled(!isSeated && isFull)
                    .accessibilityAddTraits(isSeated ? .isSelected : [])
                    .contextMenu {
                        Button("Forget \(player.name)", systemImage: "trash", role: .destructive) { forget(player) }
                    }
                }
            }
        }
        .sensoryFeedback(.selection, trigger: seated)
    }

    private func add() {
        let name = newName.trimmingCharacters(in: .whitespaces)
        newName = ""
        guard !name.isEmpty else { return }
        isAdding = true // the next name
        // The names are unique ignoring case, like in the database.
        if let existing = saved.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) {
            seat(existing.name)
            return
        }
        @Dependency(\.defaultDatabase) var database
        do {
            try database.write { db in try Player.insert { Player.Draft(name: name) }.execute(db) }
            seat(name)
        } catch {
            logger.error("Saving player \(name) failed: \(error)")
        }
    }

    private func seat(_ name: String) {
        guard !seated.contains(name), !isFull else { return }
        withAnimation(.spring(response: 0.4, dampingFraction: 0.7)) { seated.append(name) }
    }

    private func toggle(_ name: String) {
        if seated.contains(name) {
            withAnimation(.snappy) { seated.removeAll { $0 == name } }
        } else {
            seat(name)
        }
    }

    private func forget(_ player: Player) {
        @Dependency(\.defaultDatabase) var database
        do {
            try database.write { db in try Player.find(player.id).delete().execute(db) }
            withAnimation { seated.removeAll { $0 == player.name } }
        } catch {
            logger.error("Forgetting player \(player.name) failed: \(error)")
        }
    }
}

/// The players around a round table. Drag one onto another to swap; tap for Rookie or Pro.
private struct SeatingTable: View {
    let mode: PartyMode
    @Binding var seated: [String]
    @Binding var rookies: Set<String>
    @State private var dragged: String?
    @State private var dragOffset: CGSize = .zero

    /// Empty chairs up to the fewest players the game needs.
    private var seats: Int {
        max(seated.count, mode.players.lowerBound)
    }

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size.width
            let avatar = size * (seats > 6 ? 0.15 : 0.18)
            ZStack {
                Circle()
                    .fill(.white.opacity(0.07))
                    .overlay { Circle().strokeBorder(.white.opacity(0.15), lineWidth: 2) }
                    .frame(width: size * 0.56)
                ModeArt(mode: .party(mode), size: size * 0.36)
                ForEach(seated.count ..< max(seats, seated.count), id: \.self) { index in
                    Circle()
                        .strokeBorder(.white.opacity(0.35), style: StrokeStyle(lineWidth: 2, dash: [6]))
                        .frame(width: avatar, height: avatar)
                        .position(point(index, size: size))
                        .accessibilityHidden(true)
                }
                ForEach(seated, id: \.self) { name in
                    let index = seated.firstIndex(of: name) ?? 0
                    seat(name, index: index, avatar: avatar)
                        .offset(dragged == name ? dragOffset : .zero)
                        .gesture(drag(name, size: size))
                        .position(point(index, size: size))
                        .zIndex(dragged == name ? 1 : 0)
                        .transition(.scale.combined(with: .opacity))
                }
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .frame(maxWidth: 420)
        .sensoryFeedback(.impact, trigger: rookies)
    }

    private func seat(_ name: String, index: Int, avatar: CGFloat) -> some View {
        let isRookie = rookies.contains(name)
        return Button {
            if mode.hasLevels {
                withAnimation(.snappy) { rookies.formSymmetricDifference([name]) }
            }
        } label: {
            VStack(spacing: 3) {
                PlayerAvatar(name: name, size: avatar)
                    .overlay(alignment: .topLeading) {
                        Text("\(index + 1)")
                            .font(.caption2.bold().monospacedDigit())
                            .foregroundStyle(.black)
                            .frame(width: 20, height: 20)
                            .background(.white, in: Circle())
                    }
                    .overlay(alignment: .topTrailing) {
                        if mode.hasLevels, isRookie {
                            Image(systemName: "lightbulb.fill")
                                .font(.caption2)
                                .foregroundStyle(.black)
                                .frame(width: 20, height: 20)
                                .background(.yellow, in: Circle())
                                .transition(.scale)
                        }
                    }
                Text(name).font(.caption.bold()).lineLimit(1).frame(maxWidth: avatar * 1.6)
            }
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel("Seat \(index + 1): \(name)")
        .accessibilityValue(mode.hasLevels ? Text(isRookie ? "Rookie" : "Pro") : Text(verbatim: ""))
        .accessibilityAction(named: "Move earlier") { swap(index, index - 1) }
        .accessibilityAction(named: "Move later") { swap(index, index + 1) }
    }

    private func point(_ index: Int, size: CGFloat) -> CGPoint {
        let angle = Double(index) / Double(max(seats, 1)) * 2 * .pi - .pi / 2
        return CGPoint(x: size / 2 + cos(angle) * size * 0.39, y: size / 2 + sin(angle) * size * 0.39)
    }

    private func swap(_ a: Int, _ b: Int) {
        guard seated.indices.contains(a), seated.indices.contains(b) else { return }
        withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) { seated.swapAt(a, b) }
    }

    private func drag(_ name: String, size: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 6)
            .onChanged { value in
                dragged = name
                dragOffset = value.translation
            }
            .onEnded { value in
                guard let from = seated.firstIndex(of: name) else { return }
                let start = point(from, size: size)
                let end = CGPoint(x: start.x + value.translation.width, y: start.y + value.translation.height)
                let nearest = seated.indices.min { distance(point($0, size: size), end) < distance(point($1, size: size), end) } ?? from
                withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) {
                    seated.swapAt(from, nearest)
                    dragged = nil
                    dragOffset = .zero
                }
            }
    }

    private func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat {
        hypot(a.x - b.x, a.y - b.y)
    }
}

/// How a game works, from the question mark of its setup.
struct RulesSheet: View {
    let mode: PartyMode
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    ModeArt(mode: .party(mode), size: 180).frame(maxWidth: .infinity)
                    Text(mode.tagline).font(.title2.bold())
                    ForEach(Array(mode.rules.enumerated()), id: \.offset) { index, rule in
                        HStack(alignment: .firstTextBaseline, spacing: 14) {
                            Text("\(index + 1)").font(.title2.weight(.black)).foregroundStyle(.secondary).frame(width: 24)
                            Text(rule)
                        }
                    }
                }
                .padding(24)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
            }
            .background { TintedBackground(year: GameMode.party(mode).year) }
            .navigationTitle(mode.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .preferredColorScheme(.dark)
    }
}

/// The downloaded packs as covers to pick from.
struct PackGrid: View {
    let datasets: [Dataset]
    @Binding var picked: Set<String>
    var allowsSeveral = true

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 16, alignment: .top)], spacing: 26) {
            ForEach(datasets) { dataset in
                let isPicked = picked.contains(dataset.id)
                Button {
                    withAnimation(.snappy) {
                        if allowsSeveral {
                            picked.formSymmetricDifference([dataset.id])
                        } else {
                            picked = [dataset.id]
                        }
                    }
                } label: {
                    VStack(spacing: 12) {
                        PackCover(name: dataset.displayName, icon: dataset.icon, width: 100)
                            .padding(.trailing, 14)
                            .padding(.vertical, 14)
                            .scaleEffect(isPicked ? 1 : 0.9)
                            .opacity(isPicked ? 1 : 0.6)
                            .overlay(alignment: .bottomTrailing) {
                                if isPicked {
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(.title)
                                        .foregroundStyle(.black, .white)
                                        .transition(.scale)
                                }
                            }
                        VStack(spacing: 2) {
                            Text(dataset.displayName).font(.headline).multilineTextAlignment(.center).lineLimit(2)
                            Text("\(dataset.songCount) songs").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressableStyle())
                .accessibilityAddTraits(isPicked ? .isSelected : [])
            }
        }
        .sensoryFeedback(.selection, trigger: picked)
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
        ScrollView {
            VStack(spacing: 24) {
                if datasets.isEmpty {
                    NoPacks()
                } else {
                    PackGrid(datasets: datasets, picked: $picked)
                    Text("Pick several to mix them into one deck. Mixed artist packs are placed by year.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                Button("Get Song Packs", systemImage: "plus") { showingLibrary = true }
                    .font(.headline)
            }
            .padding(20)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .background { TintedBackground(year: GameMode.party(mode).year) }
        .navigationTitle("Which Songs?")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .safeAreaInset(edge: .bottom) {
            Button(action: begin) {
                Text(picked.count > 1 ? "Start with \(picked.count) Packs" : "Start")
            }
            .buttonStyle(StageButtonStyle(fillsWidth: true))
            .disabled(picked.isEmpty)
            .frame(maxWidth: 520)
            .padding(.horizontal, 20)
            .padding(.bottom, 8)
        }
        .sheet(isPresented: $showingLibrary) { DatasetLibrarySheet() }
        .onChange(of: datasets, initial: true) {
            picked.formIntersection(datasets.map(\.id))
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

struct NoPacks: View {
    var body: some View {
        VStack(spacing: 24) {
            CardFan(years: [1965, 1980, 1995], width: 110) {
                Image(systemName: "arrow.down").font(.system(size: 44, weight: .black))
            }
            Text("Download a song pack to play.").font(.headline)
        }
        .padding(.vertical, 40)
    }
}
