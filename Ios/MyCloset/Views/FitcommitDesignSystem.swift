import SwiftUI

enum FitcommitDesign {
    static let contentMaxWidth: CGFloat = 720
    static let navigationMaxWidth: CGFloat = 560
    static let horizontalPadding: CGFloat = 20
    static let cardRadius: CGFloat = 16
    static let buttonRadius: CGFloat = 16

    static let primary = Color(red: 49 / 255, green: 94 / 255, blue: 1)
    static let primaryDark = Color(red: 33 / 255, green: 69 / 255, blue: 199 / 255)
    static let primarySoft = Color(red: 233 / 255, green: 238 / 255, blue: 1)
    static let cardTitle = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(FitcommitDesign.primarySoft) : UIColor(FitcommitDesign.primaryDark)
    })
    static let canvas = Color(
        uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor.systemBackground
                : UIColor(red: 247 / 255, green: 247 / 255, blue: 244 / 255, alpha: 1)
        }
    )
    static let surface = Color(
        uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark ? UIColor.secondarySystemBackground : UIColor.white
        }
    )
    static let border = Color(
        uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor.separator
                : UIColor(red: 231 / 255, green: 231 / 255, blue: 226 / 255, alpha: 1)
        }
    )
}

enum FitcommitMotion {
    static let tabSelection = Animation.spring(response: 0.42, dampingFraction: 0.78, blendDuration: 0.08)
    static let tabVisibility = Animation.easeInOut(duration: 0.22)
    static let press = Animation.spring(response: 0.22, dampingFraction: 0.78)
}

private struct FitResponsiveContentModifier: ViewModifier {
    let maxWidth: CGFloat

    func body(content: Content) -> some View {
        content
            .frame(maxWidth: maxWidth)
            .frame(maxWidth: .infinity, alignment: .center)
    }
}

private struct FitSurfaceCardModifier: ViewModifier {
    let cornerRadius: CGFloat

    func body(content: Content) -> some View {
        content
            .background(FitcommitDesign.surface, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(FitcommitDesign.border, lineWidth: 1)
            }
    }
}

private struct FitLiquidGlassModifier: ViewModifier {
    let cornerRadius: CGFloat
    let tint: Color?
    let interactive: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.glassEffect(
                .regular.tint(tint).interactive(interactive),
                in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            )
        } else {
            content
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.24), lineWidth: 0.8)
                }
        }
    }
}

extension View {
    func fitResponsiveContent(maxWidth: CGFloat = FitcommitDesign.contentMaxWidth) -> some View {
        modifier(FitResponsiveContentModifier(maxWidth: maxWidth))
    }

    func fitFormBackground() -> some View {
        scrollContentBackground(.hidden)
            .background(FitcommitDesign.canvas.ignoresSafeArea())
    }

    func fitSurfaceCard(cornerRadius: CGFloat = FitcommitDesign.cardRadius) -> some View {
        modifier(FitSurfaceCardModifier(cornerRadius: cornerRadius))
    }

    func fitLiquidGlass(
        cornerRadius: CGFloat,
        tint: Color? = nil,
        interactive: Bool = false
    ) -> some View {
        modifier(FitLiquidGlassModifier(cornerRadius: cornerRadius, tint: tint, interactive: interactive))
    }
}

struct FitPrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15, weight: .bold))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .frame(minHeight: 56)
            .background(
                isEnabled ? (configuration.isPressed ? FitcommitDesign.primaryDark : FitcommitDesign.primary) : Color.secondary,
                in: RoundedRectangle(cornerRadius: FitcommitDesign.buttonRadius, style: .continuous)
            )
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.985 : 1)
            .animation(reduceMotion ? nil : FitcommitMotion.press, value: configuration.isPressed)
    }
}

