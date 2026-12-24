import XCTest

/// bug-185 (product owner, beta 5 on a real Duo): choosing Owned showed the Play status rows (Taking a break, Finished) only after the
/// menu was closed and opened again. Now the same open menu shows them at once, and Wishlist or Watching takes them away at once.
/// Closed: the game page's Status menu and the Library tile's press-and-hold menu.
@MainActor
final class StatusMenuLiveUITests: XCTestCase {
    private func launch(_ route: String) -> XCUIApplication {
        continueAfterFailure = true
        let app = XCUIApplication()
        app.launchArguments = ["-qaRoute", route, "-qaDemo", "YES"]
        app.launch()
        return app
    }

    private func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); a.name = name; a.lifetime = .keepAlways; add(a)
    }

    /// The game page's Status menu, Owned to Wishlist and back, without reopening it.
    func testGamePageStatusMenuChangesInPlace() {
        let app = launch("playstatus/dawnwalker/playing")
        let status = app.descendants(matching: .any)["rail.status"]
        XCTAssertTrue(status.waitForExistence(timeout: 40), "no Status button on the game page")
        sleep(2)
        status.tap()
        let breakRow = app.buttons["Taking a break"]
        XCTAssertTrue(breakRow.waitForExistence(timeout: 5), "Owned: the menu lacks Taking a break")
        app.buttons["Wishlist"].tap()
        sleep(1); shot("game-1-wishlist-chosen")
        XCTAssertTrue(app.buttons["Owned"].waitForExistence(timeout: 3), "the menu closed on Wishlist")
        XCTAssertFalse(breakRow.exists, "Wishlist: Taking a break still shows")
        app.buttons["Owned"].tap()
        sleep(1); shot("game-2-owned-chosen")
        XCTAssertTrue(breakRow.waitForExistence(timeout: 3), "Owned: Taking a break did not show in the open menu")
        XCTAssertTrue(app.buttons["Finished"].exists, "Owned: Finished did not show in the open menu")
    }

    /// The Library tile's press-and-hold menu, Wishlist to Owned, without reopening it.
    func testTileMenuChangesInPlace() {
        let app = launch("playstatus/dawnwalker/playing")
        let status = app.descendants(matching: .any)["rail.status"]
        XCTAssertTrue(status.waitForExistence(timeout: 40), "no Status button on the game page")
        sleep(2)
        status.tap()
        XCTAssertTrue(app.buttons["Wishlist"].waitForExistence(timeout: 5))
        app.buttons["Wishlist"].tap()
        sleep(1)
        // Close the menu and go back to the Library.
        app.mainWindow.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5)).tap()
        sleep(1)
        let back = app.descendants(matching: .any)["gameBack"]
        if back.waitForExistence(timeout: 5) { back.tap() }
        let tile = app.mainWindow.buttons["tile-dawnwalker"]
        let library = app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'frontCover' OR identifier BEGINSWITH 'tile-'")).firstMatch
        XCTAssertTrue(library.waitForExistence(timeout: 15), "the Library did not show")
        XCTAssertTrue(app.scrollUntilHittable(tile), "the Dawnwalker tile never came into view")
        tile.press(forDuration: 1.2)
        let owned = app.buttons["Owned"]
        XCTAssertTrue(owned.waitForExistence(timeout: 5), "press and hold opened no status menu")
        XCTAssertFalse(app.buttons["Taking a break"].exists, "Wishlist: Taking a break shows")
        owned.tap()
        sleep(1); shot("tile-1-owned-chosen")
        XCTAssertTrue(app.buttons["Taking a break"].waitForExistence(timeout: 3), "Owned: Taking a break did not show in the open menu")
        XCTAssertTrue(app.buttons["Finished"].exists, "Owned: Finished did not show in the open menu")
    }
}
