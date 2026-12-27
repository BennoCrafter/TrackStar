import AuthenticationServices
import MusicKit
import SQLiteData
import SwiftUI

struct OnboardingView: View {
    @Binding var hasSeenOnboarding: Bool

    /// `-onboardingStep 3` starts there, for screenshots.
    @State private var step = Step(rawValue: UserDefaults.standard.integer(forKey: "onboardingStep")) ?? .welcome
    @State private var isMovingForward = true
    /// While the music service asks for access; a second tap would skip a page.
    @State private var isConnecting = false
    @State private var confetti = 0
    @AppStorage(SettingsKey.musicService) private var musicService = MusicService.appleMusic
    @FetchAll private var installed: [Dataset]

    @Environment(\.webAuthenticationSession) private var webAuthenticationSession
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    /// Welcome → play a round → the games → pick and allow a music service → get a song pack → done.
    private enum Step: Int, CaseIterable {
        case welcome, tryIt, games, music, packs, done
    }

    private var continueTitle: LocalizedStringKey {
        switch step {
        case .welcome: "Let's Go"
        case .music: musicService == .spotify ? "Connect Spotify" : "Allow Apple Music"
        case .packs where installed.isEmpty: "Maybe Later"
        case .done: "Start Playing"
        default: "Continue"
        }
    }

    /// Full-size iPad gets a centered card instead of a full-screen layout stretched across a huge canvas.
    private var usesCardLayout: Bool {
        horizontalSizeClass == .regular && verticalSizeClass == .regular
    }

    // MARK: - Body

    var body: some View {
        ZStack {
            TintedBackground()
            if usesCardLayout {
                let shape = RoundedRectangle(cornerRadius: 32, style: .continuous)
                flow
                    .frame(maxWidth: 600, maxHeight: 860)
                    .background(.black.opacity(0.45), in: shape)
                    .clipShape(shape)
                    .overlay { shape.strokeBorder(.white.opacity(0.15)) }
                    .padding(40)
            } else {
                flow
            }
        }
        .foregroundStyle(.white)
        .preferredColorScheme(.dark)
    }

    /// The bars stay put while the pages slide between them.
    private var flow: some View {
        VStack(spacing: 0) {
            topBar
            currentPage
                .id(step)
                .transition(pageTransition)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                // The round's card is dragged around, which isn't a page swipe.
                .simultaneousGesture(DragGesture(minimumDistance: 40).onEnded(handleSwipe), isEnabled: step != .tryIt)
            Button(action: handleContinueTap) {
                ZStack {
                    Text(continueTitle).opacity(isConnecting ? 0 : 1)
                    if isConnecting {
                        ProgressView().tint(.black)
                    }
                }
            }
            .buttonStyle(StageButtonStyle(fillsWidth: true))
            .disabled(isConnecting)
            .frame(maxWidth: 480)
            .padding(.horizontal, 24)
            .padding(.vertical, 12)
        }
        .sensoryFeedback(.selection, trigger: step)
    }

    private var topBar: some View {
        ZStack {
            HStack(spacing: 6) {
                ForEach(Step.allCases, id: \.self) { page in
                    Capsule()
                        .fill(page == step ? Color.accentColor : .white.opacity(0.25))
                        .frame(width: page == step ? 22 : 7, height: 7)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Step \(step.rawValue + 1) of \(Step.allCases.count)")

            HStack {
                if step != .welcome {
                    Button { move(by: -1) } label: {
                        Image(systemName: "chevron.left")
                            .font(.headline)
                            .frame(width: 44, height: 44)
                            .background(.white.opacity(0.12), in: Circle())
                    }
                    .accessibilityLabel("Back")
                }
                Spacer()
                if step != .done {
                    Button("Skip", action: finish)
                        .font(.subheadline.weight(.semibold)) // "Überspringen" beside the dots
                        .foregroundStyle(.secondary)
                        .frame(minWidth: 44, minHeight: 44)
                }
            }
            .buttonStyle(PressableStyle())
            .disabled(isConnecting)
        }
        .frame(height: 44)
        .padding(.horizontal, 20)
        .padding(.top, 12)
    }

    // MARK: - Pages

    private var currentPage: some View {
        OnboardingPageView {
            switch step {
            case .welcome:
                OrbitingCards(size: 300)
                    .modifier(StaggeredEntrance(delay: 0))
                OnboardingText(title: "Welcome to TrackStar!", detail: "The music game where you guess when a song came out.")

            case .tryIt:
                OnboardingText(title: "Try a Round", detail: "Say “Like a Prayer” by Madonna is playing. Where does it go in your timeline?")
                MiniRound()

            case .games:
                OnboardingText(title: "One Party, Many Games", detail: "Pass one phone around, play solo, or put printed cards on the table.")
                games

            case .music:
                OnboardingGuide(title: "Where should the songs play?", detail: "You can change it later in Settings.")
                MusicServicePicker(selection: $musicService)
                    .modifier(StaggeredEntrance(delay: 0.15))

            case .packs:
                OnboardingGuide(title: "Which songs do you want to start with?", detail: "Tap a song pack to download it. There are more in the store later.")
                FirstPackPicker()
                    .modifier(StaggeredEntrance(delay: 0.15))

            case .done:
                CardFan(years: [1965, 1985, 2015], width: 150) {
                    Image(systemName: "star.fill").font(.system(size: 72))
                }
                .padding(.vertical, 40)
                .modifier(StaggeredEntrance(delay: 0))
                .overlay { ConfettiBurst(trigger: confetti) }
                .zIndex(1) // confetti falls in front of the text
                .sensoryFeedback(.success, trigger: confetti)
                .task {
                    try? await Task.sleep(for: .milliseconds(350))
                    guard !Task.isCancelled, !reduceMotion else { return }
                    confetti += 1
                }
                OnboardingText(title: "You're all set!", detail: "Get everyone together and let the music play.")
            }
        }
    }

    private var games: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: 12)], spacing: 12) {
            ForEach(PartyMode.allCases) { game(.party($0), title: $0.title, tint: $0.tint) }
            game(.cardGame, title: "Card Game", tint: .purple)
        }
        .modifier(StaggeredEntrance(delay: 0.3))
    }

    private func game(_ mode: GameMode, title: LocalizedStringKey, tint: Color) -> some View {
        VStack(spacing: 10) {
            ModeArt(mode: mode, size: 92)
            Text(title)
                .font(.system(.subheadline, design: .rounded, weight: .bold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .padding(12)
        .frame(maxWidth: .infinity)
        .background(tint.opacity(0.25), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    // MARK: - Navigation

    private var pageTransition: AnyTransition {
        guard !reduceMotion else { return .opacity }
        return .asymmetric(
            insertion: .move(edge: isMovingForward ? .trailing : .leading),
            removal: .move(edge: isMovingForward ? .leading : .trailing)
        )
        .combined(with: .opacity)
    }

    /// On `.music` the button asks for access first; the answer doesn't block moving on.
    private func handleContinueTap() {
        guard step == .music else {
            move(by: 1)
            return
        }
        isConnecting = true
        Task {
            switch musicService {
            case .appleMusic: _ = await MusicAuthorization.request()
            case .spotify: try? await SpotifyAccount.shared.connect(using: webAuthenticationSession)
            }
            isConnecting = false
            move(by: 1)
        }
    }

    /// Mirrors the Continue/Back buttons. Swiping past `.music` doesn't ask for access;
    /// the game asks again before the first song.
    private func handleSwipe(_ value: DragGesture.Value) {
        let horizontal = value.translation.width
        guard !isConnecting, abs(horizontal) > abs(value.translation.height) * 1.5 else { return }
        // Only the button leaves the onboarding.
        guard step != .done || horizontal > 0 else { return }
        move(by: horizontal < 0 ? 1 : -1)
    }

    private func move(by offset: Int) {
        guard let next = Step(rawValue: step.rawValue + offset) else {
            if offset > 0 {
                finish()
            }
            return
        }
        // The direction first, so the outgoing page leaves by the right edge; then the page on the next tick.
        isMovingForward = offset > 0
        Task {
            withAnimation(.snappy(duration: 0.35)) { step = next }
        }
    }

    private func finish() {
        withAnimation { hasSeenOnboarding = true }
        // A new user hasn't missed anything, so no "What's New" right after onboarding.
        UserDefaults.standard.set(ReleaseNotes.version, forKey: seenReleaseNotesVersionKey)
    }
}

#Preview {
    @Previewable @State var hasSeenOnboarding = false
    let _ = prepareDependencies { $0.defaultDatabase = try! Schema.appDatabase() }
    OnboardingView(hasSeenOnboarding: $hasSeenOnboarding)
}
