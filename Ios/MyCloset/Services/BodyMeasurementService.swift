import Foundation
import SwiftData

struct BodyMeasurementRecord: Codable, Identifiable {
    let id: UUID
    let userID: UUID
    let measuredAt: Date
    let heightCM: Double
    let shoulderWidthCM: Double
    let hipWidthCM: Double
    let armLengthCM: Double
    let legLengthCM: Double
    let shapeCode: String
    let method: String
    let algorithmVersion: String

    private enum CodingKeys: String, CodingKey {
        case id
        case userID = "user_id"
        case measuredAt = "measured_at"
        case heightCM = "height_cm"
        case shoulderWidthCM = "shoulder_width_cm"
        case hipWidthCM = "hip_width_cm"
        case armLengthCM = "arm_length_cm"
        case legLengthCM = "leg_length_cm"
        case shapeCode = "body_shape_code"
        case method = "measurement_method"
        case algorithmVersion = "algorithm_version"
    }

    init(profile: BodyProfile, userID: UUID) {
        func centimeters(_ meters: Float) -> Double {
            (Double(meters) * 10_000).rounded() / 100
        }
        id = profile.id
        self.userID = userID
        measuredAt = profile.date
        heightCM = centimeters(profile.height)
        shoulderWidthCM = centimeters(profile.shoulderWidth)
        hipWidthCM = centimeters(profile.hipWidth)
        armLengthCM = centimeters(profile.armLength)
        legLengthCM = centimeters(profile.legLength)
        shapeCode = Self.shapeCode(for: profile.bodyShape)
        method = "camera_pose"
        algorithmVersion = "ios-arkit-v1"
    }

    var canUpload: Bool {
        (100...230).contains(heightCM) && (10...100).contains(shoulderWidthCM)
            && (10...100).contains(hipWidthCM) && (10...150).contains(armLengthCM)
            && (20...180).contains(legLengthCM)
    }

    func cache(in context: ModelContext, existing: BodyProfile?) {
        let profile = existing ?? BodyProfile(id: id, date: measuredAt, height: 0, shoulderWidth: 0,
                                               hipWidth: 0, armLength: 0, legLength: 0,
                                               recommendedFit: "", bodyShape: "", image: nil)
        profile.date = measuredAt
        profile.height = Float(heightCM / 100)
        profile.shoulderWidth = Float(shoulderWidthCM / 100)
        profile.hipWidth = Float(hipWidthCM / 100)
        profile.armLength = Float(armLengthCM / 100)
        profile.legLength = Float(legLengthCM / 100)
        profile.bodyShape = shapeCode
        profile.syncedToServer = true
        if existing == nil { context.insert(profile) }
    }

    static func shapeCode(for value: String) -> String {
        if value == "inverted_triangle" || value.hasPrefix("역삼각형") { return "inverted_triangle" }
        if value == "triangle" || value.hasPrefix("삼각형") { return "triangle" }
        if value == "rectangle" || value.hasPrefix("직사각형") { return "rectangle" }
        return "unknown"
    }
}

enum BodyMeasurementService {
    private static let table = "body_measurements"
    private static let pageSize = 100

    // A persisted UUID is also the server primary key, so interrupted uploads can be retried safely.
    static func sync(_ profile: BodyProfile, in context: ModelContext, accountID: String) async throws {
        guard let userID = UUID(uuidString: accountID) else { throw URLError(.userAuthenticationRequired) }
        let record = BodyMeasurementRecord(profile: profile, userID: userID)
        guard profile.syncedToServer != true, record.canUpload else { return }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(date.ISO8601Format(.iso8601(timeZone: .gmt, includingFractionalSeconds: true)))
        }
        _ = try await request(accountID: accountID, method: "POST", body: encoder.encode(record),
                              prefer: "resolution=ignore-duplicates,return=minimal")
        guard !profile.isDeleted else { return }
        profile.syncedToServer = true
        try commit(context)
    }

    static func refresh(in context: ModelContext, accountID: String) async throws {
        guard let userID = UUID(uuidString: accountID) else { throw URLError(.userAuthenticationRequired) }
        try checkAccount(userID)
        let local = try context.fetch(FetchDescriptor<BodyProfile>())
        let cachedAtStart = Set(local.filter { $0.syncedToServer == true }.map(\.id))
        let remote = try await fetch(accountID: accountID)
        try checkAccount(userID)
        let current = try context.fetch(FetchDescriptor<BodyProfile>())
        let byID = Dictionary(uniqueKeysWithValues: current.map { ($0.id, $0) })
        let remoteIDs = Set(remote.map(\.id))

        for record in remote { record.cache(in: context, existing: byID[record.id]) }
        for profile in current where cachedAtStart.contains(profile.id) && !remoteIDs.contains(profile.id) {
            context.delete(profile)
        }
        try commit(context)

        for profile in current where !profile.isDeleted && profile.syncedToServer != true {
            try await sync(profile, in: context, accountID: accountID)
        }
    }

    static func delete(_ profile: BodyProfile, in context: ModelContext, accountID: String) async throws {
        guard let userID = UUID(uuidString: accountID) else { throw URLError(.userAuthenticationRequired) }
        try checkAccount(userID)
        if profile.syncedToServer == true || BodyMeasurementRecord(profile: profile, userID: userID).canUpload {
            // A pending record may already exist remotely if the response to an earlier upload was lost.
            _ = try await request(accountID: accountID, method: "DELETE",
                                  query: [URLQueryItem(name: "id", value: "eq.\(profile.id.uuidString.lowercased())")])
        }
        context.delete(profile)
        try commit(context)
    }

    private static func fetch(accountID: String) async throws -> [BodyMeasurementRecord] {
        guard let userID = UUID(uuidString: accountID) else { throw URLError(.userAuthenticationRequired) }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let text = try decoder.singleValueContainer().decode(String.self)
            if let date = try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(text) {
                return date
            }
            return try Date.ISO8601FormatStyle().parse(text)
        }
        var records: [UUID: BodyMeasurementRecord] = [:]
        var offset = 0
        while true {
            let data = try await request(accountID: accountID, query: [
                URLQueryItem(name: "select", value: "id,user_id,measured_at,height_cm,shoulder_width_cm,hip_width_cm,arm_length_cm,leg_length_cm,body_shape_code,measurement_method,algorithm_version"),
                URLQueryItem(name: "order", value: "measured_at.desc,id.desc"),
                URLQueryItem(name: "limit", value: String(pageSize)),
                URLQueryItem(name: "offset", value: String(offset)),
            ])
            let page = try decoder.decode([BodyMeasurementRecord].self, from: data)
            guard page.allSatisfy({ $0.userID == userID }) else { throw URLError(.userAuthenticationRequired) }
            if page.isEmpty { return Array(records.values) }
            for record in page { records[record.id] = record }
            offset += page.count
        }
    }

    private static func request(accountID: String, method: String = "GET",
                                query: [URLQueryItem] = [], body: Data? = nil, prefer: String? = nil) async throws -> Data {
        guard let userID = UUID(uuidString: accountID),
              let base = SupabaseConfiguration.restURL, let key = SupabaseConfiguration.anonKey else {
            throw URLError(.userAuthenticationRequired)
        }
        try checkAccount(userID)
        guard let token = try await AuthenticationManager.shared.validAccessToken() else {
            throw URLError(.userAuthenticationRequired)
        }
        try checkAccount(userID)
        guard var components = URLComponents(url: base.appending(path: table), resolvingAgainstBaseURL: false) else {
            throw URLError(.badURL)
        }
        if method != "POST" {
            components.queryItems = query + [URLQueryItem(name: "user_id", value: "eq.\(userID.uuidString.lowercased())")]
        }
        guard let url = components.url else { throw URLError(.badURL) }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.httpMethod = method
        request.httpBody = body
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue(key, forHTTPHeaderField: "apikey")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if body != nil { request.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        if let prefer { request.setValue(prefer, forHTTPHeaderField: "Prefer") }

        let (data, response) = try await URLSession.shared.data(for: request)
        try checkAccount(userID)
        guard let result = response as? HTTPURLResponse, (200..<300).contains(result.statusCode) else {
            throw URLError(.badServerResponse)
        }
        return data
    }

    private static func checkAccount(_ userID: UUID) throws {
        try Task.checkCancellation()
        guard AuthenticationManager.shared.currentUserID.flatMap(UUID.init(uuidString:)) == userID else {
            throw URLError(.userAuthenticationRequired)
        }
    }

    private static func commit(_ context: ModelContext) throws {
        do { try context.save() }
        catch {
            context.rollback()
            throw error
        }
    }
}
