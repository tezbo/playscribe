import SwiftUI

/// s-tour-b-04 (Iris, spec-01-04.md and her 24 Dec correction): the Book prompt is a card drawn over the app, in Closed only, clear of the
/// trailing rail. The Book tip and the Tabletop tip are NOT overlays: they are in-flow cards (`InFlowPoseTip`) the Library places in its
/// own page, so they push content down and never cover a control or another card.
struct PoseTipOverlay: View {
    @Environment(AppModel.self) private var model
    var duo: DuoContext

    var body: some View {
        if model.poseTip == .bookPrompt, duo.pose == .closed {
            GeometryReader { _ in
                PoseTipCard(tip: .bookPrompt, floating: true, maxHeight: duo.size.height * 0.7, cardWidth: max(0, duo.size.width - 32))
                    .frame(width: max(0, duo.size.width - 32))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                    .padding(EdgeInsets(top: 0, leading: 16, bottom: 16, trailing: 0))
            }
            .slideTransition(.bottom, fading: true)
            .zIndex(4)
        }
    }
}

/// mf-02: the Closed Book prompt a finished dead-end tour still owes. The 1 s starts when its turn comes, with no limit on how long the
/// alerts offer was up; anything that takes the turn back within that second (a toast, the app leaving the front) starts it again.
struct BookPromptAfterTour: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        let ready = model.bookPromptReady && scenePhase == .active
        content.task(id: ready) {
            guard ready else { return }
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            model.showBookPromptAfterTour()
        }
    }
}

/// bug-339 (Iris): the outer cover notice a finished tour still owes, a moment after "That’s the tour." has gone.
struct OuterNoticeAfterTour: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        let ready = model.outerNoticeReady && scenePhase == .active
        content.task(id: ready) {
            guard ready else { return }
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.2)) { model.showOwedOuterNotice() }
        }
    }
}

/// The Book tip (left page, under the Library title and Checked line, above Playing/Upcoming) and the Tabletop tip (lower half, 12 pt
/// under Previous/Next, above Playing/Upcoming), placed in the Library's own flow. It collapses on Got it or the time-out
/// (a fade under Reduce Motion). A stale tip (the device changed pose) draws nothing while the model catches up.
struct InFlowPoseTip: View {
    @Environment(AppModel.self) private var model
    @Environment(\.duo) private var duo
    var tip: PoseTip
    /// The column the card keeps to: the left page in Book, nil (the content column) in Tabletop.
    var width: CGFloat? = nil

    private var showing: Bool {
        guard model.poseTip == tip else { return false }
        switch tip {
        case .book: return duo.pose == .book && duo.division != nil
        case .tabletop: return duo.pose == .tabletop
        case .bookPrompt: return false
        }
    }

    var body: some View {
        if showing {
            PoseTipCard(tip: tip, floating: false)
                .frame(width: width, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .slideTransition(.top, fading: true)
        }
    }
}

/// Offers its one child at most `cap` of height and takes the height the child wants, so the child hugs its content below the cap.
struct HeightCap: Layout {
    var cap: CGFloat

    private func offer(_ proposal: ProposedViewSize) -> ProposedViewSize {
        ProposedViewSize(width: proposal.width, height: min(proposal.height ?? .infinity, cap))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        subviews.first?.sizeThatFits(offer(proposal)) ?? .zero
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        // The same offer as when it was measured, so the child makes the same choice.
        subviews.first?.place(at: bounds.origin, anchor: .topLeading, proposal: offer(proposal))
    }
}

struct PoseTipCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    var tip: PoseTip
    /// True for the Closed prompt, which floats over the page and so carries a shadow.
    var floating: Bool
    /// The floating prompt's height cap (bug-227): where the words need more, they scroll and the button stays under them, on screen.
    var maxHeight: CGFloat? = nil
    /// The card's width where the caller fixes it: the picture goes when it would leave the words under 150 pt (a 90 pt column broke "Open", bug-227).
    var cardWidth: CGFloat? = nil

    /// bug-227 (Iris): the fold picture is the quickest way to say "fold like this", so it stays through AX2 (64 pt) and goes from AX3, where the
    /// words need the card's whole width to wrap on whole words.
    private var showsPicture: Bool { tip == .bookPrompt && typeSize < .accessibility3 && (cardWidth ?? .infinity) - 32 - 64 - 12 >= 150 }

    private var words: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(tip.title).font(PlayscribeFont.headline).foregroundStyle(PlayscribeRole.textPrimary)
                .fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
            Text(tip.line(onUpdate: model.poseTipOnUpdate)).font(PlayscribeFont.subheadline).foregroundStyle(PlayscribeRole.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // A real button: a capsule with a border, and a 44 pt hit area inside the label (a frame outside the Button
    // left only the words tappable, Iris on 53d7565a).
    private var button: some View {
        Button { model.endPoseTip() } label: {
            Text(tip.button).font(PlayscribeFont.subheadline.weight(.semibold)).foregroundStyle(PlayscribeRole.action)
                .padding(.horizontal, 16)
                .frame(minWidth: 44, minHeight: 44)
                .controlBorder(.outlinedButton, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("poseTipButton")
        .tappableFrame()
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            if showsPicture { FoldPicture().accessibilityHidden(true) }
            if let maxHeight, floating, typeSize.isAccessibilitySize {
                // Only at accessibility sizes can the words outrun the card (at standard sizes they fit, and ViewThatFits left the card at its full
                // cap with the words centred in it: Closed portrait std still, run 51950100402). The words first in full; when they and the button do not fit the cap, the words scroll above a button that stays put.
                // The cap is a layout, not `.frame(maxHeight:)`: that frame always grew to the cap and left empty bands (bug-275).
                HeightCap(cap: maxHeight) {
                    ViewThatFits(in: .vertical) {
                        VStack(alignment: .leading, spacing: 6) { words; button }
                        VStack(alignment: .leading, spacing: 6) {
                            // The words run on past the card's cap: their bottom edge fades so it is clear there is more (Iris).
                            ScrollView { words }.scrollIndicators(.hidden)
                                .mask(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.85), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
                            button
                        }
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 6) { words; button }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        // Cards keep to AX3 text, so a card never fills a page.
        .dynamicTypeSize(...DynamicTypeSize.accessibility3)
        // The shadow is the card shape's own: on the whole view every word cast one too, a smudge behind the text (bug-275).
        .background {
            RoundedRectangle(cornerRadius: 16, style: .continuous).fill(PlayscribeRole.card)
                .shadow(color: .black.opacity(floating ? 0.25 : 0), radius: floating ? 12 : 0, y: floating ? 4 : 0)
        }
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(PlayscribeColor.vellum300.opacity(0.25), lineWidth: 1))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("poseTip-\(tip.rawValue)")
    }
}

/// The fold picture: two pages meeting at a hinge, 64 pt. The right page swings open and shut only with Reduce Motion off.
struct FoldPicture: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var open = false

    var body: some View {
        HStack(spacing: 2) {
            RoundedRectangle(cornerRadius: 6, style: .continuous).fill(PlayscribeRole.action.opacity(0.25))
            RoundedRectangle(cornerRadius: 6, style: .continuous).fill(PlayscribeRole.action.opacity(0.5))
                .rotation3DEffect(.degrees(reduceMotion ? 0 : (open ? 0 : 50)), axis: (x: 0, y: 1, z: 0), anchor: .leading)
        }
        .frame(width: 64, height: 64)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 1.2).repeatForever(autoreverses: true)) { open = true }
        }
    }
}
