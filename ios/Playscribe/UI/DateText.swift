import SwiftUI

/// A line that carries a date, with the date kept on one line: "Out on PS5 since / 3 Sep 2026", never "since 3 / Sep 2026" (bug-274).
/// Where the column is narrower than the date itself the plain words wrap as usual, because a date bound with no-break spaces would then
/// break inside a word. VoiceOver and UI tests read the plain line.
struct DateText: View {
    var text: String
    /// Draws the line, for one in two colours. It must keep the words and their order.
    var styled: (String) -> Text
    init(_ text: String, styled: @escaping (String) -> Text = { Text($0) }) { self.text = text; self.styled = styled }

    var body: some View {
        let dates = Self.dates(in: text)
        if dates.isEmpty {
            styled(text)
        } else {
            // Each child can shrink to nothing, so the ones not shown collapse in place (as WholeWordText's do).
            WholeDates {
                styled(Self.binding(text)).frame(minWidth: 0, minHeight: 0, alignment: .topLeading).clipped()
                styled(text).frame(minWidth: 0, minHeight: 0, alignment: .topLeading).clipped()
                ForEach(Array(dates.enumerated()), id: \.offset) { _, d in
                    Text(Self.binding(d)).fixedSize().frame(minWidth: 0, minHeight: 0, alignment: .topLeading).clipped()
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(text)
            .accessibilityAddTraits(.isStaticText)
        }
    }

    private nonisolated static let month = "(?:Jan(?:uary)?|Feb(?:ruary)?|Mar(?:ch)?|Apr(?:il)?|May|June?|July?|Aug(?:ust)?|Sept?(?:ember)?|Oct(?:ober)?|Nov(?:ember)?|Dec(?:ember)?)"

    /// Every date in the app's own forms: "3 Sep 2026", "3 Sep", "Sep 2026".
    nonisolated static func dates(in s: String) -> [String] {
        let pattern = "\\b[0-9]{1,2} \(month)\\b(?: [0-9]{4}\\b)?|\\b\(month) [0-9]{4}\\b"
        var out: [String] = []
        var from = s.startIndex
        while let r = s.range(of: pattern, options: .regularExpression, range: from..<s.endIndex) {
            out.append(String(s[r]))
            from = r.upperBound
        }
        return out
    }

    /// The line with no-break spaces inside its dates.
    nonisolated static func binding(_ s: String) -> String {
        dates(in: s).reduce(s) { $0.replacingOccurrences(of: $1, with: $1.replacingOccurrences(of: " ", with: "\u{00A0}")) }
    }
}

/// Shows its first child, the line with bound dates, where every date (the third child on) fits the width; otherwise the second, the plain line.
private struct WholeDates: Layout {
    private func shown(_ subviews: Subviews, _ proposal: ProposedViewSize) -> Int {
        guard let width = proposal.width, width.isFinite else { return 0 }
        let widest = subviews.dropFirst(2).map { $0.sizeThatFits(.unspecified).width }.max() ?? 0
        return widest <= width ? 0 : 1
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard subviews.count > 1 else { return .zero }
        return subviews[shown(subviews, proposal)].sizeThatFits(proposal)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count > 1 else { return }
        let pick = shown(subviews, proposal)
        for (i, v) in subviews.enumerated() {
            v.place(at: bounds.origin, anchor: .topLeading, proposal: i == pick ? ProposedViewSize(bounds.size) : .zero)
        }
    }

    /// The baseline of the line shown, so a row that lines its texts up by baseline still does.
    func explicitAlignment(of guide: VerticalAlignment, in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGFloat? {
        guard subviews.count > 1 else { return nil }
        return bounds.minY + subviews[shown(subviews, proposal)].dimensions(in: ProposedViewSize(bounds.size))[guide]
    }
}
