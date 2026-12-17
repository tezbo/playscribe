import CoreGraphics
import Foundation
import Testing
@testable import Playscribe

/// bug-164 (Jun, Takashi, beta 5): a reason picked for a break shows on the game page's status line, the rail's spoken label keeps
/// ownership and adds the play status, and the rail menu grows to the window (lower half only in Tabletop).
@MainActor
struct BreakReasonTraceTests {
    private let oct = Date(timeIntervalSince1970: 1_791_000_000)   // 2026-10-03 UTC

    @Test("the status line names the reason after the date, in Iris's words; no reason leaves it unchanged")
    func statusLine() {
        #expect(PlayStatus.onBreak(reason: .waitingForContent, since: oct).ownedLine() == "Owned, taking a break since Oct 2026, waiting for new content")
        #expect(PlayStatus.onBreak(reason: .bug, since: oct).ownedLine() == "Owned, taking a break since Oct 2026, after a bug or crash")
        #expect(PlayStatus.onBreak(reason: .drifted, since: oct).ownedLine() == "Owned, taking a break since Oct 2026, drifted off")
        #expect(PlayStatus.onBreak(reason: nil, since: oct).ownedLine() == "Owned, taking a break since Oct 2026")
        #expect(PlayStatus.finished(since: oct).ownedLine() == "Owned, finished in Oct 2026")
    }

    @Test("the rail's spoken label adds the play status after the ownership")
    func spokenClause() {
        #expect(PlayStatus.unset.spokenClause == "")
        #expect(PlayStatus.playing.spokenClause == ", playing now")
        #expect(PlayStatus.onBreak(reason: .bug, since: oct).spokenClause == ", taking a break")
        #expect(PlayStatus.finished(since: oct).spokenClause == ", finished")
    }

    @Test("the rail menu grows to the window less 24 pt each end, and in Tabletop only within the lower half")
    func menuCap() {
        let closed = CGSize(width: 466, height: 678)
        #expect(RailMenuList.cap(pose: .closed, size: closed, division: nil, hasTitle: false) == 630)
        #expect(RailMenuList.cap(pose: .closed, size: closed, division: nil, hasTitle: true) == 594)
        let inner = CGSize(width: 669, height: 951)
        let fold = CGRect(x: 0, y: 455.5, width: 669, height: 40)
        #expect(RailMenuList.cap(pose: .tabletop, size: inner, division: fold, hasTitle: false) == 951 - 495.5 - 48)
        #expect(RailMenuList.cap(pose: .closed, size: .zero, division: nil, hasTitle: false) == 340, "unmeasured: the old cap")
    }
}
