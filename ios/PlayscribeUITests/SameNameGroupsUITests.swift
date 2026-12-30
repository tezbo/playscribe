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

    func testOpeningTheFixedGroupLeavesTheNewGroupShut() throws {
        for ax5 in [false, true] {
            let app = launch(ax5: ax5)
            let groups = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Quality of life changes"))
            XCTAssertTrue(groups.element(boundBy: 1).waitForExistence(timeout: 15), "both same-named groups should be on the page (ax5 \(ax5))")
            let fixed = groups.element(boundBy: 1)   // New comes first on the page, then Fixed
            XCTAssertTrue(app.scrollUntilHittable(fixed), "Fixed's group not reachable (ax5 \(ax5))")
            // Nothing may be open yet, or the tap closes groups instead of opening one. Open groups are saved between launches: in run
            // 52624567463 the second launch began with what the first had opened. The route now starts with every group shut.
            for line in ["Added a button to sort", "Fixed the cursor jumping"] {
                XCTAssertFalse(any(app, beginning: line).firstMatch.exists, "SETUP: a group was open before the tap (ax5 \(ax5))")
            }
            let before = fixed.frame.minY
            fixed.tap()
            XCTAssertTrue(any(app, beginning: "Fixed the cursor jumping").firstMatch.waitForExistence(timeout: 5), "Fixed's own line should show (ax5 \(ax5))")
            XCTAssertFalse(any(app, beginning: "Added a button to sort").firstMatch.exists, "New's group opened with Fixed's (ax5 \(ax5))")
            // At rest only; the movement itself is read on a recording.
            XCTAssertEqual(groups.element(boundBy: 1).frame.minY, before, accuracy: 1, "the tapped title moved (ax5 \(ax5))")
            // And shut again, so the run's recording shows both directions.
            groups.element(boundBy: 1).tap()
            XCTAssertTrue(any(app, beginning: "Fixed the cursor jumping").firstMatch.waitForNonExistence(timeout: 5), "Fixed's group should shut again (ax5 \(ax5))")
            Thread.sleep(forTimeInterval: 1)
            app.terminate()
        }
        XCTFail("RECORDING ONLY: reached the end with every check above passed; failing keeps the run's screen video. Never merge.")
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
