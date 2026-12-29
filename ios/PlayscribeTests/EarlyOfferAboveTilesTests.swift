import Testing
import SwiftUI
import Foundation
@testable import Playscribe

/// bug-264 (Iris, Nadia; Quinn's Book AX5 still, issue #1161): the pinned first alerts offer drew "Turn on alerts" over "Not now" in Book at
/// the largest text. From AX3 it is a full-size card in the page above the tiles in every pose but Tabletop (which keeps its own place after
/// the first row); standard to AX2 stays pinned.
struct EarlyOfferAboveTilesTests {
    @Test func theOfferLeavesThePinnedInsetFromAX3InEveryPoseButTabletop() {
        for pose in [Pose.closed, .flat, .book] {
            for size in [DynamicTypeSize.large, .xxxLarge, .accessibility1, .accessibility2] {
                #expect(!LibraryShelf.earlyOfferAboveTiles(pose: pose, typeSize: size), "\(pose) \(size): pinned")
            }
            for size in [DynamicTypeSize.accessibility3, .accessibility4, .accessibility5] {
                #expect(LibraryShelf.earlyOfferAboveTiles(pose: pose, typeSize: size), "\(pose) \(size): above the tiles")
            }
        }
        for size in [DynamicTypeSize.large, .accessibility3, .accessibility5] {
            #expect(!LibraryShelf.earlyOfferAboveTiles(pose: .tabletop, typeSize: size), "Tabletop keeps its own placement")
        }
    }

    @Test func theOfferIsNeverPinnedAndInThePageAtTheSameTime() {
        for pose in [Pose.closed, .flat, .book, .tabletop] {
            for size in DynamicTypeSize.allCases {
                let inPage = LibraryShelf.earlyOfferInPage(pose: pose, accessibilitySize: size.isAccessibilitySize)
                    || LibraryShelf.earlyOfferAboveTiles(pose: pose, typeSize: size)
                let pinnedInset = !LibraryShelf.earlyOfferInPage(pose: pose, accessibilitySize: size.isAccessibilitySize)
                    && !LibraryShelf.earlyOfferAboveTiles(pose: pose, typeSize: size)
                #expect(inPage != pinnedInset, "\(pose) \(size): the card shows exactly once")
            }
        }
    }

    /// Source rule: the card is not capped any more, and the page places it above the tiles in the single column and on Book's left page.
    @Test func theCardIsNotCappedAndIsPlacedAboveTheTiles() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Playscribe")
        let src = try String(contentsOf: root.appendingPathComponent("UI/LibraryView.swift"), encoding: .utf8)
        #expect(!src.contains("compact ? DynamicTypeSize.accessibility3"), "the AX3 cap is gone")
        #expect(src.components(separatedBy: "if offerAboveTiles").count - 1 >= 3, "Upcoming, the single column and Book's left page each place it")
    }
}
