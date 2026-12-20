import SwiftUI

struct OnboardingView: View {
    let onFinish: () -> Void
    @State private var selection = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Page {
        let symbol: String
        let title: LocalizedStringKey
        let detail: LocalizedStringKey
    }

    private static let pages = [
        Page(symbol: "tshirt.fill", title: "사진 한 장으로 옷 등록",
             detail: "옷을 촬영하거나 사진 보관함에서 골라 내 옷장에 추가하세요."),
        Page(symbol: "sparkles", title: "AI가 옷을 분석해요",
             detail: "종류와 색상, 계절별로 옷을 정리하고 원하는 옷을 찾아보세요."),
        Page(symbol: "figure.stand", title: "내 체형에 맞는 코디",
             detail: "신체 치수를 기록하고 내 옷장에 있는 옷으로 AI 코디를 추천받으세요.")
    ]

    private var isLastPage: Bool { selection == Self.pages.count - 1 }

    var body: some View {
        VStack(spacing: 16) {
            Button("건너뛰기", action: onFinish)
                .frame(minHeight: 44)
                .opacity(isLastPage ? 0 : 1)
                .disabled(isLastPage)
                .accessibilityHidden(isLastPage)
                .frame(maxWidth: .infinity, alignment: .trailing)

            TabView(selection: $selection) {
                ForEach(Self.pages.indices, id: \.self) { index in
                    let page = Self.pages[index]
                    GeometryReader { geometry in
                        ScrollView {
                            VStack(spacing: 20) {
                                Image(systemName: page.symbol)
                                    .font(.system(size: 54, weight: .medium))
                                    .foregroundStyle(FitcommitDesign.primary)
                                    .frame(width: 112, height: 112)
                                    .background(FitcommitDesign.primarySoft, in: Circle())
                                    .accessibilityHidden(true)

                                Text(page.title)
                                    .font(.largeTitle.bold())
                                    .accessibilityAddTraits(.isHeader)
                                Text(page.detail)
                                    .font(.body)
                                    .foregroundStyle(.secondary)
                            }
                            .multilineTextAlignment(.center)
                            .padding()
                            .frame(maxWidth: .infinity)
                            .frame(minHeight: geometry.size.height - 48)
                            .padding(.bottom, 48)
                        }
                    }
                    .tag(index)
                }
            }
            .tabViewStyle(.page)
            .indexViewStyle(.page(backgroundDisplayMode: .always))

            Button {
                if isLastPage {
                    onFinish()
                } else {
                    withAnimation(reduceMotion ? nil : .easeInOut) { selection += 1 }
                }
            } label: {
                if isLastPage { Text("시작하기") } else { Text("다음") }
            }
            .buttonStyle(FitPrimaryButtonStyle())
        }
        .padding(.horizontal, FitcommitDesign.horizontalPadding)
        .padding(.bottom, 16)
        .fitResponsiveContent(maxWidth: FitcommitDesign.navigationMaxWidth)
        .background(FitcommitDesign.canvas.ignoresSafeArea())
    }
}
