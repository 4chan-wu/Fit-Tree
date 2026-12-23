import ImageIO
import SwiftUI

/// Display pixels only. Uploads, Vision, and measurements never consume a cached thumbnail.
@MainActor
final class ImagePreviews {
    static let shared = ImagePreviews()
    private let cache = NSCache<NSString, UIImage>()
    private var generation = UUID()
    private var cacheEpoch = UUID()

    private let thumbnails = SharedImageRequests<UIImage>()
    private let originals = SharedImageRequests<Data>()

    private let fetch: @MainActor (String) async throws -> Data

    init(fetch: @escaping @MainActor (String) async throws -> Data = { path in
        try await BackendClothesService.loadClothingImage(path: path)
    }) {
        self.fetch = fetch
        cache.countLimit = 64
        cache.totalCostLimit = 28 * 1024 * 1024
    }

    func trim() {
        cacheEpoch = UUID()
        cache.removeAllObjects()
    }

    func clear() {
        generation = UUID()
        cache.removeAllObjects()
        thumbnails.clear()
        originals.clear()
    }

    // Share the transfer across thumbnail sizes and the detail sheet, without retaining originals.
    func original(path: String) async -> Data? {
        await originals.load(path) { [fetch] in
            try? await fetch(path)
        }
    }

    // Storage paths include the owner. Local SwiftData IDs are scoped to the current login generation.
    func clothing(paths: [String], localID: String = "", version: Int = 0, pixels: Int,
                  localData: @escaping @MainActor () -> Data = { Data() }) async -> UIImage? {
        guard pixels > 0, !Task.isCancelled else { return nil }
        var seen = Set<String>()
        let remote = paths.filter { !$0.isEmpty && !$0.hasPrefix("local://") && seen.insert($0).inserted }
        let source = remote.isEmpty ? localID : remote.joined(separator: "\n")
        guard !source.isEmpty else { return nil }
        let key = "\(localID):\(version):\(pixels):\(source)"
        if let cached = cache.object(forKey: key as NSString) { return cached }
        let epoch = generation
        let loadEpoch = cacheEpoch
        let image = await thumbnails.load(key) { [self] in
            let data = localData()
            if !data.isEmpty, let preview = await Self.decode(data, pixels: pixels) { return preview }
            for path in remote {
                guard !Task.isCancelled else { return nil }
                if let bytes = await original(path: path),
                   let image = await Self.decode(bytes, pixels: pixels) { return image }
            }
            return nil
        }
        guard !Task.isCancelled, epoch == generation, let image, let cg = image.cgImage else { return nil }
        if loadEpoch == cacheEpoch {
            cache.setObject(image, forKey: key as NSString, cost: cg.bytesPerRow * cg.height)
        }
        return image
    }

    nonisolated static func decode(_ data: Data, pixels: Int) async -> UIImage? {
        guard !data.isEmpty, pixels > 0, !Task.isCancelled else { return nil }
        let job = Task.detached(priority: .utility) { () -> CGImage? in
            guard !Task.isCancelled, let source = CGImageSourceCreateWithData(
                data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary
            ) else { return nil }
            return CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: pixels
            ] as CFDictionary)
        }
        let cg = await withTaskCancellationHandler { await job.value } onCancel: { job.cancel() }
        guard !Task.isCancelled, let cg else { return nil }
        return UIImage(cgImage: cg)
    }
}

/// Only the last departing consumer cancels the shared task.
@MainActor
private final class SharedImageRequests<Value: Sendable> {
    private struct Request {
        let id = UUID()
        let task: Task<Value?, Never>
        var users: Set<UUID> = []
    }
    private var requests: [String: Request] = [:]

    func clear() {
        for request in requests.values { request.task.cancel() }
        requests.removeAll()
    }

    func load(_ key: String, start: @escaping @MainActor () async -> Value?) async -> Value? {
        guard !Task.isCancelled else { return nil }
        if requests[key] == nil {
            requests[key] = Request(task: Task {
                guard !Task.isCancelled else { return nil }
                return await start()
            })
        }
        let consumer = UUID()
        requests[key]?.users.insert(consumer)
        guard let request = requests[key] else { return nil }
        let value = await withTaskCancellationHandler {
            await request.task.value
        } onCancel: {
            Task { @MainActor in self.release(key, request.id, consumer) }
        }
        defer { release(key, request.id, consumer) }
        guard !Task.isCancelled, requests[key]?.id == request.id else { return nil }
        return value
    }

    private func release(_ key: String, _ id: UUID, _ consumer: UUID) {
        guard requests[key]?.id == id else { return }
        requests[key]?.users.remove(consumer)
        if requests[key]?.users.isEmpty == true {
            requests.removeValue(forKey: key)?.task.cancel()
        }
    }
}

/// Keeps decoded local data only as long as the corresponding SwiftUI row is visible.
struct DataPreview<Content: View>: View {
    let data: Data?
    let edge: CGFloat
    @ViewBuilder let content: (UIImage?) -> Content
    @Environment(\.displayScale) private var scale
    @State private var image: UIImage?

    var body: some View {
        ZStack { content(image) }
            .task(id: data) {
                image = nil
                guard let data else { return }
                let result = await ImagePreviews.decode(data, pixels: Int(ceil(edge * scale)))
                if !Task.isCancelled { image = result }
            }
            .onDisappear { image = nil }
    }
}
