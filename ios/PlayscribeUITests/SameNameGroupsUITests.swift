import XCTest

/// R-5a (bug-265, Terry, build 33): "Quality of life changes" stands under New and under Fixed; opening one must leave the other shut, and the two
/// must read apart for VoiceOver. The locators are the groups' names only, so the first test also compiles against, and fails on, the old keying.
@MainActor
final class SameNameGroupsUITests: XCTestCase {
    private func launch(ax5: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-qaRoute", "samename/dawnwalker"]
            + (ax5 ? ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"] : [])
        app.launch()
        return app
    }

    private func any(_ app: XCUIApplication, beginning text: String) -> XCUIElementQuery {
        app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", text))
    }

    /// Scrolls with a finger in the page's empty leading margin until all of `element` is on screen. A swipe up the middle of the page starts on
    /// the groups themselves at the largest text, and in run 52624567463 it opened one before the test's own tap (its recording shows it).
    private func scrollByTheMargin(_ app: XCUIApplication, until element: XCUIElement) -> Bool {
        let window = app.mainWindow
        for _ in 0..<25 {
            if element.exists, element.isHittable, element.frame.maxY < window.frame.maxY - 40 { return true }
            window.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.7))
                .press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.45)),
                       withVelocity: .slow, thenHoldForDuration: 0.2)
        }
        return false
    }

    func testOpeningTheFixedGroupLeavesTheNewGroupShut() throws {
        for ax5 in [false, true] {
            let app = launch(ax5: ax5)
            let groups = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Quality of life changes"))
            XCTAssertTrue(groups.element(boundBy: 1).waitForExistence(timeout: 15), "both same-named groups should be on the page (ax5 \(ax5))")
            let fixed = groups.element(boundBy: 1)   // New comes first on the page, then Fixed
            XCTAssertTrue(scrollByTheMargin(app, until: fixed), "Fixed's group not reachable (ax5 \(ax5))")
            // Nothing may be open yet, or the tap would close groups instead of opening one.
            for line in ["Added a button to sort", "Fixed the cursor jumping"] {
                XCTAssertFalse(any(app, beginning: line).firstMatch.exists, "SETUP: a group was open before the tap (ax5 \(ax5))")
            }
            let before = fixed.frame.minY
            fixed.tap()
            XCTAssertTrue(any(app, beginning: "Fixed the cursor jumping").firstMatch.waitForExistence(timeout: 5), "Fixed's own line should show (ax5 \(ax5))")
            XCTAssertFalse(any(app, beginning: "Added a button to sort").firstMatch.exists, "New's group opened with Fixed's (ax5 \(ax5))")
            // At rest only; the movement itself is read on a recording.
            XCTAssertEqual(groups.element(boundBy: 1).frame.minY, before, accuracy: 1, "the tapped title moved (ax5 \(ax5))")
            app.terminate()
        }
    }

    func testTwoGroupsWithOneNameReadApart() throws {
        let app = launch()
        let groups = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Quality of life changes"))
        XCTAssertTrue(groups.element(boundBy: 1).waitForExistence(timeout: 15))
        let labels = (0..<groups.count).map { groups.element(boundBy: $0).label }
        XCTAssertEqual(Set(labels).count, labels.count, "two groups read the same: \(labels)")
        XCTAssertTrue(labels.contains { $0.contains(", New,") } && labels.contains { $0.contains(", Fixed,") }, "kind missing: \(labels)")
        app.terminate()
    }
}
