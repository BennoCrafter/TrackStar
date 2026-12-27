import SwiftUI

/// One card per music service; the selected one glows in the service's color.
struct MusicServicePicker: View {
    @Binding var selection: MusicService

    var body: some View {
        VStack(spacing: 10) {
            ForEach(MusicService.allCases) { service in
                card(service)
            }
        }
        .sensoryFeedback(.selection, trigger: selection)
    }

    private func card(_ service: MusicService) -> some View {
        let isSelected = selection == service
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        return Button {
            withAnimation(.snappy) { selection = service }
        } label: {
            HStack(spacing: 14) {
                MusicServiceIcon(service: service)
                    .scaleEffect(isSelected ? 1 : 0.9)
                    .shadow(color: service.tint.opacity(isSelected ? 0.5 : 0), radius: 10, y: 4)

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(service.name)
                            .font(.headline)
                        if !service.isAvailable {
                            Text("Coming Soon")
                                .font(.caption2.weight(.semibold))
                                .fixedSize()
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(.quaternary, in: Capsule())
                        }
                    }
                    Text(service.isAvailable ? service.requirement : "Not available in this version yet.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 0)

                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(isSelected ? service.tint : Color.secondary)
                    .contentTransition(.symbolEffect(.replace))
            }
            .multilineTextAlignment(.leading)
            .padding(14)
            .background(service.tint.opacity(isSelected ? 0.14 : 0), in: shape)
            .background(Color(.secondarySystemGroupedBackground), in: shape)
            .overlay {
                shape.strokeBorder(isSelected ? service.tint : Color.primary.opacity(0.08), lineWidth: isSelected ? 2 : 1)
            }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .disabled(!service.isAvailable)
        .opacity(service.isAvailable ? 1 : 0.55)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// The service's icon on an app-icon-like tile.
struct MusicServiceIcon: View {
    let service: MusicService
    var size: CGFloat = 44

    var body: some View {
        let tile = RoundedRectangle(cornerRadius: size * 0.225, style: .continuous)
        switch service {
        case .appleMusic:
            Image(systemName: "applelogo")
                .font(.system(size: size * 0.5, weight: .medium))
                .foregroundStyle(.white)
                .offset(y: -size * 0.03)
                .frame(width: size, height: size)
                .background(
                    LinearGradient(colors: [Color(hex: 0xFB5C74), Color(hex: 0xFA233B)], startPoint: .top, endPoint: .bottom),
                    in: tile
                )
        case .spotify:
            SpotifyGlyph()
                .padding(size * 0.12)
                .frame(width: size, height: size)
                .background(.black, in: tile)
        }
    }
}

/// Spotify's mark, drawn: three arcs on a green disc, each shorter and thinner than the one above.
private struct SpotifyGlyph: View {
    /// Start, control and end point of each quadratic arc, and its line width; in units of the disc's diameter.
    private static let arcs: [(CGPoint, CGPoint, CGPoint, CGFloat)] = [
        (CGPoint(x: 0.21, y: 0.36), CGPoint(x: 0.44, y: 0.18), CGPoint(x: 0.79, y: 0.45), 0.095),
        (CGPoint(x: 0.24, y: 0.52), CGPoint(x: 0.43, y: 0.38), CGPoint(x: 0.74, y: 0.60), 0.078),
        (CGPoint(x: 0.27, y: 0.67), CGPoint(x: 0.43, y: 0.55), CGPoint(x: 0.70, y: 0.73), 0.062),
    ]

    var body: some View {
        Canvas { context, size in
            let d = min(size.width, size.height)
            context.fill(Path(ellipseIn: CGRect(x: 0, y: 0, width: d, height: d)), with: .color(Color(hex: 0x1ED760)))
            for (start, control, end, width) in Self.arcs {
                var arc = Path()
                arc.move(to: CGPoint(x: start.x * d, y: start.y * d))
                arc.addQuadCurve(to: CGPoint(x: end.x * d, y: end.y * d), control: CGPoint(x: control.x * d, y: control.y * d))
                context.stroke(arc, with: .color(.black), style: StrokeStyle(lineWidth: width * d, lineCap: .round))
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

#Preview {
    @Previewable @State var selection = MusicService.appleMusic
    MusicServicePicker(selection: $selection)
        .padding()
        .preferredColorScheme(.dark)
}
