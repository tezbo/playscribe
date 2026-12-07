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

    // MARK: PR b: the page (Iris, 7 Dec, R-7 as written)

    private func model() -> AppModel {
        let m = AppModel(storeURL: URL.temporaryDirectory.appending(path: "tips-\(UUID().uuidString).json"))
        m.resetDemo()
        return m
    }
    private func seed(_ m: AppModel, _ gameID: String, _ v: Verification = .official) {
        m.gameReleases[gameID] = (m.gameReleases[gameID] ?? []) + [
            Release(id: "\(gameID)@tips", gameID: gameID, displayName: "Update", kind: .patch, kindBasis: .studio, announcedAt: .now,
                    notes: [], sourceIDs: [], platforms: [PlatformRelease(platform: .ps5, status: .live, verification: v)])]
        m.gameTips[gameID] = [CompanionTip(release: "\(gameID)@tips", text: "Photo mode is in the pause menu.")]
    }

    @Test("Tips only: Companion shows, with no World / Tips filter")
    func tipsOnlyHasNoFilter() {
        let m = model()
        let game = "qa-tips-only"
        #expect(!m.chapters(game).contains(.companion))
        seed(m, game)
        let c = m.sectionContent(game)
        #expect(c.tipEntries == 1 && c.worldEntries == 0)
        #expect(m.chapters(game).contains(.companion))
        #expect(GameSections.companionFilters(c).isEmpty)
        #expect(m.companionEntries(game).map(\.title) == ["Photo mode is in the pause menu."])
    }

    @Test("World and tips: the World / Tips filter shows, and Tips lists the feed tip with the hand-written ones")
    func bothKindsHaveTheFilter() {
        let m = model()
        let before = m.sectionContent("dawnwalker").tipEntries
        seed(m, "dawnwalker")
        let c = m.sectionContent("dawnwalker")
        #expect(c.worldEntries > 0 && c.tipEntries == before + 1)
        #expect(GameSections.companionFilters(c) == [.world, .companion])
        m.setCompanionKind("dawnwalker", .companion)
        #expect(m.companionEntries("dawnwalker").contains { $0.title == "Photo mode is in the pause menu." })
        m.setCompanionKind("dawnwalker", .world)
        #expect(!m.companionEntries("dawnwalker").contains { $0.section == "tips" && $0.body.isEmpty })
    }

    @Test("A tip on an assumed row adds nothing: no Companion section for a game with no other entries")
    func heldBackTipAddsNothing() {
        let m = model()
        seed(m, "qa-held", .assumed)
        #expect(m.sectionContent("qa-held").tipEntries == 0)
        #expect(!m.chapters("qa-held").contains(.companion))
    }

    @Test("A tip's id is stable across launches and feed order, so a bookmark finds it again")
    func stableIDs() {
        let a = CompanionTip.id("g@1", "Photo mode is in the pause menu.")
        #expect(a == CompanionTip.id("g@1", "Photo mode is in the pause menu."))
        #expect(a != CompanionTip.id("g@2", "Photo mode is in the pause menu.") && a != CompanionTip.id("g@1", "Other."))
        let m = model()
        let game = m.data.collection.first!.gameID
        seed(m, game)
        let tip = m.feedTipEntries(game)[0]
        #expect(m.bookEntry(id: tip.id) == tip)
    }

    @Test("The companion-tips route's tips survive a feed refresh that rewrites the game's tips")
    func qaTipsSurviveRefresh() {
        let m = model()
        seed(m, "dawnwalker")
        m.qaGameTips["dawnwalker"] = m.gameTips["dawnwalker"]
        m.gameTips["dawnwalker"] = []   // what refreshHistories writes for a game whose feed file has no tips
        #expect(m.feedTipEntries("dawnwalker").map(\.title) == ["Photo mode is in the pause menu."])
    }
}
