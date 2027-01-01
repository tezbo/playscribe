import ObjectiveC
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
        // XCUITest holds each gesture until the app is still, so every swipe landed after the opening (runs 53089603930, 53092933987).
        // EVIDENCE ONLY: with that wait switched off in the test runner, the swipe follows the tap by the time set here.
        app.terminate()
        app.launchArguments += ["-qaSlowMotion", "YES"]
        app.launch()
        _ = tile.waitForExistence(timeout: 20)
        _ = app.scrollUntilHittable(tile, limit: 5)
        let f = tile.exists ? tile.frame : .zero, tap = w.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: f.midX, dy: f.midY))
        let from = at(0.005, y), to = at(0.85, y)
        print("EVIDENCE \(way) waits off: \(Self.stopWaiting(true))")
        for (i, gap) in [0.0, 1, 2, 3].enumerated() {
            let t = Date().timeIntervalSince1970
            tap.tap()
            if gap > 0 { usleep(UInt32(gap * 1_000_000)) }
            let s = Date().timeIntervalSince1970
            from.press(forDuration: 0.01, thenDragTo: to, withVelocity: 1500, thenHoldForDuration: 0)
            let e = Date().timeIntervalSince1970
            sleep(20)
            print("EVIDENCE \(way) early\(i) gap \(gap) tap \(t) swipe \(s) to \(e) pageStillOpen=\(back.exists) tileHittable=\(tile.exists && tile.isHittable)")
            let shot = XCTAttachment(screenshot: app.screenshot()); shot.name = "\(way)-early\(i)"; shot.lifetime = .keepAlways; add(shot)
            if back.exists { back.tap(); sleep(15) }
        }
        _ = Self.stopWaiting(false)
        app.terminate()
    }

    nonisolated(unsafe) private static var saved: [(Method, IMP)] = []
    /// Replaces XCUIApplicationProcess's wait for a still app, or puts it back. Returns what it replaced.
    private static func stopWaiting(_ on: Bool) -> [String] {
        if !on { for (m, i) in saved { method_setImplementation(m, i) }; saved = []; return [] }
        guard let c = NSClassFromString("XCUIApplicationProcess") else { return ["no class"] }
        var n: UInt32 = 0, names: [String] = []
        guard let list = class_copyMethodList(c, &n) else { return ["no methods"] }
        defer { free(list) }
        for k in 0..<Int(n) {
            let m = list[k], name = NSStringFromSelector(method_getName(m))
            guard name.lowercased().contains("quiescence") else { continue }
            names.append(name + " " + String(cString: method_getTypeEncoding(m)!))
            let ret = method_copyReturnType(m); defer { free(ret) }
            guard name.hasPrefix("waitForQuiescence"), ret[0] == CChar(UInt8(ascii: "v")) else { continue }
            let block: @convention(block) (AnyObject) -> Void = { _ in }
            saved.append((m, method_setImplementation(m, imp_implementationWithBlock(block))))
        }
        return names
    }
}
