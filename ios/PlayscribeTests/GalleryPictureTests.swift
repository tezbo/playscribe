import SwiftUI
import Testing
import UIKit
@testable import Playscribe

/// bug-288: a picture's name in the Gallery is never cut. It is under the picture at accessibility sizes, and on it below them.
@Suite struct GalleryPictureTests {
    private static func item(_ title: String) -> GalleryItem {
        GalleryItem(id: title, gameID: "dawnwalker", kind: .artwork, asset: "dw-wall-1736593984", title: title, alt: "Alt", href: nil)
    }

    @MainActor private static func height(_ title: String, picked: Bool = false, _ size: DynamicTypeSize, width: CGFloat) -> CGFloat {
        UIHostingController(rootView: GalleryPicture(item: item(title), picked: picked).environment(\.dynamicTypeSize, size))
            .sizeThatFits(in: CGSize(width: width, height: 5000)).height
    }

    @Test func aPictureTakesAWholeRowInClosedAtAccessibilitySizes() {
        #expect(GalleryPicture.minWidth(.accessibility1) == 280 && GalleryPicture.minWidth(.accessibility5) == 280)
        #expect(GalleryPicture.minWidth(.large) == 150 && GalleryPicture.minWidth(.xxxLarge) == 150)
    }

    /// The cell grows with the name's lines instead of cutting it, chosen or not.
    @MainActor @Test(arguments: [false, true]) func aLongNameTakesMoreLinesAtTheLargestText(picked: Bool) {
        let short = Self.height("Key art", picked: picked, .accessibility5, width: 333)
        #expect(short > 333 * 9 / 16 + 6 + 30, "picture, gap and one line: \(short)")
        #expect(Self.height("Highland settlement by the old mill", picked: picked, .accessibility5, width: 333) > short + 30)
    }

    /// Below the accessibility sizes the picture keeps its height, however long its name.
    @MainActor @Test func thePictureKeepsItsHeightAtUsualSizes() {
        #expect(Self.height("Highland settlement", .large, width: 160) == 96)
        #expect(Self.height("Highland settlement", .xxxLarge, width: 160) == 96)
    }
}
