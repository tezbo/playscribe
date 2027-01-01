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

    /// s-082 (Nadia): a break whose only news is a content launch opens itself from the tile, once, and again for the next launch.
    @Test func aLaunchOnlyBreakOpensItselfOncePerLaunch() throws {
        let m = model()
        let id = try onBreak(m)
        m.setPlayStatus(id, .onBreak(reason: .waitingForContent, since: .now.addingTimeInterval(-3600)))
        #expect(m.comebackContent(id)?.summary.updates.isEmpty != false, "SETUP: nothing counted since an hour ago")
        #expect(!m.comebackDue(id), "no update and no launch: no page")
        func day(_ back: Double) -> String { String(ISO8601DateFormatter().string(from: .now.addingTimeInterval(-back)).prefix(10)) }
        m.gameLaunches[id] = [ContentLaunch(id: "\(id)-a", name: "Sea of Sorrow", kind: .freeUpdate, date: day(0))]
        let c = try #require(m.comebackContent(id))
        try #require(c.summary.updates.isEmpty && c.summary.launches.count == 1)
        #expect(m.comebackDue(id), "a launch alone is something to open the page for")
        m.openGame(id, chapter: .updates)
        m.openComebackIfDue(id)
        #expect(m.nav.comebackOpen == true && m.comebackPage != nil)
        m.closeComeback()
        #expect(!m.comebackDue(id), "shown once: only the game page row reopens it")
        m.gameLaunches[id]?.insert(ContentLaunch(id: "\(id)-b", name: "Second", kind: .dlc, date: day(0)), at: 0)
        #expect(m.comebackDue(id), "the next launch opens it again")
    }

    /// bug-174 (Jun, Leah): "Still playing?" showed on none of six games on a fresh install. The rule is pure and tested in PlayscribeTests;
    /// this runs it through the model, with real demo games: a game set to Playing whose three newest live PS5 updates are unopened and
    /// at least 21 days old is due, and each condition (opened one, asked once, not Playing, too recent) takes it away again.
    @Test func stillPlayingIsDueThroughTheModelOnlyWhenTheRuleHolds() throws {
        let m = model()
        m.resetDemo()
        let id = try #require(m.data.collection.first?.gameID)
        m.setStatus(id, .owned)
        // The demo's games carry too few live PS5 updates of their own, so give this one three (as Simulate update does).
        for (i, kind) in [AppModel.SimKind.major, .hotfix, .mixed].enumerated() {
            m.data.simulated.insert(m.simulatedRelease(gameID: id, kind: kind, arrives: .now.addingTimeInterval(-Double(i + 1) * 3600)), at: 0)
        }
        let live = m.ps5Releases(id).filter { $0.ps5State == .onPS5 && $0.launch != true }
        for r in live { m.data.read[r.id] = nil }
        let later = try #require(live.map(\.ps5Date).max()).addingTimeInterval(60 * 86_400)
        m.setPlayStatus(id, .playing)
        #expect(m.stillPlayingDue(id, now: later) != nil, "playing, three unopened, 60 days on: due")
        let third = try #require(live.sorted { $0.ps5Date > $1.ps5Date }.dropFirst(2).first)
        #expect(m.stillPlayingDue(id, now: third.ps5Date.addingTimeInterval(86_400)) == nil, "the oldest of the three must be 21 days old")
        m.setPlayStatus(id, .unset)
        #expect(m.stillPlayingDue(id, now: later) == nil, "unset: never asked")
        m.setPlayStatus(id, .playing)
        let newest = try #require(live.sorted { $0.ps5Date > $1.ps5Date }.first)
        m.data.read[newest.id] = .now
        #expect(m.stillPlayingDue(id, now: later) == nil, "one of the three opened")
        m.data.read[newest.id] = nil
        m.markStillPlayingAsked(id)
        #expect(m.stillPlayingDue(id, now: later) == nil, "asked once, never twice")
    }
}
