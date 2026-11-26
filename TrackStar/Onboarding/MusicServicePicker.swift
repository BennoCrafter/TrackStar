import SwiftUI

/// One card per music service; the selected one is outlined.
struct MusicServicePicker: View {
    @Binding var selection: MusicService

    var body: some View {
        VStack(spacing: 10) {
            ForEach(MusicService.allCases) { service in
                row(service)
            }
        }
        .sensoryFeedback(.selection, trigger: selection)
    }

    private func row(_ service: MusicService) -> some View {
        let isSelected = selection == service
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        return Button {
            withAnimation(.snappy) { selection = service }
        } label: {
            HStack(spacing: 14) {
                Image(systemName: service.systemImage)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .background(service.tint, in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                VStack(alignment: .leading, spacing: 2) {
                    Text(service.name)
                        .font(.headline)
                    Text(service.requirement)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 0)

                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(isSelected ? Color.accentColor : .secondary)
                    .contentTransition(.symbolEffect(.replace))
            }
            .multilineTextAlignment(.leading)
            .padding(14)
            .background(Color(.secondarySystemGroupedBackground), in: shape)
            .overlay { shape.strokeBorder(isSelected ? Color.accentColor : .clear, lineWidth: 2) }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

#Preview {
    @Previewable @State var selection = MusicService.appleMusic
    MusicServicePicker(selection: $selection)
        .padding()
}
