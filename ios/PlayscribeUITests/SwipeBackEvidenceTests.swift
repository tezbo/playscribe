import XCTest

/// EVIDENCE ONLY (bug-261, never merged): opens Control's page from its Library tile and drags the back gesture partway, holding it
/// so a screen recording and the app's -qaSwipeTrace file catch the page mid-swipe. Three drags: a cancel (20%, let go), a slow drag
/// held at 60%, then a full drag that goes back. The run's workflow reads the trace; this test only drives the gesture.
final class SwipeBackEvidenceTests: XCTestCase {
    override func setUp() { continueAfterFailure = true }

    func testHoldMidSwipe() throws {
        let env = ProcessInfo.processInfo.environment
        let size = env["SWIPE_AX5"] ?? "0", pose = env["SWIPE_POSE"] ?? ""
        for ax5 in size == "both" ? [false, true] : [size == "1"] { walk(ax5: ax5, pose: pose) }
    }

    private func walk(ax5: Bool, pose: String) {
        let app = XCUIApplication(), tag = ax5 ? "ax5" : "std"
        app.launchArguments = ["-qaRoute", "demo", "-qaSwipeTrace", "YES", "-qaShelfTrace", "YES"]
            + (pose.isEmpty ? [] : ["-qaPose", pose])
            + (ax5 ? ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"] : [])
        app.launch()
        let tiles = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'tile-'"))
        guard tiles.firstMatch.waitForExistence(timeout: 30) else { return XCTFail("\(tag): no tiles at all") }
        sleep(3)
        print("EVIDENCE \(tag) tiles " + tiles.allElementsBoundByIndex.map { "\($0.identifier) \($0.frame)" }.joined(separator: "; "))
        // Control's tile where it is on screen, else the first tile: Book AX5 (run 52605562413) shows two other games and its page
        // does not scroll from the middle of the window. The swipe is what is under test, not which game.
        let control = app.descendants(matching: .any).matching(identifier: "tile-control-resonant").firstMatch
        if pose == "tabletop" || !control.exists { _ = app.scrollUntilHittable(tiles.firstMatch, limit: 5) }
        let tile = control.exists && control.isHittable ? control : tiles.firstMatch
        print("EVIDENCE \(tag) window \(app.mainWindow.frame) opens \(tile.identifier)")
        let back = app.descendants(matching: .any)["gameBack"]
        let y = pose == "tabletop" ? 0.75 : 0.5
        // The cancel lets go at 20% after a still second: at 40% the page went back in every earlier run (e.g. 52605558695), so
        // those runs hold no cancel at all.
        for (name, to, hold) in [("cancel", 0.08, 1.0), ("held", 0.6, 4.0), ("complete", 0.85, 0.2)] {
            if !back.exists { tile.tap() }
            XCTAssertTrue(back.waitForExistence(timeout: 15), "\(tag) \(name): the page did not open")
            sleep(3)
            print("EVIDENCE \(tag) start \(name) \(Date().timeIntervalSince1970)")
            let w = app.mainWindow
            w.coordinate(withNormalizedOffset: CGVector(dx: 0.005, dy: y))
                .press(forDuration: 0.1, thenDragTo: w.coordinate(withNormalizedOffset: CGVector(dx: to, dy: y)),
                       withVelocity: 250, thenHoldForDuration: hold)
            sleep(3)
            print("EVIDENCE \(tag) end \(name) \(Date().timeIntervalSince1970) pageStillOpen=\(back.exists)")
            if name == "cancel" { XCTAssertTrue(back.exists, "\(tag): the cancelled swipe went back") }
        }
        // s-081 (Iris, 1 Jan): the system zoom may close a page that is dragged down from its top. Recorded, not asserted: she decides.
        for (name, x, from, to) in [("pull", 0.3, 0.3, 0.9), ("stage", 0.4, 0.15, 0.48)] where name == "pull" || pose == "tabletop" {
            if !back.exists { tile.tap() }
            XCTAssertTrue(back.waitForExistence(timeout: 15), "\(tag) \(name): the page did not open")
            sleep(3)
            let w = app.mainWindow, top = pose == "tabletop" && name == "pull" ? 0.6 : from
            print("EVIDENCE \(tag) start \(name) \(Date().timeIntervalSince1970)")
            w.coordinate(withNormalizedOffset: CGVector(dx: x, dy: top))
                .press(forDuration: 0.05, thenDragTo: w.coordinate(withNormalizedOffset: CGVector(dx: x, dy: to)), withVelocity: 900, thenHoldForDuration: 0)
            sleep(3)
            print("EVIDENCE \(tag) end \(name) \(Date().timeIntervalSince1970) pageStillOpen=\(back.exists)")
        }
        app.terminate()
    }
}
