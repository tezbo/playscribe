import Foundation
import Testing
@testable import Playscribe

/// Marcus (Jun's 0.8 candidate 2, c689dd1a): Minecraft's tile said "Updated 8 Dec" while its page said "Likely on PS5", and Gran Turismo 7's
/// tile said "Released Mar 2022" while its page led with an August press-reported PS5 update. The tile reads the page's newest PS5 update,
/// in the page's words (R-1, J-5f).
@MainActor
struct TileMatchesPageTests {
    private func game() -> CatalogGame {
        CatalogGame(id: "t", name: "T", platforms: [.ps5], releaseDate: "2022-03-04", releasePrecision: .day, playableSince: nil,
                    releasedElsewhere: nil, releasedElsewhereOn: nil, coverage: .none)
    }

    private func release(_ id: String, daysAgo: Int, _ verification: Verification) -> Release {
        let day = Date.now.addingTimeInterval(-Double(daysAgo) * 86_400)
        let live = Field(value: day, verification: verification, sourceID: "s", checkedAt: day)
        return Release(id: id, gameID: "t", displayName: id, kind: .patch, kindBasis: .studio, announcedAt: day, notes: [], sourceIDs: [],
                       platforms: [PlatformRelease(platform: .pc, status: .live, liveAt: live, verification: .official),
                                   PlatformRelease(platform: .ps5, status: .live, liveAt: live, verification: verification)], headline: nil)
    }

    private func row(latest: Release?, reported: Release? = nil) -> AppModel.LibraryRow {
        AppModel.LibraryRow(game: game(), status: .owned, addedAt: .now, unread: 0, latest: latest, reported: reported)
    }

    @Test("a likely update reads Likely on PS5 on the tile, never Updated")
    func likelyTile() {
        let m = AppModel(storeURL: URL.temporaryDirectory.appending(path: "tile-likely-\(UUID().uuidString).json"))
        let r = release("Update 26.70", daysAgo: 12, .assumed)
        let official = release("Update 1", daysAgo: 12, .official)
        m.markRead(r.id); m.markRead(official.id)
        #expect(r.isLikelyOnPS5)
        let p = m.tileCaption(row(latest: r))
        #expect(p.lead == "Likely on PS5" && p.statusLead)
        #expect(p.plain.hasPrefix("Likely on PS5 ") && !p.plain.contains("Updated"))
        #expect(m.tileAccessibilityLabel(row(latest: r)).contains("likely on PS5"))
        // An official update keeps the plain words.
        #expect(m.tileCaption(row(latest: official)).lead == "Updated")
    }

    @Test("a newer press-reported PS5 update leads the tile as Reported on PS5, and the sort reads its date")
    func reportedTile() {
        let m = AppModel(storeURL: URL.temporaryDirectory.appending(path: "tile-rep-\(UUID().uuidString).json"))
        let rep = release("Update 1.71", daysAgo: 130, .reported)
        let p = m.tileCaption(row(latest: nil, reported: rep))
        #expect(p.lead == "Reported on PS5" && p.statusLead && p.plain.hasPrefix("Reported on PS5 "))
        #expect(row(latest: nil, reported: rep).updatedKey.latest == rep.ps5Date, "the order follows the date the tile shows")
        let older = release("Update 1.5", daysAgo: 300, .official)
        #expect(m.newestReportedPS5("t", after: older) == nil, "no history is held for this id: nothing to report")
    }
}
