import Testing
import Foundation
import UIKit
@testable import Playscribe

/// Share text: no stray markup, no blank gaps, no doubled full stops; the link opens the update.
struct ShareTextTests {
    @Test func lineStripsMarkupAndDoubledStops() {
        #expect(ShareText.line("Improved ladder interaction animations..") == "Improved ladder interaction animations.")
        #expect(ShareText.line("[*]Fixed  a crash\n\n[/*]") == "Fixed a crash")
    }

    @Test func updateLineNeverRepeatsTheVersion() {
        let art = UIImage()
        #expect(ShareCard(gameName: "G", updateName: "Patch 9.9", version: "9.9", changes: [], art: art).updateLine == "Patch 9.9")
        #expect(ShareCard(gameName: "G", updateName: "Hotfix", version: "1.0.4", changes: [], art: art).updateLine == "Hotfix, PS5\u{00A0}version\u{00A0}1.0.4")
    }

    @Test("imp-share-card-version-line-labels: a second number always says it is the PS5 version")
    func updateLineNamesThePS5Version() {
        #expect(ShareCard.updateLine("Update 1.4.2", version: "01.004.002", reported: false) == "Update 1.4.2, PS5\u{00A0}version\u{00A0}01.004.002")
        #expect(ShareCard.updateLine("Update 1.4.2", version: "01.004.002", reported: true) == "Update 1.4.2, reported as PS5\u{00A0}version\u{00A0}01.004.002")
        #expect(ShareCard.updateLine("Update 01.004.002", version: "01.004.002", reported: false) == "Update 01.004.002")
        #expect(ShareCard.updateLine("Update 1.4.2", version: nil, reported: false) == "Update 1.4.2")
        #expect(ShareCard.updateLine("Update 1.4.2", version: " ", reported: false) == "Update 1.4.2")
    }

    @Test func linkIsUniversalAndEncoded() {
        #expect(ShareText.link(gameID: "witcher-3", releaseID: "5.01")?.absoluteString == "https://playscribe.codeconnectors.co/r/witcher-3/5.01")
        #expect(ShareText.link(gameID: "g", releaseID: "a b")?.absoluteString == "https://playscribe.codeconnectors.co/r/g/a%20b")
    }
}
