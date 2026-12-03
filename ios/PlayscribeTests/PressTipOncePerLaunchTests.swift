import Testing
import Foundation
@testable import Playscribe

/// bug-094 (N-7): the "Press and hold a game…" tip never reappears after an unfold, so it never lands on content being read.
struct PressTipOncePerLaunchTests {
    @Test("The tip is due on the first Library of a launch and not again after a pose change rebuilds it (bug-094)")
    func offeredOncePerLaunch() {
        #expect(AppModel.pressTipDue(shows: nil, offeredThisLaunch: false))
        #expect(AppModel.pressTipDue(shows: 1, offeredThisLaunch: false))
        #expect(!AppModel.pressTipDue(shows: 1, offeredThisLaunch: true))
    }

    @Test("Two lifetime shows still end it (bug-094)")
    func twoShowsEndIt() {
        #expect(!AppModel.pressTipDue(shows: 2, offeredThisLaunch: false))
    }

    @Test("A launch with the tip not yet offered, on the Library: the tip is not offered while a game page is open (bug-094)")
    func notOverAGamePage() throws {
        let src = try String(contentsOfFile: #filePath.replacingOccurrences(of: "PlayscribeTests/PressTipOncePerLaunchTests.swift", with: "Playscribe/Model/AppModel.swift"), encoding: .utf8)
        let start = try #require(src.range(of: "func showPressTipIfNeeded"))
        let slice = String(src[start.lowerBound...].prefix(600))
        #expect(slice.contains("nav.gameID == nil"))
        #expect(slice.contains("pressTipOffered = true"))
    }
}
