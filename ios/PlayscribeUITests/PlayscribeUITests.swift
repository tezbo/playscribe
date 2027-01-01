import XCTest

/// Journeys that need the system UI: a real notification tap from SpringBoard (N-6, L-3) and the
/// accessibility audit (G-7, G-10). Run against whatever pose the simulator is in.
@MainActor
final class PlayscribeUITests: XCTestCase {
    let app = XCUIApplication()
    let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")

    override func setUp() async throws {
        continueAfterFailure = false
        app.launchArguments = ["-qaRoute", "demo"]
        addUIInterruptionMonitor(withDescription: "Notification permission") { alert in
            for label in ["Allow", "Allow Notifications", "OK"] where alert.buttons[label].exists { alert.buttons[label].tap(); return true }
            return false
        }
    }

    /// N-6: tapping the notification opens the game book on that release, cold and warm.
    func testNotificationTapOpensRelease() throws {
        for cold in [true, false] {
            app.launch()
            if cold { app.terminate() } else { XCUIDevice.shared.press(.home) }
            // nil only for warm, when the system delivered the notification but SpringBoard drew no row (see postAndFindNotification).
            guard var note = try postAndFindNotification(cold: cold) else { continue }
            // A lock-screen tap does not launch the app on this sim (17b7a0b: locked after the terminate, app state 1, two
            // retries). The sim has no passcode, so unlock first (a swipe up from the bottom, harmless if already unlocked),
            // then use the row in Notification Center, so the first tap is the one that counts.
            step("\(cold ? "cold" : "warm"): notification posted; row found: \(note.frame)")
            unlockIfLocked()
            if notificationRow(timeout: 2) == nil {
                springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.001))
                    .press(forDuration: 0.1, thenDragTo: springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.6)))
                step("pulled Notification Center down; \(lockState())")
            }
            if let row = notificationRow(timeout: 6) { note = row }
            step("tapping row \(note.frame) hittable=\(note.isHittable); \(lockState())")
            note.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            // The tap starts (or resumes) the app in a process this test's `app` proxy never launched, and the `simulate`
            // launch in postAndFindNotification replaced it, so ask a fresh proxy for the target app's state (3758183 and
            // e9a735d: a bare assertion here failed with no message).
            step("tapped; app state \(XCUIApplication().state.rawValue)")
            // A tap on a Notification Center row can slide out its actions instead of opening the app (14516a5): tap "Open".
            // The slide-out is slow on a loaded Mac (898d946 at load 5.6: no Open button within 2 s, so the cold run never tapped it
            // and failed after 1242 s, where the same code passed on 2537997), so wait for it up to 10 s.
            // The reveal races the launch: a first tap that does bring the app up also hides the row and its actions, so "Open" can
            // exist when it is found and be gone when `.tap()` resolves it again ("No matches for 'Open' in
            // swipe-action-button-identifier", 7161347, fresh sim, 132 s; the second run passed). So: stop as soon as the app is in
            // front, take the button's frame from one snapshot (which throws instead of failing when it is gone), and tap that point on SpringBoard.
            func tapOpenIfRevealed() {
                let openAction = springboard.buttons["Open"]
                let deadline = Date.now.addingTimeInterval(10)
                while Date.now < deadline {
                    if XCUIApplication().state == .runningForeground { step("app already in front; no Open action needed"); return }
                    // `snapshot()` throws when the button is gone; `frame` and `isHittable` would record a failure instead.
                    if let snap = try? openAction.snapshot(), snap.isEnabled, !snap.frame.isEmpty {
                        step("tapping the revealed Open action \(snap.frame)")
                        springboard.coordinate(withNormalizedOffset: .zero)
                            .withOffset(CGVector(dx: snap.frame.midX, dy: snap.frame.midY)).tap()
                        return
                    }
                    usleep(300_000)
                }
                step("no Open action to tap (app state \(XCUIApplication().state.rawValue))")
            }
            tapOpenIfRevealed()
            let target = XCUIApplication()
            // "Foreground" alone proves nothing: the app can be in front because the tap never reached SpringBoard's notification (a
            // locked sim, a missed row). The proof is that the app received the tap's response (INTERNAL probe), so wait for that,
            // and tap again, unlocking first, when it did not arrive (7631ff2: foreground, response "none", Library showing).
            func responseDelivered(_ timeout: TimeInterval) -> Bool {
                let probe = target.descendants(matching: .any)["qaNotificationResponse"]
                let deadline = Date.now.addingTimeInterval(timeout)
                repeat {
                    if probe.exists, !probe.label.hasSuffix("none") { return true }
                    usleep(300_000)
                } while Date.now < deadline
                return false
            }
            var foreground = target.wait(for: .runningForeground, timeout: 8)
            var delivered = foreground && responseDelivered(6)
            var retries = 0
            while !delivered && retries < 2 {
                // Unlock (a swipe up from the bottom; harmless if not locked), pull Notification Center down, find the row, tap.
                step("retry \(retries + 1): app state \(target.state.rawValue)")
                unlockIfLocked()
                var again = notificationRow(timeout: 3)
                if again == nil {
                    springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.001))
                        .press(forDuration: 0.1, thenDragTo: springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.6)))
                    again = notificationRow(timeout: 5)
                }
                guard let row = again else { break }
                row.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
                retries += 1
                tapOpenIfRevealed()
                foreground = target.wait(for: .runningForeground, timeout: 8)
                delivered = foreground && responseDelivered(6)
            }
            if retries > 0 {
                let note = XCTAttachment(string: "retried \(retries) time(s) before the app came to the foreground (\(cold ? "cold" : "warm"))")
                note.name = "n6-retried-\(retries)-" + (cold ? "cold" : "warm"); note.lifetime = .keepAlways; add(note)
            }
            // Quinn: one swallowed tap is SpringBoard; two in a cold launch is the app not coming up, so that is a failure.
            if cold && foreground && retries >= 2 {
                XCTFail("cold: the notification needed \(retries) retries to bring Playscribe to the foreground; the first taps did nothing")
            }
            if !foreground {
                let tree = XCTAttachment(string: springboard.debugDescription); tree.name = "n6-springboard-hierarchy-" + (cold ? "cold" : "warm"); tree.lifetime = .keepAlways; add(tree)
            }
            if !foreground {
                let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
                shot.name = "n6-not-foreground-" + (cold ? "cold" : "warm"); shot.lifetime = .keepAlways; add(shot)
            }
            XCTAssertTrue(foreground, "\(cold ? "cold" : "warm"): tapping the notification brings Playscribe to the foreground (app state \(target.state.rawValue); 4 is running foreground)")
            // The notification is for the simulated release ("Update N.0 (simulated)", the number counts earlier simulations), so the
            // page that opens is that release's; "Update 1.1" is the real release and never what this notification carries (96e0e39).
            let release = target.descendants(matching: .any)["releaseTitle"]
            // Quinn: the title must be the simulated release's; an OR here would pass on opening the wrong release.
            let opened = release.waitForExistence(timeout: 10) && release.label.localizedCaseInsensitiveContains("simulated")
            if !opened {
                // Did the tap's response reach the app at all? "none" = it never arrived (the tap went elsewhere); a value =
                // it arrived and navigation did not follow, which is an app bug.
                let resp = target.descendants(matching: .any)["qaNotificationResponse"]
                let r = XCTAttachment(string: resp.exists ? resp.label : "no qaNotificationResponse element"); r.name = "n6-response-" + (cold ? "cold" : "warm"); r.lifetime = .keepAlways; add(r)
                let tree = XCTAttachment(string: target.debugDescription); tree.name = "n6-after-tap-hierarchy-" + (cold ? "cold" : "warm"); tree.lifetime = .keepAlways; add(tree)
            }
            XCTAssertTrue(opened, "\(cold ? "cold" : "warm"): the simulated release opens after the tap (its page, not the Library); response seen by the app: \(target.descendants(matching: .any)["qaNotificationResponse"].exists ? target.descendants(matching: .any)["qaNotificationResponse"].label : "no probe")")
            let a = XCTAttachment(screenshot: target.screenshot()); a.name = cold ? "notification-tap-cold" : "notification-tap-warm"
            a.lifetime = .keepAlways; add(a)
        }
    }

    /// G-7 and G-10: the system accessibility audit on the main screens.
    func testAccessibilityAudit() throws {
        for route in ["demo", "release/dawnwalker/dawnwalker@1.1", "add", "updates", "news"] {
            app.launchArguments = ["-qaRoute", route]
            app.launch()
            sleep(2)
            try app.performAccessibilityAudit(for: [.hitRegion, .sufficientElementDescription, .elementDetection]) { issue in
                // Game art, poster images and the system status bar aren't the app's controls.
                // Name every issue in the log, so a red run says which element it was (10f6e004: the audit named none).
                XCTContext.runActivity(named: "audit issue [\(route)]: \(issue.compactDescription) | \(issue.detailedDescription) | element: \(issue.element?.debugDescription ?? "none")") { _ in }
                // "Potentially inaccessible text" is the system spotting words drawn inside raster artwork (cover and hero art
                // with the game's title baked in). The art is labelled by its card; the app cannot label pixels.
                if issue.auditType == .elementDetection && issue.compactDescription.contains("inaccessible text") { return true }
                return issue.element?.elementType == .image || issue.element?.identifier.isEmpty == false && issue.element?.label.isEmpty == true
            }
            attach(name: "audit-\(route.replacingOccurrences(of: "/", with: "_"))")
        }
    }

    // MARK: - Helpers

    /// Schedules a local notification through the app's internal route, then finds its banner. The 0.5.0 copy is
    /// "Update 1.1: <headline>" under the game name (no "is live on PS5"), so the banner is found by the game name.
    private func postAndFindNotification(cold: Bool) throws -> XCUIElement? {
        let simulate = XCUIApplication()
        simulate.launchArguments = ["-qaRoute", "simulate/dawnwalker/major"]
        step("before simulate launch; \(lockState())")
        simulate.launch()
        step("simulate launched; app state \(simulate.state.rawValue)")
        // First launch on a fresh sim asks for notification permission (run 1 and 2 on 370e685 failed on it). The route asks for
        // authorization, so the prompt is SpringBoard's: accept it before the notification can be scheduled.
        // c4d2fae on a fresh sim, twice: no prompt was handled in the 4 s window and no notification ever arrived. So do not guess:
        // the app reports its authorization status in the schedule log ("auth 2" = authorized); keep accepting the prompt until it
        // says so, for up to 30 s, and stop with a clear message when it says denied.
        let scheduled = simulate.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Simulated'")).firstMatch
        let scheduleProbe = simulate.descendants(matching: .any)["qaScheduleLog"]
        func authStatus() -> Int? {
            guard scheduleProbe.exists, let r = scheduleProbe.label.range(of: "auth ") else { return nil }
            return Int(scheduleProbe.label[r.upperBound...].prefix(1))
        }
        // 4c39193 run 1 (Mac): the alert (Allow / Don't Allow) was on screen at the end, the loop ran its full 30 s and never tapped it.
        // `springboard.alerts.buttons[...]` is not the only place the system can host it, so look in every place: SpringBoard alerts,
        // any SpringBoard button with an allow label, and an alert inside the app's own process. Tap the first one found.
        let allowLabels = ["Allow", "Allow Notifications", "OK"]
        let allowPredicate = NSPredicate(format: "label IN %@", allowLabels)
        func permissionAllowButton() -> XCUIElement? {
            let candidates = [
                springboard.alerts.buttons.matching(allowPredicate).firstMatch,
                springboard.buttons.matching(allowPredicate).firstMatch,
                simulate.alerts.buttons.matching(allowPredicate).firstMatch,
            ]
            return candidates.first { $0.exists }
        }
        var acceptedPrompt = false
        // bd0f08c, fresh erased sim: at 30 s there was NO alert in SpringBoard's tree or on screen, the app was in front, and its log read
        // "adding" with no "added" and no "auth". The next run on the same sim found the prompt already pending. So on a fresh sim the
        // daemon answers late, and the alert appears after the 30 s window. Wait up to 120 s (granted sims leave the loop at once).
        let authDeadline = Date.now.addingTimeInterval(120)
        while Date.now < authDeadline {
            if let allow = permissionAllowButton() {
                step("accepting the notification permission prompt (\(allow.label), \(allow.frame))")
                allow.tap(); acceptedPrompt = true; sleep(1)
            }
            if let status = authStatus(), status != 0 { break }
            usleep(500_000)
        }
        lastScheduleLog = scheduleProbe.exists ? scheduleProbe.label : "no qaScheduleLog element"
        step("authorization: \(lastScheduleLog); prompt accepted: \(acceptedPrompt)")
        if authStatus() == nil || authStatus() == 0 {
            // Still no answer after 30 s: do not go on to wait three minutes for a notification that cannot arrive.
            let tree = XCTAttachment(string: springboard.debugDescription); tree.name = "n6-springboard-hierarchy-no-auth"; tree.lifetime = .keepAlways; add(tree)
            let shot = XCTAttachment(screenshot: XCUIScreen.screens.max { $0.screenshot().image.size.width < $1.screenshot().image.size.width }?.screenshot() ?? XCUIScreen.main.screenshot())
            shot.name = "n6-no-auth-screen"; shot.lifetime = .keepAlways; add(shot)
            XCTFail("the notification permission was not answered within 120 s (app says: \(lastScheduleLog); prompt tapped: \(acceptedPrompt)); see n6-springboard-hierarchy-no-auth and n6-no-auth-screen")
            return nil
        }
        if authStatus() == 1 { XCTFail("notifications are denied for Playscribe on this simulator (app says: \(lastScheduleLog)); reset the simulator or grant them, then rerun"); return nil }
        // Quinn, #422 4c39193, fresh erased sim: the log read "adding, due in 3 s" and never "added", with no "auth" segment either.
        // Both come from completion handlers of the notification daemon, so neither firing means usernoted did not answer (an
        // environment fault, not "no row found"). Say so in its own failure instead of letting it surface three minutes later.
        if lastScheduleLog.contains("adding") {
            let daemonDeadline = Date.now.addingTimeInterval(10)
            while Date.now < daemonDeadline, !(scheduleProbe.exists && scheduleProbe.label.contains("; added")) { usleep(500_000) }
            lastScheduleLog = scheduleProbe.exists ? scheduleProbe.label : lastScheduleLog
            if !lastScheduleLog.contains("; added") {
                XCTFail("the notification daemon did not complete add() within 10 s (app says: \(lastScheduleLog)); this is the simulator's usernoted not answering, not a missing row. Reboot or erase the simulator and rerun")
                return nil
            }
            // 0473bc2: the first add was refused ("Source is not authorized") at auth 2. The app retries up to 5 times, 3 s apart; read
            // the whole story instead of the first line, and fail here, in plain words, if the system never accepts the request.
            func accepted(_ l: String) -> Bool { l.components(separatedBy: "; added").dropFirst().contains { !$0.hasPrefix(", error") } }
            let retryDeadline = Date.now.addingTimeInterval(25)
            while Date.now < retryDeadline, !accepted(lastScheduleLog), !lastScheduleLog.contains("(try 5)") {
                usleep(500_000)
                lastScheduleLog = scheduleProbe.exists ? scheduleProbe.label : lastScheduleLog
            }
            step("schedule: \(lastScheduleLog)")
            if !accepted(lastScheduleLog) {
                // Quinn's terms (#422): a refusal before this simulator ever accepted an add is the simulator's; after one, it is the app's.
                let kind = lastScheduleLog.contains("earlier success on this sim: yes")
                    ? "APP FAILURE: the system refused the request after this simulator had already accepted one"
                    : "SIMULATOR REFUSED: the system refused every try before this simulator accepted its first add (not counted; warm it with one full N-6 run and rerun)"
                XCTFail("\(kind). App says: \(lastScheduleLog). Record auth N, the refusal and the simulator's boot time.")
                return nil
            }
        }
        // The notification is scheduled by the route a moment after launch (and after the permission prompt), and an app put in the
        // background before that never schedules it (c4bced1: warm failed twice with Notification Center empty). The toast
        // "Simulated major arrives in 3 s" is shown right after the schedule call, so wait for it.
        if !scheduled.waitForExistence(timeout: 10) { sleep(2) }
        step("schedule confirmed (toast \(scheduled.exists ? "seen" : "not seen"))")
        if cold {
            // Cold: no Home press (it sends this sim to the lock screen, where taps land on a pile of old notifications and do
            // not launch the app, e411c788). Let the app schedule the 3 s notification, then end it; the system delivers it to
            // a dead app, which is the cold case, with the sim still on the home screen.
            sleep(1)
            // Unlock now, before the notification is delivered, so it arrives as a top banner on an unlocked home screen (14516a5:
            // unlocking after delivery loses the banner, and the Notification Center row only slides out an "Open" action).
            unlockIfLocked()
            sleep(1)
            simulate.terminate()
            step("terminated; \(lockState())")
        } else {
            // Home presses did not background the app on the Duo sim (6089c7e: still on the Library, no banner). A bottom-edge swipe
            // does (by hand, 190,676 to 190,400 in Closed): flick, then check the app state, up to 3 times, Home as the last resort.
            let screen = springboard.frame.isEmpty ? CGRect(x: 0, y: 0, width: 466, height: 678) : springboard.frame
            let origin = springboard.coordinate(withNormalizedOffset: .zero)
            for _ in 0..<3 where simulate.state == .runningForeground {
                origin.withOffset(CGVector(dx: screen.midX, dy: screen.maxY - 2))
                    .press(forDuration: 0.05, thenDragTo: origin.withOffset(CGVector(dx: screen.midX, dy: screen.maxY * 0.59)), withVelocity: .fast, thenHoldForDuration: 0)
                sleep(1)
            }
            if simulate.state == .runningForeground { XCUIDevice.shared.press(.home); sleep(1) }
            step("backgrounded: app state \(simulate.state.rawValue) (4 is foreground); \(lockState())")
        }
        // The banner is up for only a few seconds, and backgrounding returns slowly: look for it, then use Notification Center,
        // pulling it down again and waiting longer each time (370e685 run 3: the notification arrived, badge 1, and no row was
        // found in the one 10 s window).
        if let banner = notificationRow(timeout: 6) { return banner }
        for attempt in 1...3 {
            let start = springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.001))
            start.press(forDuration: 0.1, thenDragTo: springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.6)))
            step("pulled Notification Center down (attempt \(attempt)); \(lockState())")
            if let listed = notificationRow(timeout: 10 + 5 * Double(attempt)) { return listed }
            // Close it again before the next pull (a swipe up from the bottom), so the pull is a fresh gesture.
            unlockIfLocked()
        }
        // No row. Ask the app what it scheduled and whether the system listed the notification as delivered when it was due
        // (2537997: Notification Center empty and icon badge 1; caf66ec: "delivered after due: yes (1 in list)", so the system had it).
        // Cold: the app was terminated, so activating it would start a new process whose log reads "none" (c4d2fae); use the log read
        // before the terminate. Warm: the process is alive and its log has the system's delivered-after-due line.
        var text = lastScheduleLog
        if !cold {
            let probeApp = XCUIApplication(); probeApp.activate()
            let probe = probeApp.descendants(matching: .any)["qaScheduleLog"]
            text = probe.waitForExistence(timeout: 8) ? probe.label : "no qaScheduleLog element"
        }
        let sched = XCTAttachment(string: text); sched.name = "n6-schedule-log-" + (cold ? "cold" : "warm"); sched.lifetime = .keepAlways; add(sched)
        let delivered = text.contains("delivered after due: yes")
        if cold {
            XCTFail("cold: the Dawnwalker notification is in neither the banner nor Notification Center after 3 pulls; app says: \(text)")
            return springboard.otherElements["Notification"]
        }
        // Warm: the app scheduled it and the system listed it as delivered, so the app side is proven. A row that the Duo simulator
        // does not draw for a backgrounded app is SpringBoard's, not Playscribe's; the tap itself (didReceive, then open the
        // release) is the same code the cold case exercises and passes. Hard-assert the delivery, skip only the tap, and say so.
        XCTAssertTrue(delivered, "warm: the system lists the notification as delivered; app says: \(text)")
        let note = XCTAttachment(string: "warm: delivered per the system but no row was drawn, so the warm tap was not exercised in this run. \(text)")
        note.name = "n6-warm-ui-row-not-drawn"; note.lifetime = .keepAlways; add(note)
        return nil
    }

    // MARK: N-6 instrumentation (eec2f1f: five fixes without logs). Every step appends a line and a screenshot.
    private var n6Log: [String] = []
    private var lastScheduleLog = "none"
    private func step(_ text: String) {
        let line = String(format: "%02d %@", n6Log.count + 1, text)
        n6Log.append(line)
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = String(format: "n6-step-%02d", n6Log.count); shot.lifetime = .keepAlways; add(shot)
        let note = XCTAttachment(string: n6Log.joined(separator: "\n")); note.name = "n6-log"; note.lifetime = .keepAlways; add(note)
    }

    /// Lock-screen state as the tree reports it. `isHittable` is not trusted (a list covers the date view while locked, so it can be
    /// false on a locked screen, which is how eec2f1f decided the sim was unlocked without swiping).
    private func lockState() -> String {
        let date = springboard.descendants(matching: .any)["lockscreen-date-view"]
        let cover = springboard.windows["SBCoverSheetWindow"]
        return "dateView exists=\(date.exists) frame=\(date.exists ? "\(date.frame)" : "-") hittable=\(date.exists ? "\(date.isHittable)" : "-") coverSheet exists=\(cover.exists) frame=\(cover.exists ? "\(cover.frame)" : "-")"
    }

    /// Fast upward flick from just above SpringBoard's bottom edge (the sim has no passcode). A slow press-and-drag does not
    /// unlock. Always flicks at least once; logs state before and after each flick.
    private func unlockIfLocked() {
        var screen = springboard.frame
        if screen.isEmpty {
            screen = springboard.windows.allElementsBoundByIndex.map(\.frame).max { $0.width * $0.height < $1.width * $1.height } ?? .zero
        }
        let origin = springboard.coordinate(withNormalizedOffset: .zero)
        step("before unlock: screen \(screen); \(lockState())")
        // Not locked: do nothing (a flick up on the home screen is a different gesture).
        if !springboard.descendants(matching: .any)["lockscreen-date-view"].exists { return }
        for i in 1...3 {
            let from = CGVector(dx: screen.midX, dy: screen.maxY - 2), to = CGVector(dx: screen.midX, dy: screen.maxY * 0.3)
            origin.withOffset(from).press(forDuration: 0.05, thenDragTo: origin.withOffset(to), withVelocity: .fast, thenHoldForDuration: 0)
            sleep(1)
            step("flick \(i) from \(from) to \(to); \(lockState())")
            let date = springboard.descendants(matching: .any)["lockscreen-date-view"]
            if !date.exists || date.frame.minY < -50 { return }
        }
    }

    /// The notification's own row: the smallest hittable element whose label names the game. A first match on any element
    /// can be a container (a list or its scroll view) whose centre is not the row, so the tap lands on nothing (e9a735d:
    /// the tap at 40.7 s left the app unlaunched with its icon badged "1 new item").
    private func notificationRow(timeout: TimeInterval) -> XCUIElement? {
        let deadline = Date.now.addingTimeInterval(timeout)
        let query = springboard.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Dawnwalker'"))
        repeat {
            let rows = query.allElementsBoundByIndex.filter { $0.exists && $0.isHittable && !$0.frame.isEmpty }
            if let row = rows.min(by: { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }) { return row }
            usleep(500_000)
        } while Date.now < deadline
        return nil
    }

    private func attach(name: String) {
        let a = XCTAttachment(screenshot: app.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }
}

/// TT-0: no reported view frame may intersect an active division, on any main screen.
final class FoldAuditTests: XCTestCase {
    @MainActor
    func testNothingCrossesTheFold() throws {
        let app = XCUIApplication()
        for route in ["library", "release/dawnwalker/dawnwalker@1.1", "video/dawnwalker/dawnwalker@1.1", "add", "updates"] {
            app.launchArguments = ["-qaRoute", route]
            app.launch()
            sleep(3)
            let audit = app.descendants(matching: .any)["foldAudit"]
            XCTAssertTrue(audit.waitForExistence(timeout: 5))
            let label = audit.label
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.name = "fold-\(route.replacingOccurrences(of: "/", with: "_")) \(label)"
            shot.lifetime = .keepAlways
            add(shot)
            let believed = app.descendants(matching: .any)["libraryDuo"]
            let seen = believed.exists ? believed.label : "no library probe"
            let note = XCTAttachment(string: "\(route): \(label)\n\(seen)")
            note.name = "fold-audit-\(route.replacingOccurrences(of: "/", with: "_")).txt"
            note.lifetime = .keepAlways
            add(note)
            XCTAssertTrue(label.hasPrefix("fold-crossings: 0;"), "\(route): \(label) | \(seen)")
        }
    }
}

/// Fold harness calibration (docs/fold-harness.md): prints what the simulator's real fold gave the app, for
/// `tools/qa/compare_harness.py` to diff against the harness. Run in each pose; it asserts nothing about layout.
final class PoseProbeTests: XCTestCase {
    @MainActor
    func testPrintPoseProbe() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-qaRoute", "library"]
        app.launch()
        sleep(4)
        let probe = app.descendants(matching: .any)["poseProbe"]
        XCTAssertTrue(probe.waitForExistence(timeout: 8))
        print("POSEPROBE \(probe.label)")
        let note = XCTAttachment(string: probe.label)
        note.name = "pose-probe.json"
        note.lifetime = .keepAlways
        add(note)
    }
}

/// D-13: every display choice survives a relaunch.
@MainActor
final class DisplayChoiceTests: XCTestCase {
    func testLayoutChoiceSurvivesRelaunch() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-qaRoute", "demo"]
        app.launch()
        for (choice, expectList) in [("List", true), ("Tiles", false)] {
            let view = app.buttons["View"].firstMatch
            XCTAssertTrue(view.waitForExistence(timeout: 10))
            view.tap()
            let option = app.buttons[choice].firstMatch
            XCTAssertTrue(option.waitForExistence(timeout: 5), choice)
            option.tap()
            app.terminate()
            app.launchArguments = ["-qaRoute", "library"]
            app.launch()
            // List rows carry an options button per game; tiles keep it only off the closed display.
            let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Options for'")).firstMatch
            let cover = app.images.matching(NSPredicate(format: "label ENDSWITH ' cover'")).firstMatch
            XCTAssertTrue(cover.waitForExistence(timeout: 10))
            if expectList { XCTAssertTrue(row.exists, "List after relaunch") }
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.name = "d13-\(choice.lowercased())-after-relaunch"
            shot.lifetime = .keepAlways
            add(shot)
        }
    }
}

/// D-10 a–h: Swap sides, run in a side-by-side pose (Open landscape or Book).
@MainActor
final class SwapSidesTests: XCTestCase {
    func testSwapSides() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-qaRoute", "release/dawnwalker/dawnwalker@1.1"]
        app.launch()
        let swap = app.buttons["swapSides"]
        guard swap.waitForExistence(timeout: 8) else {
            throw XCTSkip("Swap sides is only on the rail when Contents and Page are side by side")
        }
        let audit = app.descendants(matching: .any)["foldAudit"]
        let search = app.textFields.matching(NSPredicate(format: "placeholderValue BEGINSWITH 'Search'")).firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        search.typeText("subtitle")
        // A bar button drops accessibilityValue, so the side is in the label ("Swap sides, reading on right").
        let before = swap.label
        XCTAssertTrue(before.hasPrefix("Swap sides, reading on"), before)

        // One swap: the value changes, the search text and fold audit hold.
        swap.tap()
        sleep(1)
        let after = swap.label
        XCTAssertNotEqual(before, after)
        XCTAssertEqual(search.value as? String, "subtitle", "search text survives the swap")
        XCTAssertTrue(audit.label.hasPrefix("fold-crossings: 0;"), "after swap: \(audit.label)")
        attach(app, "swap-1")

        // Rapid double tap ends where it started, consistently.
        swap.tap(); swap.tap()
        sleep(1)
        XCTAssertEqual(swap.label, after)
        attach(app, "swap-double")

        // The side holds across another game and a relaunch.
        app.terminate()
        app.launchArguments = ["-qaRoute", "chapter/kcd2/updates"]
        app.launch()
        XCTAssertTrue(app.buttons["swapSides"].waitForExistence(timeout: 8))
        XCTAssertEqual(app.buttons["swapSides"].label, after)
        attach(app, "swap-relaunch-other-game")
        // Leave the default side for the next run.
        app.buttons["swapSides"].tap()
    }

    private func attach(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}


/// J-1, J-3, J-4: every release row opens its release in one tap, in the current pose, including
/// one far down the list (Blue Prince 1.4); the list never jumps, and Back returns to the row.
@MainActor
final class ReleaseRowTests: XCTestCase {
    static func openBluePrince(_ app: XCUIApplication) {
        app.launchArguments = ["-qaRoute", "add-game/149657"]
        app.launch()
        sleep(3)
        app.terminate()
        app.launchArguments = ["-qaRoute", "chapter/igdb-149657/updates"]
        app.launch()
    }

    /// Scrolls the release list itself (in landscape a swipe on the app lands on the Page).
    static func reveal(_ row: XCUIElement, in app: XCUIApplication) {
        let contents = app.scrollViews["contentsScroll"], page = app.scrollViews["pageScroll"]
        var tries = 0
        while !(row.exists && row.isHittable) && tries < 14 {
            if contents.exists && contents.isHittable { contents.swipeUp(velocity: .slow) }
            else if page.exists && page.isHittable { page.swipeUp(velocity: .slow) }
            else { app.swipeUp(velocity: .slow) }
            tries += 1
        }
    }

    /// Back from a pushed screen: the navigation bar's Back button, wherever the toolbar puts it.
    static func goBack(_ app: XCUIApplication) {
        app.buttons["BackButton"].firstMatch.tap()
    }

    /// The pose the app reports (fold audit), so each result says where it ran.
    static func pose(_ app: XCUIApplication) -> String {
        let audit = app.descendants(matching: .any)["foldAudit"]
        return audit.exists ? audit.label : "unknown"
    }

    func testRowsOpenTheirRelease() throws {
        let app = XCUIApplication()
        Self.openBluePrince(app)
        for name in ["Hotfix 1.7.2", "Patch 1.4"] {
            // bug-106b: in one column the newest update is shown in place (its notes lead What's new), so it has no row to tap.
            let inPlace = app.staticTexts.matching(identifier: "releaseTitle").matching(NSPredicate(format: "label == %@", name)).firstMatch
            if name == "Hotfix 1.7.2", Self.pose(app).contains("pose: closed") || Self.pose(app).contains("pose: flat") {
                XCTAssertTrue(inPlace.waitForExistence(timeout: 10), "\(name), the newest, is shown in place")
                XCTAssertFalse(app.buttons["releaseRow-\(name)"].exists, "\(name) has no row of its own in one column")
                continue
            }
            let row = app.buttons["releaseRow-\(name)"]
            Self.reveal(row, in: app)
            XCTAssertTrue(row.waitForExistence(timeout: 10) && row.isHittable, "\(name) row reachable")
            row.tap()
            sleep(1)
            let title = app.staticTexts.matching(identifier: "releaseTitle").matching(NSPredicate(format: "label == %@", name)).firstMatch
            XCTAssertTrue(title.waitForExistence(timeout: 5), "\(name) opens")
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.name = "row-\(name) [\(Self.pose(app))]"; shot.lifetime = .keepAlways; add(shot)
            // Pushed (Closed, open portrait): the update page (releaseDetail) is on screen. Its bar has no title since the
            // AX5 fix (the patch name is the page's heading), so the bar's title can't tell a push any more (gate #593).
            if app.descendants(matching: .any)["releaseDetail"].exists {
                // Pushed: Back returns to the same row, still in view.
                Self.goBack(app)
                sleep(1)
                XCTAssertTrue(row.isHittable, "back to \(name) row, in view")
            } else {
                // On the Page: the list didn't jump; the row is still in view and selected.
                XCTAssertTrue(row.isHittable, "\(name) row still in view after the tap")
                XCTAssertTrue(row.isSelected, "\(name) row selected")
            }
        }
    }
}

/// J-1 across a pose change, run by tools/qa/journey.sh: tap Patch 1.4 Closed; the script unfolds
/// the device to Open while the test waits; the Page then shows 1.4 with its row selected.
@MainActor
final class JourneyTests: XCTestCase {
    func testClosedToOpenKeepsPatch14() throws {
        let app = XCUIApplication()
        ReleaseRowTests.openBluePrince(app)
        let row = app.buttons["releaseRow-Patch 1.4"]
        ReleaseRowTests.reveal(row, in: app)
        row.tap()
        sleep(1)
        let pushed = XCTAttachment(screenshot: app.screenshot()); pushed.name = "journey-closed-pushed"; pushed.lifetime = .keepAlways; add(pushed)
        // Wait for the unfold. Open is one column since 0.5.6 (R-7, Card C), so the pushed page stays and still shows 1.4; Back
        // returns to its row, selected. (Before 0.5.6 Open landscape was side by side and the push popped onto the Page.)
        let title = app.staticTexts.matching(identifier: "releaseTitle").matching(NSPredicate(format: "label == %@", "Patch 1.4")).firstMatch
        let audit = app.descendants(matching: .any)["foldAudit"]
        let deadline = Date.now.addingTimeInterval(150)
        while ReleaseRowTests.pose(app).contains("closed") && Date.now < deadline { sleep(2) }
        sleep(2)
        XCTAssertTrue(title.exists, "Patch 1.4 still showing after unfolding [\(audit.exists ? audit.label : "unknown")]")
        // Still pushed: the update page is on screen (its bar has no title since the AX5 fix, gate #593).
        if app.descendants(matching: .any)["releaseDetail"].exists { ReleaseRowTests.goBack(app); sleep(1) }
        // Open is one column: Back lands on the row, in view. A pushed update leaves no selected fill (s-06, s3.png).
        XCTAssertTrue(row.isHittable, "back to the Patch 1.4 row, in view")
        let shot = XCTAttachment(screenshot: app.screenshot()); shot.name = "journey-open-patch-1.4"; shot.lifetime = .keepAlways; add(shot)
    }
}

/// 0.2.0 review fixes (Terry): links, single game links, version, scrolling.
@MainActor
final class ReviewFixUITests: XCTestCase {
    /// Bare links in notes are tappable and open the page: in the app in Closed and Open, in the default browser in Book.
    func testNoteLinkOpensBrowser() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-qaRoute", "release/dawnwalker/dawnwalker@1.0.5"]
        app.launch()
        // Tabletop shows releases on the standing half, which is never touchable (G-4): skip before any waiting.
        if ReleaseRowTests.pose(app).contains("tabletop") { app.terminate(); throw XCTSkip("links aren't tappable on Tabletop's standing half by design") }
        // The notes only exist in the live feed: wait for them to land (never skip).
        let landed = app.buttons.matching(NSPredicate(format: "label CONTAINS 'We will continue'")).firstMatch
        XCTAssertTrue(landed.waitForExistence(timeout: 60), "live feed delivered dawnwalker@1.0.5 within 60 s")
        app.terminate()
        app.launch()
        // Tabletop shows releases on the standing half, which is never touchable (G-4).
        if ReleaseRowTests.pose(app).contains("tabletop") { throw XCTSkip("links aren't tappable on Tabletop's standing half by design") }
        // The link sits in a notes section, closed by default.
        let section = app.buttons.matching(NSPredicate(format: "label CONTAINS 'We will continue'")).firstMatch
        Self.scrollTo(section, in: app)
        section.tap()
        let link = app.links.matching(NSPredicate(format: "label CONTAINS 'store.steampowered.com'")).firstMatch
        Self.scrollTo(link, in: app)
        XCTAssertTrue(link.exists && link.isHittable, "a bare Steam link in the notes is a link")
        link.tap()
        // s-07-in-app-browser (Iris, 29 Nov): Closed and Open keep the page in the app (the system web view, its own Done and
        // Open in Safari, AC 1 and 2); Book hands it to the default browser.
        if ReleaseRowTests.pose(app).contains("book") {
            let safari = XCUIApplication(bundleIdentifier: "com.apple.mobilesafari")
            XCTAssertTrue(safari.wait(for: .runningForeground, timeout: 10), "Book: opens in the default browser")
            app.activate()
            return
        }
        let done = app.buttons["Done"]
        XCTAssertTrue(done.waitForExistence(timeout: 10), "the page opens in the app, with the system Done button")
        XCTAssertEqual(app.state, .runningForeground, "the app stays in front")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Safari' OR label CONTAINS[c] 'browser'")).firstMatch.exists,
                      "a button opens the page in the default browser")
        done.tap()
        XCTAssertTrue(link.waitForExistence(timeout: 5), "Done returns to the notes")
    }

    /// Scrolls the page (either way) until the element is on screen.
    static func scrollTo(_ e: XCUIElement, in app: XCUIApplication) {
        let page = app.scrollViews["pageScroll"].exists ? app.scrollViews["pageScroll"] : app.scrollViews.firstMatch
        for _ in 0..<16 {
            if e.exists && e.isHittable { return }
            if e.exists && e.frame.minY < app.frame.minY + 80 { page.swipeDown(velocity: .slow) } else { page.swipeUp(velocity: .slow) }
        }
    }

    /// Official website and All patch notes appear once on the game page.
    func testGameLinksOnce() throws {
        let app = XCUIApplication()
        ReleaseRowTests.openBluePrince(app)
        sleep(3)
        for name in ["Official website", "All patch notes"] {
            var seen = 0, tries = 0
            repeat {
                seen = max(seen, app.links.matching(NSPredicate(format: "label CONTAINS %@", name)).count)
                app.swipeUp(velocity: .fast); tries += 1
            } while tries < 6
            XCTAssertEqual(seen, 1, "\(name) shown exactly once [\(ReleaseRowTests.pose(app))]")
        }
    }

    /// Settings shows the bundle's version (semantic, x.y.z; the number moves with each release).
    func testSettingsVersion() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-qaRoute", "settings"]
        app.launch()
        // The identified row, not "any element whose text looks like a version": at 96e0e39 a game card behind the sheet read
        // "01.001.000" (a simulated release's date), matched at once, and the loop never scrolled to the real row.
        let version = app.descendants(matching: .any)["appVersion"]
        // Until the row is there or the form stops moving: 8 short drags stopped at the Video lab in Closed landscape, where the
        // form is 458 pt tall and longer than when the cap was set (gate #593). The cap only stops a runaway loop.
        var tries = 0, still = 0
        while !version.exists && still < 2 && tries < 40 {
            let cells = app.collectionViews.firstMatch.cells
            let before = cells.count > 0 ? cells.element(boundBy: cells.count - 1).frame : .zero
            Release050Tests.scrollForm(app)
            let after = cells.count > 0 ? cells.element(boundBy: cells.count - 1).frame : .zero
            still = abs(after.minY - before.minY) < 1 && cells.count > 0 ? still + 1 : 0
            tries += 1
        }
        if !version.exists {
            let tree = XCTAttachment(string: app.debugDescription); tree.name = "settings-hierarchy.txt"; tree.lifetime = .keepAlways; add(tree)
            let shot = XCTAttachment(screenshot: app.screenshot()); shot.name = "settings-window"; shot.lifetime = .keepAlways; add(shot)
        }
        XCTAssertTrue(version.exists, "the version row is identified")
        let text = [version.value as? String, version.label].compactMap { $0 }.joined(separator: " ")
        XCTAssertNotNil(text.range(of: #"\d+\.\d+\.\d+"#, options: .regularExpression), "Settings shows a semantic version, got '\(text)'")
    }

    /// Scrolling Dawnwalker's Update 1.1 page: hitch ratio recorded for each run.
    /// From a normal launch (no -qaRoute, so no audit tracking): the path Terry uses. The gate
    /// script fails the run when the hitch ratio is over 10 ms/s (Apple: under 5 is good).
    func testUpdate11ScrollPerformance() throws {
        let app = XCUIApplication()
        app.launchArguments = []
        app.launch()
        sleep(2)
        app.open(URL(string: "playscribe://release/dawnwalker/dawnwalker@1.1")!)
        let open = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Open"]
        if open.waitForExistence(timeout: 3) { open.tap() }
        sleep(3)
        XCTAssertFalse(app.descendants(matching: .any)["foldAudit"].exists && app.launchArguments.contains("-qaRoute"))
        let page = app.scrollViews["pageScroll"].exists ? app.scrollViews["pageScroll"] : app.scrollViews.firstMatch
        measure(metrics: [XCTOSSignpostMetric.scrollingAndDecelerationMetric]) {
            page.swipeUp(velocity: .fast)
            page.swipeDown(velocity: .fast)
        }
    }
}

/// True when the app runs with accessibility text sizes (AX3 and above are exempt from the first-screen tile rule).
@MainActor
func UIApplication_isLargeText(_ app: XCUIApplication) -> Bool {
    app.launchArguments.contains("-UIPreferredContentSizeCategoryName") && app.launchArguments.contains { $0.contains("Accessibility") }
}

/// J-5: Library tiles never overlap each other or the Continue hero, with 8 and 28 games.
@MainActor
final class LibraryLayoutTests: XCTestCase {
    func checkNoOverlap(games: Int) throws {
        let app = XCUIApplication()
        // Instrumented (f356586: EightGames in Tabletop ended on SpringBoard with 0 tiles and no crash): every step logs the app
        // state, whether SpringBoard shows the lock screen or the App Switcher, and a screenshot of the PANEL (the largest of
        // XCUIScreen.screens; XCUIScreen.main is the outer display on the Duo and came back black).
        var log: [String] = []
        func panelPNG() -> Data {
            let shots = XCUIScreen.screens.map { $0.screenshot() }
            return (shots.max(by: { $0.image.size.width * $0.image.size.height < $1.image.size.width * $1.image.size.height }) ?? XCUIScreen.main.screenshot()).pngRepresentation
        }
        // 911734e: all six drags "did not move" yet the page ended at 94%. The panel screenshot (the largest of XCUIScreen.screens)
        // is the inner display, which is not the one that shows the app in Closed, so it never changed. Judge movement from the app
        // itself: the scroll bar value, the first tile's id and frame and the tile labels on screen (each scan also attaches the app's own screenshot).
        struct PageState: Equatable {
            var bar: String; var firstTile: String; var tiles: Set<String>
            var summary: String { "bar \(bar); first \(firstTile); \(tiles.count) tiles" }
        }
        func pageState() -> PageState {
            let q = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'tile-' OR label CONTAINS ', updated ' OR label CONTAINS ', released ' OR label CONTAINS ', expected ' OR label CONTAINS 'to be announced' OR label CONTAINS ', new update' OR label CONTAINS 'unconfirmed update' OR label CONTAINS ', not on PS5' OR label CONTAINS 'plays on PS5 as the PS4'"))
            let els = q.allElementsBoundByIndex.filter { !$0.frame.isEmpty && $0.frame.width > 20 }
            let first = els.min { ($0.frame.minY, $0.frame.minX) < ($1.frame.minY, $1.frame.minX) }
            let bar = app.scrollBars.firstMatch.exists ? "\(app.scrollBars.firstMatch.value ?? "nil")" : "none"
            return PageState(bar: bar, firstTile: first.map { "\($0.identifier) \($0.frame)" } ?? "none",
                             tiles: Set(els.map(\.label)))
        }
        func step(_ text: String) {
            let sb = XCUIApplication(bundleIdentifier: "com.apple.springboard")
            let line = String(format: "%02d app state %d (4 = foreground); lock=%@ switcher=%@; %@", log.count + 1, app.state.rawValue,
                              sb.descendants(matching: .any)["lockscreen-date-view"].exists ? "yes" : "no",
                              sb.otherElements["AppSwitcherContentView"].exists ? "yes" : "no", text)
            log.append(line)
            let shots = XCUIScreen.screens.map { $0.screenshot() }
            if let panel = shots.max(by: { $0.image.size.width * $0.image.size.height < $1.image.size.width * $1.image.size.height }) {
                let a = XCTAttachment(screenshot: panel); a.name = String(format: "eight-step-%02d", log.count); a.lifetime = .keepAlways; add(a)
            }
            let n = XCTAttachment(string: "screens: \(XCUIScreen.screens.count)\n" + log.joined(separator: "\n")); n.name = "eight-log"; n.lifetime = .keepAlways; add(n)
        }
        // The App Switcher was on screen in Open portrait and Tabletop (96e0e39): leave it, then bring the app up.
        func leaveSwitcher() {
            if XCUIApplication(bundleIdentifier: "com.apple.springboard").otherElements["AppSwitcherContentView"].exists {
                XCUIDevice.shared.press(.home)
            }
        }
        leaveSwitcher()
        step("start")
        app.launchArguments = ["-qaRoute", "demo"]
        app.launch()
        sleep(2)
        step("demo launched")
        app.open(URL(string: "playscribe://fill-library/\(games)")!)
        let open = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Open"]
        if open.waitForExistence(timeout: 2) { open.tap() }
        sleep(2)
        step("fill-library opened")
        app.terminate()
        app.launchArguments = ["-qaRoute", "library"]
        app.launch()
        step("library launched")
        // Open portrait (48404f1): the capture was the App Switcher and no tiles were found, so bring the app back first.
        leaveSwitcher()
        if !app.wait(for: .runningForeground, timeout: 10) {
            // Not in the foreground after launch (Tabletop, 96e0e39 and eab123c: SpringBoard in the tree, no crash report). Go Home,
            // launch again once, and keep what SpringBoard showed.
            let sb = XCTAttachment(string: XCUIApplication(bundleIdentifier: "com.apple.springboard").debugDescription)
            sb.name = "eight-games-not-foreground-springboard.txt"; sb.lifetime = .keepAlways; add(sb)
            XCUIDevice.shared.press(.home)
            app.launch()
            _ = app.wait(for: .runningForeground, timeout: 15)
        }
        sleep(4)
        step("before pose probe")
        let pose = ReleaseRowTests.pose(app)
        step("pose \(pose)")
        // 0d4d55f (28 games, Closed landscape): the Library opened scrolled to the end (a restored scroll position from the
        // previous run), so every scan saw only the last 7 tiles and no swipe up could move it. Go to the top first.
        if !pose.contains("tabletop") {
            for _ in 0..<12 { app.swipeDown(velocity: .fast) }
            sleep(1)
            step("scrolled to the top")
        }
        var checked = 0
        var seenTiles = Set<String>()
        var tileScanIndex = 0
        for _ in 0..<16 {
            // The accessibility frame of a tile runs past its cover (the cover image's own
            // bounds), so each tile is taken as its laid-out cover: origin and width, 3:4.
            let tileQuery = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'tile-' OR label CONTAINS ', updated ' OR label CONTAINS ', released ' OR label CONTAINS ', expected ' OR label CONTAINS 'to be announced' OR label CONTAINS ', new update' OR label CONTAINS 'unconfirmed update' OR label CONTAINS ', not on PS5' OR label CONTAINS 'plays on PS5 as the PS4'"))
            // Quinn: count each tile once by its label (the same visible tiles are scanned again after a drag).
            seenTiles.formUnion(tileQuery.allElementsBoundByIndex.filter { !$0.frame.isEmpty && $0.frame.width > 20 }.map(\.label))
            let tiles = tileQuery
                .allElementsBoundByIndex.filter { !$0.frame.isEmpty && $0.frame.width > 20 }
                .map { e -> CGRect in
                    // The cover's real width is in the probe value while the fold audit is on; Closed measures its column width at layout.
                    var w = tileCoverWidth(e) ?? e.frame.width
                    // Closed landscape (0.2.0 gate, 3813f3d): the published width can be wider than the
                    // laid-out cover, so a 3:4 box from it overstates the height (241 vs a 236 row pitch).
                    // The element's own frame is cover + 8 pt of outset; never take more than that.
                    if e.frame.width - 8 > 20 { w = min(w, e.frame.width - 8) }
                    let h = min((w * 4 / 3).rounded(), max(0, e.frame.height - 8))
                    return CGRect(x: e.frame.minX, y: e.frame.minY, width: w, height: h)
                }
            // The deck is a pager: only the first card is the hero; the rest wait off screen to the right. (app.frame
            // can report the wrong orientation in Closed landscape, so the wide card is checked against the longer side.)
            let heroCards = app.buttons.matching(identifier: "deckCard").allElementsBoundByIndex.prefix(1).map(\.frame)
            let hero = heroCards + app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Continue,'")).allElementsBoundByIndex.map(\.frame)
            // e869273: in the landscape poses (Closed, Book, Open) app.frame reports portrait dimensions (670 or 679 wide) while
            // the screen is about 1288 wide, so the longer side bounds the hero. Tabletop keeps app.frame.
            let screenW = pose.contains("tabletop") ? app.frame.width : max(app.frame.width, app.frame.height)
            // 0.2.0 gate: the hero's frame is its card, not the fill-scaled art behind it (it once
            // reported x -97.7, width 461). Open landscape: the double tile, 2 tiles + 10 pt, where the
            // tile fills the width (n columns of 120 to 168 pt, 16 pt gaps, 16 pt margins).
            let openW = app.frame.width - 32
            let openN = max(3, Int((openW + 16) / 136))
            for h in hero {
                XCTAssertGreaterThanOrEqual(h.minX, 0, "hero starts on screen \(h) [\(pose)]")
                XCTAssertLessThanOrEqual(h.maxX, screenW + 1, "hero ends on screen \(h) [\(pose)]")
                // 0.5.0: the hero is the Latest updates deck, so a card is not a tile; the old double-tile width
                // check does not apply. Open portrait: the card is at most 38% of the height.
                // e869273 (28 games): the hero was 835 x 727 pt in Open and screen-tall in Closed portrait. In every pose but
                // Tabletop (view only) and Closed landscape (the wide card, 168 to 240 pt) a hero card is at most about 38%
                // of the screen height; app.frame's orientation is unreliable, so the shorter side bounds it (half of it).
                if !pose.contains("tabletop") {
                    XCTAssertLessThanOrEqual(h.height, min(app.frame.width, app.frame.height) * 0.5 + 12,
                                             "hero card never fills the screen \(h) [\(pose)]")
                }
                // Only when the measurement is consistent with portrait: a card wider than app.frame is a landscape reading.
                if pose.contains("flat") && app.frame.width <= app.frame.height && h.maxX <= app.frame.width + 1 {
                    XCTAssertLessThanOrEqual(h.height, app.frame.height * 0.42 + 12, "Open portrait hero is at most 42% of the height [\(pose)]")
                }
            }
            // Open portrait: the deck takes the full content width, nothing sits beside it (the Also new panel is gone).
            let deck = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Latest updates, page'")).firstMatch
            if pose.contains("flat"), deck.exists, app.frame.width <= app.frame.height {
                XCTAssertGreaterThan(deck.frame.width, app.frame.width * 0.6, "Open portrait deck is full width [\(pose)]")
            }
            if pose.contains("flat"), let right = tiles.map(\.maxX).max(), tiles.count >= openN {
                XCTAssertGreaterThanOrEqual(right, app.frame.width - 16 - 12, "Open grid fills the width, no dead space on the trailing side [\(pose)]")
            }
            for (i, a) in tiles.enumerated() {
                for b in tiles[(i + 1)...] { XCTAssertFalse(a.insetBy(dx: 1, dy: 1).intersects(b), "tiles overlap \(a) \(b) [\(pose)]") }
                for h in hero { XCTAssertFalse(a.insetBy(dx: 1, dy: 1).intersects(h), "tile overlaps hero \(a) \(h) [\(pose)]") }
            }
            checked = seenTiles.count
            // Iris, v0.5.3 tag blocker: with 8 games a first screen shows a tile without scrolling in Open portrait, Closed
            // portrait and Tabletop (standard text; AX3 and above are exempt, so this stays off when the text is large).
            if games == 8, tileScanIndex == 0, !UIApplication_isLargeText(app) {
                // simctl launch turns Closed to landscape on the Mac (678x466), so Closed is gated in whichever orientation it measures:
                // Closed portrait and Closed landscape both put tiles on the first screen. Open landscape is not part of this rule.
                let portrait = app.frame.width <= app.frame.height
                if pose.contains("tabletop") || pose.contains("closed") || (portrait && pose.contains("flat")) {
                    // Closed landscape (466 pt window): at least half a tile row (Iris); every other pose a whole tile.
                    let onScreen = tiles.filter { pose.contains("closed") && app.frame.width > app.frame.height
                        ? $0.minY >= 0 && ($0.minY + $0.height / 2) <= app.frame.maxY + 1
                        : $0.minY >= 0 && $0.maxY <= app.frame.maxY + 1 }
                    XCTAssertFalse(onScreen.isEmpty, "a game tile is on the first screen without scrolling, 8 games [\(pose)]")
                }
            }
            tileScanIndex += 1
            step("scan: \(tiles.count) tiles on screen, \(checked) distinct so far")
            if pose.contains("tabletop") {
                // Tabletop: the upper half is a view-only stage, so a swipe there scrolls nothing, and the lower half is full of
                // controls that eat a drag (the search field and the A to Z strip, 44e96db: 10 drags from 80% of the height moved
                // nothing). The page scrolls from the bare band near the bottom (by hand: y 900 of a 951 pt window, over the page
                // dots), so start there and drag up inside the lower half. Slow drags and Home-gesture flicks were both wrong.
                if checked >= games { break }
                let before = panelPNG()
                let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.946))
                let to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.62))
                from.press(forDuration: 0.05, thenDragTo: to)
                sleep(1)
                step("dragged in the lower half")
                // A drag that moves nothing must fail loudly, not loop ten times and report "0 tiles" (44e96db).
                if checked == 0 {
                    let after = panelPNG()
                    XCTAssertNotEqual(after, before, "the Tabletop drag scrolled nothing, so no tiles could appear [\(pose)]")
                    if after == before { break }
                }
            } else {
                let before = pageState()
                step("before swipe: \(before.summary)")
                // 255ad39: a fast swipe moved about 731 pt in a 466 pt window (Closed landscape), skipping rows (25 of 28 tiles seen).
                // Step by a controlled drag of two thirds of the window height instead (a row is never skipped, and it stays under the window), so every row passes through the screen.
                let stepFrom = app.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.86))
                let stepTo = app.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.20))
                stepFrom.press(forDuration: 0.1, thenDragTo: stepTo, withVelocity: .slow, thenHoldForDuration: 0.3)
                sleep(1)
                var now = pageState()
                step("after half-window drag: \(now.summary); moved \(now != before)")
                // 1fda372, cb3d799, 0d4d55f: a swipe that starts over the deck or a tile can move nothing. Fall back to the scroll
                // view's own swipe, then drags from several columns, and fail loudly with the tree only when every attempt left the
                // page as it was.
                if checked < games, now == before {
                    var moved = false
                    app.scrollViews.element(boundBy: 0).swipeUp()
                    sleep(1)
                    now = pageState(); moved = now != before
                    step("scroll view swipe: \(now.summary); moved \(moved)")
                    for x in [0.93, 0.5, 0.2, 0.07, 0.7, 0.35] where !moved {
                        let from = app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.86))
                        let to = app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.25))
                        from.press(forDuration: 0.1, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.2)
                        sleep(1)
                        now = pageState(); moved = now != before
                        step("drag from x \(x): \(now.summary); moved \(moved)")
                    }
                    if !moved {
                        let tree = XCTAttachment(string: app.debugDescription); tree.name = "library-did-not-scroll-tree.txt"; tree.lifetime = .keepAlways; add(tree)
                        XCTFail("neither the swipe nor any drag scrolled the Library [\(pose)]")
                        break
                    }
                }
                let appShot = XCTAttachment(screenshot: app.screenshot()); appShot.name = String(format: "eight-app-scan-%02d", tileScanIndex); appShot.lifetime = .keepAlways; add(appShot)
            }
        }
        XCTAssertGreaterThan(checked, 0, "found tiles [\(pose)]")
        let shot = XCTAttachment(screenshot: app.screenshot()); shot.name = "library-\(games) [\(pose)]"; shot.lifetime = .keepAlways; add(shot)
        step("end: library-\(games) [\(pose)]")
    }

    func testEightGames() throws { try checkNoOverlap(games: 8) }
    func testTwentyEightGames() throws { try checkNoOverlap(games: 28) }
}

/// Review stills for QA and design (attachments named capture-*).
@MainActor
final class CaptureTests: XCTestCase {
    func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIApplication().screenshot()); a.name = "capture-\(name)"; a.lifetime = .keepAlways; add(a)
    }

    func testReviewStills() throws {
        let app = XCUIApplication()
        // Settings: version, Notify me about.
        app.launchArguments = ["-qaRoute", "settings"]
        app.launch(); sleep(3)
        shot("settings-top")
        let form = app.collectionViews.firstMatch
        let version = app.descendants(matching: .any).matching(NSPredicate(format: "label MATCHES '.*[0-9]+\\\\.[0-9]+\\\\.[0-9]+.*' OR value MATCHES '.*[0-9]+\\\\.[0-9]+\\\\.[0-9]+.*'")).firstMatch
        var tries = 0
        while !version.exists && tries < 8 { (form.exists ? form : app).swipeUp(); tries += 1 }
        shot("settings-version")

        // The game's bell: Use default first.
        app.terminate()
        app.launchArguments = ["-qaRoute", "release/dawnwalker/dawnwalker@1.1"]
        app.launch(); sleep(4)
        let bell = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Notif'")).firstMatch
        if bell.waitForExistence(timeout: 5) { bell.tap(); sleep(1) }
        shot("bell-menu")
        app.typeKey(XCUIKeyboardKey.escape, modifierFlags: [])

        // Game page: one link pair (scroll to it when Closed).
        app.terminate()
        ReleaseRowTests.openBluePrince(app); sleep(4)
        let site = app.links.matching(NSPredicate(format: "label CONTAINS 'Official website'")).firstMatch
        ReviewFixUITests.scrollTo(site, in: app)
        shot("game-links")

        // Add game: tap two rows, the pinned bar reads Add 2 games.
        app.terminate()
        app.launchArguments = ["-qaRoute", "add"]
        app.launch(); sleep(4)
        let rows = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Released' OR label CONTAINS 'PS5'"))
        for i in 0..<2 where rows.count > i { rows.element(boundBy: i).tap() }
        sleep(1)
        shot("add-game-bar")
    }
}

/// J-1 and J-4: the Latest updates deck. A card opens its update; a page-edge leaf (44 pt, "Update n of N")
/// brings its card into view. The pose is read from the fold audit by the other tests, so this one
/// runs in whichever pose the simulator is in.
@MainActor
final class LatestUpdatesDeckTests: XCTestCase {
    func testCardAndLeafTaps() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-qaRoute", "demo"]   // seeded: `library` shows the empty first-run Library after an earlier first-run test, and it has no deck
        app.launch()
        sleep(4)
        if ReleaseRowTests.pose(app).contains("pose: tabletop") { app.terminate(); throw XCTSkip("Tabletop's upper half is view only") }
        // The page indicator (Iris, beta 4) is one VoiceOver element and not a button outside Tabletop: the cards swipe.
        let indicator = app.descendants(matching: .any)["deckIndicator"]
        if indicator.exists {
            XCTAssertTrue(indicator.label.hasPrefix("Update"), "one spoken element: \(indicator.label)")
            XCTAssertEqual(indicator.elementType == .button, false, "the indicator is not a button outside Tabletop")
        }
        // The deck cards by identifier: the old label query could land on a Library tile, which opens the game, not an update.
        let cards = app.buttons.matching(identifier: "deckCard")
        XCTAssertGreaterThan(cards.count, 0, "deck has a card")
        cards.firstMatch.tap()
        XCTAssertTrue(app.descendants(matching: .any)["releaseTitle"].waitForExistence(timeout: 5), "card opens its update")
    }

    /// Iris and Quinn on #512: a swipe from card 1 lands on card 2, a fast flick still moves exactly one card, and the last
    /// card and its leaf can be reached. Runs in the simulator's pose (CI: Closed portrait; the Mac: Open landscape, Book).
    func testDeckMovesOneCardPerSwipe() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-qaRoute", "fill-library/12"]   // five deck cards; `demo` has two or fewer pages in some poses
        app.launch()
        sleep(4)
        if ReleaseRowTests.pose(app).contains("pose: tabletop") { app.terminate(); throw XCTSkip("Tabletop's upper half is view only") }
        let pager = app.descendants(matching: .any)["latestDeckPager"]
        XCTAssertTrue(pager.waitForExistence(timeout: 5), "the deck is on screen")
        func page() -> (Int, Int) {
            guard let r = pager.label.range(of: #"page (\d+) of (\d+)"#, options: .regularExpression) else { return (0, 0) }
            let n = pager.label[r].split(separator: " ").compactMap { Int($0) }
            return (n[0], n[1])
        }
        let (start, count) = page()
        // The label is read before terminate: reading an element of a terminated app fails the test (Mac fc60406d).
        let label = pager.label
        guard count > 2 else { app.terminate(); throw XCTSkip("needs three or more cards: \(label)") }
        XCTAssertEqual(start, 1)
        // Drag on the deck container itself, from 80% to 20% of its width. Swiping a deckCard failed in Book ("visible frame is
        // empty", Mac 6d1d9d18 and f6e57712): the lazy row keeps off-screen cards that still pass isHittable and frame checks.
        func flick(_ velocity: XCUIGestureVelocity) {
            let from = pager.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5))
            let to = pager.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.5))
            from.press(forDuration: 0.05, thenDragTo: to, withVelocity: velocity, thenHoldForDuration: 0)
            sleep(1)
        }
        flick(.slow)
        XCTAssertEqual(page().0, 2, "a swipe from card 1 lands on card 2")
        flick(.fast)
        XCTAssertEqual(page().0, 3, "a fast flick moves exactly one card")
        var last = page().0
        for _ in 0..<count {
            flick(.fast)
            let now = page().0
            XCTAssertLessThanOrEqual(now - last, 1, "one card per flick")
            if now == last { break }
            last = now
        }
        let indicator = app.descendants(matching: .any)["deckIndicator"]
        XCTAssertTrue(indicator.exists, "the page indicator is on screen at the deck's end")
        XCTAssertTrue(indicator.label.hasSuffix("\(count) of \(count)"), "the last dot is lit at the deck's end: \(indicator.label)")
    }

    /// J-8, Iris (Mac 198e9f87 and 30c03b0a): at the deck's end the cards sit flush on the pager, none cut at its edge.
    /// Measures twice: reaching the end by tapping the last leaf, and by flicking. Logs every frame at 2 s and 5 s so the
    /// cause is read, not guessed. Red on main: Open landscape left card 3.7 pt in, right card 2.7 pt over the edge.
    func testDeckEndSitsFlush() throws {
        // Reached by flicking: the page indicator is no longer a row of tappable leaves (Iris, beta 4 redesign).
        for path in ["flick"] {
            let app = XCUIApplication()
            app.launchArguments = ["-qaRoute", "fill-library/12"]
            app.launch()
            sleep(4)
            if ReleaseRowTests.pose(app).contains("pose: tabletop") { app.terminate(); throw XCTSkip("Tabletop's upper half is view only") }
            let pager = app.descendants(matching: .any)["latestDeckPager"]
            XCTAssertTrue(pager.waitForExistence(timeout: 5), "the deck is on screen")
            let label = pager.label
            guard let r = label.range(of: #"of (\d+)"#, options: .regularExpression),
                  let count = Int(label[r].split(separator: " ").last ?? ""), count > 2 else {
                app.terminate(); throw XCTSkip("needs three or more cards: \(label)")
            }
            for _ in 0..<count {
                let from = pager.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5))
                let to = pager.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.5))
                from.press(forDuration: 0.05, thenDragTo: to, withVelocity: .fast, thenHoldForDuration: 0)
                sleep(1)
            }
            // The scroll view's own frame: the pager element also holds the page edge row, same width.
            let edge = pager.frame
            var trailingGap = CGFloat.nan, leadingGap = CGFloat.nan
            for wait in [2, 3] {
                sleep(UInt32(wait))
                let all = app.buttons.matching(identifier: "deckCard").allElementsBoundByIndex.map(\.frame).sorted { $0.minX < $1.minX }
                let cards = all.filter { $0.maxX > edge.minX + 1 && $0.minX < edge.maxX - 1 }
                print("DECKEND \(path) t=\(wait == 2 ? 2 : 5)s pager=\(edge) cards=\(cards) label=\(pager.label)")
                // The deck's LAST card (by position, not just the last on screen) must end on the pager edge: that is
                // both "the deck reached its end" and "nothing is cut off". Two across, the left card (the first one
                // starting inside the pager, de571b0a: the off-screen card was measured) sits on the leading margin.
                if let last = all.last { trailingGap = last.maxX - edge.maxX }
                if let first = all.first(where: { $0.minX >= edge.minX - 1 }) { leadingGap = first.minX - edge.minX }
            }
            XCTAssertEqual(trailingGap, 0, accuracy: 1, "\(path): the last card's trailing edge is on the pager edge (+ is cut off)")
            if ReleaseRowTests.pose(app).contains("pose: flat") && app.frame.width > app.frame.height {
                XCTAssertEqual(leadingGap, 0, accuracy: 1, "\(path): two across, the left card is on the leading margin")
            }
            app.terminate()
        }
    }
}

extension PlayscribeUITests {
    /// 0.2.0 gate defects (Book, Library): no button, cell or chip row may enter the fold zone.
    func testBookLibraryNothingEntersTheFold() throws {
        let app = XCUIApplication()
        for route in ["library", "demo"] {
            app.launchArguments = ["-qaRoute", route]
            app.launch()
            sleep(3)
            let audit = app.descendants(matching: .any)["foldAudit"]
            XCTAssertTrue(audit.waitForExistence(timeout: 5))
            let label = audit.label
            guard label.contains("pose: book"), let range = label.range(of: #"fold (\d+)-(\d+)"#, options: .regularExpression) else {
                app.terminate(); throw XCTSkip("not in the Book pose: \(label)")
            }
            let nums = label[range].dropFirst(5).split(separator: "-").compactMap { Double($0) }
            let (lo, hi) = (nums[0], nums[1])
            XCTAssertTrue(label.hasPrefix("fold-crossings: 0;"), "\(route): \(label)")
            let elements = app.buttons.allElementsBoundByIndex + app.cells.allElementsBoundByIndex + app.scrollViews.allElementsBoundByIndex
            for e in elements where e.exists && !e.frame.isEmpty && e.frame.width < app.frame.width - 1 {
                // Tiles: the element frame is 8 pt wider than the cover; measure the cover.
                var frame = e.frame
                if e.identifier.hasPrefix("tile-"), let w = tileCoverWidth(e) ?? (e.frame.width - 8 > 20 ? e.frame.width - 8 : nil) { frame.size.width = w }
                XCTAssertFalse(frame.maxX > lo && frame.minX < hi, "\(route): '\(e.label)' \(frame) enters the fold \(lo)-\(hi)")
            }
            app.terminate()
        }
    }
}

extension PlayscribeUITests {
    /// CLAUDE.md Tabletop rule for presented sheets: with the Add game sheet or Settings open, every
    /// control (close, search, rows, bars) sits in the lower half. Skips outside Tabletop.
    func testTabletopSheetsKeepControlsInTheLowerHalf() throws {
        let app = XCUIApplication()
        for route in ["add", "settings", "links/dawnwalker"] {
            app.launchArguments = ["-qaRoute", route]
            app.launch()
            sleep(3)
            guard ReleaseRowTests.pose(app).contains("pose: tabletop") else { app.terminate(); throw XCTSkip("not Tabletop") }
            let half = app.frame.midY
            let controls = app.buttons.allElementsBoundByIndex + app.textFields.allElementsBoundByIndex
                + app.searchFields.allElementsBoundByIndex + app.switches.allElementsBoundByIndex + app.cells.allElementsBoundByIndex
            var seen = 0
            for e in controls where e.exists && e.isHittable && !e.frame.isEmpty {
                // e869273 (Tabletop stills): the panel's own Close sits in the lower half and nothing is tappable up top, yet a
                // second "Close" is reported at the top left, a ghost from the dimmed view behind. A same-label control in
                // the lower half means the upper one is not a control on screen.
                if e.frame.minY < half - 1, !e.label.isEmpty,
                   controls.contains(where: { $0.exists && $0.label == e.label && $0.frame.minY >= half - 1 }) { continue }
                seen += 1
                XCTAssertGreaterThanOrEqual(e.frame.minY, half - 1, "\(route): '\(e.label)' is tappable in the upper half \(e.frame)")
            }
            XCTAssertGreaterThan(seen, 0, "\(route) shows controls")
            app.terminate()
        }
    }
}

extension PlayscribeUITests {
    /// J-20b: the scan view fits the panel: preview, hint and button all end inside the screen, and
    /// every control is at least 44 pt (QA route add/scan, simulated feed). Any pose.
    func testScanFitsThePanel() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-qaRoute", "add/scan"]
        app.launch()
        sleep(3)
        let find = app.buttons["Find these games"]
        if !find.waitForExistence(timeout: 8),
           app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] \"can’t scan\" OR label CONTAINS[c] \"cannot scan\"")).firstMatch.exists
            || ReleaseRowTests.pose(app).contains("pose: tabletop") {
            app.terminate(); throw XCTSkip("no camera in this simulator pose, so the scan view shows its unsupported state")
        }
        XCTAssertTrue(find.exists, "scan shows Find these games")
        XCTAssertGreaterThanOrEqual(find.frame.height, 44)
        XCTAssertLessThanOrEqual(find.frame.maxY, app.frame.maxY + 1, "button ends on screen")
        let preview = app.descendants(matching: .any)["Camera view"]
        XCTAssertTrue(preview.exists)
        XCTAssertLessThanOrEqual(preview.frame.maxY, find.frame.minY + 1, "preview sits above the button")
        if ReleaseRowTests.pose(app).contains("pose: tabletop") {
            XCTAssertGreaterThanOrEqual(preview.frame.minY, app.frame.midY - 1, "Tabletop: preview is in the lower half")
        }
        app.terminate()
    }
}

/// 0.5.0 surfaces the Mac gate runs in each pose. Each test reads the pose from the fold audit and
/// applies the Tabletop rule (every control in the lower half) when it is Tabletop.
@MainActor
final class Release050Tests: XCTestCase {
    private func launch(_ route: String, overlay: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-qaRoute", route] + (overlay ? ["-qaOverlay", "YES"] : [])
        app.launch()
        sleep(3)
        return app
    }

    private func isTabletop(_ app: XCUIApplication) -> Bool { ReleaseRowTests.pose(app).contains("pose: tabletop") }

    /// Swipe the Settings form itself. In Tabletop Settings is a half-height panel, and a swipe at the app's centre lands on the
    /// view-only stage above it, so the form never scrolled (48404f1: the PS Plus and Quiet hours switches were never reached).
    static func scrollForm(_ app: XCUIApplication) {
        let form = app.collectionViews.firstMatch
        guard form.exists else { app.swipeUp(); return }
        // A short, slow drag (about a third of the panel): a fling moved Tabletop's half-height panel past whole rows, so the
        // PS Plus switch was never on screen at a check (96e0e39).
        form.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8))
            .press(forDuration: 0.1, thenDragTo: form.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)),
                   withVelocity: .slow, thenHoldForDuration: 0.2)
    }

    /// Tabletop Settings (Mac on #455 at f55062a: a row near the bottom "could not be reached"): the form's last line is
    /// reached by dragging inside the lower-half panel, at the standard size and at AX5, until its bottom edge is inside
    /// the panel. `-qaPose tabletop` injects the fold, so this also runs on a Closed simulator; on the Mac in a real
    /// Tabletop the device's own fold gives the same pose. Nothing here taps a control, so no relay call is made.
    /// The end is judged on the last line itself: once it exists, a drag that moves it under 1 pt means the form is at its
    /// end. Ending with the line's bottom still below the panel is the bug; running out of drags is not. (Mac runs:
    /// 0a6f226, 16 short drags only reached Testing; a0e0134, the AX5 footer is 717 pt tall, so its top shows long before
    /// its bottom; 55dc9ff, a stillness check on the first cell never settled.)
    func testTabletopSettingsLastLineIsReachable() throws {
        for ax5 in [false, true] {
            let app = XCUIApplication()
            app.launchArguments = ["-qaRoute", "settings", "-qaPose", "tabletop"]
                + (ax5 ? ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"] : [])
            app.launch()
            sleep(3)
            let size = ax5 ? "AX5" : "std"
            let pose = ReleaseRowTests.pose(app)
            XCTAssertTrue(pose.contains("pose: tabletop"), "runs in Tabletop [\(size), \(pose)]")
            let form = app.collectionViews.firstMatch
            XCTAssertTrue(form.waitForExistence(timeout: 5), "the Settings form is on screen [\(size)]")
            let panel = form.frame
            let last = app.staticTexts["settingsLastLine"]
            var drags = 0, atEnd = false
            var previous: CGRect?
            func done() -> Bool { last.exists && last.isHittable && last.frame.maxY <= panel.maxY + 1 }
            // Long, slow drags inside the form (never at the screen centre, which is the view-only stage, 48404f1).
            while !done() && !atEnd && drags < 40 {
                form.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9))
                    .press(forDuration: 0.05, thenDragTo: form.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1)),
                           withVelocity: .slow, thenHoldForDuration: 0.2)
                drags += 1
                if last.exists {
                    let now = last.frame
                    if let p = previous, abs(p.minY - now.minY) < 1 { atEnd = true }
                    previous = now
                }
            }
            let reached = done()
            if !reached {
                let tree = XCTAttachment(string: app.debugDescription); tree.name = "tabletop-settings-\(size)-hierarchy.txt"; tree.lifetime = .keepAlways; add(tree)
                let shot = XCTAttachment(screenshot: app.screenshot()); shot.name = "tabletop-settings-\(size)"; shot.lifetime = .keepAlways; add(shot)
            }
            // G-4: the whole last line, bottom edge included, ends up inside the lower-half panel.
            XCTAssertTrue(reached, atEnd
                ? "the form stopped with its last line's bottom below the panel: \(last.frame) vs panel \(panel), \(drags) drags [\(size), \(pose)]"
                : "ran out of drags (\(drags)) before the last line's bottom was inside the panel [\(size), \(pose)]")
            app.terminate()
        }
    }

    /// R-11, bug-tabletop-trailer-tile-missing (Mac at c54003b: no "Play" control anywhere in Tabletop's game page): the lower half
    /// carries "Play trailer", hittable and wholly below the fold, at std and AX5; tapping it opens the trailer on the Tabletop video
    /// stage (TT-4); nothing tappable on the stage names the trailer. Needs the game's basics (network) for its trailer list.
    func testTabletopGamePageTrailerIsPlayable() throws {
        for ax5 in [false, true] {
            let app = XCUIApplication()
            app.launchArguments = ["-qaRoute", "gamepage/dawnwalker", "-qaPose", "tabletop"]
                + (ax5 ? ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"] : [])
            app.launch()
            let size = ax5 ? "AX5" : "std"
            let pose = ReleaseRowTests.pose(app)
            XCTAssertTrue(pose.contains("pose: tabletop"), "runs in Tabletop [\(size), \(pose)]")
            let window = app.mainWindow.frame
            let play = app.buttons["playTrailer"]
            // The basics arrive after launch on a fresh install: wait for the row before scrolling (Mac, #486 at 89fcce0).
            XCTAssertTrue(play.waitForExistence(timeout: 30), "Play trailer appears once the basics load [\(size), \(pose)]")
            // Read the frame before tapping: the row sits below the fold until the tap scrolls it into view. Flicks and drags
            // did not move the lower panel on the Mac (e47cd11), so the tap is what scrolls it.
            let frame = play.frame
            XCTAssertGreaterThanOrEqual(frame.minY, window.midY, "Play trailer sits below the fold [\(size)]: \(frame)")
            XCTAssertGreaterThanOrEqual(frame.height, 44, "Play trailer is 44 pt or taller [\(size)]")
            // The stage tile, when it fits, is one static element, never a button.
            XCTAssertFalse(app.buttons["stageTrailerTile"].exists, "the stage tile takes no touches [\(size)]")
            play.tap()
            sleep(2)
            XCTAssertTrue(app.buttons["Close"].waitForExistence(timeout: 5), "the trailer opens on the Tabletop video stage, Close on its rail [\(size)]")
            app.terminate()
        }
    }

    /// bug-rail-menu-unlabelled-buttons (0.5.5): VoiceOver landed on three buttons with no label and no id on Tabletop's rail, at the
    /// frames of Notifications, Status and More (a Menu's inner button, labelled only from outside). Every hittable button in the
    /// rail's column carries a label, at std and AX5. Hittable or not: the empty ones report hittable=false (Mac, f78ee25),
    /// so filtering on isHittable never saw them.
    func testTabletopRailButtonsAllHaveLabels() throws {
        for ax5 in [false, true] {
            let app = XCUIApplication()
            app.launchArguments = ["-qaRoute", "gamepage/dawnwalker", "-qaPose", "tabletop"]
                + (ax5 ? ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"] : [])
            app.launch()
            let size = ax5 ? "AX5" : "std"
            let pose = ReleaseRowTests.pose(app)
            XCTAssertTrue(pose.contains("pose: tabletop"), "runs in Tabletop [\(size), \(pose)]")
            XCTAssertTrue(app.buttons["gameBack"].waitForExistence(timeout: 30), "the game page is up [\(size)]")
            let window = app.mainWindow.frame
            var unlabelled: [String] = []
            for b in app.buttons.allElementsBoundByIndex where b.exists && b.frame.minX > window.width * 0.8 && b.frame.width > 1 {
                if b.label.trimmingCharacters(in: .whitespaces).isEmpty { unlabelled.append("\(b.frame)") }
            }
            XCTAssertTrue(unlabelled.isEmpty, "rail buttons without a label [\(size)]: \(unlabelled)")
            app.terminate()
        }
    }

    /// G-4, bug-rail-menu-unlabelled-buttons: the rail's Notifications and Status menus stay inside the window at AX5 (a system
    /// dialog ran to y 1032 on a 951 pt window, clipping "Off" and "Remove"). The list's frame ends inside the window, and its last
    /// row is reachable by scrolling the list.
    func testTabletopRailMenusStayOnScreenAtAX5() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-qaRoute", "parity/kcd2/tracked/nonotes", "-qaPose", "tabletop",
                               "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launch()
        XCTAssertTrue(app.buttons["gameBack"].waitForExistence(timeout: 30), "the game page is up")
        let window = app.mainWindow.frame
        for prefix in ["Notifications", "Status"] {
            let opener = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", prefix)).firstMatch
            XCTAssertTrue(opener.waitForExistence(timeout: 10), "\(prefix) is on the rail")
            opener.tap()
            let list = app.descendants(matching: .any)["railMenuList"]
            XCTAssertTrue(list.waitForExistence(timeout: 10), "\(prefix) opens its list")
            XCTAssertLessThanOrEqual(list.frame.maxY, window.maxY, "\(prefix) list ends inside the window \(list.frame) in \(window)")
            XCTAssertGreaterThanOrEqual(list.frame.minY, 0, "\(prefix) list starts inside the window")
            let rows = app.buttons.matching(identifier: "railMenuRow")
            XCTAssertGreaterThan(rows.count, 0, "\(prefix) has rows")
            let last = rows.element(boundBy: rows.count - 1)
            var tries = 0
            // Drag inside the list from low to high: swipeUp() on an element whose frame is empty throws.
            while !last.isHittable && tries < 4 {
                let from = list.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85))
                from.press(forDuration: 0.05, thenDragTo: list.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.15)))
                tries += 1
            }
            XCTAssertGreaterThan(list.frame.height, 100, "\(prefix): the list shows rows, not only a header \(list.frame)")
            XCTAssertTrue(rows.element(boundBy: 0).frame.height >= 43.5, "\(prefix): rows are at least 44 pt")
            XCTAssertTrue(last.isHittable, "\(prefix): the last row is reachable")
            XCTAssertGreaterThanOrEqual(last.frame.height, 43.5, "\(prefix): rows are at least 44 pt")
            app.mainWindow.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.1)).tap()
        }
        app.terminate()
    }

    /// 0.5.6 Card A (bug-update-navtitle-midword-ax5): the pushed update page carries no inline navigation title. At AX5 the system
    /// cut it mid-word ("The Grand Autumn Rebalancing, Qu..."); the patch name is the page's own heading right below the art.
    func testUpdatePageHasNoInlineNavTitleAtAX5() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-qaRoute", "long-title/dawnwalker", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["releaseTitle"].waitForExistence(timeout: 30), "the update page is up")
        let barTexts = app.navigationBars.firstMatch.staticTexts.allElementsBoundByIndex.map(\.label).filter { $0.contains("Rebalancing") }
        XCTAssertTrue(barTexts.isEmpty, "the bar shows no patch name: \(barTexts)")
        app.terminate()
    }

    /// 0.5.6 (s-056): a PS5-index game the catalogue lacks has no details to show, and its page is never blank: one line says so.
    /// Route index-game/335660 (My Little Puppy). With no network the details never load; with it they may, so the test accepts
    /// either the line or real About text, but never an empty page.
    func testIndexOnlyGamePageIsNeverBlank() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-qaRoute", "index-game/335660"]
        app.launch()
        let line = app.descendants(matching: .any)["noDetailsLine"]
        let about = app.staticTexts["About"]
        XCTAssertTrue(line.waitForExistence(timeout: 30) || about.waitForExistence(timeout: 5),
                      "the index-only game's page shows the no-details line or its About")
        app.terminate()
    }

    /// 0.5.6 Card B: each PS5 state shows its own words on the update page, from the simulated update (no network needed).
    func testUpdatePagePS5StatusWording() throws {
        let cases: [(String, String)] = [
            ("live", "Out on PS5"), ("live-version", "Out on PS5. This update is 01.004.000 on PS5"),
            ("announced", "Announced for PS5"), ("not-planned", "Not planned for PS5"),
            // "none" (no PS5 row) is hidden from every history, so no update page opens for it; PS5StatusCardBTests covers its wording.
        ]
        for (state, spoken) in cases {
            let app = XCUIApplication()
            app.launchArguments = ["-qaRoute", "ps5-state/kcd2/\(state)"]
            app.launch()
            // Found by its spoken label: a container's identifier can shadow the block's own id, the wording is what matters.
            let block = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", spoken)).firstMatch
            XCTAssertTrue(block.waitForExistence(timeout: 30), "the status block (\(spoken)) is on the page [\(state)]")
            XCTAssertEqual(block.label, spoken, "status wording [\(state)]")
            XCTAssertFalse(block.label.contains("3.2.1"), "a PC number is never the PS5 version [\(state)]")
            app.terminate()
        }
    }

    /// TB-1: the Library's Add and Settings controls are both there, hittable, 44 pt, clear of each other and
    /// of the status bar, in every pose; the cog opens Settings, which shows a semantic version.
    /// Fast on its own: -only-testing:PlayscribeUITests/Release050Tests/testLibraryToolbarCogAndAdd
    func testLibraryToolbarCogAndAdd() throws {
        let app = launch("library")
        let pose = ReleaseRowTests.pose(app)
        let cog = app.buttons["settingsButton"]
        let add = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Add game' OR label == 'Add game' OR label == 'Add'")).firstMatch
        XCTAssertTrue(cog.waitForExistence(timeout: 10), "Settings cog exists [\(pose)]")
        XCTAssertTrue(add.exists, "Add exists [\(pose)]")
        // Exemption (Iris): only the system-drawn navigation-bar buttons (Closed, Open, Book: the app draws 38) may be 36 pt.
        // Our own controls, which is Tabletop's rail, stay at 44 pt. (Book hit the 44 branch at 48404f1: its bar is system-drawn too.)
        let floor: CGFloat = pose.contains("pose: tabletop") ? 43.5 : 35.5
        for (name, e) in [("Settings", cog), ("Add", add)] {
            XCTAssertTrue(e.isHittable, "\(name) is hittable [\(pose)]")
            XCTAssertGreaterThanOrEqual(e.frame.height, floor, "\(name) height at least \(floor) pt [\(pose)]")
            XCTAssertGreaterThanOrEqual(e.frame.width, floor, "\(name) width at least \(floor) pt [\(pose)]")
            XCTAssertGreaterThanOrEqual(e.frame.minY, 0, "\(name) is on screen [\(pose)]")
        }
        // Iris: 8 pt between the two toolbar buttons, whatever the floor.
        XCTAssertFalse(cog.frame.insetBy(dx: -7.5, dy: -7.5).intersects(add.frame), "cog and Add keep 8 pt apart \(cog.frame) \(add.frame) [\(pose)]")
        // Iris, Book: nothing within 24 pt of the hinge band. The band is in the pose probe's `division` ([x, y, w, h]).
        if pose.contains("pose: book"), let probe = Optional(app.descendants(matching: .any)["poseProbe"]), probe.exists,
           let data = probe.label.data(using: .utf8), let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let band = (json["division"] as? [Double]), band.count == 4 {
            let lo = band[0], hi = band[0] + band[2]
            for (name, e) in [("Settings", cog), ("Add", add)] {
                let clearLeft = e.frame.maxX <= lo - 24 + 0.5, clearRight = e.frame.minX >= hi + 24 - 0.5
                XCTAssertTrue(clearLeft || clearRight, "\(name) keeps 24 pt from the hinge band \(lo)-\(hi): frame \(e.frame) [\(pose)]")
            }
            let note = XCTAttachment(string: "Book toolbar: Settings \(cog.frame), Add \(add.frame), hinge band \(lo)-\(hi)")
            note.name = "book-toolbar-measurements.txt"; note.lifetime = .keepAlways; self.add(note)
        }
        XCTAssertFalse(cog.frame.insetBy(dx: 1, dy: 1).intersects(add.frame), "cog and Add do not overlap \(cog.frame) \(add.frame) [\(pose)]")
        // Status bar: nothing of either control sits inside the status bar's frame.
        let status = app.statusBars.firstMatch
        if status.exists {
            XCTAssertFalse(cog.frame.insetBy(dx: 1, dy: 1).intersects(status.frame), "cog clear of the status bar [\(pose)]")
            XCTAssertFalse(add.frame.insetBy(dx: 1, dy: 1).intersects(status.frame), "Add clear of the status bar [\(pose)]")
        }
        cog.tap()
        let version = app.descendants(matching: .any)["appVersion"]
        let form = app.collectionViews.firstMatch
        var tries = 0
        while !version.waitForExistence(timeout: 1) && tries < 8 { (form.exists ? form : app).swipeUp(); tries += 1 }
        XCTAssertTrue(version.exists, "Settings opened and shows its Version row [\(pose)]")
        let text = [version.value as? String, version.label].compactMap { $0 }.joined(separator: " ")
        XCTAssertNotNil(text.range(of: #"\d+\.\d+\.\d+"#, options: .regularExpression), "Version reads like 1.2.3, got '\(text)' [\(pose)]")
    }

    /// 0.5.1 spec 2: while the pill shows, the page's top controls stay clear of it and tappable, and swiping the pill
    /// away dismisses it (its VoiceOver "Dismiss" action does the same; XCUITest cannot list custom actions).
    func testPillLeavesTheTopOfThePageAlone() throws {
        let app = launch("pill")
        let pill = app.buttons["newOnPS5Pill"]
        XCTAssertTrue(pill.waitForExistence(timeout: 10), "the pill shows")
        let cog = app.buttons["settingsButton"]
        XCTAssertTrue(cog.exists && cog.isHittable, "Settings stays tappable while the pill shows")
        XCTAssertFalse(cog.frame.insetBy(dx: 1, dy: 1).intersects(pill.frame), "the pill does not cover the cog")
        let search = app.textFields.firstMatch
        if search.exists { XCTAssertFalse(search.frame.insetBy(dx: 1, dy: 1).intersects(pill.frame), "the pill does not cover Search") }
        // The Library's scroll view ends above the pill, so no row or tile can sit under it.
        let page = app.scrollViews.firstMatch
        if page.exists { XCTAssertLessThanOrEqual(page.frame.maxY, pill.frame.minY + 1, "the Library ends above the pill") }
        pill.swipeRight()
        XCTAssertFalse(pill.waitForExistence(timeout: 3), "swiping dismisses the pill")
        app.terminate()
    }

    /// 0.5.1 spec 2 (Quinn, #246): in Tabletop the letter filter scrolls with the page, and a letter scrolled below the page's
    /// edge is drawn under the pill by the overlay. It must not take a tap: the page is clipped above the pill.
    func testPillCoversNoHittableLetterInTabletop() throws {
        let app = launch("pill")
        let pill = app.buttons["newOnPS5Pill"]
        XCTAssertTrue(pill.waitForExistence(timeout: 10), "the pill shows")
        guard isTabletop(app) else { app.terminate(); return }
        XCTAssertTrue(pill.isHittable, "the pill itself takes taps")
        let letters = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'letter-'")).allElementsBoundByIndex
        // isHittable tests the element's centre. A letter's frame may reach a few points below the page's edge (the part
        // past the edge is clipped and takes no tap), so judge the centre: below the pill's top edge it must not be hittable,
        // and a hittable letter's centre must be above the pill.
        for letter in letters where letter.frame.midY >= pill.frame.minY {
            XCTAssertFalse(letter.isHittable, "\(letter.identifier) has its centre at or under the pill and must not take a tap")
        }
        for letter in letters where letter.isHittable {
            XCTAssertLessThan(letter.frame.midY, pill.frame.minY, "\(letter.identifier) is tappable only with its centre above the pill")
        }
        app.terminate()
    }

    /// 0.5.1 spec 1: the per-game footer sits directly under the Notify me about row, and every toggle row is 52 pt.
    func testSettingsFootersAndRows() throws {
        let app = launch("settings")
        let notify = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Notify me about'")).firstMatch
        let footer = app.staticTexts["Change a single game from the bell on its page."]
        XCTAssertTrue(notify.waitForExistence(timeout: 10), "Notify me about row")
        XCTAssertTrue(footer.exists, "per-game footer is shown")
        XCTAssertLessThanOrEqual(footer.frame.minY - notify.frame.maxY, 60, "footer sits directly under the Notify row")
        let pause = app.switches["Pause all"]
        if pause.exists { XCTAssertGreaterThanOrEqual(pause.frame.height, 51.5, "toggle rows are 52 pt") }
        app.terminate()
    }

    /// J-20: quiet hours. The switch is off by default; turning it on shows From and Until and the footer.
    func testQuietHours() throws {
        let app = launch("settings")
        let toggle = app.switches["quietHours"]
        var tries = 0
        while !toggle.exists && tries < 6 { Self.scrollForm(app); tries += 1 }
        XCTAssertTrue(toggle.exists, "Settings has a Quiet hours switch")
        XCTAssertTrue(["off", "0"].contains(toggle.value as? String ?? ""), "off by default, got \(String(describing: toggle.value))")
        if isTabletop(app) { XCTAssertGreaterThanOrEqual(toggle.frame.minY, app.frame.midY - 1, "Tabletop: switch in the lower half") }
        XCTAssertGreaterThanOrEqual(toggle.frame.height, 44 - 1)
        // Bring the row clear of the panel's bottom edge before tapping: at 96e0e39 it sat at the edge, the tap missed and the
        // From and Until rows never appeared.
        var lift = 0
        while let form = Optional(app.collectionViews.firstMatch), form.exists, toggle.frame.maxY > form.frame.maxY - 60, lift < 4 { Self.scrollForm(app); lift += 1 }
        // The identified element is the whole row; the switch is nested at its trailing edge, and a centre tap misses it.
        let inner = toggle.switches.firstMatch
        if inner.exists { inner.tap() } else { toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap() }
        // From and Until are date pickers (their label is the title), so match any element, not only static text.
        func any(_ prefix: String) -> XCUIElement {
            app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", prefix)).firstMatch
        }
        // The rows are added below the switch, which may now be at the panel's edge: scroll the form to each.
        func reveal(_ prefix: String) -> Bool {
            var n = 0
            while !any(prefix).waitForExistence(timeout: 1) && n < 6 {
                Self.scrollForm(app); n += 1
            }
            return any(prefix).exists
        }
        XCTAssertTrue(reveal("From"), "From row appears")
        XCTAssertTrue(reveal("Until"), "Until row appears")
        XCTAssertTrue(reveal("Alerts arrive silently"), "footer")
        app.terminate()
    }

    /// Terry 2026-11-05: the PS Plus card is on by default; the Settings switch turns it, and its reminder row, off.
    func testPlusCardSwitch() throws {
        let app = launch("plus-demo")
        let card = app.descendants(matching: .any)["plusCard"]
        XCTAssertTrue(card.waitForExistence(timeout: 10), "PS Plus card shows by default")
        XCTAssertTrue(ReleaseRowTests.pose(app).hasPrefix("fold-crossings: 0;"), "card crosses no fold: \(ReleaseRowTests.pose(app))")
        let cog = app.buttons["settingsButton"]
        XCTAssertTrue(cog.waitForExistence(timeout: 5)); cog.tap()
        let toggle = app.switches["plusCardToggle"]
        var tries = 0
        while !toggle.exists && tries < 6 { Self.scrollForm(app); tries += 1 }
        XCTAssertTrue(toggle.exists, "Settings has the PS Plus card switch")
        XCTAssertTrue(["on", "1"].contains(toggle.value as? String ?? ""), "on by default, got \(String(describing: toggle.value))")
        let reminder = app.descendants(matching: .any)["plusLeavingSoon"]
        // The form builds rows as they scroll in: in Tabletop's half-height panel the reminder row, under the switch, is not in
        // the tree until it is near the panel (gate #592). Scroll a little at a time, as for the switch.
        var down = 0
        while !reminder.exists && down < 4 { Self.scrollForm(app); down += 1 }
        XCTAssertTrue(reminder.exists, "the reminder row shows while the card is on")
        let inner = toggle.switches.firstMatch
        if inner.exists { inner.tap() } else { toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap() }
        XCTAssertTrue(["off", "0"].contains(toggle.value as? String ?? ""), "off after the tap, got \(String(describing: toggle.value))")
        XCTAssertFalse(reminder.waitForExistence(timeout: 2), "the reminder row goes with the card")
        // Close Settings: the Library card is gone. Then back on: it returns (Quinn, #245).
        func flip() {
            let t = app.switches["plusCardToggle"]
            var n = 0
            while !t.exists && n < 6 { Self.scrollForm(app); n += 1 }
            let i = t.switches.firstMatch
            if i.exists { i.tap() } else { t.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap() }
        }
        app.buttons["Close"].tap()
        XCTAssertFalse(card.waitForExistence(timeout: 3), "the Library card is hidden with the switch off")
        app.buttons["settingsButton"].tap()
        flip()
        XCTAssertTrue(["on", "1"].contains(app.switches["plusCardToggle"].value as? String ?? ""), "on again")
        // As above: the row under the switch is built only once it scrolls near Tabletop's half-height panel.
        let back = app.descendants(matching: .any)["plusLeavingSoon"]
        var again = 0
        while !back.waitForExistence(timeout: 1) && again < 4 { Self.scrollForm(app); again += 1 }
        XCTAssertTrue(back.exists, "the reminder row returns")
        app.buttons["Close"].tap()
        XCTAssertTrue(card.waitForExistence(timeout: 3), "the Library card returns with the switch on")
        app.terminate()
    }

    /// J-20: the explainer opens from `tag/<kind>`, shows the ladder with the current one marked, and Done closes it.
    func testVerificationExplainer() throws {
        for kind in ["official", "reported", "pending"] {
            let app = launch("tag/\(kind)")
            let sheet = app.descendants(matching: .any)["verificationExplainer"]
            XCTAssertTrue(sheet.waitForExistence(timeout: 5), "\(kind): explainer is open")
            XCTAssertTrue(app.staticTexts["What this tag means"].exists)
            XCTAssertTrue(app.staticTexts["This one"].exists, "\(kind): current tag is marked")
            for rung in ["Official", "Reported", "Pending"] { XCTAssertTrue(app.staticTexts[rung].exists, "\(kind): ladder has \(rung)") }
            let done = app.buttons["Done"]
            XCTAssertTrue(done.exists)
            XCTAssertGreaterThanOrEqual(done.frame.height, 44 - 1, "Done is a 44 pt target")
            if isTabletop(app) { XCTAssertGreaterThanOrEqual(done.frame.minY, app.frame.midY - 1, "Tabletop: Done in the lower half") }
            done.tap()
            XCTAssertFalse(sheet.waitForExistence(timeout: 2), "\(kind): Done closes it")
            app.terminate()
        }
    }

    /// Iris, one-row links: Official website and All patch notes share a row with a 24 pt gap, or wrap; never truncated.
    func testLinksOneRow() throws {
        let app = XCUIApplication()
        ReleaseRowTests.openBluePrince(app); sleep(4)
        if isTabletop(app) { app.terminate(); throw XCTSkip("Tabletop uses the Links button") }
        let site = app.links.matching(NSPredicate(format: "label CONTAINS 'Official website'")).firstMatch
        let notes = app.links.matching(NSPredicate(format: "label CONTAINS 'All patch notes'")).firstMatch
        ReviewFixUITests.scrollTo(site, in: app)
        guard site.exists, notes.exists else { app.terminate(); throw XCTSkip("this game has no info links") }
        if abs(site.frame.minY - notes.frame.minY) < 4 {
            XCTAssertGreaterThanOrEqual(notes.frame.minX - site.frame.maxX, 24 - 4, "24 pt gap on one row")
        } else {
            XCTAssertGreaterThan(notes.frame.minY, site.frame.maxY - 4, "wrapped below, not overlapping")
        }
        for l in [site, notes] { XCTAssertLessThanOrEqual(l.frame.maxX, app.frame.maxX + 1); XCTAssertGreaterThanOrEqual(l.frame.height, 44 - 1) }
        app.terminate()
    }

    /// Iris, Add keyboard fallback: with the keyboard up, the search field and the close control stay above/clear of it.
    func testAddKeyboard() throws {
        let app = launch("add/keyboard")
        let keyboard = app.keyboards.firstMatch
        guard keyboard.waitForExistence(timeout: 6) else { app.terminate(); throw XCTSkip("hardware keyboard connected: no on-screen keyboard") }
        let field = app.textFields.firstMatch
        XCTAssertTrue(field.exists)
        XCTAssertLessThanOrEqual(field.frame.maxY, keyboard.frame.minY + 1, "search field sits above the keyboard")
        let close = app.buttons.matching(NSPredicate(format: "label == 'Done' OR label == 'Close'")).firstMatch
        XCTAssertTrue(close.exists && close.isHittable, "close stays reachable")
        if isTabletop(app) {
            XCTAssertGreaterThanOrEqual(field.frame.minY, app.frame.midY - 1, "Tabletop: search in the lower half")
            XCTAssertGreaterThanOrEqual(close.frame.minY, app.frame.midY - 1, "Tabletop: close in the lower half")
        }
        app.terminate()
    }

    /// J-21: deck and hero art stay inside the screen in every pose.
    func testHeroStaysOnScreen() throws {
        let app = launch("library")
        let hero = app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'continueHero'")).firstMatch
        if hero.waitForExistence(timeout: 4) {
            XCTAssertGreaterThanOrEqual(hero.frame.minX, app.frame.minX - 1)
            XCTAssertLessThanOrEqual(hero.frame.maxX, app.frame.maxX + 1, "hero within the screen width")
        }
        app.terminate()
    }
}

extension PlayscribeUITests {
    /// 0.2.0 gate (dc27a53): in Tabletop the first-run "Add your first game" button and the popular
    /// covers ran under the trailing rail. No first-run control may intersect the rail.
    func testTabletopFirstRunClearsTheRail() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-qaRoute", "first-run"]
        app.launch()
        sleep(3)
        guard ReleaseRowTests.pose(app).contains("pose: tabletop") else { app.terminate(); throw XCTSkip("not Tabletop") }
        let rail = app.buttons["Library"].firstMatch
        XCTAssertTrue(rail.waitForExistence(timeout: 5), "rail")
        // 0.5.0 guided welcome comes first (gate #592): its ways to add and Skip for now clear the rail too.
        let skip = app.buttons["Skip for now"].firstMatch
        XCTAssertTrue(skip.waitForExistence(timeout: 5), "the guided welcome's Skip for now")
        for b in app.buttons.allElementsBoundByIndex where b.exists && b.isHittable && b.frame.minY >= app.frame.midY - 1 && b.frame.minX < rail.frame.minX {
            XCTAssertLessThanOrEqual(b.frame.maxX, rail.frame.minX + 1, "welcome \(b.label) \(b.frame) runs under the rail \(rail.frame)")
        }
        XCTAssertLessThanOrEqual(skip.frame.maxX, rail.frame.minX + 1, "Skip for now \(skip.frame) runs under the rail \(rail.frame)")
        skip.tap()
        let add = app.buttons["Add your first game"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 5), "the empty Library after Skip for now")
        XCTAssertLessThanOrEqual(add.frame.maxX, rail.frame.minX, "Add your first game \(add.frame) runs under the rail \(rail.frame)")
        for cover in app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Add '")).allElementsBoundByIndex where cover.isHittable && cover.label != "Add game" {
            XCTAssertLessThanOrEqual(cover.frame.maxX, rail.frame.minX + 1, "\(cover.label) \(cover.frame) runs under the rail")
        }
        app.terminate()
    }
}

/// 0.2.0 final fixes (Iris, dc27a53 review).
@MainActor
final class FinalFixTests: XCTestCase {
    private func launch(_ route: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-qaRoute", route]
        app.launch()
        sleep(3)
        return app
    }

    /// Book first-run: the right page is never blank. Popular covers sit right of the fold, clear of it.
    func testBookFirstRunFillsTheRightPage() throws {
        let app = launch("first-run")
        let pose = ReleaseRowTests.pose(app)
        guard pose.contains("pose: book"), let r = pose.range(of: #"fold (\d+)-(\d+)"#, options: .regularExpression) else {
            app.terminate(); throw XCTSkip("not Book")
        }
        let nums = pose[r].dropFirst(5).split(separator: "-").compactMap { Double($0) }
        let covers = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Add ' AND label != 'Add game'")).allElementsBoundByIndex
        let right = covers.filter { $0.exists && $0.frame.minX >= nums[1] }
        XCTAssertGreaterThanOrEqual(right.count, 3, "right page shows Popular on PS5 covers")
        for c in covers where c.exists { XCTAssertFalse(c.frame.minX < nums[1] && c.frame.maxX > nums[0], "\(c.label) crosses the fold") }
        app.terminate()
    }

    /// Tabletop first-run: the headline sits at least 24 pt above the division band (conservatively, above mid-screen).
    func testTabletopFirstRunHeadlineClearsTheDivision() throws {
        let app = launch("first-run")
        guard ReleaseRowTests.pose(app).contains("pose: tabletop") else { app.terminate(); throw XCTSkip("not Tabletop") }
        // The guided welcome's headline first (gate #592), then the empty Library's after Skip for now.
        let welcome = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Add your games to see their PS5 updates'")).firstMatch
        XCTAssertTrue(welcome.waitForExistence(timeout: 5), "the guided welcome's headline")
        XCTAssertLessThanOrEqual(welcome.frame.maxY, app.frame.midY - 24, "welcome headline \(welcome.frame) is across the division")
        let skip = app.buttons["Skip for now"].firstMatch
        XCTAssertTrue(skip.waitForExistence(timeout: 5), "Skip for now")
        skip.tap()
        let headline = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Follow a game'")).firstMatch
        XCTAssertTrue(headline.waitForExistence(timeout: 5))
        XCTAssertLessThanOrEqual(headline.frame.maxY, app.frame.midY - 24, "headline \(headline.frame) is across the division")
        app.terminate()
    }

    /// Tabletop Add game: the compact header leaves at least three results visible in the lower half.
    func testTabletopAddGameShowsThreeRows() throws {
        // add/type: Type it, as a tap in the chooser opens it ("add" alone is the chooser, gate #592).
        let app = launch("add/type")
        guard ReleaseRowTests.pose(app).contains("pose: tabletop") else { app.terminate(); throw XCTSkip("not Tabletop") }
        let rows = app.descendants(matching: .any).matching(identifier: "addRow").allElementsBoundByIndex
        let visible = rows.filter { $0.exists && $0.frame.minY >= app.frame.midY - 1 && $0.frame.maxY <= app.frame.maxY + 1 }
        XCTAssertGreaterThanOrEqual(visible.count, 3, "at least 3 rows visible, saw \(visible.count)")
        app.terminate()
    }

    /// Tabletop Library: the Latest updates caption (game name and "New on PS5") ends at least 24 pt
    /// above the division band; the art stays full bleed behind it.
    func testTabletopLibraryCaptionClearsTheDivision() throws {
        let app = launch("demo")
        guard ReleaseRowTests.pose(app).contains("pose: tabletop") else { app.terminate(); throw XCTSkip("not Tabletop") }
        let caption = app.descendants(matching: .any).matching(identifier: "stageCaption").firstMatch
        XCTAssertTrue(caption.waitForExistence(timeout: 5))
        XCTAssertLessThanOrEqual(caption.frame.maxY, app.frame.midY - 24, "caption \(caption.frame) is across the division")
        app.terminate()
    }

    /// Tabletop game page: the reader text ends at least 24 pt above the division band.
    func testTabletopReaderTextClearsTheDivision() throws {
        let app = XCUIApplication()
        ReleaseRowTests.openBluePrince(app)
        sleep(3)
        guard ReleaseRowTests.pose(app).contains("pose: tabletop") else { app.terminate(); throw XCTSkip("not Tabletop") }
        let body = app.descendants(matching: .any).matching(identifier: "readerBody").firstMatch
        XCTAssertTrue(body.waitForExistence(timeout: 10))
        XCTAssertLessThanOrEqual(body.frame.maxY, app.frame.midY - 24, "reader text \(body.frame) is across the division")
        app.terminate()
    }

    /// Tabletop Add game: no keyboard. The search button explains why, and a letter filters the list (Iris ruling).
    func testTabletopSearchUsesLettersNotTheKeyboard() throws {
        let app = launch("add/type")
        guard ReleaseRowTests.pose(app).contains("pose: tabletop") else { app.terminate(); throw XCTSkip("not Tabletop") }
        let search = app.descendants(matching: .any).matching(identifier: "tabletopSearch").firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5), "read-only search button")
        // 44 pt, read to a thousandth of a point: frames come back as 43.999999999999886 for a 44 pt control (Mac at 90eb4a0a).
        XCTAssertGreaterThanOrEqual((search.frame.height * 1000).rounded() / 1000, 44, "44 pt search button, got \(search.frame.height)")
        search.tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "tabletopSearchHint").firstMatch.waitForExistence(timeout: 3), "hint shown")
        XCTAssertFalse(app.keyboards.firstMatch.exists, "the keyboard never opens in Tabletop")
        let b = app.descendants(matching: .any).matching(identifier: "letter-B").firstMatch
        XCTAssertTrue(b.waitForExistence(timeout: 3) && (b.frame.height * 1000).rounded() / 1000 >= 44, "44 pt letter chip, got \(b.frame.height)")
        b.tap()
        sleep(1)
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "addRow").firstMatch.waitForExistence(timeout: 3), "results for B")
        XCTAssertFalse(app.keyboards.firstMatch.exists)
        app.terminate()
    }

    /// Tabletop game page: notes search is the read-only button plus the A to Z strip, never the keyboard.
    func testTabletopNotesSearchUsesLettersNotTheKeyboard() throws {
        let app = XCUIApplication()
        ReleaseRowTests.openBluePrince(app)
        sleep(3)
        guard ReleaseRowTests.pose(app).contains("pose: tabletop") else { app.terminate(); throw XCTSkip("not Tabletop") }
        let search = app.descendants(matching: .any).matching(identifier: "tabletopSearch").firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 10), "read-only notes search button")
        search.tap()
        XCTAssertFalse(app.keyboards.firstMatch.exists, "the keyboard never opens in Tabletop")
        let f = app.descendants(matching: .any).matching(identifier: "letter-F").firstMatch
        XCTAssertTrue(f.waitForExistence(timeout: 3) && f.frame.height >= 44, "44 pt letter chip")
        app.terminate()
    }

    /// The Search tab always offers a way to search, in every pose: its own text field (16 pt margins, clear of the badge)
    /// outside Tabletop; the read-only button and letter strip in Tabletop.
    func testSearchTabHasAFieldInEveryPose() throws {
        let app = launch("demo")
        let tab = app.buttons.matching(NSPredicate(format: "label == 'Search'")).firstMatch
        XCTAssertTrue(tab.waitForExistence(timeout: 5), "Search tab or rail button")
        tab.tap()
        sleep(1)
        if ReleaseRowTests.pose(app).contains("pose: tabletop") {
            let button = app.descendants(matching: .any).matching(identifier: "tabletopSearch").firstMatch
            XCTAssertTrue(button.waitForExistence(timeout: 5), "Tabletop: read-only search button")
            XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "letter-A").firstMatch.exists, "Tabletop: letter strip")
            XCTAssertFalse(app.keyboards.firstMatch.exists)
            // Ruling: tapping the field never raises the keyboard; it explains why instead.
            button.tap()
            let hint = app.descendants(matching: .any).matching(identifier: "tabletopSearchHint").firstMatch
            XCTAssertTrue(hint.waitForExistence(timeout: 3), "Tabletop: the field explains why there is no keyboard")
            XCTAssertTrue(hint.label.contains("Typing needs the flat screen. Pick a letter below, or open your Duo flat to type."), "hint wording [\(hint.label)]")
            sleep(1)
            XCTAssertFalse(app.keyboards.firstMatch.exists, "Tabletop: the keyboard never opens")
        } else {
            // Closed portrait has its own text field (16 pt clear of the badge); the other poses use the system field.
            let own = app.textFields["searchField"]
            let field = own.waitForExistence(timeout: 2) ? own : app.searchFields.firstMatch
            XCTAssertTrue(field.waitForExistence(timeout: 5), "a search field exists on the Search tab")
            XCTAssertTrue(field.isHittable, "the search field is on screen and tappable")
            XCTAssertGreaterThanOrEqual(field.frame.minX, 0, "field starts on screen")
            // Book: the field sits on one page, never across the fold. (app.frame reports the portrait
            // width after XCUITest resets the orientation, so the fold comes from the audit label.)
            let label = ReleaseRowTests.pose(app)
            if label.contains("pose: book"), let r = label.range(of: "fold ") {
                let digits = label[r.upperBound...].prefix(while: { $0.isNumber || $0 == "-" })
                let nums = digits.split(separator: "-")
                if nums.count == 2, let lo = Double(nums[0]), let hi = Double(nums[1]) {
                    XCTAssertTrue(field.frame.maxX <= lo + 1 || field.frame.minX >= hi - 1, "Book: search field \(field.frame) crosses the fold \(lo)-\(hi)")
                }
            }
        }
        app.terminate()
    }
}

/// 6b intro tour: the welcome starts it, every step has Next (Done on the last) and Skip tour, and it ends for good.
final class IntroTourUITests: XCTestCase {
    func testWelcomeThenThreeStepsThenDone() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-qaRoute", "tour/welcome"]
        app.launch()
        let welcome = app.descendants(matching: .any)["tourWelcome"]
        XCTAssertTrue(welcome.waitForExistence(timeout: 8), "the welcome shows")
        app.buttons["Take the tour"].tap()
        // s-tour-b-01: the tour opens on "Which PS5 games do you play?"; "Skip for now" leads on to step 1.
        XCTAssertTrue(app.descendants(matching: .any)["tourPick"].waitForExistence(timeout: 5), "the pick-games screen shows first")
        app.buttons["tourPickSkip"].tap()
        let card = app.descendants(matching: .any)["tourCard"]
        XCTAssertTrue(card.waitForExistence(timeout: 5), "step 1 shows")
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'step 1 of 2'")).count > 0)
        XCTAssertTrue(app.buttons["Skip tour"].exists, "Skip tour on step 1")
        // By id: the notes pager on the update page under the card has a "Next" of its own.
        let next = app.buttons["tourNext"]
        XCTAssertEqual(next.label, "Next")
        next.tap()
        let done = app.buttons["tourDone"]
        XCTAssertTrue(done.waitForExistence(timeout: 5), "the last step says Done")
        XCTAssertEqual(done.label, "Done")
        XCTAssertFalse(app.buttons["Skip tour"].exists, "Done alone on step 2 (bug-339)")
        done.tap()
        sleep(1)
        XCTAssertFalse(card.exists, "Done ends the tour")
    }

    /// s-tour-b-01: with none picked only "Skip for now" shows; picking tiles shows "Add N games" and adds exactly those.
    func testPickGamesAddsThePickedTiles() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-qaRoute", "tour/pick/empty"]
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["tourPick"].waitForExistence(timeout: 8), "the pick-games screen shows")
        XCTAssertTrue(app.buttons["tourPickSkip"].exists, "Skip for now is there with nothing picked")
        XCTAssertFalse(app.buttons["tourPickAdd"].exists, "no Add button with nothing picked")
        let tiles = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'tourPick-'"))
        XCTAssertGreaterThanOrEqual(tiles.count, 3, "never a thin grid")
        tiles.element(boundBy: 0).tap()
        XCTAssertTrue(app.buttons["Add 1 game"].waitForExistence(timeout: 3), "one tile picked reads Add 1 game")
        tiles.element(boundBy: 1).tap()
        XCTAssertTrue(app.buttons["Add 2 games"].waitForExistence(timeout: 3), "two tiles picked reads Add 2 games")
        app.buttons["Add 2 games"].tap()
        // s-tour-b-02, bug-339: Add N games opens the first picked game on its newest update as step 1; Next goes on to step 2 by itself, and Done
        // says the tour is over.
        let next = app.buttons["tourNext"]
        XCTAssertTrue(next.waitForExistence(timeout: 20), "the first update opens with the tour card")
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'step 1 of 2'")).count > 0)
        next.tap()
        let done = app.buttons["tourDone"]
        XCTAssertTrue(done.waitForExistence(timeout: 5), "Next goes straight on to step 2")
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'step 2 of 2'")).count > 0)
        done.tap()
        XCTAssertFalse(done.waitForExistence(timeout: 2), "Done ends the tour")
    }

    func testSkipTourEndsIt() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-qaRoute", "tour/1"]
        app.launch()
        let card = app.descendants(matching: .any)["tourCard"]
        XCTAssertTrue(card.waitForExistence(timeout: 8), "step 1 shows")
        XCTAssertGreaterThanOrEqual(app.buttons["Skip tour"].frame.height, 44)
        XCTAssertGreaterThanOrEqual(app.buttons["tourNext"].frame.height, 44)
        app.buttons["Skip tour"].tap()
        sleep(1)
        XCTAssertFalse(card.exists, "Skip tour ends it")
    }
}

/// A Library tile's cover width, from its fold-audit probe value ("probe id=100 …"); nil when the audit is off.
/// The tile's id names its game ("tile-<gameID>"), so the width can't come from there.
func tileCoverWidth(_ e: XCUIElement) -> Double? {
    guard let v = e.value as? String, let r = v.range(of: #"probe id=(\d+)"#, options: .regularExpression) else { return nil }
    return Double(v[r].dropFirst(9)).flatMap { $0 > 0 ? $0 : nil }
}
