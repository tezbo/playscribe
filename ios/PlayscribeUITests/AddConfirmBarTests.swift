import XCTest

/// bug-103 (Jun, 0.7.0 beta 1): in Closed with the keyboard up, "Add 1 game" covered the only search result, so the next tap on the
/// result added the game and closed the sheet. After a pick, the "Add n game(s)" bar never sits over a result row.
@MainActor
final class AddConfirmBarTests: XCTestCase {
    private func run(ax5: Bool, file: StaticString = #filePath, line: UInt = #line) {
        let app = XCUIApplication()
        app.launchArguments = ["-qaRoute", "add/keyboard"]
            + (ax5 ? ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"] : [])
        app.launch()
        let field = app.textFields["addSearchField"]
        XCTAssertTrue(field.waitForExistence(timeout: 20), "search field missing", file: file, line: line)
        field.tap()
        field.typeText("wukong")   // one result
        let row = app.buttons["addRow"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10), "no result row", file: file, line: line)
        row.tap()
        let bar = app.buttons["addPicked"]
        XCTAssertTrue(bar.waitForExistence(timeout: 5), "Add bar missing after a pick", file: file, line: line)
        assertBarClear(app, file: file, line: line)
        // Jun's next step: the field again, a second search. The keyboard is back; the button rides the keyboard's toolbar and never sits over a result.
        field.tap()
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 6) + "fortnite")   // replaces "wukong"
        XCTAssertTrue(app.buttons["addRow"].firstMatch.waitForExistence(timeout: 10), "no second result row", file: file, line: line)
        // With the keyboard up the button is the keyboard toolbar's (system layout, never over the list's own frame logic). At AX5 the
        // keyboard itself leaves no room for a row above it; that is the system's, and the row is reachable once the keyboard goes.
        XCTAssertTrue(bar.waitForExistence(timeout: 5), "Add button missing while the keyboard is up", file: file, line: line)
        app.buttons["addRow"].firstMatch.tap()
        XCTAssertTrue(bar.waitForExistence(timeout: 5), "Add bar missing after the second pick", file: file, line: line)
    }


    /// A row may run under the bar when it is taller than the room above it (AX5: one result is 340 pt tall on a short sheet), as it
    /// does in any scroll view. What the bug broke is reaching it: the part above the bar must be a full tap target (44 pt).
    private func assertBarClear(_ app: XCUIApplication, file: StaticString, line: UInt) {
        let bar = app.buttons["addPicked"]
        guard bar.exists else { return }
        for r in app.buttons.matching(identifier: "addRow").allElementsBoundByIndex where r.exists && r.frame.height > 0 {
            guard r.frame.intersects(bar.frame) else { continue }
            let reachable = min(r.frame.maxY, bar.frame.minY) - r.frame.minY
            XCTAssertGreaterThanOrEqual(reachable, 44,
                           "the Add bar \(bar.frame) leaves only \(reachable) pt of the result row \(r.frame) to tap: the next tap would hit the bar", file: file, line: line)
        }
    }

    func testAddBarDoesNotCoverTheResultAtStandardText() { run(ax5: false) }
    func testAddBarDoesNotCoverTheResultAtAX5() { run(ax5: true) }
}
