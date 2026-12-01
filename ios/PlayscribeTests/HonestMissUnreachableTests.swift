import Foundation
import Testing
@testable import Playscribe

/// Honest-miss state 3 (Iris's spec, docs/api.md "Couldn't check"): `lastSuccessfulCheck` on a feed index entry means the latest
/// read of one of the game's own sources failed. The line replaces the Checked line; the key's absence means the normal line.
@MainActor
struct HonestMissUnreachableTests {
    private func decode(_ json: String) throws -> FeedClient.Index {
        try JSONCoding.decoder.decode(FeedClient.Index.self, from: Data(json.utf8))
    }

    @Test func theKeyPresentWithADateMeansUnreachableSinceThen() throws {
        let idx = try decode(#"{"updatedAt":"2026-11-30T10:00:00Z","games":[{"id":"a","lastSuccessfulCheck":"2026-11-28T09:00:00Z"}]}"#)
        let u = try #require(idx.games[0].unreachable)
        #expect(u.since == ISO8601DateFormatter().date(from: "2026-11-28T09:00:00Z"))
    }

    @Test func theKeyPresentAsNullMeansASourceWasNeverRead() throws {
        let idx = try decode(#"{"updatedAt":"2026-11-30T10:00:00Z","games":[{"id":"a","lastSuccessfulCheck":null}]}"#)
        let u = try #require(idx.games[0].unreachable)
        #expect(u.since == nil)
        #expect(HonestMiss.unreachableLine(since: nil) == "Couldn’t check for new PS5 updates yet.")
    }

    @Test func theKeyAbsentMeansTheNormalCheckedLine() throws {
        let idx = try decode(#"{"updatedAt":"2026-11-30T10:00:00Z","games":[{"id":"a","name":"A"}]}"#)
        #expect(idx.games[0].unreachable == nil)
    }

    @Test func theLineNamesTheDateInTheListsForm() {
        let d = ISO8601DateFormatter().date(from: "2026-11-28T09:00:00Z")!
        #expect(HonestMiss.unreachableLine(since: d) == "Couldn’t check for new PS5 updates since \(d.localShortDay).")
        #expect(HonestMiss.unreachableLine(since: d, spoken: true).hasPrefix("Couldn’t check for new PS5 updates since "))
        #expect(!HonestMiss.unreachableLine(since: d).contains("Checked"))
    }

    @Test func theTimeLineIsUnreachableFirstElseChecked() throws {
        let m = AppModel(storeURL: URL.temporaryDirectory.appending(path: "hm-unreach-\(UUID().uuidString).json"))
        let id = try #require(m.games.keys.sorted().first)
        m.feedIndexGames = [.init(id: id)]
        #expect(m.timeLine(id).hasPrefix("Checked "))
        m.feedIndexGames = [.init(id: id, unreachable: .init(since: Date(timeIntervalSince1970: 1_795_000_000)))]
        #expect(m.timeLine(id).hasPrefix("Couldn’t check for new PS5 updates since "))
        #expect(m.timeLineSpoken(id).hasPrefix("Couldn’t check for new PS5 updates since "))
    }
}
