import XCTest

/// EVIDENCE ONLY (s-081, never merged): Shelf on one game, from its tile, in the pose the workflow folded to. For each way of stopping
/// the pull: the cancel, a full swipe back, a hard pull down (and a drag on Tabletop's stage), then a swipe back 0.3 s into the opening,
/// three times (Apple forums 796805: the tile can vanish). The workflow reads the recording and Documents/qa-shelf.txt.
final class SwipeBackEvidenceTests: XCTestCase {
    override func setUp() { continueAfterFailure = true }

    func testHoldMidSwipe() throws {
        let pose = ProcessInfo.processInfo.environment["SWIPE_POSE"] ?? ""
        for way in ["light", "dark"] { walk(way: way, pose: pose) }
    }

    private func walk(way: String, pose: String) {
        let app = XCUIApplication()
        app.launchArguments = ["-qaRoute", "library/playing", "-qaShelfTrace", "YES", "-qaAppearance", way] + (pose.isEmpty ? [] : ["-qaPose", pose])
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
        // XCUITest waits for an app to settle between gestures, which let every opening finish (run 53089603930). Gestures sent through
        // SpringBoard's coordinates don't wait for Playscribe, so these land while the page is still growing.
        let board = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let f = tile.exists ? tile.frame : .zero, size = w.frame.size
        print("EVIDENCE \(way) springboard \(board.frame) window \(w.frame) tile \(f)")
        func raw(_ x: Double, _ y: Double) -> XCUICoordinate { board.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: y)) }
        for i in 1...5 {
            guard tile.exists, tile.isHittable else { print("EVIDENCE \(way) early\(i): tile not hittable"); break }
            let tap = raw(f.midX, min(f.midY, size.height - 40)), from = raw(4, size.height * y), to = raw(size.width * 0.8, size.height * y)
            let t = Date().timeIntervalSince1970
            tap.tap()
            from.press(forDuration: 0.02, thenDragTo: to, withVelocity: 1500, thenHoldForDuration: 0)
            let t2 = Date().timeIntervalSince1970
            usleep(700_000)
            let soon = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); soon.name = "\(way)-early\(i)-soon"; soon.lifetime = .keepAlways; add(soon)
            sleep(3)
            print("EVIDENCE \(way) early\(i) tap \(t) swiped by \(t2) pageStillOpen=\(back.exists) tileHittable=\(tile.exists && tile.isHittable)")
            let shot = XCTAttachment(screenshot: app.screenshot()); shot.name = "\(way)-early\(i)"; shot.lifetime = .keepAlways; add(shot)
            if back.exists { back.tap(); sleep(2) }
        }
        app.terminate()
    }
}
