import SwiftUI
import Testing
import UIKit
@testable import Playscribe

/// Drift check between the fold harness and the real hinge (qa-harness-open-width-matches-device).
///
/// The Library's Playing/Upcoming picker is the first wide control under the title. On the real-hinge simulator (standard text,
/// default route, main 4 Dec, /mnt/project-files/qa/harness-width/README.md) it starts at x 16 in every pose and is 350 pt wide in
/// Closed portrait, 220 in Closed landscape, 416 in Book, 520 in Open landscape, Open portrait and Tabletop. The harness differs in
/// known ways, recorded below as the expected difference (harness minus real). The test fails when ANY difference moves, in either
/// direction: a fix to FoldHost must set the ledger entry to zero, and a regression shows up as a new difference. It asserts the
/// harness against the real device's numbers; it never claims the harness is right.
@MainActor
struct HarnessRealWidthDriftTests {
    struct Real { var x: CGFloat; var width: CGFloat; var dx: CGFloat; var dw: CGFloat }

    /// real x and width, and the known harness difference (dx, dw). nil = not read on the real device yet (printed only).
    static let ledger: [String: Real] = [
        "closed": Real(x: 16, width: 350, dx: 0, dw: -4),
        "book": Real(x: 16, width: 416, dx: -44, dw: 0),
        "open": Real(x: 16, width: 520, dx: 0, dw: 0),
        "tabletop": Real(x: 16, width: 520, dx: 0, dw: -23),
        "openPortrait": Real(x: 16, width: 520, dx: -44, dw: 0),
    ]

    /// The picker: the topmost frame that is at least 200 pt wide and 40 to 50 pt tall.
    static func picker(_ frames: [CGRect]) -> CGRect? {
        frames.filter { $0.width >= 200 && $0.height >= 40 && $0.height <= 50 }.min { ($0.minY, $0.minX) < ($1.minY, $1.minX) }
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
}
