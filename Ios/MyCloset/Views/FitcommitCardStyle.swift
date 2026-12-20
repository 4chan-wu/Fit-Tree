import SwiftUI

struct FitHistoryRow<Content: View>: View {
    let systemImage: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.headline)
                .foregroundStyle(FitcommitDesign.cardTitle)
                .frame(width: 40, height: 40)
                .background(FitcommitDesign.cardTitle.opacity(0.10), in: RoundedRectangle(cornerRadius: 12))
                .accessibilityHidden(true)
            content()
            Spacer(minLength: 6)
            Image(systemName: "chevron.forward")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
        }
        .multilineTextAlignment(.leading)
        .foregroundStyle(.primary)
        .padding(13)
        .fitSurfaceCard()
        .contentShape(RoundedRectangle(cornerRadius: FitcommitDesign.cardRadius))
    }
}
