import SwiftUI

/// Honest-miss, "Loading" (spec state 3 and bug-085): an update page whose release isn't there. It tries once to fetch the game's
/// history; a spinner (VoiceOver label "Loading update", no visible words) shows after 0.5 s; after 10 s with nothing it says "Can’t load updates", with Retry
/// (E-3). Plain facts in secondary text, one VoiceOver element, whole-word wrap, Retry at least 44 pt tall.
struct MissingUpdateView: View {
    @Environment(AppModel.self) private var model
    var gameID: String
    @State private var phase = HonestMiss.MissingPhase.quiet
    @State private var attempt = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            switch phase {
            case .quiet:
                Color.clear.frame(height: 44)
            case .loading:
                // The spinner alone: a system spinner says "loading" without words (HIG, Iris's retro, polish-spinner-no-loading-text).
                // "Loading update" stays as the VoiceOver label.
                ProgressView()
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(HonestMiss.loadingLabel)
                    .accessibilityIdentifier("missingUpdateLoading")
            case .failed:
                VStack(alignment: .leading, spacing: 4) {
                    Text(HonestMiss.cantLoad).font(PlayscribeFont.subheadline).foregroundStyle(PlayscribeRole.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("cantLoadUpdates")
                    Button { attempt += 1 } label: {
                        Text("Retry").frame(minWidth: 44, minHeight: 44, alignment: .leading).contentShape(Rectangle())
                    }
                    .font(PlayscribeFont.subheadline.weight(.semibold))
                    .foregroundStyle(PlayscribeRole.action)
                    .tappableFrame()
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 8)
        .task(id: attempt) {
            phase = .quiet
            let started = Date.now
            async let fetch: Void = model.refreshHistories([gameID])
            try? await Task.sleep(for: .seconds(HonestMiss.spinnerAfter))
            phase = HonestMiss.missingPhase(elapsed: Date.now.timeIntervalSince(started))
            try? await Task.sleep(for: .seconds(HonestMiss.failsAfter - HonestMiss.spinnerAfter))
            await fetch
            phase = HonestMiss.missingPhase(elapsed: Date.now.timeIntervalSince(started))
        }
    }
}
