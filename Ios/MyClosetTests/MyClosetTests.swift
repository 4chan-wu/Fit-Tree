//
//  MyClosetTests.swift
//  MyClosetTests
//
//  Created by chan22 on 4/29/26.
//

import Foundation
import SwiftData
import Testing
@testable import MyCloset

struct MyClosetTests {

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
