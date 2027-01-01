import XCTest

/// EVIDENCE ONLY (s-081, never merged): Shelf on one game, from its tile, in the pose the workflow folded to. For each way of stopping
/// the pull: the cancel, a full swipe back, a hard pull down (and a drag on Tabletop's stage), then a swipe back 0.3 s into the opening,
/// three times (Apple forums 796805: the tile can vanish). The workflow reads the recording and Documents/qa-shelf.txt.
final class SwipeBackEvidenceTests: XCTestCase {
    override func setUp() { continueAfterFailure = true }

    func testHoldMidSwipe() throws {
        let pose = ProcessInfo.processInfo.environment["SWIPE_POSE"] ?? ""
        for way in ["none", "options", "blocker"] { walk(way: way, pose: pose) }
    }

    private func walk(way: String, pose: String) {
        let app = XCUIApplication()
        app.launchArguments = ["-qaRoute", "library/playing", "-qaShelfTrace", "YES", "-qaShelfPull", way, "-qaAppearance", way == "blocker" ? "dark" : "light"] + (pose.isEmpty ? [] : ["-qaPose", pose])
        app.launch()
        let tile = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'tile-'")).firstMatch
        let back = app.descendants(matching: .any)["gameBack"]
        // Closed builds its tiles only once they are scrolled to, under the front cover.
        _ = tile.waitForExistence(timeout: 20)
        _ = app.scrollUntilHittable(tile, limit: 5)
        guard tile.exists else { return XCTFail("\(way): no tile") }
        let w = app.mainWindow, y = pose == "tabletop" ? 0.75 : 0.5
        func at(_ x: Double, _ y: Double) -> XCUICoordinate { w.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y)) }
        func step(_ name: String, settle: UInt32 = 3, _ drag: () -> Void) {
            if !back.exists { tile.tap() }
            XCTAssertTrue(back.waitForExistence(timeout: 15), "\(way) \(name): the page did not open")
            sleep(settle); let t = Date().timeIntervalSince1970
            drag(); sleep(3)
            print("EVIDENCE \(way) \(name) from \(t) pageStillOpen=\(back.exists) tile=\(tile.exists ? "\(tile.frame)" : "gone")")
        }
        step("cancel") { at(0.005, y).press(forDuration: 0.1, thenDragTo: at(0.08, y), withVelocity: 250, thenHoldForDuration: 1) }
        step("pull") { at(0.3, pose == "tabletop" ? 0.6 : 0.3).press(forDuration: 0.05, thenDragTo: at(0.3, 0.95), withVelocity: 900, thenHoldForDuration: 0) }
        if pose == "tabletop" { step("stage") { at(0.4, 0.15).press(forDuration: 0.05, thenDragTo: at(0.4, 0.48), withVelocity: 900, thenHoldForDuration: 0) } }
        step("back") { at(0.005, y).press(forDuration: 0.1, thenDragTo: at(0.85, y), withVelocity: 250, thenHoldForDuration: 0.2) }
        for i in 1...3 {
            guard tile.exists, tile.isHittable else { print("EVIDENCE \(way) early\(i): tile not hittable"); break }
            tile.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            at(0.005, y).press(forDuration: 0.02, thenDragTo: at(0.8, y), withVelocity: 1500, thenHoldForDuration: 0)
            sleep(3)
            print("EVIDENCE \(way) early\(i) pageStillOpen=\(back.exists) tileHittable=\(tile.exists && tile.isHittable)")
            let shot = XCTAttachment(screenshot: app.screenshot()); shot.name = "\(way)-early\(i)"; shot.lifetime = .keepAlways; add(shot)
            if back.exists { back.tap(); sleep(2) }
        }
        app.terminate()
    }
}
