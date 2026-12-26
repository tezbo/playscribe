import Testing
import Foundation
@testable import Playscribe

/// bug-238: "Checked" reads the feed's checked.json `checkedAt`, and falls back to `updatedAt` when it is missing, undecodable or older.
struct FeedCheckedAtTests {
    let updated = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func checkedAtWinsWhenNewer() {
        let at = updated.addingTimeInterval(3 * 3600)
        #expect(FeedClient.effectiveChecked(updatedAt: updated, checkedAt: at) == at)
    }

    @Test func fallsBackToUpdatedAt() {
        #expect(FeedClient.effectiveChecked(updatedAt: updated, checkedAt: nil) == updated)
        #expect(FeedClient.effectiveChecked(updatedAt: updated, checkedAt: updated.addingTimeInterval(-60)) == updated)
    }

    @Test func decodesTheFeedFile() {
        let raw = Data(#"{ "version": 1, "checkedAt": "2026-12-26T12:30:00.000Z" }"#.utf8)
        #expect(FeedClient.decodeChecked(raw) == Date(timeIntervalSince1970: 1_798_288_200))
        #expect(FeedClient.decodeChecked(Data("nope".utf8)) == nil)
        #expect(FeedClient.decodeChecked(Data(#"{"version":1}"#.utf8)) == nil)
    }
}
