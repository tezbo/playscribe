import Foundation
import Testing
@testable import Playscribe

/// s-07-tips-app-wire (PR a): the feed's Companion tips decode additively, and only a tip whose release the app holds with a live
/// official or reported PS5 row becomes a Tips entry (Nadia, 7 Dec). docs/companion-tips.md.
@MainActor
struct CompanionTipsTests {
    private func release(_ id: String, _ rows: [PlatformRelease]) -> Release {
        Release(id: id, gameID: "g", displayName: id, kind: .patch, kindBasis: .studio, announcedAt: .now, notes: [], sourceIDs: [], platforms: rows)
    }
    private func row(_ p: Platform, _ s: PlatformStatus, _ v: Verification) -> PlatformRelease {
        PlatformRelease(platform: p, status: s, verification: v)
    }
    private var history: [Release] {
        [release("g@1", [row(.ps5, .live, .official)]), release("g@2", [row(.ps5, .live, .reported)]),
         release("g@3", [row(.ps5, .live, .assumed)]), release("g@4", [row(.pc, .live, .official)]),
         release("g@5", [row(.ps5, .announced, .official)]), release("g@6", [row(.ps5, .live, .pending)])]
    }

    @Test("games/<id>.json: tips decode; a missing or malformed tips list never costs the history")
    func decodesAdditively() throws {
        let with = #"{ "releases": [], "issues": [], "tips": [{ "release": "g@1", "text": "Photo mode is in the pause menu." }] }"#
        let h = try JSONCoding.decoder.decode(FeedClient.GameHistory.self, from: Data(with.utf8))
        #expect(h.tips == [CompanionTip(release: "g@1", text: "Photo mode is in the pause menu.")])
        let without = try JSONCoding.decoder.decode(FeedClient.GameHistory.self, from: Data(#"{ "releases": [] }"#.utf8))
        #expect(without.tips.isEmpty)
        let bad = try JSONCoding.decoder.decode(FeedClient.GameHistory.self, from: Data(#"{ "releases": [], "tips": [{ "text": 3 }] }"#.utf8))
        #expect(bad.tips.isEmpty && bad.releases.isEmpty)
    }

    @Test("Only official or reported live PS5 rows show; assumed, pending, PC-only, not live and unknown releases never do")
    func filtersByTheLivePS5Row() {
        let tips = ["g@1", "g@2", "g@3", "g@4", "g@5", "g@6", "g@9"].map { CompanionTip(release: $0, text: "Tip for \($0).") }
        let shown = CompanionTip.entries(gameID: "g", tips: tips, releases: history)
        #expect(shown.map(\.title) == ["Tip for g@1.", "Tip for g@2."])
        #expect(shown.allSatisfy { $0.section == "tips" && $0.verification == "official" && $0.chapter == .companion && !$0.spoiler })
        #expect(Set(shown.map(\.id)).count == shown.count)
    }

    @Test("Blank and repeated tips are dropped; feed order is kept")
    func dropsBlankAndRepeats() {
        let tips = [CompanionTip(release: "g@2", text: "B."), CompanionTip(release: "g@1", text: "  "),
                    CompanionTip(release: "g@1", text: "A."), CompanionTip(release: "g@1", text: " B. ")]
        #expect(CompanionTip.entries(gameID: "g", tips: tips, releases: history).map(\.title) == ["B.", "A."])
    }

    @Test("Shown tips land in Companion's Tips group, and the footer names only official game material (V-3)")
    func feedsCompanionTipsGroup() {
        let entries = CompanionTip.entries(gameID: "g", tips: [CompanionTip(release: "g@1", text: "A.")], releases: history)
        let slots = CompanionModel.build(entries: [], tips: entries, links: nil)
        let groups = slots.compactMap { slot -> CompanionModel.Group? in if case .guide(let g) = slot { g.group } else { nil } }
        #expect(groups == [.tips])
        let footer = slots.compactMap { slot -> [String]? in if case .sources(let s) = slot { s } else { nil } }.first
        #expect(footer == ["Official game material"])
        #expect(CompanionModel.build(entries: [], tips: CompanionTip.entries(gameID: "g", tips: [], releases: history), links: nil).isEmpty)
    }
}
