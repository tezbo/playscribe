import SwiftUI

/// s-09-play-status (Iris, /design/comeback/spec.md part 1): "Playing it now?" with three optional chips, and, once "Taking a break"
/// is chosen, "What stopped you?" with the optional reasons. None is chosen to start with, so skipping leaves the status unset;
/// tapping the chosen chip again clears it. Chips are 44 pt tall; at AX sizes they stack one per line, full width.
struct PlayStatusRows: View {
    @Binding var play: PlayStatus
    /// Only a break reveals the reason row on the Add sheet; the game page shows it in its own sheet.
    var showsReason = true
    /// bug-235 (Iris): in Add, answered questions fold into one summary row with Change, so the games below get the room.
    var foldsWhenAnswered = false
    /// The answers have just folded.
    var onFold: () -> Void = {}
    /// Change opened the questions again; the next full answer folds them.
    @State private var unfolded = false
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The folded row's words, nil while the questions show. "Playing now" folds only at accessibility sizes, where its three answers
    /// stack and push the games off screen; below them they are one line and stay as chips.
    static func foldedSummary(_ play: PlayStatus, size: DynamicTypeSize, now: Date = .now) -> String? {
        if play.choice == .playing, !size.isAccessibilitySize { return nil }
        return play.answeredSummary(now: now)
    }

    private var folded: String? { foldsWhenAnswered && !unfolded ? Self.foldedSummary(play, size: typeSize) : nil }

    var body: some View {
        Group {
            if let folded { summaryRow(folded).transition(.opacity) } else { questions.transition(.opacity) }
        }
        .animation(reduceMotion ? .linear(duration: 0.15) : .easeInOut(duration: 0.25), value: folded != nil)
        // The last question's answer folds the row, also a changed one. A new reason alone doesn't: "when" may be next.
        .onChange(of: play.stopEstimate()) { _, e in if e != nil { unfolded = false } }
        .onChange(of: play.choice) { _, c in if c == .playing { unfolded = false } }
        .onChange(of: folded != nil) { _, now in if now { onFold() } }
    }

    private func summaryRow(_ summary: String) -> some View {
        let layout = typeSize >= .accessibility3 ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            Text(summary).font(PlayscribeFont.subheadline).foregroundStyle(PlayscribeRole.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("playSummary")
            Button { unfolded = true } label: {
                Text("Change").font(PlayscribeFont.subheadline).foregroundStyle(PlayscribeRole.action)
                    .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Change your answers")
            .accessibilityIdentifier("playSummaryChange")
            .tappableFrame()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var questions: some View {
        VStack(alignment: .leading, spacing: 10) {
            group("Playing it now?", id: "playStatusRow") {
                ForEach(PlayStatus.Choice.allCases) { c in
                    PlayChip(title: c.label, on: play.choice == c) { play = play.toggling(c) }
                }
            }
            if showsReason, play.choice == .onBreak {
                group("What stopped you?", id: "breakReasonRow") {
                    ForEach(BreakReason.allCases) { r in
                        PlayChip(title: r.label, on: play.reason == r) { play = play.choosing(r) }
                    }
                }
            }
            // s-09-break-since-when (Iris): after the reasons on a break, straight after the chips when finished. Optional.
            if let question = play.stopQuestion {
                group(question, id: "stopEstimateRow") {
                    ForEach(PlayStatus.StopEstimate.allCases) { e in
                        PlayChip(title: e.label, on: play.stopEstimate() == e) { play = play.choosing(e) }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func group<Content: View>(_ title: String, id: String, @ViewBuilder _ chips: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(PlayscribeFont.subheadline).foregroundStyle(PlayscribeRole.textSecondary)
                .accessibilityAddTraits(.isHeader)
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 8) { chips() }
            } else {
                FlowLayout(spacing: 8) { chips() }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
        .accessibilityIdentifier(id)
    }
}

/// One toggle chip: the Library's selectable chip ground, 44 pt tall, whole-word wrap.
struct PlayChip: View {
    var title: String
    var on: Bool
    var action: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(PlayscribeFont.subheadline)
                .foregroundStyle(PlayscribeRole.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 14).padding(.vertical, 8)
                .frame(maxWidth: typeSize.isAccessibilitySize ? .infinity : nil, minHeight: 44)
                .modifier(SelectableChipGround(on: on))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? [.isSelected] : [])
        .accessibilityIdentifier("playchip-\(title)")
        .tappableFrame()
    }
}

/// "Still playing <Game>?": asked once per game, ever, at the top of its page (never an alert or modal). Any answer or the close
/// button ends it. "Taking a break" starts the break at the first unopened update's date and shows the reason chips inline.
struct StillPlayingCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    var gameID: String
    var name: String
    var since: Date
    private var asking: Bool { model.stillPlayingAsking == gameID }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // At AX sizes the ✕ has its own row (corner space), so the title can use the card's full width and wrap on whole words.
            let close = Button { model.markStillPlayingAsked(gameID) } label: {
                Image(systemName: "xmark").font(PlayscribeFont.headline).frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain).foregroundStyle(PlayscribeRole.textSecondary)
            .accessibilityLabel("Don’t ask again").accessibilityIdentifier("stillPlayingClose").tappableFrame()
            let words = VStack(alignment: .leading, spacing: 4) {
                Text("Still playing \(name)?").font(PlayscribeFont.headline).fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Text("You haven’t opened its last \(PlayStatus.stillPlayingUnopened) PS5 updates in Playscribe.")
                    .font(PlayscribeFont.subheadline).foregroundStyle(PlayscribeRole.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            // Capped at AX3 as the page's title and status line are: at AX5 one long word is wider than the card.
            .dynamicTypeSize(...DynamicTypeSize.accessibility3)
            if typeSize.isAccessibilitySize {
                HStack(spacing: 0) { Spacer(minLength: 0); close }
                    .padding(.bottom, -14)   // the ✕ keeps its 44 pt frame but the title starts under it
                words
            } else {
                HStack(alignment: .top, spacing: 8) { words; Spacer(minLength: 0); close }
            }
            if asking {
                PlayStatusReasonChips(gameID: gameID)
                Button("Done") { model.markStillPlayingAsked(gameID) }
                    .frame(minHeight: 44).accessibilityIdentifier("stillPlayingDone").tappableFrame()
            } else {
                let buttons = Group {
                    Button("Still playing") { model.markStillPlayingAsked(gameID) }
                        .buttonStyle(.bordered).buttonBorderShape(.capsule).controlBorder(.outlinedButton, in: Capsule()).frame(minHeight: 44).accessibilityIdentifier("stillPlayingYes").tappableFrame()
                    Button("Taking a break") {
                        model.setPlayStatus(gameID, .onBreak(reason: nil, since: since), dated: false)   // bug-finish-date-never-given: an inferred date, never the player's answer
                        model.markStillPlayingAsked(gameID)
                        model.stillPlayingAsking = gameID
                    }
                    .buttonStyle(.bordered).buttonBorderShape(.capsule).controlBorder(.outlinedButton, in: Capsule()).frame(minHeight: 44).accessibilityIdentifier("stillPlayingBreak").tappableFrame()
                }
                if typeSize.isAccessibilitySize { VStack(alignment: .leading, spacing: 8) { buttons } }
                else { HStack(spacing: 8) { buttons } }
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility3)   // the whole card, buttons too: the first screen must show its answers
        .padding(14)
        .background(PlayscribeRole.chipFill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityIdentifier("stillPlayingCard")
    }
}

/// The reason chips on their own (the card's second step), bound to the game's stored break.
struct PlayStatusReasonChips: View {
    @Environment(AppModel.self) private var model
    var gameID: String
    var body: some View {
        let now = model.playStatus(gameID)
        VStack(alignment: .leading, spacing: 6) {
            Text("What stopped you?").font(PlayscribeFont.subheadline).foregroundStyle(PlayscribeRole.textSecondary)
            ForEach(BreakReason.allCases) { r in
                PlayChip(title: r.label, on: now.reason == r) { model.setPlayStatus(gameID, now.choosing(r)) }
            }
        }
    }
}
