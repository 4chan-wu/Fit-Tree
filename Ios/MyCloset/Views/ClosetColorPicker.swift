import SwiftUI

/// Preserve the original stored value, including custom HEX colors, until a new color is chosen.
struct ClosetColorPicker: View {
    @Binding var selection: String
    @State private var expanded = false
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(spacing: 8) {
            Button {
                expanded.toggle()
            } label: {
                HStack {
                    Text("대표 색상")
                        .foregroundStyle(.primary)
                    Spacer()
                    if selection.isEmpty {
                        ProgressView()
                    } else {
                        swatch(selection)
                        Text(LocalizedStringKey(ClosetItemPresentation.colorLabel(for: selection)))
                            .foregroundStyle(FitcommitDesign.cardTitle)
                    }
                    Image(systemName: expanded ? "chevron.up" : "chevron.down")
                        .font(.caption.bold())
                        .foregroundStyle(.secondary)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(expanded ? Text("펼쳐짐") : Text("접힘"))

            if expanded {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: typeSize.isAccessibilitySize ? 150 : 88))]) {
                    ForEach(ClosetItemPresentation.colorOptions, id: \.self) { value in
                        let selected = selection == value
                        Button {
                            selection = value
                            expanded = false
                        } label: {
                            HStack(spacing: 5) {
                                swatch(value)
                                Text(LocalizedStringKey(ClosetItemPresentation.colorLabel(for: value)))
                                    .font(.subheadline)
                            }
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(FitcommitDesign.canvas, in: RoundedRectangle(cornerRadius: 12))
                            .overlay {
                                RoundedRectangle(cornerRadius: 12)
                                    .stroke(selected ? FitcommitDesign.primary : .clear, lineWidth: 2)
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                    HStack(spacing: 4) {
                        Text("직접 선택")
                            .font(.subheadline)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .accessibilityHidden(true)
                        ColorPicker("직접 선택", selection: customColor, supportsOpacity: false)
                            .labelsHidden()
                    }
                    .frame(maxWidth: .infinity, minHeight: 44)
                }
            }
        }
    }

    private func swatch(_ value: String) -> some View {
        Circle()
            .fill(ClosetItemPresentation.color(for: value) ?? .clear)
            .frame(width: 20, height: 20)
            .overlay(Circle().stroke(Color.primary.opacity(0.18), lineWidth: 1))
            .accessibilityHidden(true)
    }

    private var customColor: Binding<Color> {
        Binding {
            ClosetItemPresentation.color(for: selection) ?? .gray
        } set: { color in
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0
            guard UIColor(color).getRed(&r, green: &g, blue: &b, alpha: nil) else { return }
            func byte(_ channel: CGFloat) -> Int { Int((min(max(channel, 0), 1) * 255).rounded()) }
            selection = String(format: "#%02X%02X%02X", byte(r), byte(g), byte(b))
        }
    }
}
