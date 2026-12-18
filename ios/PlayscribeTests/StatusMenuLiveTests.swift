import Foundation
import Testing
@testable import Playscribe

/// bug-185 (product owner, beta 5 on a real Duo): choosing Owned in the status menu showed no Play status until the menu was closed
/// and opened again. A choice that adds or removes sections keeps the menu open, and the menu is read live, so the rows change at once.
@MainActor
struct StatusMenuLiveTests {
    private func model() throws -> (AppModel, String) {
        let m = AppModel(storeURL: URL.temporaryDirectory.appending(path: "status-live-\(UUID().uuidString).json"))
        m.resetDemo()
        let id = try #require(m.data.collection.first?.gameID)
        return (m, id)
    }

    private func keepsOpen(_ m: AppModel, _ id: String, _ item: String) -> Bool? {
        m.statusMenu(id).flatMap(\.items).first { $0.id == item }?.keepsOpen
    }

    @Test("Owned keeps the menu open from Wishlist or Watching; Wishlist and Watching keep it open from Owned; a same-side change closes it")
    func ownershipChoices() throws {
        let (m, id) = try model()
        m.setStatus(id, .wishlist)
        #expect(keepsOpen(m, id, "owned") == true)
        #expect(keepsOpen(m, id, "watching") == false)
        #expect(!m.statusMenu(id).compactMap(\.title).contains("Play status"))

        m.statusMenu(id).flatMap(\.items).first { $0.id == "owned" }?.action()
        // The live menu, read again, now holds Play status with Taking a break and Finished.
        let rows = m.statusMenu(id).flatMap(\.items).map(\.title)
        #expect(rows.contains("Taking a break") && rows.contains("Finished"))
        #expect(keepsOpen(m, id, "owned") == false)
        #expect(keepsOpen(m, id, "wishlist") == true)
        #expect(keepsOpen(m, id, "watching") == true)

        m.statusMenu(id).flatMap(\.items).first { $0.id == "watching" }?.action()
        #expect(!m.statusMenu(id).flatMap(\.items).map(\.title).contains("Taking a break"))
    }

    @Test("a play status that brings or takes away follow-up rows keeps the menu open; reasons and Playing now close it")
    func playChoices() throws {
        let (m, id) = try model()
        m.setStatus(id, .owned)
        m.setPlayStatus(id, .unset)
        #expect(keepsOpen(m, id, "play-onBreak") == true)
        #expect(keepsOpen(m, id, "play-finished") == true)
        #expect(keepsOpen(m, id, "play-playing") == false)
        #expect(keepsOpen(m, id, "remove") == false)

        m.setPlayStatus(id, .onBreak(reason: nil, since: .now))
        #expect(keepsOpen(m, id, "play-unset") == true)
        #expect(keepsOpen(m, id, "play-finished") == true, "a break's reasons go, the finish question stays: the sections change")
        let reasons = m.statusMenu(id).flatMap(\.items).filter { $0.id.hasPrefix("reason-") }
        #expect(!reasons.isEmpty && reasons.allSatisfy { !$0.keepsOpen })
    }

    @Test("the game page's live Status keeps one bar identity whatever its rows, so an open menu is not rebuilt")
    func railIdentityStable() throws {
        let (m, id) = try model()
        m.setStatus(id, .wishlist)
        let before = try #require(m.gameActions(id).first { $0.id == "status" })
        m.setStatus(id, .owned)
        let after = try #require(m.gameActions(id).first { $0.id == "status" })
        #expect(before.menuIdentity == "status" && after.menuIdentity == "status")
        #expect(after.currentSections.flatMap(\.items).map(\.title).contains("Taking a break"))
        #expect(after.currentSections.first?.title == "In your library as…")
    }
}
