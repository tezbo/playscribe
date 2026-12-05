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
        let rows = app.buttons.matching(identifier: "addRow").allElementsBoundByIndex
        for r in rows where r.exists && r.frame.height > 0 {
            XCTAssertFalse(r.frame.intersects(bar.frame),
                           "the Add bar \(bar.frame) covers a result row \(r.frame): the next tap would add and close", file: file, line: line)
        }
    }

    func testAddBarDoesNotCoverTheResultAtStandardText() { run(ax5: false) }
    func testAddBarDoesNotCoverTheResultAtAX5() { run(ax5: true) }
}
