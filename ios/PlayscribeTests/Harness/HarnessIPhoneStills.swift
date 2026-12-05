import SwiftUI
import Testing
import UIKit
@testable import Playscribe

/// s-07-iphone-audit (no app changes): the main screens on a plain iPhone, from the fold harness, because the iOS 27.1 simulator
/// runtime offers only the iPhone Duo (every plain iPhone device type is "Incompatible device"). Off unless `HARNESS_IPHONE_DIR` is set.
///   HARNESS_IPHONE_DIR  folder for <screen>-<pose>-<size>.png, -frames.txt and index.txt
///   HARNESS_SCREENS     comma list (default: all below)
///   HARNESS_SIZES       comma list of std, ax5 (default both)
/// Shows app-owned layout: wraps, truncation, overlap, chips, widths. It does not show the system tab bar or real safe areas.
extension HarnessStillsTests {
    static let iPhoneScreens: [String: (route: String?, view: String?)] = [
        "library": (nil, nil), "game": ("game/kcd2", nil), "gamepage": ("gamepage/dawnwalker", nil), "updates": ("many-updates/updates", nil),
        "updatepage": ("no-notes-update/dawnwalker", nil), "settings": (nil, "settings"), "upcoming": ("library/upcoming", nil),
        "firstrun": ("first-run", nil),
    ]

    @Test(arguments: ["iphone", "iphoneLandscape", "promax", "promaxLandscape"], ["std", "ax5"])
    func writeIPhoneStill(_ id: String, _ size: String) async throws {
        let env = ProcessInfo.processInfo.environment
        guard let dir = env["HARNESS_IPHONE_DIR"], !dir.isEmpty else { return }
        if let sizes = env["HARNESS_SIZES"], !sizes.isEmpty, !sizes.split(separator: ",").map({ $0.trimmingCharacters(in: .whitespaces) }).contains(size) { return }
        let category = try #require(Self.sizes.first { $0.0 == size }?.1)
        let wanted = (env["HARNESS_SCREENS"].flatMap { $0.isEmpty ? nil : $0 } ?? Self.iPhoneScreens.keys.sorted().joined(separator: ","))
            .split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        for name in wanted {
            guard let screen = Self.iPhoneScreens[name] else {
                Self.append("missing: \(name) is not a known iPhone screen; pose \(id) size \(size)", toIndexIn: dir)
                continue
            }
            try await still(id, size, category, route: screen.route, view: screen.view, tall: 1, dir: dir, file: "\(name)-\(id)-\(size)")
        }
    }

    /// With no reserved region, the pose can only be Closed, or Open on a regular-width landscape phone; never Book or Tabletop.
    @Test(arguments: ["iphone", "iphoneLandscape", "promax", "promaxLandscape"])
    func aPlainPhoneIsNeverBookOrTabletop(_ id: String) {
        let p = HarnessPose.named(id)
        let ctx = DuoReader<EmptyView>.context(size: p.container, compact: p.compactWidth, division: nil, occlusions: [])
        #expect(ctx.pose == p.expected, "\(p.id): \(ctx.pose)")
        #expect(ctx.pose != .book && ctx.pose != .tabletop)
    }
}
