import SwiftUI
import Testing
@testable import Playscribe

/// bug-189 (product owner, beta 5 on a real Duo; Iris's rule): the game page's art band crops key art 30% down, not at the centre,
/// so GTA VI's Jason and Lucia keep their heads; a game's own headerFocusY moves it for the odd piece of art.
@MainActor
struct HeaderCropTests {
    @Test func defaultKeepsTheTop() {
        #expect(PageArtBand.cropAnchor(nil) == UnitPoint(x: 0.5, y: 0.3))
        let g = CatalogGame(id: "igdb-999002", name: "Crop", platforms: [.ps5], coverage: .none)
        #expect(PageArtBand.cropAnchor(g) == UnitPoint(x: 0.5, y: 0.3))
    }

    @Test func perGameFocusIsClamped() {
        var g = CatalogGame(id: "igdb-999003", name: "Crop", platforms: [.ps5], coverage: .none)
        g.headerFocusY = 0.6
        #expect(PageArtBand.cropAnchor(g) == UnitPoint(x: 0.5, y: 0.6))
        g.headerFocusY = 1.4
        #expect(PageArtBand.cropAnchor(g).y == 1)
    }
}
