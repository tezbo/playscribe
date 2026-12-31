import SwiftUI
import UIKit

/// bug-289: one type size for every line of a list of changes, so no line splits a long word ("optimizati / ons" on the break page in
/// Closed at AX5) and the lines still match each other. `WordFitText` sizes one text by its own words, which would leave the lines of a
/// list at different sizes, and it cannot draw a line with links in it. This looks at the longest words of the WHOLE list instead: every
/// line takes the largest size at which the list's widest word fits the column. Nothing is ever cut, and standard sizes are untouched.
nonisolated struct LineFit: Equatable {
    /// The font of the lines: its file name, its size at Large and the text style it scales with (as `PlayscribeFont` declares it).
    nonisolated enum Face {
        case body, subheadline
        var size: CGFloat { switch self { case .body: 17; case .subheadline: 15 } }
        var style: UIFont.TextStyle { switch self { case .body: .body; case .subheadline: .subheadline } }
        func font(_ step: DynamicTypeSize) -> UIFont {
            let base = UIFont(name: "InstrumentSans-Regular", size: size) ?? .systemFont(ofSize: size)
            return UIFontMetrics(forTextStyle: style).scaledFont(for: base, compatibleWith: UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(step)))
        }
    }

    /// The sizes to try, largest first (`WordFitText.steps`), and the widest word of the list at each. Empty at standard sizes.
    var steps: [DynamicTypeSize] = []
    var widest: [CGFloat] = []

    init(_ lines: [String], face: Face, from size: DynamicTypeSize) {
        guard size.isAccessibilitySize else { return }
        let words = Self.candidates(lines)
        guard !words.isEmpty else { return }
        steps = WordFitText.steps(from: size)
        widest = steps.map { step in
            let font = face.font(step)
            return words.map { ($0 as NSString).size(withAttributes: [.font: font]).width.rounded(.up) }.max() ?? 0
        }
    }

    /// The size for a column `width` wide; nil when nothing needs to change (a standard size, or the width is not known yet).
    func size(in width: CGFloat) -> DynamicTypeSize? {
        guard width > 0, !steps.isEmpty else { return nil }
        return steps[SizeStepPicker.pick(widest: widest, available: width)]
    }

    /// The longest pieces a line can not break inside, which hold the widest one. A line may break after a hyphen, a dash or a slash, so
    /// "quality-of-life" counts as its parts. A web address is left out: it fits no column, and would hold the list at the smallest size.
    static func candidates(_ lines: [String]) -> [String] {
        var pieces = Set<String>()
        for line in lines {
            for word in line.split(whereSeparator: \.isWhitespace) where !word.contains("://") {
                var piece = ""
                for c in word {
                    piece.append(c)
                    if breaksAfter.contains(c) { pieces.insert(piece); piece = "" }
                }
                if !piece.isEmpty { pieces.insert(piece) }
            }
        }
        return Array(pieces.sorted { ($0.count, $0) > ($1.count, $1) }.prefix(12))
    }
    static let breaksAfter: Set<Character> = ["-", "\u{2013}", "\u{2014}", "/"]
}

extension View {
    /// Draws this line at its list's size (`LineFit`). The line takes the full column, so the width it reads never depends on the size it
    /// picks and the two cannot chase each other.
    func lineFit(_ fit: LineFit) -> some View { modifier(LineFitModifier(fit: fit)) }
}

private struct LineFitModifier: ViewModifier {
    var fit: LineFit
    @Environment(\.dynamicTypeSize) private var size
    @State private var width: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .dynamicTypeSize(fit.size(in: width) ?? size)
            .frame(maxWidth: .infinity, alignment: .leading)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }
}
