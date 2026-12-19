import UIKit

/// bug-197 (Iris): the band behind a cover-only header is one flat colour, the cover's dominant hue darkened until white
/// title text on it measures at least 4.5:1 (WCAG AA). Pure maths here so the tests can measure it without a screen.
nonisolated enum CoverTone {
    /// Lowest contrast the band keeps against white text.
    static let minimumContrast = 4.5
    /// The title's colour on the band: the hero ground's cream (PlayscribeColor.onDarkText), so the measure is the real pair.
    static let text = UIColor(red: 0.957, green: 0.933, blue: 0.890, alpha: 1)

    /// The cover's dominant hue: pixels are bucketed by hue (12 buckets) weighted by saturation and brightness, and the
    /// heaviest bucket's average wins. A near-grey cover (no bucket carries weight) gives its plain average.
    static func dominant(_ image: UIImage) -> UIColor? {
        guard let cg = image.cgImage else { return nil }
        let side = 24
        // The context owns its buffer: a borrowed `&array` is only valid for the init call (PixelBufferTests).
        guard let ctx = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.interpolationQuality = .medium
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: side, height: side))
        guard let data = ctx.data else { return nil }
        let px = data.bindMemory(to: UInt8.self, capacity: side * side * 4)
        var rgb: [(Double, Double, Double)] = []
        for i in stride(from: 0, to: side * side * 4, by: 4) {
            rgb.append((Double(px[i]) / 255, Double(px[i + 1]) / 255, Double(px[i + 2]) / 255))
        }
        let c = dominant(rgb)
        return UIColor(red: c.0, green: c.1, blue: c.2, alpha: 1)
    }

    static func dominant(_ pixels: [(Double, Double, Double)]) -> (Double, Double, Double) {
        guard !pixels.isEmpty else { return (0, 0, 0) }
        var weight = [Double](repeating: 0, count: 12)
        var sums = [(Double, Double, Double)](repeating: (0, 0, 0), count: 12)
        var all = (0.0, 0.0, 0.0)
        for p in pixels {
            all = (all.0 + p.0, all.1 + p.1, all.2 + p.2)
            let mx = max(p.0, p.1, p.2), mn = min(p.0, p.1, p.2)
            let d = mx - mn
            guard mx > 0.08, d > 0.08 else { continue }
            var h: Double
            if mx == p.0 { h = (p.1 - p.2) / d } else if mx == p.1 { h = (p.2 - p.0) / d + 2 } else { h = (p.0 - p.1) / d + 4 }
            h = (h / 6).truncatingRemainder(dividingBy: 1); if h < 0 { h += 1 }
            let b = min(11, Int(h * 12))
            let w = d
            weight[b] += w
            sums[b] = (sums[b].0 + p.0 * w, sums[b].1 + p.1 * w, sums[b].2 + p.2 * w)
        }
        let n = Double(pixels.count)
        guard let best = weight.indices.max(by: { weight[$0] < weight[$1] }), weight[best] > n * 0.02 else {
            return (all.0 / n, all.1 / n, all.2 / n)
        }
        let w = weight[best]
        return (sums[best].0 / w, sums[best].1 / w, sums[best].2 / w)
    }

    /// Darkens the colour in 5% steps, keeping its hue, until the cream title on it measures at least 4.5:1.
    static func band(for c: UIColor) -> UIColor {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        c.getRed(&r, green: &g, blue: &b, alpha: &a)
        var out = UIColor(red: r, green: g, blue: b, alpha: 1)
        var k: CGFloat = 1
        while Contrast.ratio(text, out) < minimumContrast && k > 0 {
            k -= 0.05
            out = UIColor(red: r * max(k, 0), green: g * max(k, 0), blue: b * max(k, 0), alpha: 1)
        }
        return out
    }
}
