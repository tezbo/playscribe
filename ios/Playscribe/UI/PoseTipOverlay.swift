import SwiftUI

/// s-tour-b-04 (Iris, spec-01-04.md): the Book prompt, the Book tip and the Tabletop tip. One card at a time, drawn over the app and
/// placed from the container and its reserved regions (DuoReader), never from the device:
/// - the prompt, in Closed only: bottom of the content, clear of the trailing rail;
/// - the Book tip: the left page's lower edge, never in the hinge band;
/// - the Tabletop tip: the lower half, under the section bar; nothing on the stage (G-4).
struct PoseTipOverlay: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var duo: DuoContext

    var body: some View {
        if let tip = model.poseTip, fits(tip) {
            GeometryReader { _ in
                card(tip)
                    .frame(width: cardWidth(tip))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: alignment(tip))
                    .padding(insets(tip))
            }
            .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .bottom)))
            .zIndex(4)
        }
    }

    /// A tip belongs to its pose; a stale one (the device unfolded) draws nothing while the model catches up.
    private func fits(_ tip: PoseTip) -> Bool {
        switch tip {
        case .bookPrompt: duo.pose == .closed
        case .book: duo.pose == .book && duo.division != nil
        case .tabletop: duo.pose == .tabletop && duo.division != nil
        }
    }

    private func cardWidth(_ tip: PoseTip) -> CGFloat {
        switch tip {
        case .book: max(0, (duo.division?.minX ?? duo.size.width) - 32)
        case .tabletop: max(0, duo.size.width - TabletopRail.width - 32)
        case .bookPrompt: max(0, duo.size.width - duo.safeArea.trailing - 32 - 68)
        }
    }

    private func alignment(_ tip: PoseTip) -> Alignment { tip == .tabletop ? .topLeading : .bottomLeading }

    private func insets(_ tip: PoseTip) -> EdgeInsets {
        switch tip {
        case .tabletop:
            // Under the section bar, in the lower half: 56 pt below the fold keeps the bar's row clear.
            EdgeInsets(top: (duo.division?.maxY ?? 0) + 56, leading: 16, bottom: 0, trailing: 0)
        case .book: EdgeInsets(top: 0, leading: 16, bottom: 16, trailing: 0)
        case .bookPrompt: EdgeInsets(top: 0, leading: 16, bottom: 16, trailing: 0)
        }
    }

    private func card(_ tip: PoseTip) -> some View {
        HStack(alignment: .top, spacing: 12) {
            if tip == .bookPrompt { FoldPicture().accessibilityHidden(true) }
            VStack(alignment: .leading, spacing: 6) {
                Text(tip.title).font(PlayscribeFont.headline).foregroundStyle(PlayscribeRole.textPrimary)
                    .fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                Text(tip.line).font(PlayscribeFont.subheadline).foregroundStyle(PlayscribeRole.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button(tip.button) { model.endPoseTip() }
                    .font(PlayscribeFont.subheadline.weight(.semibold)).foregroundStyle(PlayscribeRole.action)
                    .frame(minWidth: 44, minHeight: 44, alignment: .leading)
                    .accessibilityIdentifier("poseTipButton")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        // The prompt and the Book tip are pinned cards, so they keep to AX3 text; Tabletop's lower half is under 500 pt, AX2.
        .dynamicTypeSize(...(tip == .tabletop ? DynamicTypeSize.accessibility2 : DynamicTypeSize.accessibility3))
        .background(PlayscribeRole.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(PlayscribeColor.vellum300.opacity(0.25), lineWidth: 1))
        .shadow(color: .black.opacity(0.25), radius: 12, y: 4)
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
