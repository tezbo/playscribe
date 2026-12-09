import XCTest

/// bug-129: the early alerts offer must give VoiceOver both of its buttons as separate items, "Turn on alerts" and "Not now", at
/// standard sizes and at AX5 (N-1). Jun's element list (beta 2) and the offera11y dump (run 48343474477) showed "Turn on alerts"
/// only at standard sizes. The accessibility tree of the offer is attached either way, so a failure names what VoiceOver sees.
final class AlertsOfferVoiceOverTests: XCTestCase {
    private func check(size: String?, name: String) {
        let app = XCUIApplication()
        app.launchArguments = ["-qaRoute", "add-game-offer"]
        if let size { app.launchArguments += ["-UIPreferredContentSizeCategoryName", size] }
        XCUIDevice.shared.orientation = .portrait
        app.launch()
        let offer = app.descendants(matching: .any)["alertsOffer"]
        let found = offer.waitForExistence(timeout: 20)
        let tree = XCTAttachment(string: found ? offer.debugDescription : app.debugDescription)
        print("alerts-offer-tree-\(name):\n\(found ? offer.debugDescription : app.debugDescription)")
        tree.name = "alerts-offer-tree-\(name)"
        tree.lifetime = .keepAlways
        add(tree)
        XCTAssertTrue(found, "\(name): the alerts offer never appeared")
        for label in ["Turn on alerts", "Not now"] {
            let button = offer.buttons[label]
            XCTAssertTrue(button.exists, "\(name): \"\(label)\" is not its own button in the offer, so VoiceOver cannot reach it")
            if button.exists { XCTAssertTrue(button.isHittable, "\(name): \"\(label)\" is not hittable") }
        }
        app.terminate()
    }

    func testBothButtonsStandard() { check(size: nil, name: "std") }

    func testBothButtonsAX5() { check(size: "UICTContentSizeCategoryAccessibilityXXXL", name: "ax5") }
}
