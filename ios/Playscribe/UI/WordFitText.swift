import SwiftUI

/// Text that wraps freely (no line cap) but never breaks a word by letter. When its widest word is wider than the column, it
/// steps the Dynamic Type size down one size at a time until that word fits, never below `.xxxLarge` (bug-112: "Dawnwalke / r"
/// in the Updates row at AX5 in Closed). Below that floor the word is left to the layout. A title ending in a numeral should be
/// passed glued (`gluingTrailingNumeral`), so the numeral counts as part of its word.
struct WordFitText: View {
    var text: String
    var font: Font
    @Environment(\.dynamicTypeSize) private var size

    /// The sizes to try, largest first: the current size down to `.xxxLarge`. Only the current size at or below `.xxxLarge`.
    nonisolated static func steps(from size: DynamicTypeSize) -> [DynamicTypeSize] {
        let all = DynamicTypeSize.allCases
        guard let i = all.firstIndex(of: size), let floor = all.firstIndex(of: .xxxLarge), i > floor else { return [size] }
        return Array(all[floor...i].reversed())
    }

    var body: some View {
        let steps = Self.steps(from: size)
        let words = WholeWordText.words(of: text)
        SizeStepPicker(steps: steps.count, words: words.count) {
            ForEach(steps.indices, id: \.self) { s in
                Text(text).font(font).dynamicTypeSize(steps[s]).fixedSize(horizontal: false, vertical: true)
                    .frame(minWidth: 0, minHeight: 0, alignment: .topLeading).clipped()
            }
            ForEach(steps.indices, id: \.self) { s in
                ForEach(words.indices, id: \.self) { w in
                    Text(words[w]).font(font).dynamicTypeSize(steps[s]).fixedSize()
                        .frame(minWidth: 0, minHeight: 0, alignment: .topLeading).clipped()
                }
            }
        }
        .clipped()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
    }
}

/// Shows one of its first `steps` children: the first (largest size) whose widest word fits the offered width on one line.
/// The children after them are every word at every size, only measured. Every child it does not show is placed at the origin
/// with a zero proposal (0 x 0, clipped), as in WholeWordText's PickVariant.
struct SizeStepPicker: Layout {
    var steps: Int
    var words: Int

    struct Cache { var chosen: [Int: Int] = [:] }
    func makeCache(subviews: Subviews) -> Cache { Cache() }

    /// The first step whose widest word fits `available`; the last step when none does; the first when the width is unknown.
    nonisolated static func pick(widest: [CGFloat], available: CGFloat?) -> Int {
        guard let available, !widest.isEmpty else { return 0 }
        return widest.firstIndex { $0 <= available } ?? widest.count - 1
    }

    private func width(_ p: ProposedViewSize) -> CGFloat? { p.width.flatMap { $0.isFinite ? $0 : nil } }

    private func choose(_ subviews: Subviews, width: CGFloat?, cache: inout Cache) -> Int {
        let key = width.map { Int(($0 * 4).rounded()) } ?? -1
        if let hit = cache.chosen[key] { return hit }
        guard steps > 0, words > 0, subviews.count >= steps + steps * words else { return 0 }
        let widest = (0..<steps).map { s in
            (0..<words).map { subviews[steps + s * words + $0].sizeThatFits(.unspecified).width }.max() ?? 0
        }
        let pick = Self.pick(widest: widest, available: width)
        cache.chosen[key] = pick
        return pick
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) -> CGSize {
        guard !subviews.isEmpty else { return .zero }
        let w = width(proposal)
        return subviews[choose(subviews, width: w, cache: &cache)].sizeThatFits(ProposedViewSize(width: w, height: nil))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) {
        guard !subviews.isEmpty else { return }
        let chosen = choose(subviews, width: bounds.width, cache: &cache)
        for (i, s) in subviews.enumerated() {
            s.place(at: bounds.origin, anchor: .topLeading, proposal: i == chosen ? ProposedViewSize(width: bounds.width, height: nil) : .zero)
        }
    }
}
