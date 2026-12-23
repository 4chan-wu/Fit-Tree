import Foundation
import SwiftData
import Testing
@testable import MyCloset

@MainActor
struct ClosetEditTests {
    private func row() throws -> BackendClothesRow {
        try JSONDecoder().decode(BackendClothesRow.self, from: Data(
            #"{"id":42,"main_category":"top","display_name":"셔츠","main_color":"white","image_path":"owner/old.jpg","season":["fall","winter"]}"#.utf8
        ))
    }

    private func store() throws -> ModelContainer {
        try ModelContainer(for: ClosetItem.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    }

    @Test func metadataOnlyCreationKeepsLocalPhotoAvailableForRetry() throws {
        let item = try row().closetItem
        item.imageData = Data([1, 2])
        item.recordCreatedPhoto(path: "local://original")
        #expect(item.hasUnsyncedEdit)
        #expect(item.hasPendingPhoto)
        #expect(item.imageData == Data([1, 2]))
        item.recordCreatedPhoto(path: "owner/photo.jpg")
        #expect(!item.hasUnsyncedEdit)
        #expect(!item.hasPendingPhoto)
    }

    @Test func cancelLeavesOriginalUnchanged() throws {
        let container = try store()
        let item = try row().closetItem
        container.mainContext.insert(item)
        try container.mainContext.save()
        var edit = ClosetEditDraft(item)
        edit.name = "new"
        edit.color = "red"
        edit.photo = Data([1, 2])
        edit.seasons.removeAll()
        #expect(!container.mainContext.hasChanges)
        #expect(item.name == "셔츠")
        #expect(item.imageData.isEmpty)
        #expect(item.localImagePath == "owner/old.jpg")
        #expect(item.color == "white")
        #expect(item.season == "Fall/Winter")
    }

    @Test func failedPhotoUploadSurvivesReopeningAndDoesNotPatch() async throws {
        let container = try store()
        let remote = try row().closetItem
        var edit = ClosetEditDraft(remote)
        edit.photo = Data([1, 2, 3])
        edit.name = "  새 셔츠 "
        let saved = try edit.persist(remote, in: container.mainContext)
        do {
            try await ClosetEditSync.send(saved, upload: { _, _ in
                throw URLError(.notConnectedToInternet)
            }, update: { _, _ in
                Issue.record("Upload failure must stop the PATCH")
                return try row()
            })
            Issue.record("Expected upload error")
        } catch let error as URLError {
            #expect(error.code == .notConnectedToInternet)
        }

        let reopened = ModelContext(container)
        let item = try #require(reopened.fetch(FetchDescriptor<ClosetItem>()).first)
        #expect(item.hasUnsyncedEdit)
        #expect(item.hasPendingPhoto)
        #expect(item.name == "새 셔츠")
        try await ClosetEditSync.send(item, upload: { bytes, category in
            #expect(bytes == Data([1, 2, 3]))
            #expect(category == "top")
            return BackendClothesUploadResponse(imagePath: "owner/new.jpg", imageURL: "new", bucket: "test")
        }, update: { id, payload in
            #expect(id == "42")
            #expect(payload.imagePath == "owner/new.jpg")
            #expect(payload.localImagePath == nil)
            #expect(payload.backgroundRemovedImagePath == "")
            return try row()
        })
        #expect(!item.hasPendingPhoto)
        #expect(item.localImagePath == "owner/new.jpg")
        #expect(item.syncStatus == "synced")
    }

    @Test func metadataEditReusesLocalRowAndOmitsImageFields() async throws {
        let container = try store()
        let context = container.mainContext
        let cached = try row().closetItem
        cached.imageData = Data([5])
        context.insert(cached)
        try context.save()
        let remote = try row().closetItem
        var edit = ClosetEditDraft(remote)
        edit.color = "navy"
        let item = try edit.persist(remote, in: context)
        #expect(cached === item)
        #expect(try context.fetchCount(FetchDescriptor<ClosetItem>()) == 1)
        #expect(item.imageData == Data([5]))
        do {
            try await ClosetEditSync.send(item, upload: { _, _ in
                Issue.record("Metadata changes must not trigger uploads")
                throw URLError(.badURL)
            }, update: { _, payload in
                let data = try JSONEncoder().encode(payload)
                let json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
                #expect(json["main_color"] as? String == "navy")
                #expect(!json.keys.contains { $0.contains("image") || $0.contains("background") })
                throw URLError(.timedOut)
            })
            Issue.record("Expected PATCH failure")
        } catch let error as URLError {
            #expect(error.code == .timedOut)
        }
        let reopened = ModelContext(container)
        let pending = try #require(reopened.fetch(FetchDescriptor<ClosetItem>()).first)
        #expect(pending.color == "navy")
        #expect(pending.hasUnsyncedEdit)
    }

    @Test func analysisPreservesThreeAndFourSeasonsAndLegacyStrings() throws {
        for (json, expected) in [
            (#"{"season":["fall","winter","spring","summer"]}"#, "All-Season"),
            (#"{"season":["spring","fall","winter"]}"#, "spring/fall/winter"),
            (#"{"season":["summer","spring"]}"#, "Spring/Summer"),
            (#"{"season":"Fall/Winter"}"#, "Fall/Winter")
        ] {
            let result = try JSONDecoder().decode(AnalysisResult.self, from: Data(json.utf8))
            #expect(result.season == expected)
        }
    }
}

extension ClosetEditTests {
    @Test func replacementUploadsOriginalEvenWhenCutoutUploadFails() async throws {
        for succeeds in [false, true] {
            let container = try store()
            let item = try row().closetItem
            var edit = ClosetEditDraft(item)
            edit.photo = Data([1])
            edit.cutout = Data([2])
            let saved = try edit.persist(item, in: container.mainContext)
            let reopened = ModelContext(container)
            let stored = try #require(reopened.fetch(FetchDescriptor<ClosetItem>()).first)
            #expect(stored.imageData == Data([1]))
            #expect(stored.cutoutData == Data([2]))
            var attempted = false
            try await ClosetEditSync.send(saved, upload: { data, _ in
                #expect(data == Data([1]))
                return BackendClothesUploadResponse(imagePath: "owner/item.jpg", imageURL: "original", bucket: "test")
            }, uploadCutout: { data, _ in
                attempted = true
                #expect(data == Data([2]))
                guard succeeds else { throw URLError(.timedOut) }
                return BackendClothesUploadResponse(imagePath: "owner/cutout.png", imageURL: "cutout", bucket: "test")
            }, update: { _, payload in
                #expect(payload.imagePath == "owner/item.jpg")
                #expect(payload.backgroundRemovedImagePath == (succeeds ? "owner/cutout.png" : ""))
                #expect(payload.backgroundRemovalStatus == (succeeds ? "completed" : "failed"))
                return try row()
            })
            #expect(attempted)
            #expect(saved.syncStatus == "synced")
        }
    }
}
