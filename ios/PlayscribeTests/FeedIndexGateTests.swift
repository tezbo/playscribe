import Foundation
import Testing
@testable import Playscribe

/// bug-pop-start-stall: opening a game fetched index.json three times; a fetch under a minute old is reused, the periodic refresh and
/// Check for updates (force) still read the network.
struct FeedIndexGateTests {
    private let index = FeedClient.Index(updatedAt: Date(timeIntervalSince1970: 1_000), games: [FeedClient.Index.Game(id: "dawnwalker")])
    private let t0 = Date(timeIntervalSince1970: 10_000)

    @Test func nothingIsReusedBeforeAFetch() {
        #expect(FeedIndexGate().reusable(now: t0) == nil)
    }

    @Test func aFetchUnderAMinuteOldIsReused() {
        var gate = FeedIndexGate()
        gate.record(index, at: t0)
        #expect(gate.reusable(now: t0.addingTimeInterval(1))?.games.map(\.id) == ["dawnwalker"])
        #expect(gate.reusable(now: t0.addingTimeInterval(59.9)) != nil)
    }

    @Test func aMinuteOldFetchIsReadAgain() {
        var gate = FeedIndexGate()
        gate.record(index, at: t0)
        #expect(gate.reusable(now: t0.addingTimeInterval(60)) == nil)
        #expect(gate.reusable(now: t0.addingTimeInterval(600)) == nil)
    }

    @Test func forceAlwaysReadsTheNetwork() {
        var gate = FeedIndexGate()
        gate.record(index, at: t0)
        #expect(gate.reusable(now: t0.addingTimeInterval(1), force: true) == nil)
    }

    @Test func aClockThatWentBackwardsIsNotReused() {
        var gate = FeedIndexGate()
        gate.record(index, at: t0)
        #expect(gate.reusable(now: t0.addingTimeInterval(-5)) == nil)
    }
}
