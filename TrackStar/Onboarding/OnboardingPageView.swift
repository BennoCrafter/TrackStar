import SwiftUI

/// A page of the onboarding: its content centered, scrolling only when it doesn't fit.
struct OnboardingPageView<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                VStack(spacing: 28) { content }
                    .frame(maxWidth: 480)
                    // Inside the scroll view, which clips: strokes and glows need this room.
                    .padding(.horizontal, 24)
                    .padding(.vertical, 16)
                    .frame(maxWidth: .infinity, minHeight: geometry.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.hidden)
        }
    }
}

/// The page's title and what it means, one after the other.
struct OnboardingText: View {
    let title: LocalizedStringKey
    let detail: LocalizedStringKey

    var body: some View {
        VStack(spacing: 10) {
            Text(title)
                .font(.system(.largeTitle, design: .rounded, weight: .black))
                .accessibilityAddTraits(.isHeader)
                .modifier(StaggeredEntrance(delay: 0.12))
            Text(detail)
                .foregroundStyle(.secondary)
                .modifier(StaggeredEntrance(delay: 0.22))
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// The app icon asking the page's question in a speech bubble, so setup reads as a conversation.
struct OnboardingGuide: View {
    let title: LocalizedStringKey
    let detail: LocalizedStringKey

    var body: some View {
        HStack(alignment: .bottom, spacing: 10) {
            AppIconImage(size: 56)
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(.title3, design: .rounded, weight: .bold))
                    .accessibilityAddTraits(.isHeader)
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 14)
            .padding(.trailing, 16)
            .padding(.leading, SpeechBubble.tail + 16)
            .background(Color(white: 0.17), in: SpeechBubble())
        }
        .modifier(StaggeredEntrance(delay: 0.05))
    }
}

struct AppIconImage: View {
    let size: CGFloat

    var body: some View {
        Image("IconPreview")
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: size * 0.225, style: .continuous))
            .shadow(color: .black.opacity(0.4), radius: size * 0.08, y: size * 0.05)
            .accessibilityHidden(true)
    }
}

/// A rounded bubble with a triangle on its left edge, pointing at the middle of the icon.
private struct SpeechBubble: Shape {
    static let tail: CGFloat = 8

    func path(in rect: CGRect) -> Path {
        let body = CGRect(x: rect.minX + Self.tail, y: rect.minY, width: rect.width - Self.tail, height: rect.height)
        let tipY = max(rect.minY + 18, rect.maxY - 28)
        var tail = Path()
        tail.move(to: CGPoint(x: body.minX + 6, y: tipY - 8))
        tail.addLine(to: CGPoint(x: body.minX + 6, y: tipY + 8))
        tail.addLine(to: CGPoint(x: rect.minX, y: tipY))
        tail.closeSubpath()
        return Path(roundedRect: body, cornerRadius: 20, style: .continuous).union(tail)
    }
}

/// Fades and slides in when the page appears; without motion it only fades.
struct StaggeredEntrance: ViewModifier {
    let delay: Double
    @State private var isVisible = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .opacity(isVisible ? 1 : 0)
            .offset(y: isVisible || reduceMotion ? 0 : 18)
            .onAppear {
                withAnimation(.spring(response: 0.5, dampingFraction: 0.8).delay(delay)) { isVisible = true }
            }
    }
}
