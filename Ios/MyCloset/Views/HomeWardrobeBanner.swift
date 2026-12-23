import SwiftUI

struct HomeWardrobeBanner: View {
    let onStyleOutfit: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            OutfitBannerArtwork()
            VStack(spacing: 12) {
                Text("오늘의 추천 코디")
                    .font(.title2.bold())
                    .foregroundStyle(FitcommitDesign.cardTitle)
                    .accessibilityAddTraits(.isHeader)
                Button(action: onStyleOutfit) {
                    Text("코디하러 가기")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 22)
                        .padding(.vertical, 10)
                        .frame(minHeight: 44)
                        .background(FitcommitDesign.primaryDark, in: Capsule())
                }
                .buttonStyle(.plain)
            }
            .multilineTextAlignment(.center)
            .padding(.horizontal, 20)
            .padding(.vertical, 19)
            .frame(maxWidth: .infinity)
        }
        .fitSurfaceCard(cornerRadius: 24)
        .clipShape(RoundedRectangle(cornerRadius: 24))
    }
}

private struct OutfitBannerArtwork: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var playsEntrance = false

    var body: some View {
        HStack(spacing: 3) {
            tile("outfit_banner_jacket", colors: [
                Color(red: 50 / 255, green: 85 / 255, blue: 195 / 255),
                Color(red: 25 / 255, green: 45 / 255, blue: 118 / 255)
            ], size: 126, tilt: -6, delay: 0)
            .frame(maxWidth: .infinity)
            .layoutPriority(1)
            VStack(spacing: 3) {
                tile("outfit_banner_cap", colors: [
                    Color(red: 224 / 255, green: 227 / 255, blue: 1),
                    Color(red: 192 / 255, green: 202 / 255, blue: 1)
                ], size: 74, tilt: 9, delay: 0.15)
                tile("outfit_banner_sneaker", colors: [
                    Color(red: 168 / 255, green: 189 / 255, blue: 250 / 255),
                    Color(red: 112 / 255, green: 145 / 255, blue: 235 / 255)
                ], size: 83, tilt: -8, delay: 0.30)
            }
            .frame(width: 126)
        }
        .frame(height: 150)
        .accessibilityHidden(true)
        .onScrollVisibilityChange(threshold: 0.45) { isVisible in
            if isVisible, !reduceMotion { playsEntrance = true }
        }
    }

    private func tile(_ asset: String, colors: [Color], size: CGFloat, tilt: Double, delay: Double) -> some View {
        LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
            .overlay {
                Image(asset)
                    .resizable()
                    .scaledToFit()
                    .frame(width: size)
                    .keyframeAnimator(initialValue: 0.0, trigger: playsEntrance) { image, movement in
                        image
                            .rotationEffect(.degrees(tilt * (1 + movement)))
                            .offset(y: -movement * 15)
                            .scaleEffect(1 + movement * 0.12)
                    } keyframes: { _ in
                        LinearKeyframe(0, duration: delay + 0.01)
                        CubicKeyframe(-0.65, duration: 0.22)
                        CubicKeyframe(0.9, duration: 0.36)
                        SpringKeyframe(0, duration: 0.70)
                    }
            }
            .clipped()
    }
}
