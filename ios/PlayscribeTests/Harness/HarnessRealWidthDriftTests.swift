import SwiftUI
import Testing
import UIKit
@testable import Playscribe

/// Drift check between the fold harness and the real hinge (qa-harness-open-width-matches-device).
///
/// The Library's Playing/Upcoming picker is the first wide control under the title. On the real-hinge simulator (standard text,
/// default route, main 4 Dec, /mnt/project-files/qa/harness-width/README.md) it starts at x 16 in every pose and is 350 pt wide in
/// Closed portrait, 220 in Closed landscape, 436 in Book (since the page gap was halved, s-082; Duo run 53261633405, 2 Jan; 416 before), 520 in Open landscape, Open portrait and Tabletop. The harness differs in
/// known ways, recorded below as the expected difference (harness minus real). The test fails when ANY difference moves, in either
/// direction: a fix to FoldHost must set the ledger entry to zero, and a regression shows up as a new difference. It asserts the
/// harness against the real device's numbers; it never claims the harness is right.
@MainActor
struct HarnessRealWidthDriftTests {
    struct Real { var x: CGFloat; var width: CGFloat; var dx: CGFloat; var dw: CGFloat }

    /// real x and width, and the known harness difference (dx, dw). nil = not read on the real device yet (printed only).
    ///
    /// Book and Open portrait dx -44 are documented harness offsets, not app bugs: in the harness only, the Library picker sits at
    /// x -28 instead of 16. Offscreen, SwiftUI's per-tab hosting (below the tab controller's child) adds the 88 pt floating vertical
    /// tab bar inset to the trailing safe area, and the Library's ScrollView splits it 44 pt a side. Three test-side inset fixes did
    /// not reach that layer (probe runs 47933344419 and 47960358175, drift run 47958328146; findings in
    /// /mnt/project-files/qa/ci/harness-open-width-ancestry-7dec.md, probe code at eab3d80 on claude/harness-open-width). So harness
    /// stills of the Library picker or edge content in Book and Open portrait are not evidence of position or clipping: check those
    /// on a real device. Revisit if a harness change touches the tab view.
    static let ledger: [String: Real] = [
        "closed": Real(x: 16, width: 350, dx: 0, dw: -4),
        "closedLandscape": Real(x: 16, width: 220, dx: 0, dw: 0),
        "book": Real(x: 16, width: 436, dx: -44, dw: 0), // harness only, see above
        "open": Real(x: 16, width: 520, dx: 0, dw: 0),
        "tabletop": Real(x: 16, width: 520, dx: 0, dw: -23),
        "openPortrait": Real(x: 16, width: 520, dx: -44, dw: 0), // harness only, see above
    ]

    /// The picker: the topmost frame that is at least 200 pt wide and 40 to 50 pt tall, below the system navigation band. Offscreen,
    /// the system bar puts a 220 x 44 toolbar frame in that band (FoldHost.inNavigationBand), the same size as Closed landscape's
    /// picker, so a page that sits its picker closer to the bar must not let the bar's frame be mistaken for it
    /// (tool-harness-bar-gap-below-23pt). Frames whose bottom edge is within the band (maxY <= 60) are skipped.
    static func picker(_ frames: [CGRect]) -> CGRect? {
        frames.filter { $0.width >= 200 && $0.height >= 40 && $0.height <= 50 && $0.maxY > 60 }.min { ($0.minY, $0.minX) < ($1.minY, $1.minX) }
    }

    @Test func pickerIgnoresTheSystemBarsFrameAndFollowsThePageUpward() {
        let bar = CGRect(x: 100, y: 8, width: 220, height: 44)
        let page = CGRect(x: 16, y: 70, width: 220, height: 44)
        #expect(Self.picker([bar, page]) == page, "the bar's 220 x 44 frame is not the picker")
        let tight = CGRect(x: 16, y: 40, width: 220, height: 44)
        #expect(Self.picker([bar, tight]) == tight, "a picker 30 pt higher, a smaller gap under the bar, is still found")
        #expect(Self.picker([bar]) == nil)
    }

    @Test(.timeLimit(.minutes(3)), arguments: ["closed", "closedLandscape", "book", "open", "tabletop", "openPortrait"])
    func harnessPickerMatchesRealUpToTheLedger(_ id: String) async throws {
        let p = HarnessPose.named(id)
        let r = try #require(await FoldHost.render(p))
        defer { FoldHost.dispose(r) }
        let pk = try #require(Self.picker(r.frames), "\(id): no picker-like frame among \(r.frames.count)")
        guard let real = Self.ledger[id] else {
            print("harness error: [info, drift] \(id): picker x \(Int(pk.minX)) width \(Int(pk.width)); not read on the real device yet")
            return
        }
        let dx = pk.minX - real.x, dw = pk.width - real.width
        print("harness error: [info, drift] \(id): picker x \(Int(pk.minX)) width \(Int(pk.width)); real x \(Int(real.x)) width \(Int(real.width)); difference x \(Int(dx)) width \(Int(dw)); ledger x \(Int(real.dx)) width \(Int(real.dw))")
        #expect(abs(dx - real.dx) <= 2, "\(id): harness picker x differs from the real hinge by \(Int(dx)) pt (ledger \(Int(real.dx))); fix FoldHost and zero the ledger, or investigate the drift")
        #expect(abs(dw - real.dw) <= 2, "\(id): harness picker width differs from the real hinge by \(Int(dw)) pt (ledger \(Int(real.dw)))")
    }

    /// The Upcoming page (library/upcoming), read on the real hinge at b21cf3c (4fa7708, #794): the picker is 520 wide at x 16 and the first tile
    /// is 126 wide in Open landscape and 147 wide in Open portrait, also at x 16. The harness lays Open landscape's Upcoming page out about 84 pt
    /// wider than the 867 pt container (tiles 140 wide, 14 pt more each) and both Open poses sit 44 pt left, so it is NOT a stand-in for the
    /// real page width there. Ledger as above: harness minus real; move it only by fixing FoldHost.
    struct UpcomingReal { var pickerX: CGFloat; var tile: CGFloat; var dx: CGFloat; var dtile: CGFloat }
    static let upcoming: [String: UpcomingReal] = [
        "open": UpcomingReal(pickerX: 16, tile: 126, dx: -44, dtile: 14),
        "openPortrait": UpcomingReal(pickerX: 16, tile: 147, dx: -44, dtile: 0),
    ]

    @Test(.timeLimit(.minutes(3)), arguments: ["open", "openPortrait"])
    func harnessUpcomingMatchesRealUpToTheLedger(_ id: String) async throws {
        let p = HarnessPose.named(id)
        let model = FoldHost.demoModel()
        if let url = URL(string: "playscribe://library/upcoming") { model.handle(url: url) }
        HarnessStable.settleReadState(model, route: "library/upcoming")
        let r = try #require(await FoldHost.render(p, model: model))
        defer { FoldHost.dispose(r) }
        let pk = try #require(Self.picker(r.frames), "\(id): no picker-like frame")
        let tile = try #require(r.frames.filter { $0.height >= 200 && $0.width >= 100 && $0.width <= 200 }.min { ($0.minY, $0.minX) < ($1.minY, $1.minX) },
                                "\(id): no tile-like frame among \(r.frames.count)")
        let real = try #require(Self.upcoming[id])
        let dx = pk.minX - real.pickerX, dt = tile.width - real.tile
        print("harness error: [info, drift] upcoming \(id): picker x \(Int(pk.minX)) width \(Int(pk.width)), first tile x \(Int(tile.minX)) width \(Int(tile.width)); real picker x \(Int(real.pickerX)), tile \(Int(real.tile)); difference x \(Int(dx)) tile \(Int(dt)); ledger x \(Int(real.dx)) tile \(Int(real.dtile))")
        #expect(abs(dx - real.dx) <= 2, "upcoming \(id): harness picker x differs from the real hinge by \(Int(dx)) pt (ledger \(Int(real.dx)))")
        #expect(abs(dt - real.dtile) <= 2, "upcoming \(id): harness tile width differs from the real hinge by \(Int(dt)) pt (ledger \(Int(real.dtile)))")
    }
}
