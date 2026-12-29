import XCTest

/// bug-166 (Jun, beta 5): a screen-reader pass through Limrun's element list could not find the play-status chips, the break-reason chips,
/// the Owned / Wishlist / Watching switch, the Library's Playing / Upcoming switch or the alerts card's two buttons. Lesson of 9 Dec (bug-129):
/// Limrun's and sim-use's lists drop real controls that XCUITest's accessibility tree has, so before anyone calls this a VoiceOver gap the
/// tree XCUITest reads (the same tree VoiceOver reads) must say whether each one is there, labelled, and a button the system can activate.
/// Each control: exists as an accessibility element, has a non-empty label, is enabled, and is hittable.
@MainActor
final class VoiceOverReachTests: XCTestCase {
    private func launch(_ route: String, ax5: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-qaRoute", route]
            + (ax5 ? ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"] : [])
        app.launch()
        return app
    }

    /// The first element with this label of any type; XCUITest's tree, as VoiceOver sees it.
    private func element(_ app: XCUIApplication, _ label: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", label)).firstMatch
    }

    private func assertReachable(_ app: XCUIApplication, _ labels: [String], file: StaticString = #filePath, line: UInt = #line) {
        let dump = XCTAttachment(string: app.debugDescription); dump.name = "tree"; dump.lifetime = .keepAlways; add(dump)
        for l in labels {
            let e = element(app, l)
            XCTAssertTrue(e.waitForExistence(timeout: 10), "\(l): not in the accessibility tree", file: file, line: line)
            XCTAssertFalse(e.label.isEmpty, "\(l): empty label", file: file, line: line)
            XCTAssertTrue(e.isEnabled, "\(l): not enabled", file: file, line: line)
            // A control below the fold is reached by scrolling, as a VoiceOver user's swipe does; it must come into view.
            XCTAssertTrue(app.scrollUntilHittable(e), "\(l): not hittable after scrolling, frame \(e.frame)", file: file, line: line)
        }
    }

    func testAddSheetChipsAndSwitchAreReachable() throws {
        let app = launch("add/break")
        // add/break: Type it with "Taking a break" chosen, so the play-status chips and the reason chips are both up.
        assertReachable(app, ["Owned", "Wishlist", "Watching", "Playing now", "Taking a break", "Finished",
                              "A bug or crash", "Waiting for new content", "Got stuck or found it too hard", "Just drifted off", "Something else"])
        // They are buttons with their own identifiers, not only a group.
        XCTAssertTrue(app.buttons["playchip-Playing now"].exists, "chip is a button")
        XCTAssertTrue(app.buttons["playchip-A bug or crash"].exists, "reason chip is a button")
        app.terminate()
    }

    func testAddSheetChipsAreReachableAtAX5() throws {
        let app = launch("add/break", ax5: true)
        assertReachable(app, ["Playing now", "Taking a break", "Finished"])
        app.terminate()
    }

    func testLibrarySwitchIsReachable() throws {
        let app = launch("library/playing")
        assertReachable(app, ["Playing", "Upcoming"])
        app.terminate()
    }

    func testAlertsCardButtonsAreReachable() throws {
        let app = launch("alerts")
        assertReachable(app, ["Turn on alerts", "Not now"])
        app.terminate()
    }

    /// mf-05 (#1144, Iris): the tour's alerts card, after "Got it", has its heading and both buttons on the first screen with no scroll,
    /// at standard text (pinned) and at AX5 (in the page flow, no body line).
    func testTourAlertsCardIsWholeAfterGotIt() throws {
        for ax5 in [false, true] {
            let app = launch("tour/first/dawnwalker", ax5: ax5)
            let gotIt = app.buttons["tourTipGotIt"]
            XCTAssertTrue(gotIt.waitForExistence(timeout: 15), "Got it not in the tree (ax5 \(ax5))")
            XCTAssertTrue(app.scrollUntilHittable(gotIt), "Got it not hittable (ax5 \(ax5)), frame \(gotIt.frame)")
            gotIt.tap()
            let notNow = app.buttons["tourAlertsNotNow"], turnOn = app.buttons["tourAlertsTurnOn"]
            XCTAssertTrue(notNow.waitForExistence(timeout: 10), "Not now not in the tree (ax5 \(ax5))")
            XCTAssertTrue(turnOn.exists && turnOn.isHittable, "Turn on alerts not on the first screen (ax5 \(ax5)), frame \(turnOn.frame)")
            XCTAssertTrue(notNow.isHittable, "Not now not on the first screen without a scroll (ax5 \(ax5)), frame \(notNow.frame)")
            app.terminate()
        }
    }
}
