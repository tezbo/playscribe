import Foundation
import Testing
@testable import Playscribe

/// s-09-comeback-page: the page follows the player's own play status, opens itself once per new update, and "Jump back in" sets Playing.
@MainActor
struct ComebackRoutingTests {
    private func model() -> AppModel {
        AppModel(storeURL: URL.temporaryDirectory.appending(path: "comeback-\(UUID().uuidString).json"))
    }

    /// A demo game with at least one live PS5 update, owned, with a break that started before its newest update.
    private func onBreak(_ m: AppModel, reason: BreakReason? = .bug) throws -> String {
        m.resetDemo()
        let id = try #require(m.data.collection.first { e in
            m.releases(e.gameID).contains { $0.platforms.contains { $0.platform == .ps5 && $0.status == .live } && $0.ps4 != true }
        }?.gameID)
        m.setStatus(id, .owned)
        m.setPlayStatus(id, .onBreak(reason: reason, since: Date(timeIntervalSince1970: 0)))
        return id
    }

    @Test func noPlayStatusMeansNoComeback() throws {
        let m = model()
        let id = try onBreak(m)
        m.setPlayStatus(id, .unset)
        #expect(m.comebackContent(id) == nil, "unset never counts as a break")
        m.setPlayStatus(id, .playing)
        #expect(!m.comebackDue(id))
    }

    @Test func aBugBreakLeadsWithFixesAndSaysTheReason() throws {
        let m = model()
        let id = try onBreak(m)
        let c = try #require(m.comebackContent(id))
        #expect(c.lead == .fixes)
        #expect(c.reasonLine == "You took a break because of a bug or crash.")
        let none = try onBreak(m, reason: nil)
        #expect(m.comebackContent(none)?.reasonLine == nil, "no reason given: no reason line")
    }

    @Test func itOpensItselfOncePerUpdateAndJumpBackInSetsPlaying() throws {
        let m = model()
        let id = try onBreak(m)
        #expect(m.comebackDue(id))
        m.openGame(id, chapter: .updates)
        m.openComebackIfDue(id)
        #expect(m.nav.comebackOpen == true && m.comebackPage != nil)
        m.closeComeback()
        #expect(!m.comebackDue(id), "shown once: only the game page row reopens it until the next update")
        #expect(m.comebackContent(id) != nil, "the row still has something to show")
        m.comebackJumpBackIn(id)
        #expect(m.playStatus(id) == .playing)
        #expect(m.comebackContent(id) == nil, "the row goes once the status changes")
    }
}
