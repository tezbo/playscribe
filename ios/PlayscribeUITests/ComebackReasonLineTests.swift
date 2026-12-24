import XCTest

/// copy-comeback-wording-apply (Ezra, 18 Dec): the comeback page's reason line and fix-led count, read from the tree VoiceOver reads and
/// shown on screen once scrolled to. A bug break with fixes leads with "Lists N fixes since your break"; waiting for new content says it
/// was waiting; a drift shows no reason line at all.
@MainActor
final class ComebackReasonLineTests: XCTestCase {
    private func launch(_ route: String, ax5: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-qaRoute", route]
            + (ax5 ? ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"] : [])
        app.launch()
        return app
    }

    private func text(_ app: XCUIApplication, _ label: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", label)).firstMatch
    }

    private func shot(_ app: XCUIApplication, _ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot()); a.name = name; a.lifetime = .keepAlways; add(a)
    }

    func testBugBreakLeadsWithFixesAndSaysWhy() throws {
        let app = launch("comeback/dawnwalker/bug/mixed")
        let count = app.staticTexts["comebackCount"]
        XCTAssertTrue(count.waitForExistence(timeout: 15))
        XCTAssertTrue(count.label.hasPrefix("Lists ") && count.label.hasSuffix(" since your break"), "count line: \(count.label)")
        XCTAssertFalse(count.label.contains("updates since"), "a bug break with fixes leads with the fix count: \(count.label)")
        let why = text(app, "You took a break because of a bug or crash.")
        XCTAssertTrue(why.waitForExistence(timeout: 5), "reason line missing from the tree")
        XCTAssertTrue(app.scrollUntilHittable(why), "reason line not reachable, frame \(why.frame)")
        shot(app, "bug-reason-line")
    }

    func testBugBreakAX5ReasonLineIsReachable() throws {
        let app = launch("comeback/dawnwalker/bug/mixed", ax5: true)
        let why = text(app, "You took a break because of a bug or crash.")
        XCTAssertTrue(why.waitForExistence(timeout: 15))
        XCTAssertTrue(app.scrollUntilHittable(why), "reason line not reachable at AX5, frame \(why.frame)")
        shot(app, "bug-reason-line-ax5")
    }

    func testWaitingBreakSaysItWasWaiting() throws {
        let app = launch("comeback/dawnwalker/waiting")
        let why = text(app, "You were waiting for new content.")
        XCTAssertTrue(why.waitForExistence(timeout: 15), "reason line missing from the tree")
        XCTAssertTrue(app.scrollUntilHittable(why), "reason line not reachable, frame \(why.frame)")
        shot(app, "waiting-reason-line")
        XCTAssertFalse(app.staticTexts["comebackCount"].label.hasPrefix("Lists "), "only a bug break leads with fixes")
    }

    func testDriftedBreakShowsNoReasonLine() throws {
        let app = launch("comeback/dawnwalker/drifted")
        XCTAssertTrue(app.staticTexts["comebackCount"].waitForExistence(timeout: 15))
        for l in ["You took a break because of a bug or crash.", "You were waiting for new content.", "You took a break for no particular reason."] {
            XCTAssertFalse(text(app, l).exists, "\(l) must not show for a drift")
        }
    }
}
