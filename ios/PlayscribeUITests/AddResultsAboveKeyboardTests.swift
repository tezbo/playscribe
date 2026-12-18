import XCTest

/// bug-163 (Jun, beta 5): in Closed the "Playing it now?" and "What stopped you?" questions sat above the search box, so with the
/// keyboard up the first result began under the keyboard and nothing showed while typing. Typing three letters must show a whole result
/// above the keyboard, with the question out of the way, with and without a break already chosen.
@MainActor
final class AddResultsAboveKeyboardTests: XCTestCase {
    private func run(route: String, ax5: Bool, typeFirstTap: Bool, file: StaticString = #filePath, line: UInt = #line) throws {
        let app = XCUIApplication()
        app.launchArguments = ["-qaRoute", route]
            + (ax5 ? ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"] : [])
        app.launch()
        let field = app.textFields["addSearchField"]
        XCTAssertTrue(field.waitForExistence(timeout: 20), "search field missing", file: file, line: line)
        if typeFirstTap { field.tap() }
        let keyboard = app.keyboards.firstMatch
        guard keyboard.waitForExistence(timeout: 8) else { app.terminate(); throw XCTSkip("hardware keyboard connected: no on-screen keyboard") }
        field.typeText("cod")
        let row = app.buttons["addRow"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10), "no result row after typing three letters", file: file, line: line)
        XCTAssertGreaterThan(row.frame.height, 0, file: file, line: line)
        XCTAssertLessThanOrEqual(row.frame.minY, keyboard.frame.minY - 44,
                                 "a result must start at least 44 pt above the keyboard: row \(row.frame), keyboard \(keyboard.frame)", file: file, line: line)
        XCTAssertGreaterThanOrEqual(row.frame.minY, field.frame.maxY - 1, "results sit under the search field", file: file, line: line)
        for id in ["playStatusRow", "breakReasonRow", "stopEstimateRow"] {
            let q = app.descendants(matching: .any).matching(identifier: id).firstMatch
            XCTAssertFalse(q.exists && q.isHittable, "\(id) stays out of the way while typing", file: file, line: line)
        }
        // After the pick the keyboard goes away and the question comes back: it is asked once a game is chosen.
        if route == "add/keyboard" {
            row.tap()
            let back = app.descendants(matching: .any).matching(identifier: "playStatusRow").firstMatch
            XCTAssertTrue(back.waitForExistence(timeout: 8), "the play-status question returns after a pick", file: file, line: line)
        }
        app.terminate()
    }

    func testResultsShowAboveTheKeyboardStandard() throws { try run(route: "add/keyboard", ax5: false, typeFirstTap: false) }
    func testResultsShowAboveTheKeyboardWithABreakChosen() throws { try run(route: "add/break", ax5: false, typeFirstTap: true) }
    func testResultsShowAboveTheKeyboardAX5() throws { try run(route: "add/keyboard", ax5: true, typeFirstTap: false) }
}
