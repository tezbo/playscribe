import Foundation
import Testing
@testable import Playscribe

/// bug-097 (Iris, 5 Dec): the headline shows once; What's new drops a bullet that repeats it, on cleaned text. The groups stay whole.
struct WhatsNewOnceTests {
    private func release(headline: String?, keys: [String]) -> Release {
        Release(id: "r", gameID: "g", displayName: "Update 26.60", kind: .major, kindBasis: .inferred, announcedAt: Date(),
                notes: [], sourceIDs: [], platforms: [], headline: headline, keyChanges: keys)
    }

    @Test func aBulletThatRepeatsTheHeadlineIsDropped() {
        let r = release(headline: "Added custom sounds for Ice block", keys: ["Added custom sounds for Ice block.", "Fixed narration problems"])
        #expect(r.whatsNew(ps5Page: false) == ["Fixed narration problems"])
    }

    @Test func whenNothingIsLeftWhatsNewIsEmpty() {
        let r = release(headline: "Fixed a crash", keys: ["fixed a crash"])
        #expect(r.whatsNew(ps5Page: false).isEmpty)
    }

    @Test func noHeadlineKeepsEveryBullet() {
        #expect(release(headline: nil, keys: ["A", "B"]).whatsNew(ps5Page: false) == ["A", "B"])
    }
}
