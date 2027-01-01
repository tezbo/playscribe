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

    /// The room a row's bullet takes: the bullet, which shrinks with its line, and the 8 pt after it.
    static let bulletGap: CGFloat = 8

    /// `bullet`: each row is a bullet and its line, and both take the size.
    init(_ lines: [String], face: Face, bullet: Bool = false, from size: DynamicTypeSize) {
        guard size.isAccessibilitySize else { return }
        steps = WordFitText.steps(from: size)
        let width = { (s: String, font: UIFont) in (s as NSString).size(withAttributes: [.font: font]).width.rounded(.up) }
        // Every piece is measured, never picked by its number of letters: "WWDC2026" is wider than "illicitly" (Quinn). The widest few at
        // one size are the widest at all of them, so only those are measured again.
        let first = face.font(steps[0])
        let words = Self.candidates(lines).map { ($0, width($0, first)) }.sorted { $0.1 > $1.1 }.prefix(6).map { $0.0 }
        guard !words.isEmpty else { steps = []; return }
        widest = steps.map { step in
            let font = face.font(step)
            return (words.map { width($0, font) }.max() ?? 0) + (bullet ? width("•", font) + Self.bulletGap : 0)
        }
    }

    /// The size for a column `width` wide; nil when nothing needs to change (a standard size, or the width is not known yet).
    func size(in width: CGFloat) -> DynamicTypeSize? {
        guard width > 0, !steps.isEmpty else { return nil }
        return steps[SizeStepPicker.pick(widest: widest, available: width)]
    }

    /// The pieces a line can not break inside. A line may break after a hyphen, a dash or a slash, so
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
        return pieces.sorted()
    }
    static let breaksAfter: Set<Character> = ["-", "\u{2013}", "\u{2014}", "/"]
}

/// The size a list's rows take (nil: the player's own), set by `lineFitList`.
private struct LineFitSizeKey: EnvironmentKey { static let defaultValue: DynamicTypeSize? = nil }
extension EnvironmentValues {
    var lineFitSize: DynamicTypeSize? {
        get { self[LineFitSizeKey.self] }
        set { self[LineFitSizeKey.self] = newValue }
    }
}

/// The narrowest row of a list: one with a Follow button beside it has less room, and every row still takes one size.
private struct LineFitWidthKey: PreferenceKey {
    static let defaultValue: CGFloat = .infinity
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = min(value, nextValue()) }
}

extension View {
    /// The whole list. Its rows (`lineFitRow`) and labels (`lineFitLabel`) share the size that fits the narrowest row; anything else in it,
    /// such as the heading, keeps the player's size.
    func lineFitList(_ fit: LineFit) -> some View { modifier(LineFitList(fit: fit)) }
    /// One row: the change with its bullet, and the label under it. It takes the full column, so the width it reports never depends on the
    /// size it is given and the two cannot chase each other.
    func lineFitRow() -> some View { modifier(LineFitRow(isRow: true)) }
    /// A label over the rows ("Update 1.2"): it takes the list's size, so it is never larger than the change it belongs to (Iris).
    func lineFitLabel() -> some View { modifier(LineFitRow(isRow: false)) }
}

private struct LineFitList: ViewModifier {
    var fit: LineFit
    @State private var width: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .environment(\.lineFitSize, fit.size(in: width))
            .onPreferenceChange(LineFitWidthKey.self) { width = $0.isFinite ? $0 : 0 }
    }
}

private struct LineFitRow: ViewModifier {
    var isRow: Bool
    @Environment(\.dynamicTypeSize) private var size
    @Environment(\.lineFitSize) private var fitted

    func body(content: Content) -> some View {
        if isRow {
            content
                .dynamicTypeSize(fitted ?? size)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background { GeometryReader { g in Color.clear.preference(key: LineFitWidthKey.self, value: g.size.width) } }
        } else {
            content.dynamicTypeSize(fitted ?? size)
        }
    }
}
