import SwiftUI

/// Source on add (s-07-source-on-add, Iris's spec design/source-on-add/spec.md): the state line for a game just added that the feed
/// has no page for. Searching, nothing found and request failed; found hands over to the game's own updates and draws nothing.
/// Secondary text, no ember. Never a promise: it says what is happening, or what happened.
struct SourceSearchLine: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var gameID: String
    /// Over art (the deck card): light text with the card's shadow.
    var onArt = false
    /// The deck card keeps to one state line: nothing found reads without the Checked time (the game page keeps it; Iris, #732).
    var showsChecked = true
    /// The deck card keeps no button inside a tappable card: Retry lives on the game page (Iris, #732).
    var showsRetry = true
    /// False where nothing may be tappable (the Tabletop stage, above the fold).
    var touchable = true
    /// "This can take up to 2 minutes." belongs on the game page only: the deck card's title must win its room (Iris, #732).
    var showsWait = true

    var body: some View {
        if let s = model.sourceSearches[gameID], s.isShown {
            Group {
                if s.phase == .searching {
                    // Once a second, so the second line appears at 10 s without a timer of its own.
                    TimelineView(.periodic(from: s.startedAt, by: 1)) { ctx in content(s, now: ctx.date) }
                } else {
                    content(s, now: .now)
                }
            }
            .transition(reduceMotion ? .identity : .opacity)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: s.phase)
        }
    }

    private func content(_ s: SourceSearch, now: Date) -> some View {
        let showWait = showsWait && s.phase == .searching && now.timeIntervalSince(s.startedAt) >= SourceCopy.waitAfter
        let words = Self.words(s.phase, showsChecked: showsChecked)
        return VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                if s.phase == .searching { lead }
                Text(words).fixedSize(horizontal: false, vertical: true)
            }
            if showWait { Text(SourceCopy.wait).fixedSize(horizontal: false, vertical: true) }
            if s.phase == .requestFailed, showsRetry {
                Button { model.retrySourceSearch(gameID) } label: {
                    Text("Retry").frame(minWidth: 44, minHeight: 44, alignment: .leading).contentShape(Rectangle())
                }
                .font(PlayscribeFont.subheadline.weight(.semibold))
                .foregroundStyle(PlayscribeRole.action)
                .tappableFrame(when: touchable)
                .accessibilityHidden(!touchable)
            }
        }
        .font(PlayscribeFont.subheadline)
        .foregroundStyle(onArt ? PlayscribeColor.textPrimary.opacity(0.9) : PlayscribeRole.textSecondary)   // fixed-ground: art when `onArt`, a role otherwise
        .shadow(color: onArt ? .black.opacity(0.5) : .clear, radius: onArt ? 2 : 0)
        .frame(maxWidth: .infinity, alignment: .leading)
        // One element per state, with its whole sentence (the failed state keeps Retry as its own button).
        .accessibilityElement(children: s.phase == .requestFailed && showsRetry ? .contain : .ignore)
        .accessibilityLabel(Self.spoken(s.phase, showWait: showWait, showsChecked: showsChecked))
        .accessibilityIdentifier("sourceSearchLine")
    }

    /// A system spinner at once (the add is deliberate and the wait is known); a still magnifying glass under Reduce Motion.
    @ViewBuilder private var lead: some View {
        if reduceMotion {
            Image(systemName: "magnifyingglass").imageScale(.small).accessibilityHidden(true)
        } else {
            ProgressView().controlSize(.small).tint(onArt ? PlayscribeColor.textPrimary : nil).accessibilityHidden(true)
        }
    }

    static func words(_ phase: SourceSearch.Phase, showsChecked: Bool = true, now: Date = .now) -> String {
        switch phase {
        case .searching: SourceCopy.searching
        case .nothingFound(let at): showsChecked ? SourceCopy.nothing(checkedAt: at, now: now) : "No PS5 updates found yet."
        case .requestFailed: SourceCopy.failed
        case .found: ""
        }
    }

    static func spoken(_ phase: SourceSearch.Phase, showWait: Bool, showsChecked: Bool = true, now: Date = .now) -> String {
        switch phase {
        case .searching: showWait ? "\(SourceCopy.searching) \(SourceCopy.wait)" : SourceCopy.searching
        case .nothingFound(let at): showsChecked ? SourceCopy.nothingSpoken(checkedAt: at, now: now) : "No PS5 updates found yet."
        case .requestFailed: SourceCopy.failed
        case .found: ""
        }
    }
}
