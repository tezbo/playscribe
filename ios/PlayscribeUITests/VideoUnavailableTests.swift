import XCTest

/// R-12 (Terry, 20 Nov: "If video unavailable then it must instead say open in YouTube"). A video that can't play in our player
/// says why and offers Open in YouTube and Close, in every pose. Driven by the `video-blocked` QA route, so no real blocked video
/// or network is needed. Nothing is tapped that would leave the app.
@MainActor
final class VideoUnavailableTests: XCTestCase {
    func testBlockedEmbedOffersOpenInYouTube() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-qaRoute", "video-blocked/dawnwalker/dawnwalker@1.1"]
        app.launch()
        let pose = ReleaseRowTests.pose(app)
        XCTAssertTrue(app.staticTexts["This video plays only on YouTube"].waitForExistence(timeout: 10), "reason for 150 [\(pose)]")
        let open = app.buttons["Open in YouTube"]
        XCTAssertTrue(open.exists && open.isHittable, "Open in YouTube [\(pose)]")
        // bug-blocked-video-tap-targets (Iris, 27 Nov): a large prominent button, at least 44 pt tall in every pose.
        XCTAssertGreaterThanOrEqual(open.frame.height, 44, "Open in YouTube is at least 44 pt tall: \(open.frame) [\(pose)]")
        XCTAssertTrue(app.buttons["Close"].isHittable, "Close [\(pose)]")
        XCTAssertFalse(app.buttons["Watch on YouTube"].exists, "one wording only [\(pose)]")
    }

    func testOtherErrorKeepsOpenInYouTube() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-qaRoute", "video-blocked/dawnwalker/dawnwalker@1.1/5"]
        app.launch()
        XCTAssertTrue(app.staticTexts["This video can’t play here"].waitForExistence(timeout: 10), "generic reason")
        XCTAssertTrue(app.buttons["Open in YouTube"].exists, "Open in YouTube on every error that stops playback")
    }

    /// VB-3, R-11 (Mac at c072400): in every pose the player opens on our poster and our Play, found by a stable id, not on
    /// YouTube's start screen.
    func testOurPlayBeforePlaybackInEveryPose() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-qaRoute", "video/dawnwalker/dawnwalker@1.1"]
        app.launch()
        let pose = ReleaseRowTests.pose(app)
        let play = app.buttons["videoPlay"]
        XCTAssertTrue(play.waitForExistence(timeout: 10), "our Play before playback [\(pose)]")
        XCTAssertTrue(play.isHittable, "our Play can be tapped [\(pose)]")
        let shot = XCTAttachment(screenshot: app.screenshot()); shot.name = "pre-play [\(pose)]"; shot.lifetime = .keepAlways; add(shot)
    }

    func testBlockedScreenHasOneClose() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-qaRoute", "video-blocked/dawnwalker/dawnwalker@1.1"]
        app.launch()
        let pose = ReleaseRowTests.pose(app)
        XCTAssertTrue(app.buttons["Open in YouTube"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label == 'Close'")).count, 1, "Close once [\(pose)]")
    }
}

