//
//  MyClosetTests.swift
//  MyClosetTests
//
//  Created by chan22 on 4/29/26.
//

import Foundation
import SwiftData
import Testing
import UIKit
@testable import MyCloset

struct MyClosetTests {
    @MainActor @Test func optionalAirQuality() throws {
        for index in 0...6 {
            let data = Data(#"{"temperature":18,"feelsLike":17,"condition":"Clear","airQualityIndex":\#(index)}"#.utf8)
            let weather = try JSONDecoder().decode(HomeWeather.self, from: data)
            #expect((weather.airQualityLabel != nil) == (1...5).contains(index))
        }
    }

    @MainActor @Test func weatherAttributionIsAvailableWithoutRemoteAssets() throws {
        let payload = Data(#"{"temperature":18,"feelsLike":17,"condition":"Clear"}"#.utf8)
        _ = try JSONDecoder().decode(HomeWeather.self, from: payload)
        #expect(HomeWeather.attributionURL.absoluteString == "https://weatherkit.apple.com/legal-attribution.html")
        for (language, expected) in [("ko-KR", "WeatherKitMark-ko"), ("en-US", "WeatherKitMark-en")] {
            let name = HomeWeather.markName(for: Locale(identifier: language))
            #expect(name == expected)
            _ = try #require(UIImage(named: name))
        }
    }

    @MainActor @Test func previewDimensionsAndAccountIsolation() async throws {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 4000, height: 3000), format: format)
        let data = renderer.jpegData(withCompressionQuality: 0.9) { canvas in
            UIColor.blue.setFill()
            canvas.fill(CGRect(x: 0, y: 0, width: 4000, height: 3000))
        }
        let full = try #require(UIImage(data: data)?.preparingForDisplay()?.cgImage)
        let previews = ImagePreviews()
        var reads = 0
        let load = { @MainActor in
            await previews.clothing(paths: [], localID: "item", pixels: 400) {
                reads += 1
                return data
            }
        }
        let first = Task { await load() }
        let second = Task { await load() }
        let preview = await first.value
        let duplicate = await second.value
        let small = try #require(preview?.cgImage)
        #expect(small.width == 400 && small.height == 300)
        #expect(preview === duplicate)
        #expect(reads == 1)
        print("Preview test bytes full=\(full.bytesPerRow * full.height) preview=\(small.bytesPerRow * small.height)")
        previews.clear()
        let reloaded = await load()
        #expect(reloaded !== preview)
        #expect(reads == 2)
        previews.trim()
        _ = await load()
        #expect(reads == 3)
    }

    @MainActor @Test func damagedLocalPhotoRetriesEachRemotePathOnce() async throws {
        let thumbnail = UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8)).pngData { _ in }
        var paths: [String] = []
        let previews = ImagePreviews { path in
            paths.append(path)
            if path == "cutout" { throw URLError(.fileDoesNotExist) }
            return thumbnail
        }
        let image = await previews.clothing(paths: ["local://item", "cutout", "cutout", "original"],
                                            localID: "item", pixels: 64) { Data([1]) }
        #expect(image != nil)
        #expect(paths == ["cutout", "original"])
        let cached = await previews.clothing(paths: ["cutout", "original"], localID: "item", pixels: 64)
        #expect(cached === image)
        #expect(paths.count == 2)
    }

    @MainActor @Test func corruptAndCancelledPreviewsAreDiscarded() async {
        let bad = await ImagePreviews.decode(Data([1, 2, 3]), pixels: 320)
        #expect(bad == nil)
        let job = Task { @MainActor in
            await ImagePreviews().clothing(paths: [], localID: "cancelled", pixels: 128) {
                Issue.record("Cancelled row read original data")
                return Data()
            }
        }
        job.cancel()
        let image = await job.value
        #expect(image == nil)
    }


    @MainActor @Test func clothingAnalysisAndChatCardStayCompatible() throws {
        let analysis = Data(#"{"status":"ok","analysis":{"main_category":"top","main_color":"blue","season":["spring"],"confidence":0.85}}"#.utf8)
        let result = try JSONDecoder().decode(AnalysisResponse.self, from: analysis)
        #expect(result.analysis.category == "top")
        #expect(result.analysis.color == "blue")
        let data = Data(#"{"id":7,"sender_type":"assistant","content":"fixture","patri":{"occasion":"daily","style":"casual","choices":["swap"],"items":[{"id":32,"main_category":"top","image_path":"owner/item.jpg","main_color":"blue"}]}}"#.utf8)
        let turn = try JSONDecoder().decode(PatriChatService.Turn.self, from: data)
        let row = try #require(turn.patri?.items.first)
        let item = row.closetItem
        #expect(item.remoteID == "32")
        #expect(item.localImagePath == "owner/item.jpg")
        #expect(item.imageData.isEmpty)
        #expect(turn.patri?.choices == ["swap"])
    }

    @MainActor @Test func measurementRecordKeepsExistingUnits() throws {
        let profile = BodyProfile(height: 1.75, shoulderWidth: 0.4, hipWidth: 0.35,
                                  armLength: 0.6, legLength: 0.9, recommendedFit: "",
                                  bodyShape: "", image: nil)
        let record = BodyMeasurementRecord(profile: profile, userID: UUID())
        let json = try JSONEncoder().encode(record)
        let restored = try JSONDecoder().decode(BodyMeasurementRecord.self, from: json)
        #expect(restored.id == profile.id)
        #expect(restored.heightCM == 175)
        #expect(restored.shoulderWidthCM == 40)
    }

    @MainActor @Test func accountDeletionLeavesOtherAccountsIntact() throws {
        let firstID = UUID().uuidString
        let secondID = UUID().uuidString
        for userID in [firstID, secondID] {
            let container = try AccountStorage.makeModelContainer(userID: userID)
            container.mainContext.insert(ClosetItem(name: userID, category: "top", color: "blue", season: "", imageData: Data()))
            try container.mainContext.save()
        }
        let first = try AccountStorage.makeModelContainer(userID: firstID)
        let second = try AccountStorage.makeModelContainer(userID: secondID)
        let descriptor = FetchDescriptor<ClosetItem>()
        #expect(try first.mainContext.fetch(descriptor).map(\.name) == [firstID])
        #expect(try second.mainContext.fetch(descriptor).map(\.name) == [secondID])
        try AccountStorage.deleteLocalData(userID: firstID, context: first.mainContext)
        #expect(try first.mainContext.fetch(descriptor).isEmpty)
        #expect(try second.mainContext.fetch(descriptor).map(\.name) == [secondID])
        try AccountStorage.deleteLocalData(userID: secondID, context: second.mainContext)
    }

}

@MainActor
struct ClosetRegistrationTests {
    @Test func colorSamplesUseRGBOrder() async {
        for (color, expected) in [(UIColor.red, "red"), (.blue, "blue"), (.white, "white"), (.black, "black")] {
            let bounds = CGRect(x: 0, y: 0, width: 32, height: 32)
            let image = UIGraphicsImageRenderer(bounds: bounds).image { context in
                color.setFill()
                context.fill(bounds)
            }
            let sample = await image.dominantColorInBackground()
            #expect(sample == expected)
        }
    }

    @Test func legacyClothingKeepsOriginalColorAndSeason() throws {
        let data = Data(##"{"main_category":"top","analysis_status":"pending","main_color":"#14235A","season":["winter"]}"##.utf8)
        let item = try JSONDecoder().decode(BackendClothesRow.self, from: data).closetItem
        #expect(item.color == "#14235A")
        #expect(item.season == "winter")
        #expect(ClosetItemPresentation.colorLabel(for: item.color) == "네이비")
        #expect(ClosetItemPresentation.colorLabel(for: "회색") == "그레이")
        #expect(ClosetItemPresentation.colorLabel(for: "grey") == "그레이")
        #expect(ClosetItemPresentation.colorLabel(for: "#fff") == "화이트")
        #expect(ClosetItemPresentation.colorLabel(for: "unknown") == "기타 색상")
    }
}

extension ClosetRegistrationTests {
    @Test func registrationIncludesSelectedDetails() throws {
        var draft = ClosetRegistrationDetails()
        #expect(draft.styleTags.isEmpty)
        draft.seasons = [.fall, .winter, .spring]
        draft.tags = " 캐주얼, #미니멀 ，  "
        #expect(draft.styleTags == ["캐주얼", "미니멀"])
        #expect(draft.seasonKeys == ["spring", "fall", "winter"])
        let data = Data(#"{"main_category":"accessory","season":["spring","fall","winter"]}"#.utf8)
        let row = try JSONDecoder().decode(BackendClothesRow.self, from: data)
        #expect(row.closetItem.season == "spring/fall/winter")
        #expect(ClosetItemEditOptions.categories.contains("accessory"))
    }
}

extension ClosetRegistrationTests {
    @Test func fallDoesNotMatchEverySeason() {
        #expect(!ClosetBrowseSeason.summer.matches("fall"))
        #expect(!ClosetBrowseSeason.spring.matches("Fall/Winter"))
        #expect(ClosetBrowseSeason.fall.matches("가을"))
        #expect(ClosetBrowseSeason.fall.matches("autumn"))
        for season in ClosetBrowseSeason.allCases {
            #expect(season.matches("All-Season"))
            #expect(season.matches("사계절"))
        }
    }

    @Test func orangePhotoMatchesOrangeSwatch() async {
        let bounds = CGRect(x: 0, y: 0, width: 32, height: 32)
        let image = UIGraphicsImageRenderer(bounds: bounds).image { context in
            UIColor(red: 227 / 255, green: 130 / 255, blue: 54 / 255, alpha: 1).setFill()
            context.fill(bounds)
        }
        let sample = await image.dominantColorInBackground()
        #expect(sample == "orange")
    }
}

extension ClosetRegistrationTests {
    @Test func requiredRegistrationFieldsAndName() {
        var draft = ClosetRegistrationDetails()
        draft.name = "셔츠"
        draft.subtype = "  "
        draft.seasons = [.summer]
        #expect(draft.missingField(category: "top", color: "white") != nil)
        draft.subtype = "  반팔티  "
        #expect(draft.missingField(category: "", color: "white") != nil)
        #expect(draft.missingField(category: "top", color: "") != nil)
        #expect(draft.missingField(category: "top", color: "white") == nil)
        draft.name = "  "
        #expect(draft.missingField(category: "top", color: "white") != nil)
        let korean = Locale(identifier: "ko")
        #expect(draft.suggestedName(color: "white", locale: korean) == "화이트 반팔티")
        draft.name = "  여행 티셔츠 "
        #expect(draft.displayName == "여행 티셔츠")
        #expect(draft.suggestedName(color: "white", locale: korean) == nil)
        draft.seasons.removeAll()
        #expect(draft.missingField(category: "top", color: "white") != nil)
        for category in ClosetBrowseCategory.allCases {
            #expect(!category.suggestedTypes.isEmpty)
        }
    }
}

extension ClosetRegistrationTests {
    @Test func foregroundPaletteSeparatesAccentAndIgnoresEdges() async throws {
        let bounds = CGRect(x: 0, y: 0, width: 128, height: 128)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(bounds: bounds, format: format)
        let image = renderer.image { context in
            UIColor.green.withAlphaComponent(0.4).setFill()
            context.fill(bounds)
            UIColor.black.setFill()
            context.fill(CGRect(x: 32, y: 32, width: 64, height: 64))
            UIColor.red.setFill()
            context.fill(CGRect(x: 40, y: 40, width: 16, height: 16))
        }
        let colors = try #require(image.sampleGarmentColors())
        #expect(colors.main == "black")
        #expect(colors.accent == "red")
        #expect(colors.coverage == 0.25)
        let cutout = renderer.image { context in
            UIColor.white.setFill()
            context.fill(CGRect(x: 30, y: 30, width: 68, height: 68))
            UIColor.blue.setFill()
            context.fill(CGRect(x: 40, y: 40, width: 16, height: 16))
        }
        let imported = await cutout.prepareGarmentPhoto().colors
        #expect(imported.main == "white")
        #expect(imported.accent == "blue")
        #expect(renderer.image { _ in }.sampleGarmentColors() == nil)
        var histogram = GarmentHistogram()
        for _ in 0..<99 { histogram.add(245, 245, 245) }
        histogram.add(20, 20, 20)
        #expect(histogram.result(area: 100, allowAccent: true)?.accent == nil)
    }
}

extension ClosetRegistrationTests {
    @Test func garmentShadesUnderVaryingLight() {
        let samples: [(Int, String)] = [
            (0x393b40, "black"),
            (0x303030, "black"),
            (0x666666, "gray"),
            (0x939699, "gray"),
            (0xe4e0d8, "white"),
            (0xd1d2d3, "white"),
            (0x151f35, "navy"),
            (0x26354f, "navy"),
            (0x82b5dc, "blue"),
            (0x5d7ea3, "blue"),
            (0x304fa0, "blue"),
            (0x214834, "green"),
            (0x80854b, "green"),
            (0xb5d5bf, "green"),
            (0x573977, "purple"),
            (0xb19dd9, "purple"),
            (0x452d20, "brown"),
            (0xe4cfaa, "beige"),
            (0x861828, "red"),
            (0xaf2540, "red"),
            (0xe38236, "orange"),
            (0xf6d662, "yellow"),
            (0xf3baca, "pink"),
        ]
        for (rgb, expected) in samples {
            var histogram = GarmentHistogram()
            histogram.add(rgb >> 16, rgb >> 8 & 255, rgb & 255)
            #expect(histogram.result(area: 1, allowAccent: true)?.main == expected)
        }
    }

    @Test func neighboringWarmShadesDoNotCreateAnAccent() {
        var histogram = GarmentHistogram()
        for _ in 0..<80 { histogram.add(227, 130, 54) }
        for _ in 0..<20 { histogram.add(220, 40, 40) }
        #expect(histogram.result(area: 100, allowAccent: true)?.accent == nil)
    }

    @Test func pinkPrintOutranksBlackOutline() {
        for scenario in ["flower", "scattered", "monochrome", "shadow"] {
            var histogram = GarmentHistogram()
            for y in 0..<40 {
                for x in 0..<40 {
                    if scenario == "shadow" && y < 26 {
                        histogram.add(176, 176, 176, column: x)
                    } else if scenario != "shadow" && y < 10 {
                        histogram.add(20, 20, 20, column: x)
                    } else if (scenario == "flower" && (16..<20).contains(x) && (16..<20).contains(y))
                        || (scenario == "scattered" && y == 16 && x < 32 && x % 2 == 0) {
                        histogram.add(255, 192, 203, column: x)
                    } else {
                        histogram.add(245, 245, 245, column: x)
                    }
                }
            }
            let colors = histogram.result(area: 1600, allowAccent: true)
            #expect(colors?.main == "white")
            let expected: String? = scenario == "flower" ? "pink" : scenario == "shadow" ? nil : "black"
            #expect(colors?.accent == expected)
        }
    }
}

@MainActor private final class TestForegroundService: VisionImageServicing {
    let output: UIImage?
    private(set) var calls = 0

    init(_ output: UIImage?) { self.output = output }

    func removeBackground(from image: UIImage) async throws -> UIImage {
        calls += 1
        guard let output else { throw VisionImageServiceError.foregroundMaskUnavailable }
        return output
    }
}

extension ClosetRegistrationTests {
    @Test func automaticBackgroundRemovalAndFallback() async throws {
        let bounds = CGRect(x: 0, y: 0, width: 64, height: 64)
        let renderer = UIGraphicsImageRenderer(bounds: bounds)
        let original = renderer.image { ctx in
            UIColor.blue.setFill()
            ctx.fill(bounds)
        }
        let foreground = renderer.image { ctx in
            UIColor.red.setFill()
            ctx.fill(bounds.insetBy(dx: 14, dy: 14))
        }
        let service = TestForegroundService(foreground)
        let prepared = await original.prepareGarmentPhoto(using: service)
        #expect(prepared.preview === foreground)
        #expect(prepared.colors.main == "red")
        let png = try #require(prepared.cutoutPNG)
        let decoded = try #require(UIImage(data: png))
        #expect(decoded.sampleGarmentColors(requireTransparency: true) != nil)
        let imported = await decoded.prepareGarmentPhoto(using: service)
        #expect(imported.preview === decoded)
        #expect(service.calls == 1)
        for output in [nil, original, renderer.image { _ in }] {
            let fallback = await original.prepareGarmentPhoto(using: TestForegroundService(output))
            #expect(fallback.preview === original)
            #expect(fallback.cutoutPNG == nil)
            #expect(fallback.colors.main == "blue")
        }
    }
}
