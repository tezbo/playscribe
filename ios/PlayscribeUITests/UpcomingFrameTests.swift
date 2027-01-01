import XCTest

/// bug-321 (Jun, 0.8.1): an Upcoming tile drawn about 208 pt tall was listed as 495, and one as 1,191, so VoiceOver, Voice Control and a tap
/// aimed at the middle of that frame landed on the game below. Down the whole list: no tile's frame reaches into the tile under it, and a tap
/// on the middle of a tile opens that tile's game.
@MainActor
final class UpcomingFrameTests: XCTestCase {
    private func launch(_ size: String) -> XCUIApplication {
        continueAfterFailure = true
        let app = XCUIApplication()
        app.launchArguments = ["-qaRoute", "library/upcoming", "-qaDemo", "YES", "-UIPreferredContentSizeCategoryName", size]
        app.launch()
        return app
    }

    private func tiles(_ app: XCUIApplication) -> XCUIElementQuery {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'upcoming-'"))
    }

    private func frames(_ app: XCUIApplication) -> [(id: String, label: String, frame: CGRect)] {
        tiles(app).allElementsBoundByIndex.map { ($0.identifier, $0.label, $0.frame) }
    }

    private func walk(_ size: String) throws {
        let app = launch(size)
        try XCTSkipUnless(tiles(app).firstMatch.waitForExistence(timeout: 60), "no upcoming games loaded, so nothing was tested")
        var seen: Set<String> = [], found: [String] = []
        for _ in 0..<40 {
            let now = frames(app), before = seen.count
            for t in now {
                seen.insert(t.id)
                // The next tile down in the same column starts where this one ends, or lower.
                let below = now.filter { $0.id != t.id && abs($0.frame.minX - t.frame.minX) < 4 && $0.frame.minY > t.frame.minY + 4 }.map(\.frame.minY).min()
                if let below, t.frame.maxY > below + 1 {
                    found.append("\(t.label): \(Int(t.frame.height)) pt tall, \(Int(t.frame.maxY - below)) pt into the tile below")
                }
            }
            app.swipeUp(velocity: .slow)
            if seen.count == before, Set(frames(app).map(\.id)).isSubset(of: seen) { break }
        }
        print("bug-321 \(size): \(seen.count) tiles read, \(Set(found).count) too tall")
        XCTAssertGreaterThan(seen.count, 5, "too few tiles read to say anything")
        XCTAssertTrue(found.isEmpty, "\(Set(found).count) of \(seen.count) tiles: \(Set(found).sorted().prefix(8).joined(separator: "; "))")
    }

    func testNoTileFrameReachesIntoTheTileBelow() throws { try walk("UICTContentSizeCategoryL") }
    func testNoRowFrameReachesIntoTheRowBelowAtTheLargestText() throws { try walk("UICTContentSizeCategoryAccessibilityXXXL") }

    /// The middle of the listed frame is where VoiceOver's double tap and XCUITest's tap land.
    func testTheMiddleOfATileOpensThatGame() throws {
        let app = launch("UICTContentSizeCategoryL")
        try XCTSkipUnless(tiles(app).firstMatch.waitForExistence(timeout: 60), "no upcoming games loaded, so nothing was tested")
        // The tallest listed frame on the first screens: the one most likely to be wrong.
        app.swipeUp(velocity: .slow)
        let bounds = app.frame
        let t = try XCTUnwrap(frames(app).filter { bounds.contains(CGPoint(x: $0.frame.midX, y: $0.frame.midY)) }.max { $0.frame.height < $1.frame.height })
        print("bug-321 tap: \(t.label) \(t.frame)")
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: t.frame.midX - bounds.minX, dy: t.frame.midY - bounds.minY)).tap()
        let name = t.label.components(separatedBy: ", ").first ?? t.label
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch.waitForExistence(timeout: 15),
                      "the middle of \(name)'s frame \(t.frame) did not open it")
    }
}
