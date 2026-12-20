import Foundation
import Testing
@testable import MyCloset

struct PatriReviewTests {
    @MainActor @Test func historyRestoresBothStatesWithoutAnotherRequest() throws {
        let fixture = Data(#"[{"id":7,"sender_type":"assistant","content":"fixture","ai_message_feedback":[{"rating":"down"}],"ai_message_reports":[{"message_id":7}]},{"id":8,"sender_type":"assistant","content":"legacy"}]"#.utf8)
        let history = try JSONDecoder().decode([PatriChatService.Turn].self, from: fixture)
        let store = PatriReviewStore()
        store.restore(history)
        #expect(store.state(7).rating == "down")
        #expect(store.state(7).reported)
        #expect(store.state(8).rating == nil)
        #expect(!store.state(8).reported)
    }

    @MainActor @Test func saveOnlyCommitsAfterConfirmation() async throws {
        let state = PatriReviewState()
        await state.perform(.rating("up")) {}
        let down = PatriReview.rating("down", reason: "closet")
        await state.perform(down) { throw URLError(.timedOut) }
        #expect(state.rating == "up" && state.retry == down)
        await state.perform(down) {}
        #expect(state.rating == "down" && state.retry == nil)
        let report = PatriReview.report("privacy", details: "fixture")
        await state.perform(report) { throw URLError(.userAuthenticationRequired) }
        #expect(state.retry == report && !state.reported)
        await state.perform(report) {}
        await state.perform(report) { Issue.record("Duplicate submission") }
        await state.perform(.rating(nil)) {}
        #expect(state.reported && state.rating == nil)
    }

    @MainActor @Test func payloadContainsOnlyNecessaryFields() throws {
        let data = try PatriReview.rating(nil).payload(message: 101)
        let fields = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(fields["p_rating"] is NSNull)
        #expect(fields.count == 2)
        let report = try PatriReview.report("other", details: "  fixture ").payload(message: 101)
        let body = try #require(JSONSerialization.jsonObject(with: report) as? [String: Any])
        #expect(body["p_details"] as? String == "fixture")
        #expect(body.count == 3)
    }
}
