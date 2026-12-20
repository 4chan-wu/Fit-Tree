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

    struct Turn: Decodable {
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
                URLQueryItem(name: "select", value: "id,content,sender_type,patri"),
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

    static func createRoom(for content: String) async throws -> Int64 {
        guard let owner = AuthenticationManager.shared.currentUserID else { throw URLError(.userAuthenticationRequired) }
        let data = try JSONEncoder().encode(RoomInput(user_id: owner, title: String(content.prefix(30))))
        let rooms: [ChatRoom] = try await request("rest/v1/chat_rooms", body: data)
        guard let room = rooms.first else { throw URLError(.cannotParseResponse) }
        return room.id
    }

    static func send(_ content: String, to room: Int64, previous: Int64, image: Data? = nil) async throws -> Reply {
        let data = try JSONEncoder().encode(Prompt(previous_id: previous, room_id: room, image: image, content: content))
        return try await request("functions/v1/ai-chat", body: data)
    }

    private static func request<T: Decodable>(_ path: String, query: [URLQueryItem] = [], body: Data? = nil) async throws -> T {
        guard let base = SupabaseConfiguration.projectURL, let key = SupabaseConfiguration.anonKey,
              let token = try await AuthenticationManager.shared.validAccessToken() else {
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
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        guard (200..<300).contains(http.statusCode) else {
            if path == "functions/v1/ai-chat",
               let error = try? JSONDecoder().decode(ServerError.self, from: data) { throw error }
            throw URLError(http.statusCode == 401 ? .userAuthenticationRequired : .badServerResponse)
        }
        return try JSONDecoder().decode(T.self, from: data)
    }

    private struct ServerError: Decodable, LocalizedError {
        let error: String
        var errorDescription: String? { error }
    }
}
