import SwiftUI

/// First-letter filtering for Tabletop, where the keyboard never opens (Iris, 0.2.0 ruling): the
/// system keyboard would cover the whole lower half, and a field above it would sit in the hinge band.
enum LetterIndex {
    static let letters: [String] = (65...90).compactMap { UnicodeScalar($0).map { String($0) } } + ["#"]

    /// Does `name` start with `letter`? "#" is anything that does not start with A to Z.
    static func matches(_ name: String, _ letter: String) -> Bool {
        let first = PS5Index.fold(name).first.map { String($0).uppercased() } ?? "#"
        let isLetter = first.count == 1 && first >= "A" && first <= "Z"
        return letter == "#" ? !isLetter : first == letter
    }
}

/// The Tabletop stand-in for a search field: a read-only 44 pt button that explains itself, then an
/// A to Z and "#" strip of 44 pt chips. Tapping a letter filters; tapping it again clears.
/// Add game composes the pieces itself so the button shares the "Add as" row (0.2.0 gate: three rows).
struct TabletopSearch: View {
    @Binding var letter: String?
    var prompt = "Search"
    /// What a letter filters, for the line above the strip ("notes", "games"; bug-218).
    var noun = "games"
    @State private var hintShown = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            TabletopSearchButton(letter: letter, prompt: prompt, hintShown: $hintShown)
            TabletopSearchHint(shown: hintShown)
            // bug-218 (Jun, beta 6 and 8: "a row of letters, A to L, running off the edge. Letters for what?"): the strip says what it
            // does. It is the keyboard's stand-in on the flat-screen-only Tabletop (Iris, 0.2.0), so it stays; its chips stop growing
            // at AX1 so a screenful of them shows, and it scrolls with fading edges for the rest.
            Text("Tap a letter to show \(noun) that start with it.")
                .font(PlayscribeFont.footnote).foregroundStyle(PlayscribeRole.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("tabletopLetterCaption")
            TabletopLetterStrip(letter: $letter).dynamicTypeSize(...DynamicTypeSize.accessibility1)
        }
    }
}

struct TabletopSearchButton: View {
    var letter: String?
    var prompt: String
    /// bug-fold-typed-text-hidden (Marcus, 0.8 candidate 2): words typed before folding into Tabletop. They are kept and still filter
    /// the list, so the box shows them as a field would, instead of the empty prompt. A letter, once picked, leads.
    var typed: String = ""
    @Binding var hintShown: Bool

    private var shownTyped: String? {
        let t = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : t
    }

    var body: some View {
        Button { hintShown.toggle() } label: {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(PlayscribeRole.textSecondary)
                Text(letter.map { "Starting with \($0)" } ?? shownTyped ?? prompt)
                    .foregroundStyle(letter == nil && shownTyped != nil ? PlayscribeRole.textPrimary : PlayscribeRole.textSecondary)
                    .lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .background(PlayscribeRole.chipFill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .controlBorder(.tabletopSearch, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("tabletopSearch")
        .accessibilityLabel(prompt)
        .accessibilityValue(letter == nil ? (shownTyped ?? "") : "")
        .accessibilityHint("Typing needs the flat screen")
        .tappableFrame()
    }
}

struct TabletopSearchHint: View {
    var shown: Bool
    var body: some View {
        if shown {
            Text("Typing needs the flat screen. Pick a letter below, or open your Duo flat to type.")
                .font(PlayscribeFont.footnote).foregroundStyle(PlayscribeRole.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("tabletopSearchHint")
        }
    }
}

struct TabletopLetterStrip: View {
    @Binding var letter: String?
    /// The chip grows with the text size, so a letter at AX5 sits inside its own circle instead of running into the next one.
    @ScaledMetric(relativeTo: .headline) private var chip: CGFloat = 44

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                ForEach(LetterIndex.letters, id: \.self) { l in
                    let on = letter == l
                    Button { letter = on ? nil : l } label: {
                        Text(l).font(PlayscribeFont.headline)
                            .foregroundStyle(on ? PlayscribeRole.onAction : PlayscribeRole.textPrimary)
                            .frame(width: chip, height: chip)
                            .background(Circle().fill(on ? PlayscribeRole.action : PlayscribeRole.chipFill))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("letter-\(l)")
                    .accessibilityLabel("Titles starting with \(l)")
                    .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
                    .tappableFrame()
                }
            }
        }
        // R-7: the strip fades at its edges instead of cutting a chip hard at the right (Quinn, #526 Tabletop std).
        .edgeFade(24)
    }
}
