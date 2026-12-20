import SwiftUI
import SwiftData
import Combine

@main
struct FitcommitApp: App {
    @StateObject private var authenticationManager = AuthenticationManager.shared
    @AppStorage(AppLanguage.storageKey) private var appLanguage: AppLanguage = .system

    @AppStorage("onboarding.completed") private var completedOnboarding = false

    var body: some Scene {
        WindowGroup {
            Group {
                if authenticationManager.isLoggedIn,
                   let userID = authenticationManager.currentUserID {
                    AccountContentView(userID: userID)
                        .id(userID)
                        .onAppear { completedOnboarding = true }
                } else if !completedOnboarding {
                    OnboardingView { completedOnboarding = true }
                } else {
                    LoginView()
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in
                ImagePreviews.shared.trim()
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)) { _ in
                ImagePreviews.shared.trim()
            }
            .environmentObject(authenticationManager)
            .environment(\.locale, appLanguage.locale)
        }
    }
}

private struct AccountContentView: View {
    let userID: String
    @State private var container: ModelContainer?
    @State private var didFail = false
    @State private var retryCount = 0
    @EnvironmentObject private var authenticationManager: AuthenticationManager

    var body: some View {
        Group {
            if let container {
                MainTabView(accountID: userID)
                    .modelContainer(container)
            } else if didFail {
                ContentUnavailableView {
                    Label("옷장을 열 수 없습니다", systemImage: "externaldrive.badge.exclamationmark")
                } description: {
                    Text("기기에 저장된 데이터에 접근할 수 없습니다.")
                } actions: {
                    Button("다시 시도") { retryCount += 1 }
                    Button("로그아웃") { authenticationManager.logout() }
                }
            } else {
                ProgressView("옷장 데이터를 확인하고 있습니다.")
            }
        }
        .task(id: retryCount) {
            didFail = false
            do {
                let userID = self.userID
                let loaded = try await Task.detached(priority: .userInitiated) {
                    try AccountStorage.makeModelContainer(userID: userID)
                }.value
                try Task.checkCancellation()
                loaded.mainContext.autosaveEnabled = false
                container = loaded
            } catch is CancellationError {
                return
            } catch {
                didFail = true
            }
        }
    }
}

enum AccountStorage {
    nonisolated static func calendarConnectionKey(userID: String) -> String { "home.calendar.\(userID)" }
    nonisolated static func weatherConnectionKey(userID: String) -> String { "home.weather.\(userID)" }

    nonisolated static func directory(userID: String) throws -> URL {
        guard let id = UUID(uuidString: userID) else { throw URLError(.userAuthenticationRequired) }
        let root = try FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true
        )
        return root.appending(path: "FitcommitAccounts", directoryHint: .isDirectory)
            .appending(path: id.uuidString, directoryHint: .isDirectory)
    }

    nonisolated static func makeModelContainer(userID: String) throws -> ModelContainer {
        let directory = try directory(userID: userID)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let schema = Schema([UserProfile.self, BodyProfile.self, ClosetItem.self])
        let configuration = ModelConfiguration(schema: schema, url: directory.appending(path: "account.store"))
        return try ModelContainer(for: schema, configurations: [configuration])
    }

    nonisolated static func roomDirectory(userID: String) throws -> URL {
        try directory(userID: userID).appending(path: "Rooms", directoryHint: .isDirectory)
    }

    static func deleteLocalData(userID: String, context: ModelContext) throws {
        UserDefaults.standard.removeObject(forKey: "home.outfit.\(userID)")
        UserDefaults.standard.removeObject(forKey: calendarConnectionKey(userID: userID))
        UserDefaults.standard.removeObject(forKey: weatherConnectionKey(userID: userID))
        let rooms = try roomDirectory(userID: userID)
        if FileManager.default.fileExists(atPath: rooms.path) {
            try FileManager.default.removeItem(at: rooms)
        }
        try context.delete(model: ClosetItem.self)
        try context.delete(model: BodyProfile.self)
        try context.delete(model: UserProfile.self)
        try context.save()
    }
}
