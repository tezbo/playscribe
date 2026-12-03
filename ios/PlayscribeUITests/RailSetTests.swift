import XCTest

/// 0.5.6 hotfix, bug-055-rail-icons-shift (Terry, 14 Nov: the icons changed between poses, and in Tabletop they were half hidden
/// and scrolled). Iris's set, the same in every pose and at every text size: Back, Notifications, Status (absent for an untracked
/// game), More. More holds Check for updates, Links, Share, and Swap sides only while the pages are side by side.
/// Every button is whole and tappable without scrolling. In Tabletop every one sits below the fold and above the tab capsule.
/// Closed runs as-is; Book and Tabletop run on the synthetic fold (-qaPose). Open runs on the Mac.
@MainActor
final class RailSetTests: XCTestCase {
    private static let ax5 = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]

    private func launch(pose: String?, ax5: Bool, route: String = "gamepage/dawnwalker", landscape: Bool = false) -> XCUIApplication {
        continueAfterFailure = true
        let app = XCUIApplication()
        // Tracked (dawnwalker) and untracked (alan-wake-2) come from the demo Library, never from what the last test saved.
        var args = ["-qaRoute", route, "-qaDemo", "YES"]
        if let pose { args += ["-qaPose", pose] }
        if ax5 { args += Self.ax5 }
        if landscape { args += ["-qaOrientation", "landscape"] }
        app.launchArguments = args
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["foldAudit"].waitForExistence(timeout: 40), "the game page did not load")
        sleep(2)
        return app
    }

    /// The fold's lower edge from the pose probe, or nil when the pose has no horizontal fold.
    private func foldBottom(_ app: XCUIApplication) -> CGFloat? {
        let probe = app.descendants(matching: .any)["poseProbe"]
        guard probe.exists, let data = probe.label.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let d = obj["division"] as? [Double], d.count == 4, d[2] > d[3] else { return nil }
        return CGFloat(d[1] + d[3])
    }

    /// The top safe-area inset and the active occlusions (camera housing) from the pose probe, in the container's coordinates,
    /// which start at the screen origin (the probe's rail frames equal XCUITest's: Back at 544,32 in Closed landscape, ec82d8c).
    private func topKeepOut(_ app: XCUIApplication) -> (top: CGFloat, occlusions: [CGRect])? {
        let probe = app.descendants(matching: .any)["poseProbe"]
        guard probe.exists, let data = probe.label.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let safe = obj["safeArea"] as? [Double], safe.count == 4 else { return nil }
        let occ = (obj["occlusions"] as? [[Double]] ?? []).filter { $0.count == 4 }.map { CGRect(x: $0[0], y: $0[1], width: $0[2], height: $0[3]) }
        return (CGFloat(safe[0]), occ)
    }

    private func check(pose: String?, ax5: Bool, tracked: Bool = true, landscape: Bool = false) {
        // Untracked = not in the library, so no Status (Iris). The game page opens with Add to library (Quinn, #442).
        let route = tracked ? "gamepage/dawnwalker" : "gamepage/alan-wake-2"
        let app = launch(pose: pose, ax5: ax5, route: route, landscape: landscape)
        // The synthetic fold (-qaPose, QAPose in Duo.swift) is meant for the inner display, where its fold sits where the real one
        // does. On the outer display (466 x 678) it is not Book or Tabletop: CI run 45392778518 put a Tabletop fold on the
        // outer display, which left the lower half ~280 pt for a rail that needs ~400 on the real fold (PoseCatalog 669 x 835,
        // fold 374-414), so More fell under the tab capsule. Say so, instead of reporting rail failures that measure nothing.
        guard onInnerDisplay(app, pose: pose, tag: ax5 ? "AX5" : "std") else { return }
        if landscape {
            // Wait for the window itself to turn, not a fixed time: at 8f45d30 the Mac's run measured Closed portrait's toolbar column
            // (38 pt items beside a tab column at x 396.5 in a 466 pt window) as if it were the landscape rail, while a hand check at
            // 328d564 found the rail right once the window had turned (44 pt buttons at x 544, tab column at 608, window 678 wide).
            XCUIDevice.shared.orientation = .landscapeLeft
            func turned() -> Bool { let f = app.windows.firstMatch.frame; return f.width > f.height }
            let deadline = Date().addingTimeInterval(15)
            while !turned() && Date() < deadline { sleep(1) }
            guard turned() else {
                XCTFail("the window did not turn to landscape within 15 s (\(app.windows.firstMatch.frame)); this run measures nothing")
                XCUIDevice.shared.orientation = .portrait
                app.terminate()
                return
            }
            sleep(2)
        }
        defer { if landscape { XCUIDevice.shared.orientation = .portrait } }
        let tag = "\(pose ?? "closed")\(landscape ? " landscape" : "") \(ax5 ? "AX5" : "std") \(tracked ? "tracked" : "untracked")"
        let window = app.windows.firstMatch.frame
        let ids = tracked ? ["gameBack", "rail.notify", "rail.status", "rail.more"] : ["gameBack", "rail.notify", "rail.more"]
        var frames: [CGRect] = []
        for id in ids {
            let all = app.descendants(matching: .any).matching(identifier: id).allElementsBoundByIndex.filter { $0.frame.width > 0 }
            XCTAssertEqual(all.count, 1, "\(tag): \(id) should be on the rail exactly once, found \(all.count)")
            guard let e = all.first else { frames.append(.null); continue }
            XCTAssertTrue(e.isHittable, "\(tag): \(id) is not tappable without scrolling")
            XCTAssertTrue(window.contains(e.frame), "\(tag): \(id) is cut by the window edge, \(e.frame)")
            frames.append(e.frame)
        }
        // Labels, in Iris's words.
        XCTAssertEqual(app.descendants(matching: .any)["gameBack"].label, "Back to Library", tag)
        XCTAssertEqual(app.descendants(matching: .any)["rail.notify"].label, "Notifications", tag)
        if tracked { XCTAssertTrue(app.descendants(matching: .any)["rail.status"].label.hasPrefix("Status: "), tag) }
        else { XCTAssertFalse(app.descendants(matching: .any)["rail.status"].exists, "\(tag): an untracked game has no Status button") }
        XCTAssertEqual(app.descendants(matching: .any)["rail.more"].label, "More", tag)

        // None of these are rail buttons in any pose: they live behind More now.
        for gone in ["swapSides", "rail.refresh"] {
            XCTAssertFalse(app.descendants(matching: .any)[gone].exists, "\(tag): \(gone) is still a rail button")
        }

        let valid = frames.filter { !$0.isNull }
        guard valid.count == ids.count else { return }
        // bug-090 (Iris, Nadia): no rail control sits in the top safe area (the status area) or under the camera housing, in any
        // pose, at any text size. 0.5 pt for the probe's half-point rounding.
        if let keep = topKeepOut(app) {
            for (id, f) in zip(ids, valid) {
                XCTAssertGreaterThanOrEqual(f.minY, keep.top - 0.5, "\(tag): \(id) \(f) intersects the top safe area (\(keep.top) pt)")
                for o in keep.occlusions {
                    XCTAssertFalse(f.insetBy(dx: 0.5, dy: 0.5).intersects(o), "\(tag): \(id) \(f) intersects the occlusion \(o)")
                }
            }
        } else {
            XCTFail("\(tag): no pose probe, so the top safe area was not measured")
        }
        if let fold = foldBottom(app) {
            // Tabletop: one column, top to bottom, all below the fold and above the tab capsule.
            XCTAssertEqual(valid, valid.sorted { $0.minY < $1.minY }, "\(tag): the rail order changed")
            for (id, f) in zip(ids, valid) { XCTAssertGreaterThanOrEqual(f.minY, fold - 0.5, "\(tag): \(id) sits above the fold") }
            let tabs = app.buttons.matching(NSPredicate(format: "label == 'Library'")).allElementsBoundByIndex
                .filter { $0.frame.minX > window.width - 80 }
            if let capsule = tabs.first?.frame {
                XCTAssertLessThanOrEqual(valid.last!.maxY, capsule.minY, "\(tag): More runs into the tab capsule")
            } else {
                // Diagnostics (CI 45116390238: "no tab capsule" in every Tabletop case): every element labelled Library, of any
                // type, with its frame, so a harness problem (wrong type or place) can be told from a missing capsule.
                let any = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Library'")).allElementsBoundByIndex
                print("RailSetTests \(tag): window \(window) fold \(fold) rail \(zip(ids, valid).map { "\($0) \($1)" }) "
                      + "Library elements \(any.map { "\($0.elementType.rawValue) \($0.frame)" })")
                XCTFail("\(tag): no tab capsule on the rail; Library elements \(any.map { "\($0.elementType.rawValue) \($0.frame)" }) in window \(window)")
            }
        } else if landscape {
            // Closed landscape (Iris, 1c5ebfc walk): a second column immediately leading of the tab column, top to bottom.
            XCTAssertEqual(valid, valid.sorted { $0.minY < $1.minY }, "\(tag): the rail order changed")
            let tabs = app.buttons.matching(NSPredicate(format: "label == 'Library'")).allElementsBoundByIndex
                .filter { $0.frame.minX > window.width / 2 }
            // Which window and tab column the limit came from, so a failure can be told from a simulator left in another pose
            // (Mac at 8f45d30 reported a 396.5 limit; a hand check at 328d564 found the tab column at 608 in a 678 pt window).
            print("RailSetTests \(tag): window \(window) tabs \(tabs.map(\.frame)) rail \(zip(ids, valid).map { "\($0) \($1)" })")
            if let tab = tabs.first?.frame {
                for (id, f) in zip(ids, valid) {
                    XCTAssertLessThanOrEqual(f.maxX, tab.minX + 0.5, "\(tag): \(id) \(f) overlaps the tab column \(tab) in window \(window)")
                    XCTAssertEqual(f.width, 44, accuracy: 0.5, "\(tag): \(id) is not a 44 pt button")
                }
            } else {
                XCTFail("\(tag): no tab column found")
            }
        } else {
            // A bar or a column (Closed's rail is a column): top to bottom, then leading to trailing on one line (Mac, 909fe8b:
            // Closed's column put Status at x 398.7 and Notifications at 399, so x alone misread the order).
            XCTAssertEqual(valid, valid.sorted { abs($0.minY - $1.minY) > 1 ? $0.minY < $1.minY : $0.minX < $1.minX },
                           "\(tag): the rail order changed")
        }
        app.terminate()
    }

    func testClosedStd() { check(pose: nil, ax5: false) }
    func testClosedAX5() { check(pose: nil, ax5: true) }
    func testBookStd() { check(pose: "book", ax5: false) }
    func testBookAX5() { check(pose: "book", ax5: true) }
    func testTabletopStd() { check(pose: "tabletop", ax5: false) }
    func testTabletopAX5() { check(pose: "tabletop", ax5: true) }
    func testTabletopUntrackedAX5() { check(pose: "tabletop", ax5: true, tracked: false) }
    func testClosedLandscapeStd() { check(pose: nil, ax5: false, landscape: true) }
    func testClosedLandscapeAX5() { check(pose: nil, ax5: true, landscape: true) }
    func testClosedLandscapeUntracked() { check(pose: nil, ax5: false, tracked: false, landscape: true) }
    func testClosedLandscapeUntrackedAX5() { check(pose: nil, ax5: true, tracked: false, landscape: true) }
    func testClosedUntracked() { check(pose: nil, ax5: false, tracked: false) }

    /// A -qaPose case measures only on the inner display. Fails (never skips) and terminates the app when the window is the outer
    /// display. CI folds open with sim-use first: expect ~951 x 669 (Book, landscape) or 669 x 951 (Tabletop, portrait).
    private func onInnerDisplay(_ app: XCUIApplication, pose: String?, tag: String) -> Bool {
        guard let pose else { return true }
        let w = app.windows.firstMatch.frame
        print("innerWindow \(pose) \(tag): \(w)")
        guard min(w.width, w.height) >= 600 else {
            XCTFail("\(pose): the synthetic fold needs the inner display; this window is \(w), the outer display, so this run measures nothing")
            app.terminate()
            return false
        }
        return true
    }

    /// D-10 survives behind More while the pages are side by side, and is listed nowhere else (Iris). One pose per test, so the
    /// Mac runs each in its matching simulator pose (-qaPose switches the app, not the simulator's fold: Mac, 729eaa5).
    private func moreLists(swapSides expected: Bool, pose: String?) {
        let app = launch(pose: pose, ax5: false)
        guard onInnerDisplay(app, pose: pose, tag: "more") else { return }
        let more = app.descendants(matching: .any)["rail.more"]
        XCTAssertTrue(more.waitForExistence(timeout: 5), "no More in \(pose ?? "closed")")
        more.tap()
        XCTAssertTrue(app.buttons["Check for updates"].waitForExistence(timeout: 5), "More did not open in \(pose ?? "closed")")
        XCTAssertEqual(app.buttons["Swap sides"].exists, expected, "Swap sides in \(pose ?? "closed")'s More")
        app.terminate()
    }

    func testMoreListsSwapSidesInBook() { moreLists(swapSides: true, pose: "book") }
    func testMoreHasNoSwapSidesInClosed() { moreLists(swapSides: false, pose: nil) }
    func testMoreHasNoSwapSidesInTabletop() { moreLists(swapSides: false, pose: "tabletop") }
}
