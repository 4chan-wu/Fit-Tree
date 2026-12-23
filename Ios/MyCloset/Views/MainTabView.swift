import SwiftUI
import SwiftData

enum AppTheme: String, CaseIterable {
    case system = "시스템"
    case light = "라이트"
    case dark = "다크"

    var colorScheme: ColorScheme? {
        switch self {
        case .system:
            return nil
        case .light:
            return .light
        case .dark:
            return .dark
        }
    }
}

enum FitcommitTab: CaseIterable, Identifiable {
    case home
    case closet
    case aiChat
    case profile

    static var isAIChatEnabled: Bool {
        Bundle.main.object(forInfoDictionaryKey: "FITCOMMIT_AI_CHAT_ENABLED") as? String == "YES"
    }

    static var visibleTabs: [Self] {
        allCases.filter { isAIChatEnabled || $0 != .aiChat }
    }

    var id: Self { self }

    var title: LocalizedStringKey {
        switch self {
        case .home:
            return "홈"
        case .closet:
            return "내 옷장"
        case .aiChat:
            return "AI 코디"
        case .profile:
            return "마이 페이지"
        }
    }

    var icon: String {
        switch self {
        case .home:
            return "house"
        case .closet:
            return "hanger"
        case .aiChat:
            return "message"
        case .profile:
            return "person"
        }
    }
}

private struct FloatingTabBarVisibilityKey: EnvironmentKey {
    static let defaultValue: Binding<Bool> = .constant(true)
}

extension EnvironmentValues {
    var isFloatingTabBarVisible: Binding<Bool> {
        get { self[FloatingTabBarVisibilityKey.self] }
        set { self[FloatingTabBarVisibilityKey.self] = newValue }
    }
}

struct MainTabView: View {
    var accountID: String?
    @AppStorage("appTheme") private var appTheme: AppTheme = .system
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var liquidSelectionNamespace

    @State private var selectedTab: FitcommitTab = .home
    @State private var isTabBarHidden: Bool = false

    var body: some View {
        ZStack(alignment: .bottom) {
            FitcommitDesign.canvas
                .ignoresSafeArea()

            activeTabView
                .id(selectedTab)

            if !isTabBarHidden {
                LiquidGlassFloatingBar(
                    selectedTab: $selectedTab,
                    namespace: liquidSelectionNamespace
                )
                .padding(.horizontal, 12)
                .padding(.bottom, 8)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(FitcommitDesign.canvas)
        .environment(\.isFloatingTabBarVisible, floatingTabBarVisibility)
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .animation(reduceMotion ? nil : FitcommitMotion.tabSelection, value: selectedTab)
        .animation(reduceMotion ? nil : FitcommitMotion.tabVisibility, value: isTabBarHidden)
        .onChange(of: selectedTab) { _, _ in
            withAnimation(reduceMotion ? nil : FitcommitMotion.tabVisibility) {
                isTabBarHidden = false
            }
        }
        .preferredColorScheme(appTheme.colorScheme)
    }

    private var floatingTabBarVisibility: Binding<Bool> {
        Binding(
            get: { !isTabBarHidden },
            set: { isVisible in
                withAnimation(reduceMotion ? nil : FitcommitMotion.tabVisibility) {
                    isTabBarHidden = !isVisible
                }
            }
        )
    }

    @ViewBuilder
    private var activeTabView: some View {
        switch selectedTab {
        case .home:
            HomeView(accountID: accountID) {
                withAnimation(reduceMotion ? nil : FitcommitMotion.tabSelection) {
                    selectedTab = FitcommitTab.isAIChatEnabled ? .aiChat : .closet
                }
            }
        case .closet:
            ClosetView()
        case .aiChat:
            NavigationStack {
                if let accountID {
                    AICodiLandingView(accountID: accountID, isTabBarHidden: $isTabBarHidden) { selectedTab = .closet }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .profile:
            NavigationStack {
                MyProfileView(isTabBarHidden: $isTabBarHidden)
            }
        }
    }
}

private struct LiquidGlassFloatingBar: View {
    @Binding var selectedTab: FitcommitTab
    let namespace: Namespace.ID

    @State private var feedbackTrigger = 0

    var body: some View {
        HStack(spacing: 4) {
            ForEach(FitcommitTab.visibleTabs) { tab in
                LiquidGlassTabItem(
                    tab: tab,
                    selectedTab: $selectedTab,
                    namespace: namespace,
                    feedbackTrigger: $feedbackTrigger
                )
            }
        }
        .padding(6)
        .frame(maxWidth: FitcommitDesign.navigationMaxWidth)
        .fitLiquidGlass(cornerRadius: 22, interactive: true)
        .frame(maxWidth: .infinity, alignment: .bottom)
        .sensoryFeedback(.impact(weight: .light, intensity: 0.68), trigger: feedbackTrigger)
    }
}

private struct LiquidGlassTabItem: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let tab: FitcommitTab
    @Binding var selectedTab: FitcommitTab
    let namespace: Namespace.ID
    @Binding var feedbackTrigger: Int

    private var isSelected: Bool {
        selectedTab == tab
    }

    var body: some View {
        Button {
            feedbackTrigger += 1
            withAnimation(reduceMotion ? nil : FitcommitMotion.tabSelection) {
                selectedTab = tab
            }
        } label: {
            HStack(spacing: isSelected ? 6 : 0) {
                Image(systemName: tab.icon)
                    .symbolRenderingMode(.hierarchical)
                    .font(.system(size: 20, weight: .regular, design: .rounded))
                    .scaleEffect(isSelected ? 1.12 : 1)

                if isSelected {
                    Text(tab.title)
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .lineLimit(1)
                        .transition(.opacity.combined(with: .scale(scale: 0.92, anchor: .leading)))
                }
            }
            .foregroundStyle(isSelected ? FitcommitDesign.primary : Color.secondary)
            .frame(maxWidth: .infinity)
            .frame(height: 54)
            .background {
                if isSelected {
                    Capsule(style: .continuous)
                        .fill(FitcommitDesign.primarySoft.opacity(0.92))
                        .overlay {
                            Capsule(style: .continuous)
                                .strokeBorder(FitcommitDesign.primary.opacity(0.12), lineWidth: 0.8)
                        }
                        .matchedGeometryEffect(
                            id: "liquid-glass-selection",
                            in: namespace,
                            properties: .frame,
                            anchor: .center
                        )
                }
            }
            .contentShape(Capsule(style: .continuous))
        }
        .buttonStyle(LiquidTabPressButtonStyle())
        .accessibilityLabel(tab.title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct LiquidTabPressButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .animation(FitcommitMotion.press, value: configuration.isPressed)
    }
}

#Preview {
    MainTabView()
        .environmentObject(AuthenticationManager())
        .modelContainer(for: [UserProfile.self, BodyProfile.self, ClosetItem.self], inMemory: true)
}
