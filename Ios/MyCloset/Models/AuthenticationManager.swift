import Combine
import Foundation
import LocalAuthentication
import Security
import SwiftUI

final class AuthenticationManager: ObservableObject {
    static let shared = AuthenticationManager()

    private static let accessTokenKey = "supabase_access_token"
    private static let refreshTokenKey = "supabase_refresh_token"
    private static let userIDKey = "supabase_user_id"
    private static let expiresAtKey = "supabase_expires_at"
    var isUnlocked = false
    private var refreshTask: Task<String, Error>?
    private var sessionGeneration = UUID()

    @Published private(set) var isLoggedIn: Bool

    var accessToken: String? {
        KeychainStore.read(Self.accessTokenKey)
    }

    var currentUserID: String? {
        KeychainStore.read(Self.userIDKey)
    }

    init() {
        self.isLoggedIn = KeychainStore.read(Self.accessTokenKey) != nil
            && KeychainStore.read(Self.userIDKey) != nil
    }

    func signIn(email: String, password: String) async throws {
        let response: LoginResponse = try await request(
            path: "token",
            queryItems: [URLQueryItem(name: "grant_type", value: "password")],
            payload: LoginRequest(email: email, password: password)
        )
        guard !response.accessToken.isEmpty, UUID(uuidString: response.user.id) != nil else {
            throw AuthenticationError.invalidResponse
        }

        endPendingRefresh()
        KeychainStore.write(response.accessToken, key: Self.accessTokenKey)
        KeychainStore.write(response.refreshToken, key: Self.refreshTokenKey)
        KeychainStore.write(response.user.id, key: Self.userIDKey)
        KeychainStore.write(response.expiresAt.map(String.init), key: Self.expiresAtKey)

        await MainActor.run {
            withAnimation(.spring(response: 0.45, dampingFraction: 0.86)) {
                self.isLoggedIn = true
            }
        }
    }

    func validAccessToken() async throws -> String? {
        guard let token = accessToken else { return nil }
        let expiresAt = KeychainStore.read(Self.expiresAtKey).flatMap(Int.init) ?? 0
        if expiresAt == 0 || expiresAt > Int(Date().timeIntervalSince1970) + 60 {
            return token
        }
        if let refreshTask {
            return try await refreshTask.value
        }

        guard let refreshToken = KeychainStore.read(Self.refreshTokenKey) else {
            logout()
            return nil
        }
        let generation = sessionGeneration
        let task = Task {
            let response: LoginResponse = try await request(
                path: "token",
                queryItems: [URLQueryItem(name: "grant_type", value: "refresh_token")],
                payload: RefreshRequest(refreshToken: refreshToken)
            )
            try Task.checkCancellation()
            guard sessionGeneration == generation, response.user.id == currentUserID else {
                throw URLError(.userAuthenticationRequired)
            }
            KeychainStore.write(response.accessToken, key: Self.accessTokenKey)
            KeychainStore.write(response.refreshToken, key: Self.refreshTokenKey)
            KeychainStore.write(response.expiresAt.map(String.init), key: Self.expiresAtKey)
            return response.accessToken
        }
        refreshTask = task
        defer {
            if sessionGeneration == generation {
                refreshTask = nil
            }
        }
        do {
            return try await task.value
        } catch AuthenticationError.sessionExpired {
            if sessionGeneration == generation { logout() }
            throw AuthenticationError.sessionExpired
        }
    }

    @discardableResult
    func signUp(
        name: String,
        email: String,
        phoneNumber: String,
        password: String
    ) async throws -> Bool {
        let nickname = email.split(separator: "@").first.map(String.init) ?? "user"
        let response: SignUpResponse = try await request(
            path: "signup",
            queryItems: [URLQueryItem(name: "redirect_to", value: SupabaseConfiguration.signUpRedirectURL)],
            payload: SignUpRequest(
                email: email,
                password: password,
                data: SignUpMetadata(name: name, nickname: nickname, phoneNumber: phoneNumber)
            )
        )
        return response.accessToken == nil
    }

    func authenticate() {
        let context = LAContext()
        var error: NSError?

        if context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error) {
            let reason = "프로필 데이터를 안전하게 보호하기 위해 인증이 필요합니다."

            context.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, localizedReason: reason) { success, authenticationError in
                Task { @MainActor in
                    if success {
                        withAnimation {
                            self.isUnlocked = true
                        }
                    } else {
                        print(authenticationError?.localizedDescription ?? "Failed to authenticate")
                    }
                }
            }
        } else {
            print("Biometric authentication is not available: \(error?.localizedDescription ?? "Unknown error")")
        }
    }

    func lock() {
        isUnlocked = false
    }

    func logout() {
        endPendingRefresh()
        KeychainStore.delete(Self.accessTokenKey)
        KeychainStore.delete(Self.refreshTokenKey)
        KeychainStore.delete(Self.userIDKey)
        KeychainStore.delete(Self.expiresAtKey)

        lock()
        isLoggedIn = false
    }

    private func endPendingRefresh() {
        ImagePreviews.shared.clear()
        sessionGeneration = UUID()
        refreshTask?.cancel()
        refreshTask = nil
    }

    func deleteAccount(userID: String) async throws {
        guard let baseURL = SupabaseConfiguration.projectURL,
              let apiKey = SupabaseConfiguration.anonKey else {
            throw AuthenticationError.invalidBackendURL
        }
        guard currentUserID == userID, let token = try await validAccessToken(),
              currentUserID == userID else {
            throw AuthenticationError.sessionExpired
        }
        var request = URLRequest(url: baseURL.appending(path: "functions/v1/delete-account"))
        request.httpMethod = "POST"
        request.setValue(apiKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let response = response as? HTTPURLResponse,
              (200..<300).contains(response.statusCode),
              (try? JSONDecoder().decode(AccountDeletionResponse.self, from: data))?.deleted == true else {
            throw AuthenticationError.server("계정 삭제를 완료하지 못했습니다. 잠시 후 다시 시도해 주세요.")
        }
    }

    private func request<Response: Decodable, Payload: Encodable>(
        path: String,
        queryItems: [URLQueryItem] = [],
        payload: Payload
    ) async throws -> Response {
        guard let baseURL = SupabaseConfiguration.authURL,
              let anonKey = SupabaseConfiguration.anonKey else {
            throw AuthenticationError.invalidBackendURL
        }

        let endpoint = baseURL.appending(path: path)
        let url = queryItems.isEmpty ? endpoint : endpoint.appending(queryItems: queryItems)
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(anonKey, forHTTPHeaderField: "apikey")
        request.httpBody = try JSONEncoder().encode(payload)

        let (data, urlResponse) = try await URLSession.shared.data(for: request)
        guard let httpResponse = urlResponse as? HTTPURLResponse else {
            throw AuthenticationError.invalidResponse
        }
        guard (200..<300).contains(httpResponse.statusCode) else {
            let apiError = try? JSONDecoder().decode(APIError.self, from: data)
            if queryItems.contains(URLQueryItem(name: "grant_type", value: "refresh_token")),
               httpResponse.statusCode == 401 || ["refresh_token_not_found", "refresh_token_already_used", "session_not_found"].contains(apiError?.errorCode ?? "") {
                throw AuthenticationError.sessionExpired
            }
            throw AuthenticationError.server(apiError?.displayMessage ?? "Supabase 인증 요청에 실패했습니다.")
        }
        return try JSONDecoder().decode(Response.self, from: data)
    }
}

private struct AccountDeletionResponse: Decodable {
    let deleted: Bool
}

private struct LoginRequest: Encodable {
    let email: String
    let password: String
}

private struct LoginResponse: Decodable {
    let accessToken: String
    let refreshToken: String
    let expiresAt: Int?
    let user: AuthUser

    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case refreshToken = "refresh_token"
        case expiresAt = "expires_at"
        case user
    }
}

private struct AuthUser: Decodable {
    let id: String
}

private struct RefreshRequest: Encodable {
    let refreshToken: String

    enum CodingKeys: String, CodingKey {
        case refreshToken = "refresh_token"
    }
}

private struct SignUpRequest: Encodable {
    let email: String
    let password: String
    let data: SignUpMetadata
}

private struct SignUpMetadata: Encodable {
    let name: String
    let nickname: String
    let phoneNumber: String

    enum CodingKeys: String, CodingKey {
        case name, nickname
        case phoneNumber = "phone_number"
    }
}

private struct SignUpResponse: Decodable {
    let accessToken: String?
    let user: AuthUser?

    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case user
    }
}

private struct APIError: Decodable {
    let errorCode: String?
    let detail: String?
    let message: String?
    let msg: String?
    let errorDescription: String?

    enum CodingKeys: String, CodingKey {
        case detail, message, msg
        case errorCode = "error_code"
        case errorDescription = "error_description"
    }

    var displayMessage: String? { detail ?? message ?? msg ?? errorDescription }
}

enum AuthenticationError: LocalizedError {
    case invalidBackendURL
    case invalidResponse
    case sessionExpired
    case server(String)

    var errorDescription: String? {
        switch self {
        case .invalidBackendURL:
            return "Supabase URL 또는 공개 키가 설정되지 않았습니다."
        case .invalidResponse:
            return "Supabase 인증 응답을 확인할 수 없습니다."
        case .sessionExpired:
            return "로그인 세션이 만료되었습니다. 다시 로그인해 주세요."
        case .server(let message):
            return message
        }
    }
}

private enum KeychainStore {
    private static let service = "com.fitcommit.auth"

    static func write(_ value: String?, key: String) {
        guard let value, let data = value.data(using: .utf8) else { return }
        delete(key)
        SecItemAdd([
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: key,
            kSecValueData: data,
            kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ] as CFDictionary, nil)
    }

    static func read(_ key: String) -> String? {
        var result: AnyObject?
        let status = SecItemCopyMatching([
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: key,
            kSecReturnData: true,
            kSecMatchLimit: kSecMatchLimitOne
        ] as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func delete(_ key: String) {
        SecItemDelete([
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: key
        ] as CFDictionary)
    }
}
