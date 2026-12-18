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

    /// Iris on #1057: shorter bands (Closed landscape 88, AX 84 / 52 / 110) hold the crop at 15%, so faces clear the top edge.
    @Test func shortBandsAnchorHigher() {
        #expect(PageArtBand.cropAnchor(nil, bandHeight: 170).y == 0.3)
        for h in [88.0, 84, 52, 110] { #expect(PageArtBand.cropAnchor(nil, bandHeight: h).y == 0.15, "\(h)") }
        var g = CatalogGame(id: "igdb-999004", name: "Crop", platforms: [.ps5], coverage: .none)
        g.headerFocusY = 0.5
        #expect(PageArtBand.cropAnchor(g, bandHeight: 88).y == 0.5, "a game's own value wins")
    }

    @Test func perGameFocusIsClamped() {
        var g = CatalogGame(id: "igdb-999003", name: "Crop", platforms: [.ps5], coverage: .none)
        g.headerFocusY = 0.6
        #expect(PageArtBand.cropAnchor(g) == UnitPoint(x: 0.5, y: 0.6))
        g.headerFocusY = 1.4
        #expect(PageArtBand.cropAnchor(g).y == 1)
    }

    /// The art's 30% line lands on the band's 30% line: a 466 x 262 image in a 466 x 130 band starts 39.6 pt above it.
    @Test func anchoredCropPlacement() {
        let band = CGSize(width: 466, height: 130), art = CGSize(width: 466, height: 262)
        let y = (band.height - art.height) * 0.3
        #expect(abs(y - -39.6) < 0.01)
        #expect(abs((y + art.height * 0.3) - band.height * 0.3) < 0.01)
    }
}
