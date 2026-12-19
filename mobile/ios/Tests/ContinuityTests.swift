import XCTest
@testable import Asechka

final class ContinuityTests: XCTestCase {
    @MainActor func testPreviewIsSyntheticAndHasAnOfflineImage() async throws {
        let store = UniverseStore(previewFixture: true)
        XCTAssertFalse(store.online)
        XCTAssertEqual(store.memories.photos.map(\.id), ["fixture-photo"])
        XCTAssertEqual(store.memories.quotes.map(\.id), ["fixture-quote"])
        XCTAssertEqual(store.memories.writable, true)
        XCTAssertNotNil(store.vault.read("image:/fixture-photo.jpg"))
    }
    @MainActor func testOfflineAnswerDoesNotRevealAnUnconfirmedPairOrSpillIntoAnotherDay() throws {
        let store = UniverseStore(previewFixture: true)
        let question = DailyPromptState(day: HeartLedger.day(), prompt: "Which colour?", revealed: false,
            answers: ["youssef": DailyPromptAnswer(answered: true)])
        try store.vault.save("snapshot:/api/together", ["dailyPrompt":question])
        store.restore()
        try store.answerPrompt("Blue")
        XCTAssertEqual(store.dailyPrompt?.revealed, false)
        XCTAssertEqual(store.dailyPrompt?.answers["asnat"]?.text, "Blue")
        store.choose("youssef")
        XCTAssertNil(store.dailyPrompt?.answers["asnat"]?.text)
        var different = question
        different.day = HeartLedger.previous(question.day)
        try store.vault.save("snapshot:/api/together", ["dailyPrompt":different])
        store.choose("asnat")
        XCTAssertNil(store.dailyPrompt?.answers["asnat"])
        XCTAssertThrowsError(try store.answerPrompt("Not today"))
        XCTAssertEqual(store.pending.count, 1)
    }
    @MainActor func testReviewedChangeStaysRecoverableWithoutResurrectingDeletedPhoto() throws {
        let store = UniverseStore(previewFixture: true)
        try store.enqueue("/api/memories", ["action":"updatePhoto", "id":"removed", "caption":"My unsent edit", "expectedVersion":"old"])
        let original = try XCTUnwrap(store.pending.first)
        XCTAssertFalse(store.memories.photos.contains { $0.caption == "My unsent edit" })
        store.pending[0].error = "Conflict"
        store.restore(); store.status()
        XCTAssertTrue(store.message.contains("Couldn’t send"))
        XCTAssertEqual(store.pending.first?.body, original.body)
        store.retry(original)
        XCTAssertEqual(store.pending.first?.id, original.id)
        XCTAssertEqual(store.vault.value("outbox", as:[PendingChange].self), [original])
        XCTAssertTrue(store.message.contains("Waiting for connection"))
    }
    @MainActor func testOfflineQueueKeepsTheSameHeartNoteAndPhotoAcrossRestores() async throws {
        let store = UniverseStore(previewFixture: true)
        try store.sendHeart()
        await store.finishHeartSaves()
        try store.sendMessage("Sample", mode:"jar")
        let bytes = try XCTUnwrap(store.vault.read("image:/fixture-photo.jpg"))
        try store.enqueue("/api/memories", ["action":"addPhoto", "date":HeartLedger.day(), "author":store.actor, "photo":"data:image/jpeg;base64," + bytes.base64EncodedString()])
        let original = try XCTUnwrap(store.vault.value("outbox", as: [PendingChange].self))
        XCTAssertEqual(original.count, 3)
        for _ in 0..<2 {
            store.pending = original
            store.restore()
            await store.forceRefresh()
            XCTAssertEqual(store.pending, original)
            XCTAssertEqual(store.heartDays[HeartLedger.day()]?["asechka"], 1)
            XCTAssertEqual(store.littleMessages.count, 1)
            XCTAssertEqual(store.memories.photos.filter { $0.pending == true }.count, 1)
        }
    }
    @MainActor func testOfflineCustomQuestionsCanBeRemovedWithoutDuplication() throws {
        let store = UniverseStore(previewFixture: true)
        XCTAssertThrowsError(try store.addCustomPrompt("x"))
        try store.addCustomPrompt("Which colour?")
        store.restore(); store.restore()
        let item = try XCTUnwrap(store.dailyPrompt?.customQueue?.first)
        XCTAssertEqual(store.dailyPrompt?.customQueue?.count, 1)
        try store.removeCustomPrompt(item.id)
        XCTAssertEqual(store.dailyPrompt?.customQueue?.count, 0)
    }
    func testSnapshotOrderingUsesInstantNotFormattingOrNewerReadTime() {
        let saved = ["updatedAt":"2026-03-04T01:02:03.900Z"]
        let stale: [String:Any] = ["updatedAt":"2026-03-04T01:02:03Z", "streakStatus":["asOf":"2026-03-04T08:02:03Z"]]
        XCTAssertFalse(TogetherSnapshot.accepts(stale, replacing:saved))
        XCTAssertTrue(TogetherSnapshot.accepts(saved, replacing:stale))
        XCTAssertTrue(TogetherSnapshot.accepts(saved, replacing:saved))
    }
    @MainActor func testDigestAcknowledgementTracksIdentitiesNotCountsAndSurvivesRestore() throws {
        let store = UniverseStore(previewFixture:true)
        let now = ISO8601DateFormatter().string(from:Date())
        let first = VoiceNote(id:"one", from:"youssef", to:"asnat", durationSec:5, mime:"audio/mp4", createdAt:now)
        try store.vault.save("snapshot:/api/together", ["voiceNotes":[first]])
        store.restore()
        XCTAssertEqual(store.homeDigest().voiceCount, 1)
        try store.acknowledge(store.homeDigest())
        store.restore()
        XCTAssertEqual(store.homeDigest().voiceCount, 0)
        var another = first; another.id = "two"
        store.voiceNotes = [another]
        XCTAssertEqual(store.homeDigest().voiceCount, 1)
        store.voiceNotes = [first]
        XCTAssertNil(store.voiceNotes.first?.listenedBy)
    }
}
