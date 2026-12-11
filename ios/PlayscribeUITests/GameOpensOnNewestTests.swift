import XCTest

/// bug-072 (Terry, 25 Nov): a game never reopens on the section it was left on (R-1). Open Dawnwalker on its Gallery, relaunch with
/// the saved state (no route), and the game shows What's new.
@MainActor
final class GameOpensOnNewestUITests: XCTestCase {
    func testRelaunchAfterGalleryShowsTheNewestUpdate() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-qaRoute", "gamepage/dawnwalker/gallery"]
        app.launch()
        let bar = app.descendants(matching: .any)["sectionBar"]
        XCTAssertTrue(bar.waitForExistence(timeout: 20), "the game page did not load")
        let gallery = bar.buttons["Gallery"]
        XCTAssertTrue(gallery.waitForExistence(timeout: 5), "the Gallery tab is missing")
        XCTAssertTrue(gallery.isSelected, "the route should open on Gallery")
        sleep(2)   // the save is debounced
        app.terminate()

        app.launchArguments = []
        app.launch()
        // The relaunch may resume on the game page or on the Library; either way the game, opened again, shows What's new.
        // The Library tile by its id, scrolled into view. A label match ("The Blood of Dawnwalker…") also finds the front cover's
        // card for the game, and once another game's newer update leads the cover (CONTROL Resonant 1.5, 10 Dec) Dawnwalker's card
        // is the pager's second page, off screen at x 466 in Closed, so tapping it failed "Activation point invalid" (iOS UI on
        // main at 07b6d7f4, run 48780759122). The tiles sit below the cover's 506 pt and are not built until scrolled to, so wait
        // for the Library itself (the cover or any tile), then scroll to the tile (run 48815266783: no tile in 15 s unscrolled).
        let tile = app.mainWindow.buttons["tile-dawnwalker"]
        let library = app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'frontCover' OR identifier BEGINSWITH 'tile-'")).firstMatch
        if !app.descendants(matching: .any)["sectionBar"].waitForExistence(timeout: 8), library.waitForExistence(timeout: 15) {
            XCTAssertTrue(app.scrollUntilHittable(tile), "the Dawnwalker tile never came into view")
            tile.tap()
        }
        let bar2 = app.descendants(matching: .any)["sectionBar"]
        XCTAssertTrue(bar2.waitForExistence(timeout: 20), "the game page did not open")
        let news = bar2.buttons["What’s new"]
        XCTAssertTrue(news.waitForExistence(timeout: 5), "the What's new tab is missing")
        XCTAssertTrue(news.isSelected, "the game reopened on the section it was left on")
        app.terminate()
    }
}
