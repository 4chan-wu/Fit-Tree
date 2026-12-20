import SwiftUI
import SwiftData
import LocalAuthentication

struct MyProfileView: View {
    @Query private var userProfiles: [UserProfile]
    @AppStorage("appTheme") private var appTheme: AppTheme = .system
    @AppStorage("useFaceID") private var useFaceID: Bool = false
    @AppStorage("autoLogin") private var autoLogin: Bool = true
    @AppStorage(AppLanguage.storageKey) private var appLanguage: AppLanguage = .system
    @EnvironmentObject private var authManager: AuthenticationManager
    @Environment(\.locale) private var locale
    @Environment(\.modelContext) private var modelContext
    @Binding private var isTabBarHidden: Bool
    
    @State private var showHistory = false
    @State private var authFailed = false
    @State private var authErrorMessage = ""
    @State private var confirmsAccountDeletion = false
    @State private var isDeletingAccount = false
    @State private var accountDeletionMessage = ""
    @State private var showsAccountDeletionResult = false
    @State private var serverAccountDeleted = false

    init(isTabBarHidden: Binding<Bool> = .constant(false)) {
        self._isTabBarHidden = isTabBarHidden
    }
    
    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 0) {
                profileHeader

                Spacer().frame(height: 28)

                profileSection(title: "내 활동") {
                    VStack(spacing: 7) {
                        if let accountID = authManager.currentUserID {
                            NavigationLink {
                                BodyMeasurementView(accountID: accountID)
                            } label: {
                                ProfileActionRow(title: "내 비율 측정", systemImage: "figure.stand",
                                                 showsChevron: true)
                            }
                            .buttonStyle(.plain)
                        }

                        Button(action: handleHistoryTapped) {
                            ProfileActionRow(
                                title: "스캔 히스토리",
                                systemImage: "clock.arrow.circlepath",
                                showsChevron: true
                            )
                        }
                        .buttonStyle(.plain)

                        if FitcommitTab.isAIChatEnabled {
                            NavigationLink {
                                tabBarHiddenDestination {
                                    ChatHistoryView()
                                }
                            } label: {
                                ProfileActionRow(
                                    title: "채팅 기록",
                                    systemImage: "message",
                                    showsChevron: true
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                Spacer().frame(height: 24)

                profileSection(title: "앱 설정") {
                    VStack(spacing: 7) {
                        ProfileCardContainer {
                            HStack {
                                Label("화면 모드", systemImage: "circle.lefthalf.filled")

                                Spacer()

                                Picker("화면 모드", selection: $appTheme) {
                                    Text("시스템(자동)").tag(AppTheme.system)
                                    Text("라이트").tag(AppTheme.light)
                                    Text("다크").tag(AppTheme.dark)
                                }
                                .labelsHidden()
                            }
                        }

                        ProfileCardContainer {
                            Toggle(isOn: $useFaceID) {
                                Label("측정 기록 접근 시 Face ID 사용", systemImage: "faceid")
                            }
                            .tint(.accentColor)
                        }

                        if let accountID = authManager.currentUserID {
                            NavigationLink {
                                tabBarHiddenDestination { ServiceConnectionsView(accountID: accountID) }
                            } label: {
                                ProfileActionRow(
                                    title: "서비스 연동", systemImage: "link", showsChevron: true
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                Spacer().frame(height: 24)

                profileSection(title: "기타") {
                    VStack(spacing: 7) {
                        ProfileCardContainer {
                            Toggle(isOn: $autoLogin) {
                                Label("자동 로그인", systemImage: "person.badge.key")
                            }
                            .tint(.accentColor)
                        }
                    }
                }

                Spacer().frame(height: 24)

                profileSection(title: "정보 및 약관") {
                    VStack(spacing: 7) {
                        NavigationLink {
                            tabBarHiddenDestination {
                                AppLanguageView(selection: $appLanguage)
                            }
                        } label: {
                            ProfileActionRow(title: "언어", systemImage: "globe",
                                             showsChevron: true, detail: appLanguage.title)
                        }
                        .buttonStyle(.plain)

                        NavigationLink {
                            tabBarHiddenDestination {
                                PrivacyPolicyView()
                            }
                        } label: {
                            ProfileActionRow(title: "개인정보처리방침", systemImage: "hand.raised",
                                             showsChevron: true)
                        }
                        .buttonStyle(.plain)

                        if let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String {
                            ProfileCardContainer {
                                HStack {
                                    Label("앱 버전 정보", systemImage: "info.circle")
                                    Spacer()
                                    Text(verbatim: version)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }

                Spacer().frame(height: 32)

                Button(action: handleLogoutTapped) {
                    HStack(spacing: 12) {
                        Image(systemName: "rectangle.portrait.and.arrow.right")
                        Text("로그아웃")
                            .fontWeight(.semibold)
                        Spacer()
                    }
                    .foregroundColor(.red)
                    .padding(.horizontal, 18)
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: 54)
                    .fitSurfaceCard()
                }
                .buttonStyle(.plain)

                Button(role: .destructive) {
                    confirmsAccountDeletion = true
                } label: {
                    ProfileActionRow(title: isDeletingAccount ? "계정 삭제 중…" : "계정 삭제", systemImage: "person.crop.circle.badge.minus")
                }
                .buttonStyle(.plain)
                .padding(.top, 8)

                Spacer().frame(height: 120)
            }
            .padding(.horizontal, FitcommitDesign.horizontalPadding)
            .padding(.top, 16)
            .fitResponsiveContent()
        }
        .background(FitcommitDesign.canvas.ignoresSafeArea())
        .disabled(isDeletingAccount)
        .alert("계정을 삭제할까요?", isPresented: $confirmsAccountDeletion) {
            Button("삭제", role: .destructive) { Task { await deleteAccount() } }
            Button("취소", role: .cancel) {}
        } message: {
            Text("계정, 옷장, 업로드한 사진과 이 기기에 저장된 측정 기록이 삭제됩니다. 이 작업은 되돌릴 수 없습니다.")
        }
        .alert(serverAccountDeleted ? "계정 삭제됨" : "계정 삭제 실패", isPresented: $showsAccountDeletionResult) {
            Button("확인") {
                if serverAccountDeleted { authManager.logout() }
            }
        } message: {
            Text(AppLanguage.text(accountDeletionMessage, locale: locale))
        }
        .fitLocalizedNavigationTitle("마이 페이지")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(isPresented: $showHistory) {
            if let accountID = authManager.currentUserID {
                tabBarHiddenDestination {
                    ScanHistoryView(accountID: accountID)
                }
            }
        }
        .onAppear {
            setTabBarHidden(false)
        }
        .alert("인증 실패", isPresented: $authFailed) {
            Button("취소", role: .cancel) { }
            Button("다시 시도") {
                handleHistoryTapped() // 알럿에서 다시 시도를 누르면 즉시 재인증 실행
            }
        } message: {
            Text(AppLanguage.text(authErrorMessage, locale: locale))
        }
    }

    private func tabBarHiddenDestination<Content: View>(
        @ViewBuilder content: () -> Content
    ) -> some View {
        content()
            .onAppear {
                setTabBarHidden(true)
            }
            .onDisappear {
                setTabBarHidden(false)
            }
    }

    private func setTabBarHidden(_ hidden: Bool) {
        withAnimation(.easeInOut(duration: 0.22)) {
            isTabBarHidden = hidden
        }
    }

    private var profileHeader: some View {
        NavigationLink {
            tabBarHiddenDestination {
                UserInfoDetailView()
            }
        } label: {
            VStack(spacing: 18) {
                profileImage

                VStack(spacing: 10) {
                    Text(displayNickname)
                        .font(.title3.bold())
                        .foregroundStyle(isNicknameMissing ? FitcommitDesign.cardTitle : Color.primary)

                    ProfileEditCTA(isProminent: isNicknameMissing)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(20)
            .fitSurfaceCard()
            .padding(.vertical, 4)
        }
        .buttonStyle(.plain)
    }

    private var currentUserProfile: UserProfile? {
        userProfiles.first
    }

    private var displayNickname: String {
        let nickname = currentUserProfile?.nickname.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return nickname.isEmpty ? AppLanguage.text("닉네임을 설정해주세요", locale: locale) : nickname
    }

    private var isNicknameMissing: Bool {
        let nickname = currentUserProfile?.nickname.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return nickname.isEmpty
    }

    @ViewBuilder
    private var profileImage: some View {
        DataPreview(data: currentUserProfile?.imageData, edge: 80) { image in
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 80, height: 80)
                    .clipShape(Circle())
                    .overlay {
                        Circle()
                            .strokeBorder(Color.white.opacity(0.24), lineWidth: 1)
                    }
            } else {
                Image(systemName: "person.circle.fill")
                    .resizable()
                    .frame(width: 80, height: 80)
                    .foregroundColor(FitcommitDesign.cardTitle)
                    .background(Circle().fill(FitcommitDesign.cardTitle.opacity(0.1)))
            }
        }
    }

    private func profileSection<Content: View>(
        title: LocalizedStringKey,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title)
                .font(.footnote.weight(.semibold))
                .foregroundColor(.secondary)
                .padding(.horizontal, 4)

            Spacer().frame(height: 12)

            VStack(spacing: 7) {
                content()
            }
            .frame(maxWidth: .infinity)
        }
    }
    
    private func handleHistoryTapped() {
        if useFaceID {
            let context = LAContext()
            var error: NSError?
            
            // 1. 생체 인식(Face ID) 강제 정책 사용 (.deviceOwnerAuthenticationWithBiometrics)
            if context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error) {
                let reason = AppLanguage.text("스캔 히스토리에 접근하기 위해 Face ID 인증이 필요합니다.", locale: locale)
                context.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, localizedReason: reason) { success, _ in
                    DispatchQueue.main.async {
                        if success {
                            // 2. 인증 성공 시에만 State를 변경하여 Navigation 작동 (UI 바인딩)
                            showHistory = true
                        } else {
                            // 3. 실패 또는 취소 시 재시도를 묻는 알럿 호출
                            authErrorMessage = "인증에 실패했습니다. 다시 시도하시겠습니까?"
                            authFailed = true
                        }
                    }
                }
            } else {
                authErrorMessage = "Face ID를 사용할 수 없습니다. 아이폰 설정에서 앱의 Face ID 접근 권한을 허용해주세요."
                authFailed = true
            }
        } else {
            showHistory = true
        }
    }

    private func handleLogoutTapped() {
        authManager.logout()
    }

    private func deleteAccount() async {
        guard !isDeletingAccount, let userID = authManager.currentUserID else { return }
        isDeletingAccount = true
        defer { isDeletingAccount = false }
        do {
            try await authManager.deleteAccount(userID: userID)
            serverAccountDeleted = true
            try AccountStorage.deleteLocalData(userID: userID, context: modelContext)
            authManager.logout()
        } catch {
            accountDeletionMessage = serverAccountDeleted
                ? "서버 계정은 삭제됐지만 기기 데이터 일부를 지우지 못했습니다. 이 계정에서 로그아웃합니다."
                : error.localizedDescription
            showsAccountDeletionResult = true
        }
    }
}

private struct ProfileActionRow: View {
    let title: LocalizedStringKey
    let systemImage: String
    var showsChevron: Bool = false
    var detail: LocalizedStringKey?

    var body: some View {
        HStack(spacing: 12) {
            Label(title, systemImage: systemImage)
                .foregroundColor(.primary)

            Spacer()

            if let detail {
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.trailing)
            }

            if showsChevron {
                Image(systemName: "chevron.right")
                    .font(.footnote)
                    .foregroundColor(.secondary)
            }
        }
        .padding(.horizontal, 18)
        .frame(maxWidth: .infinity)
        .frame(minHeight: 54)
        .fitSurfaceCard()
    }
}

private struct ProfileEditCTA: View {
    let isProminent: Bool

    var body: some View {
        HStack(spacing: 8) {
            Text(isProminent ? "내 정보 설정하기" : "프로필 정보 수정하기")
                .font(.subheadline.weight(.semibold))

            Image(systemName: "chevron.right")
                .font(.caption.weight(.bold))
        }
        .foregroundColor(isProminent ? .white : FitcommitDesign.cardTitle)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background {
            Capsule()
                .fill(isProminent ? FitcommitDesign.primary : FitcommitDesign.cardTitle.opacity(0.15))
        }
        .overlay {
            Capsule()
                .strokeBorder(FitcommitDesign.cardTitle.opacity(isProminent ? 0 : 0.18), lineWidth: 1)
        }
        .accessibilityLabel(isProminent ? "내 정보 설정하기" : "프로필 정보 수정하기")
    }
}

private struct ProfileCardContainer<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        content()
            .padding(.horizontal, 18)
            .frame(maxWidth: .infinity)
            .frame(minHeight: 54)
            .fitSurfaceCard()
    }
}
