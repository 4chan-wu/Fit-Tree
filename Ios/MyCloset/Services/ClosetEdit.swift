import Foundation
import SwiftData

/// Only commit these values on "수정 완료". Closing the sheet discards the draft.
struct ClosetEditDraft {
    var name: String
    var category: String
    var subcategory: String
    var color: String
    var seasons: Set<String>
    var wardrobe: String
    var photo: Data?
    var cutout: Data?

    init(_ item: ClosetItem, defaultWardrobe: String = "") {
        name = item.name
        category = item.category
        subcategory = item.subcategory
        color = item.color
        seasons = Set(ClosetBrowseSeason.allCases.filter { $0.matches(item.season) }.map(\.rawValue))
        wardrobe = item.wardrobeID ?? defaultWardrobe
    }

    @MainActor
    func persist(_ source: ClosetItem, in context: ModelContext) throws -> ClosetItem {
        // Server rows are detached and can have a different local UUID from their cached copy.
        let target: ClosetItem
        if source.modelContext == nil, let id = source.remoteID, !id.isEmpty {
            var request = FetchDescriptor<ClosetItem>(predicate: #Predicate { $0.remoteID == id },
                                                      sortBy: [SortDescriptor(\.timestamp, order: .reverse)])
            request.fetchLimit = 1
            target = try context.fetch(request).first ?? source
        } else {
            target = source
        }
        if target.modelContext == nil { context.insert(target) }
        if target !== source {
            if target.localImagePath != source.localImagePath { target.imageData = source.imageData }
            target.localImagePath = source.localImagePath
            target.imageURL = source.imageURL
            target.styleTags = source.styleTags
            if target.backgroundRemovedImagePath != source.backgroundRemovedImagePath {
                target.cutoutData = source.cutoutData
            }
            target.backgroundRemovedImagePath = source.backgroundRemovedImagePath
            target.backgroundRemovedImageURL = source.backgroundRemovedImageURL
            target.backgroundRemovalStatus = source.backgroundRemovalStatus
            target.backgroundRemovalError = source.backgroundRemovalError
            target.analysisStatus = source.analysisStatus
            target.analysisError = source.analysisError
            target.needsAnalysis = source.needsAnalysis
            target.confidence = source.confidence
        }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        target.name = trimmed.isEmpty ? "새로운 옷" : trimmed
        target.category = category.isEmpty ? "top" : category
        target.subcategory = subcategory.trimmingCharacters(in: .whitespacesAndNewlines)
        target.color = color.isEmpty ? "gray" : color
        target.season = ClosetItemEditOptions.seasons.filter(seasons.contains).joined(separator: "/")
        target.wardrobeID = wardrobe.isEmpty ? nil : wardrobe
        target.analysisMethod = "manual"
        target.syncStatus = target.remoteID?.isEmpty == false ? "pending_sync" : "local_only"
        target.syncError = nil
        if let photo {
            target.imageData = photo
            target.cutoutData = cutout
            target.localImagePath = target.pendingPhotoReference
            target.backgroundRemovedImagePath = nil
            target.backgroundRemovedImageURL = nil
            target.backgroundRemovalStatus = cutout == nil ? "failed" : "completed"
            target.backgroundRemovalError = nil
        }
        do {
            try context.save()
            return target
        } catch {
            context.rollback()
            throw error
        }
    }
}

extension ClosetItem {
    // A distinct local reference keeps pending replacements retryable after a relaunch.
    fileprivate var pendingPhotoReference: String { "local://pending-photo/\(id.uuidString)" }

    // Creation can succeed with just the metadata when Storage is offline.
    func recordCreatedPhoto(path: String?) {
        if let path, !path.isEmpty, !path.hasPrefix("local://") {
            localImagePath = path
            syncStatus = "synced"
        } else {
            localImagePath = pendingPhotoReference
            syncStatus = "sync_failed"
        }
        syncError = nil
    }

    var hasPendingPhoto: Bool { localImagePath?.hasPrefix("local://pending-photo/") == true }
    var hasUnsyncedEdit: Bool { syncStatus == "sync_failed" || syncStatus == "pending_sync" }
}

@MainActor
enum ClosetEditSync {
    static func send(
        _ item: ClosetItem,
        upload: (Data, String) async throws -> BackendClothesUploadResponse,
        uploadCutout: (Data, String) async throws -> BackendClothesUploadResponse = { data, category in
            guard let userID = BackendClothesService.configuredUserID else { throw URLError(.userAuthenticationRequired) }
            return try await BackendClothesService.uploadImage(
                imageData: data, userID: userID, mainCategory: category, cutout: true
            )
        },
        update: (String, BackendClothesUpdatePayload) async throws -> BackendClothesRow
    ) async throws {
        guard let id = item.remoteID, !id.isEmpty else { return }
        let photo: BackendClothesUploadResponse?
        if item.hasPendingPhoto {
            guard !item.imageData.isEmpty else { throw URLError(.cannotDecodeContentData) }
            photo = try await upload(item.imageData, item.category)
        } else {
            photo = nil
        }
        var cutout: BackendClothesUploadResponse?
        if photo != nil, let png = item.cutoutData {
            cutout = try? await uploadCutout(png, item.category)
        }
        // Metadata-only PATCH requests must leave every server image field untouched.
        let row = try await update(id, BackendClothesUpdatePayload(
            wardrobeID: item.wardrobeID, mainCategory: item.category,
            subcategory: item.subcategory, mainColor: item.color,
            season: item.season.split(separator: "/").map(String.init), styleTags: item.styleTags,
            imageURL: photo?.imageURL, imagePath: photo?.imagePath, localImagePath: nil,
            backgroundRemovedImagePath: photo == nil ? nil : (cutout?.imagePath ?? ""),
            backgroundRemovedImageURL: photo == nil ? nil : (cutout?.imageURL ?? ""),
            backgroundRemovalStatus: photo == nil ? nil : (cutout == nil ? "failed" : "completed"),
            backgroundRemovalError: photo == nil ? nil : "",
            confidence: nil, analysisMethod: "manual", analysisStatus: item.analysisStatus,
            analysisError: item.analysisError, analyzedAt: nil, needsAnalysis: item.needsAnalysis,
            syncStatus: "synced", memo: "manual_edit", displayName: item.name
        ))
        if let photo {
            item.localImagePath = photo.imagePath
            item.imageURL = photo.imageURL
            item.backgroundRemovedImagePath = cutout?.imagePath
            item.backgroundRemovedImageURL = cutout?.imageURL
        }
        item.wardrobeID = row.wardrobeID ?? item.wardrobeID
        item.syncStatus = "synced"
        item.syncError = nil
    }
}
