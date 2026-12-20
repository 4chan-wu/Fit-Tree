import Foundation

struct ChatRoom: Decodable, Identifiable {
    let id: Int64
    let title: String?
}

enum PatriChatService {
    struct Card: Decodable {
        let choices: [String]
        let items: [BackendClothesRow]
        let occasion: String
        let style: String
        let saved: Bool?
    }

    struct Rating: Decodable { let rating: String }
    struct Report: Decodable { let message_id: Int64 }
    struct Turn: Decodable {
        let ai_message_feedback: [Rating]?
        let ai_message_reports: [Report]?
        let id: Int64
        let patri: Card?
        let sender_type: String
        let content: String
    }

    private struct RoomInput: Encodable {
        let user_id: String
        let title: String
    }

    private struct Prompt: Encodable {
        let guided = true
        let previous_id: Int64
        let room_id: Int64
        let image: Data?
        let content: String
    }

    struct Reply: Decodable {
        let id: Int64
        let patri: Card?
        let ai_message: String
    }

    static func outfits(occasion: String, style: String) async throws -> [BackendClothesRow] {
        let data = try JSONEncoder().encode(["occasion": occasion, "style": style])
        return try await request("functions/v1/ai-chat/outfits", body: data)
    }

    static func rooms() async throws -> [ChatRoom] {
        try await request("rest/v1/chat_rooms", query: [
            URLQueryItem(name: "select", value: "id,title"),
            URLQueryItem(name: "order", value: "updated_at.desc,id.desc")
        ])
    }

    static func messages(in room: Int64) async throws -> [Turn] {
        guard let owner = AuthenticationManager.shared.currentUserID else { throw URLError(.userAuthenticationRequired) }
        var history: [Turn] = []
        while true {
            let page: [Turn] = try await request("rest/v1/chat_messages", query: [
                URLQueryItem(name: "chat_room_id", value: "eq.\(room)"),
                URLQueryItem(name: "select", value: "id,content,sender_type,patri,ai_message_feedback(rating),ai_message_reports(message_id)"),
                URLQueryItem(name: "order", value: "id.asc"),
                URLQueryItem(name: "limit", value: "100"),
                URLQueryItem(name: "offset", value: String(history.count))
            ])
            try Task.checkCancellation()
            guard AuthenticationManager.shared.currentUserID == owner else { throw CancellationError() }
            history += page
            if page.count < 100 { return history }
        }
    }

    struct ReviewResult: Decodable {
        let ok: Bool
        let limited: Bool?
    }

    static func review(message: Int64, owner: String, action: PatriReview) async throws {
        guard message > 0, owner == AuthenticationManager.shared.currentUserID else {
            throw URLError(.userAuthenticationRequired)
        }
        let result: ReviewResult = try await request("rest/v1/rpc/" + action.rpc,
                                                     body: action.payload(message: message))
        if result.limited == true { throw ReviewLimit() }
        guard result.ok else { throw URLError(.badServerResponse) }
    }

    struct ReviewLimit: Error {}

    static func createRoom() async throws -> Int64 {
        guard let owner = AuthenticationManager.shared.currentUserID else { throw URLError(.userAuthenticationRequired) }
        let data = try JSONEncoder().encode(RoomInput(user_id: owner, title: ""))
        let rooms: [ChatRoom] = try await request("rest/v1/chat_rooms", body: data)
        guard let room = rooms.first else { throw URLError(.cannotParseResponse) }
        return room.id
    }

    static func send(_ content: String, to room: Int64, previous: Int64, image: Data? = nil) async throws -> Reply {
        let data = try JSONEncoder().encode(Prompt(previous_id: previous, room_id: room, image: image, content: content))
        return try await request("functions/v1/ai-chat", body: data)
    }

    private static func request<T: Decodable>(_ path: String, query: [URLQueryItem] = [], body: Data? = nil) async throws -> T {
        guard let owner = AuthenticationManager.shared.currentUserID,
              let base = SupabaseConfiguration.projectURL, let key = SupabaseConfiguration.anonKey,
              let token = try await AuthenticationManager.shared.validAccessToken(),
              owner == AuthenticationManager.shared.currentUserID else {
            throw URLError(.userAuthenticationRequired)
        }
        var request = URLRequest(url: base.appending(path: path).appending(queryItems: query))
        request.httpMethod = body == nil ? "GET" : "POST"
        request.httpBody = body
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue(key, forHTTPHeaderField: "apikey")
        if body != nil { request.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        if path == "rest/v1/chat_rooms", body != nil {
            request.setValue("return=representation", forHTTPHeaderField: "Prefer")
        }
        let (data, response) = try await URLSession.shared.data(for: request)
        guard owner == AuthenticationManager.shared.currentUserID else { throw URLError(.userAuthenticationRequired) }
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        guard (200..<300).contains(http.statusCode) else {
            if http.statusCode == 401 || http.statusCode == 403 { throw URLError(.userAuthenticationRequired) }
            if path == "functions/v1/ai-chat",
               let error = try? JSONDecoder().decode(ServerError.self, from: data) { throw error }
            throw URLError(http.statusCode == 401 ? .userAuthenticationRequired : .badServerResponse)
        }
        return try JSONDecoder().decode(T.self, from: data)
    }

    private struct ServerError: Decodable, LocalizedError {
        let error: String
        let code: String?
        var errorDescription: String? {
            switch code {
            case "blocked": String(localized: "안전하게 코디를 도와드릴게요. 개인정보 없이 입을 상황이나 옷의 색상을 알려주시거나 옷만 나온 사진을 보내 주세요.")
            case "unavailable": String(localized: "지금은 안전 확인을 마치지 못했어요. 잠시 후 다시 시도해 주세요.")
            default: error
            }
        }
    }
}
