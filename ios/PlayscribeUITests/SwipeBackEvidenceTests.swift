import XCTest

/// EVIDENCE ONLY (bug-261, never merged): opens Control's page from its Library tile and drags the back gesture partway, holding it
/// so a screen recording and the app's -qaSwipeTrace file catch the page mid-swipe. Three drags: a cancel (40%, let go), a slow drag
/// held at 60%, then a full drag that goes back. The run's workflow reads the trace; this test only drives the gesture.
final class SwipeBackEvidenceTests: XCTestCase {
    override func setUp() { continueAfterFailure = true }

    func testHoldMidSwipe() throws {
        let ax5 = ProcessInfo.processInfo.environment["SWIPE_AX5"] == "1"
        let pose = ProcessInfo.processInfo.environment["SWIPE_POSE"] ?? ""
        let app = XCUIApplication()
        app.launchArguments = ["-qaRoute", "demo", "-qaSwipeTrace", "YES", "-qaShelfTrace", "YES"]
            + (pose.isEmpty ? [] : ["-qaPose", pose])
            + (ax5 ? ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"] : [])
        app.launch()
        // Tiles below the cover are built only once scrolled to (lessons-qa, 11 Dec): wait for any tile, then scroll to Control's.
        let tiles = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'tile-'"))
        XCTAssertTrue(tiles.firstMatch.waitForExistence(timeout: 30), "no tiles at all")
        let tile = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH 'tile-' AND label CONTAINS[c] 'Control'")).firstMatch
        _ = app.scrollUntilHittable(tile)
        print("EVIDENCE tiles " + tiles.allElementsBoundByIndex.map { $0.identifier }.joined(separator: " "))
        XCTAssertTrue(tile.exists, "no Control tile")
        print("EVIDENCE window \(app.mainWindow.frame) tile \(tile.identifier)")
        let back = app.descendants(matching: .any)["gameBack"]
        for (name, to, hold) in [("cancel", 0.4, 0.2), ("held", 0.6, 4.0), ("complete", 0.85, 0.2)] {
            if !back.exists { tile.tap() }
            XCTAssertTrue(back.waitForExistence(timeout: 15), "\(name): Control's page did not open")
            sleep(3)
            print("EVIDENCE start \(name) \(Date().timeIntervalSince1970)")
            let w = app.mainWindow
            w.coordinate(withNormalizedOffset: CGVector(dx: 0.005, dy: 0.5))
                .press(forDuration: 0.1, thenDragTo: w.coordinate(withNormalizedOffset: CGVector(dx: to, dy: 0.5)),
                       withVelocity: 250, thenHoldForDuration: hold)
            print("EVIDENCE end \(name) \(Date().timeIntervalSince1970)")
            sleep(3)
        }
    }
}
