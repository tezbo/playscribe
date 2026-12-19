import Testing
import UIKit
@testable import Playscribe

/// bug-197 (Iris): a cover-only header's band is the cover's dominant hue, darkened until the cream title measures 4.5:1.
@Suite struct CoverToneTests {
    @Test func bandMeetsContrastForBrightColours() {
        for c in [UIColor.white, .yellow, .orange, .red, .cyan, UIColor(red: 0.9, green: 0.75, blue: 0.4, alpha: 1)] {
            #expect(Contrast.ratio(CoverTone.text, CoverTone.band(for: c)) >= CoverTone.minimumContrast)
        }
    }

    @Test func darkColourIsKept() {
        let navy = UIColor(red: 0.05, green: 0.08, blue: 0.2, alpha: 1)
        #expect(Contrast.luminance(CoverTone.band(for: navy)) == Contrast.luminance(navy))
    }

    @Test func bandKeepsHue() {
        var h1: CGFloat = 0, h2: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        let orange = UIColor(red: 0.95, green: 0.55, blue: 0.1, alpha: 1)
        orange.getHue(&h1, saturation: &s, brightness: &b, alpha: &a)
        CoverTone.band(for: orange).getHue(&h2, saturation: &s, brightness: &b, alpha: &a)
        #expect(abs(h1 - h2) < 0.01)
    }

    @Test func dominantPicksTheHeaviestHueNotTheAverage() {
        // 70% saturated red, 30% saturated blue: the red wins, where a plain average would be purple.
        let px = Array(repeating: (0.8, 0.1, 0.1), count: 70) + Array(repeating: (0.1, 0.1, 0.8), count: 30)
        let c = CoverTone.dominant(px)
        #expect(c.0 > 0.7 && c.2 < 0.2)
    }

    @Test func greyCoverGivesItsAverage() {
        let px = Array(repeating: (0.5, 0.5, 0.5), count: 10) + Array(repeating: (0.3, 0.3, 0.3), count: 10)
        let c = CoverTone.dominant(px)
        #expect(abs(c.0 - 0.4) < 0.001)
    }
}
