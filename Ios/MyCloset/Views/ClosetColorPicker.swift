import SwiftUI

/// Preserve the original stored value, including custom HEX colors, until a new color is chosen.
struct ClosetColorPicker: View {
    @Binding var selection: String
    var inline = false
    @State private var expanded = false
    private let palette = ["black", "gray", "white", "beige", "brown", "navy", "blue",
                           "green", "yellow", "orange", "red", "pink", "purple"]

    var body: some View {
        VStack(spacing: 8) {
            if inline {
                heading
            } else {
                Button { expanded.toggle() } label: {
                    heading.frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityValue(expanded ? Text("펼쳐짐") : Text("접힘"))
            }
            if inline || expanded {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 44), spacing: 2)], spacing: 2) {
                    ForEach(palette, id: \.self) { value in
                        let selected = selection == value
                        Button {
                            selection = value
                            expanded = false
                        } label: {
                            swatch(value, size: 32)
                                .overlay {
                                    if selected {
                                        Image(systemName: "checkmark")
                                            .font(.footnote.bold())
                                            .foregroundStyle(["white", "beige", "yellow", "pink", "orange"].contains(value) ? Color.black : .white)
                                    }
                                }
                                .background {
                                    if selected {
                                        Circle().stroke(FitcommitDesign.primary, lineWidth: 2)
                                            .frame(width: 39, height: 39)
                                    }
                                }
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text(LocalizedStringKey(ClosetItemPresentation.colorLabel(for: value))))
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                    ColorPicker("직접 선택", selection: customColor, supportsOpacity: false)
                        .labelsHidden()
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .frame(maxWidth: 364)
            }
        }
    }

    private var heading: some View {
        HStack(spacing: 7) {
            Text("대표 색상").font(.subheadline.weight(.semibold))
            Spacer()
            if selection.isEmpty {
                ProgressView()
            } else {
                swatch(selection, size: 16)
                Text(LocalizedStringKey(ClosetItemPresentation.colorLabel(for: selection)))
                    .font(.subheadline.weight(.medium))
            }
            if !inline {
                Image(systemName: expanded ? "chevron.up" : "chevron.down")
                    .font(.caption.bold()).foregroundStyle(.secondary)
            }
        }
    }

    private func swatch(_ value: String, size: CGFloat) -> some View {
        Circle()
            .fill(ClosetItemPresentation.color(for: value) ?? .clear)
            .frame(width: size, height: size)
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
