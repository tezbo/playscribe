import SwiftUI

// The Closed-pose front cover (docs/cover-motion.md, board card duo-closed-cover, 0.7.0).
// This file is the cover itself and its Settings row, Still mode only. Iris (12 Nov) chose layout A: the cover is the
// Closed Library's first page, full bleed under the status bar, controls on a floating rail, the Library peeking 40 pt
// below. LibraryView wraps it after #424 and #455 merge, so until then it shows only in the internal preview
// (Settings > Front cover, or `-qaRoute cover` / `cover/one`). Nothing here is reachable in a TestFlight or App Store build.

/// The three motion modes (Settings > "Cover motion"). All three are built; the Trailer loop is in TrailerLoop.swift (6a).
enum CoverMotion: String, CaseIterable, Identifiable {
    case trailer, keyArt, still
    var id: String { rawValue }

    static let key = "coverMotion"
    /// Nadia, 12 Nov (confirmed 13 Nov): the default is Key-art motion; Still and Trailer loop are choices in Settings.
    static let defaultMode: CoverMotion = .keyArt

    var label: String {
        switch self {
        case .trailer: "Trailer loop"
        case .keyArt: "Key-art motion"
        case .still: "Still"
        }
    }

    /// Built so far. The Settings row lists only these, and a stored mode that is not built yet shows Still.
    var isBuilt: Bool { true }

    /// The next mode down: a Trailer loop that cannot play shows Key-art motion, and Key-art motion falls back to Still.
    var fallback: CoverMotion {
        switch self {
        case .trailer: .keyArt
        case .keyArt, .still: .still
        }
    }

    /// What the cover actually does. CM-1 (Terry via Sam, 12 Nov): only Reduce Motion forces Still. Autoplay videos off
    /// stops the Trailer loop alone, which falls back to Key-art motion (that motion is not video). A mode not built yet
    /// falls back the same way.
    func resolved(reduceMotion: Bool, autoplay: Bool) -> CoverMotion {
        if reduceMotion { return .still }
        var mode = self
        if mode == .trailer && !autoplay { mode = .keyArt }
        while !mode.isBuilt { mode = mode.fallback }
        return mode
    }
}

/// The internal preview gate. Off by default everywhere, and never on in a distribution build, so the 0.5.x
/// Library and its QA stills are unchanged until 0.7 wires the cover in.
@Observable
final class FrontCoverPreview {
    static let shared = FrontCoverPreview()
    static var available: Bool { BuildChannel.showsInternalTools }
    /// Set by `-qaRoute cover` and by the Settings button; read by the modifier on the Settings form itself, so it opens
    /// even while the cover row is far down the lazy form and never laid out (Mac, #467). Never persisted, so a killed
    /// run cannot leave the preview popping up over a later QA shot of Settings.
    var open = false
    /// Set by `-qaRoute cover`, which opens Settings only to host the preview: when the pose gate closes the cover, Settings
    /// closes too, so the person lands on the Library.
    var openedByRoute = false

    /// Iris (#467): the cover is the closed device's front. Open, Book and Tabletop go straight to the Library (in Tabletop a
    /// close control would sit above the fold). The pose comes from the container (DuoReader), never from device checks.
    static func shows(pose: Pose) -> Bool { pose == .closed }

    /// The pose left Closed while the cover was up: close it at once, no animation (Reduce Motion safe). The deck position
    /// lives in the model (`deckSelection`), so it is kept.
    @MainActor func closeForPose(_ model: AppModel) {
        var t = Transaction()
        t.disablesAnimations = true
        withTransaction(t) {
            open = false
            if openedByRoute { model.settingsOpen = false }
            openedByRoute = false
        }
    }
}

extension AppModel {
    /// A dark screen covers the whole app: the update player, a trailer, or Settings' front cover preview. Its clock is white in light
    /// appearance too, and the status bar's own window has to be told so: no colour scheme set on a view reaches it (bug-306).
    var darkCoverUp: Bool { player != nil || trailer != nil || (FrontCoverPreview.available && FrontCoverPreview.shared.open) }
}

extension View {
    /// Presents the front cover preview when `FrontCoverPreview.shared.open` is set. Applied once, on the Settings form.
    func frontCoverPreview() -> some View { modifier(FrontCoverPreviewPresenter()) }
}

private struct FrontCoverPreviewPresenter: ViewModifier {
    func body(content: Content) -> some View {
        let preview = FrontCoverPreview.shared
        content.fullScreenCover(isPresented: Binding(get: { FrontCoverPreview.available && preview.open }, set: { preview.open = $0 })) {
            FrontCoverPreviewScreen()
        }
    }
}

/// One page of the cover: the card's key art full bleed, the shade, the plate (eyebrow, game name, chips) and the
/// Playscribe lockup bottom-left. The whole page is the Continue target; nothing else on the art is tappable.
struct FrontCoverPage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.qaSolid) private var qaSolid
    @AppStorage(CoverMotion.key) private var stored: CoverMotion = CoverMotion.defaultMode
    @AppStorage(YouTubeController.autoplayKey) private var autoplay = false
    var card: DeckCard
    /// Room kept under the lockup for the dots row (bug-182: one horizontal row in every pose, no vertical column), and trailing
    /// room for the rail at accessibility sizes (the plate never sits under the rail, Iris condition 5).
    var bottomRoom: CGFloat = 0
    var railInset: CGFloat = 0
    /// The cover's own safe area: the page is drawn under it, the plate is kept inside it.
    var safeArea: EdgeInsets = EdgeInsets()
    @State private var plateTop: CGFloat = 0
    @State private var pageHeight: CGFloat = 0
    @State private var pageWide = false
    /// The frames of the top controls as the window draws them (CoverControls.frames), and the caption's own frame, both in window space.
    @State private var controls: [CGRect] = []
    @State private var plateFrame: CGRect = .zero
    /// How many sizes the caption has stepped down at accessibility sizes: only while its box intersects a control (CoverCaptionFit).
    @State private var capStep = 0

    var body: some View {
        Button {
            if let r = card.release { model.openGame(card.game.id, chapter: .updates, releaseID: r.id) }
            else { model.openGame(card.game.id, chapter: .updates) }
        } label: {
            ZStack(alignment: .bottomLeading) {
                // Iris (#467): at accessibility sizes the plate covers the lower half, so the focal point goes to the top half.
                // Key-art motion (s-07) moves only this layer; the shade and the plate below stay still.
                // Trailer loop (6a): the official loop over the key art once its first frame is ready; the key art moves under
                // it meanwhile, and stays if the source fails.
                if let loop = trailerLoop {
                    TrailerLoopCoverArt(url: loop) { keyArt(moving: keyArtMoves) }
                    // A near-white frame put the status bar glyphs and the close control white on white (Mac, 3c091e12): in
                    // loop mode the top and trailing edges, where the system bar and the rail sit, get their own shade.
                    loopEdgeShade
                } else {
                    keyArt(moving: moving)
                }
                if !solid { fade }
                captionBlock
                .padding(.leading, 20 + safeArea.leading)
                .padding(.trailing, (typeSize.isAccessibilitySize ? 20 + railInset : 20) + safeArea.trailing)
                .padding(.top, solid ? 20 : 0)
                .padding(.bottom, 28 + bottomRoom + safeArea.bottom)
                .frame(maxWidth: .infinity, alignment: .leading)
                // Increase Contrast / Reduce Transparency: a solid scrim behind the plate, not a fade (as the deck cards).
                .background { if solid { PlayscribeColor.ink950.opacity(0.92) } }
            }
            .coordinateSpace(.named("coverPage"))
            .onGeometryChange(for: CGSize.self) { $0.size } action: { s in
                if abs(s.height - pageHeight) > 0.5 { pageHeight = s.height }
                if (s.width > s.height) != pageWide { pageWide = s.width > s.height }
                remeasureControls()
            }
            // The bar draws after the first layout, and a text size change moves its buttons: measure again then.
            .task(id: typeSize) { capStep = 0; for ms in [0, 250, 800] { try? await Task.sleep(for: .milliseconds(ms)); remeasureControls() } }
            .onChange(of: controls) { capStep = 0 }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .tappableFrame()
        // CM-7: one element; the motion mode is never announced.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(FrontCoverPage.label(card))
        .accessibilityValue(card.unread ? card.chipText : "")
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("frontCover")
    }

    @ViewBuilder private var captionBlock: some View {
        // Cover content never runs under a control (Iris on #817). At accessibility sizes the caption starts at the largest size that
        // fits the page and steps down only while its box really intersects a measured control frame (imp-cover-measure-controls-bottom,
        // Iris 8 Dec, option B): the trailing pad already keeps it clear of the rail, so it usually keeps its size. AX3 and below stay as signed.
        if typeSize > .accessibility3 {
            let limit = CoverCaptionFit.caps[min(capStep, CoverCaptionFit.caps.count - 1)]
            ViewThatFits(in: .vertical) {
                plateStack(cap: min(CoverCaptionFit.caps[0], limit))
                plateStack(cap: min(CoverCaptionFit.caps[1], limit))
                plateStack(cap: min(CoverCaptionFit.caps[2], limit))
                plateStack(cap: min(CoverCaptionFit.caps[3], limit))
                plateStack(cap: min(CoverCaptionFit.caps[4], limit))
            }
            .frame(maxHeight: plateRoom ?? .infinity, alignment: .bottomLeading)
        } else {
            plateStack(cap: .accessibility3)
        }
    }

    private func remeasureControls() {
        let f = CoverControls.frames()
        if f != controls { controls = f }
    }

    /// The page's height under the status bar and above the foot's padding. The controls are not in it: a collision with one is
    /// CoverCaptionFit's call, from measured frames, not a fixed allowance.
    private var plateRoom: CGFloat? {
        guard pageHeight > 0 else { return nil }
        let top = safeArea.top + 8
        let bottom = 28 + bottomRoom + safeArea.bottom
        return max(120, pageHeight - top - bottom)
    }

    private func plateStack(cap: DynamicTypeSize) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            FrontCoverPlate(card: card)
            CoverLockup()
        }
        .dynamicTypeSize(...cap)
        // Where the plate starts (the eyebrow's top edge), for the scrim at accessibility sizes.
        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named("coverPage")).minY } action: { y in
            if abs(y - plateTop) > 0.5 { plateTop = y }
        }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { f in
            plateFrame = f
            if typeSize > .accessibility3, CoverCaptionFit.collides(plate: f, controls: controls), capStep < CoverCaptionFit.caps.count - 1 { capStep += 1 }
        }
    }

    private var solid: Bool { contrast == .increased || reduceTransparency || qaSolid }

    /// The lead card (the first in the deck) is the one `-qaCoverLoop` applies to.
    var lead = false
    @State private var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled

    private func keyArt(moving: Bool) -> some View {
        KeyArtMotionArt(asset: card.game.keyArtAsset, game: card.game, focus: card.game.coverFocus ?? CoverFocus(x: 0.5, y: 0.5),
                        focusTargetY: typeSize.isAccessibilitySize ? 0.25 : 0.5,
                        maxFocalY: typeSize.isAccessibilitySize ? 0.5 : 1, moving: moving)
            .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)) { _ in
                lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
            }
    }

    /// The loop to play, when Trailer loop is the resolved mode and everything it needs holds (TrailerLoopRule).
    private var trailerLoop: URL? {
        let url = TrailerLoopRule.url(for: card.game, lead: lead)
        return TrailerLoopRule.plays(stored: stored, reduceMotion: reduceMotion || Self.qaReduceMotion, autoplay: autoplay,
                                     loop: url, lowPower: lowPower) ? url : nil
    }

    /// Loop mode only: 65 percent ink at the top edge fading out by 150 pt, and the same along the trailing edge by 90 pt, so
    /// white status glyphs and the close control hold at least 4.5:1 over any frame (the bottom has the cover's own shade).
    private var loopEdgeShade: some View {
        let ink = PlayscribeColor.ink950
        return ZStack {
            LinearGradient(colors: [ink.opacity(0.65), ink.opacity(0)], startPoint: .top, endPoint: .bottom)
                .frame(height: 150 + safeArea.top).frame(maxHeight: .infinity, alignment: .top)
            LinearGradient(colors: [ink.opacity(0), ink.opacity(0.65)], startPoint: .leading, endPoint: .trailing)
                .frame(width: 90 + safeArea.trailing).frame(maxWidth: .infinity, alignment: .trailing)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// Under a loop, the key art moves as Key-art motion would (it shows while the loop loads, or if it fails).
    private var keyArtMoves: Bool {
        guard let asset = card.game.keyArtAsset else { return false }
        return !KeyArtQuality.isMurky(asset: asset)
    }

    /// QA (internal builds, launch with `-qaReduceMotion YES`): the cover resolves as under Reduce Motion (CM-1), for CI stills,
    /// where the simulator's switch can't be set per launch. Read here, not from the environment: the preview is a full-screen
    /// cover presented from Settings, outside RootView's environment.
    static var qaReduceMotion: Bool {
        #if INTERNAL
        return UserDefaults.standard.bool(forKey: "qaReduceMotion")
        #else
        return false
        #endif
    }

    /// Key-art motion runs when it is the resolved mode (Reduce Motion forces Still, CM-1) and the art passes the murky check.
    private var moving: Bool {
        // A Trailer loop with no loop to play (none in the feed, Low Power, not https) moves as Key-art motion.
        let mode = stored.resolved(reduceMotion: reduceMotion || Self.qaReduceMotion, autoplay: autoplay)
        guard mode == .keyArt || mode == .trailer, let asset = card.game.keyArtAsset else { return false }
        return !KeyArtQuality.isMurky(asset: asset)
    }

    /// CM-5: the shade is part of the cover, not the art, so the caption meets AA over any art (and, later, any loop
    /// frame). The top darkens a little for the status bar and the rail.
    private var fade: some View {
        LinearGradient(stops: Self.fadeStops(accessibility: typeSize.isAccessibilitySize || pageWide,
                                             plateTop: pageHeight > 0 && plateTop > 0 ? Double(plateTop / pageHeight) : nil,
                                             followPlate: card.unread && card.freshLabel != nil,
                                             pageHeight: Double(pageHeight))
                        .map { .init(color: PlayscribeColor.ink950.opacity($0.opacity), location: $0.location) },
                       startPoint: .top, endPoint: .bottom)
    }

    /// The shade's stops, as (opacity, location). Standard sizes: the signed shade, solid under the lockup. Accessibility sizes (Iris, 0a4230d): the
    /// plate covers the lower half and its eyebrow sat on pale art at about 40 percent, so the shade follows the plate: clear
    /// until just above it, 88 percent black at the eyebrow's top edge (the accent holds 4.5:1 over art up to about 60 percent
    /// luminance there), 92 percent by the title, solid at the foot.
    /// A wide page (Closed landscape) takes the same plate-following shade at every size (Quinn, 0e77e33 landscape still): the
    /// plate fills most of the height, so the signed portrait shade left the NEW UPDATE eyebrow on bright art at 3.1:1 (the
    /// fix #514 used for bright art: a bottom-weighted scrim reaching up to the eyebrow). Portrait keeps the signed shade.
    /// `followPlate` (r060 day-one, Iris on #506): the "Day-one patch" line sits above the eyebrow, where the standard shade was
    /// still ramping (2.3:1 over KCD II's armour in Closed landscape), so the shade follows the plate at standard sizes too,
    /// 88 percent from the line's top edge, and keeps the signed solid foot from 90 percent down.
    /// `pageHeight` (points): when known, the shade eases in over `plateRamp` points above the plate (smoothstep, 16 stops)
    /// instead of 6 percent of the page, which was about 20 pt in Closed landscape and read as a cut across the art (Iris on
    /// #506). The ramp ends at the plate's top edge, so the plate itself stays 88 percent or more.
    static let plateRamp: Double = 96

    static func fadeStops(accessibility: Bool, plateTop: Double?, followPlate: Bool = false,
                          pageHeight: Double = 0) -> [(opacity: Double, location: Double)] {
        guard accessibility || followPlate else {
            // Solid from 90 percent down (Iris, 19 Nov, on Terry's cover review): a title logo in the key art read as a ghost
            // behind the Playscribe mark, so the foot under the lockup is plain ink.
            return [(0.55, 0), (0, 0.18), (0, 0.45), (0.92, 0.82), (1, 0.9), (1, 1)]
        }
        guard let top = plateTop.map({ min(max($0, 0.2), 0.9) }) else {
            return [(0.55, 0), (0, 0.18), (0, 0.25), (0.92, 0.7), (1, 1)]
        }
        var plate: [(opacity: Double, location: Double)]
        if pageHeight > 0 {
            let start = max(0.05, top - Self.plateRamp / pageHeight)
            let ramp = (0...16).map { i -> (opacity: Double, location: Double) in
                let t = Double(i) / 16
                return (0.88 * t * t * (3 - 2 * t), start + (top - start) * t)
            }
            plate = [(0.55, 0), (0, min(0.18, start))] + ramp + [(0.92, min(0.98, top + 0.08)), (1, 1)]
        } else {
            plate = [(0.55, 0), (0, min(0.18, top - 0.1)), (0, top - 0.06), (0.88, top), (0.92, min(0.98, top + 0.08)), (1, 1)]
        }
        guard !accessibility else { return plate }
        return plate.filter { $0.location < 0.9 } + [(1, 0.9), (1, 1)]
    }

    /// CM-7: "<Game> cover, update 1.1 on PS5, 22 Oct". A card with no release says when the game came out.
    static func label(_ card: DeckCard) -> String {
        let day = card.dayText ?? ""
        guard let r = card.release else {
            return day.isEmpty ? "\(card.game.name) cover" : "\(card.game.name) cover, \(card.releaseWord.lowercased()) \(day)"
        }
        let update = r.displayName.prefix(1).lowercased() + r.displayName.dropFirst()
        return "\(card.game.name) cover, \(update) on PS5" + (day.isEmpty ? "" : ", \(day)")
    }
}

/// The cover's caption: eyebrow, game name (never cut), and the chips, which wrap before any is dropped. Capped at AX3
/// like the other hero captions.
struct FrontCoverPlate: View {
    var card: DeckCard
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // r060 day-one (Iris): an unread day-one patch keeps its "Day-one patch" line above the eyebrow, sentence case (Iris, ux-copy); a plain new update
            // has only the unread dot (Iris, 19 Nov).
            if card.unread, let label = card.freshLabel {
                Text(label)
                    .font(PlayscribeFont.caption.weight(.semibold))
                    .tracking(12 * 0.12)
                    .foregroundStyle(PlayscribeColor.onDarkAccent)
                    .accessibilityIdentifier("dayOneEyebrow")
            }
            // Iris (19 Nov, on #541): the patch name is the most prominent text on an update's cover. A small eyebrow carries the
            // game and the day ("Kingdom Come: Deliverance II, 25 Jun"), with the unread dot before it until the update is
            // opened (#467's NEW UPDATE). The game name is never cut: the eyebrow wraps.
            if let eyebrow = Self.eyebrow(card) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    if card.unread { UnreadDot() }
                    Text(eyebrow)
                        .font(PlayscribeFont.subheadline.weight(.semibold))
                        .foregroundStyle(PlayscribeColor.onDarkText.opacity(0.85))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Text(Self.headline(card))
                .font(PlayscribeFont.title).foregroundStyle(PlayscribeColor.onDarkText)
                .fixedSize(horizontal: false, vertical: true)
            // Iris (#619, closedportrait cover): the FlowLayout reported one row while placing two, so a wrapped "11 changes" sat
            // on the Playscribe wordmark. A ViewThatFits always reports the height of the version it draws: one row, then the
            // status and version with the count below, then one chip a row. The chips wrap; none is dropped.
            let chips = Self.chips(card)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) { ForEach(chips, id: \.text) { chip($0.text, live: $0.live) } }
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) { ForEach(chips.prefix(2), id: \.text) { chip($0.text, live: $0.live) } }
                    ForEach(chips.dropFirst(2), id: \.text) { chip($0.text, live: $0.live) }
                }
                VStack(alignment: .leading, spacing: 6) { ForEach(chips, id: \.text) { chip($0.text, live: $0.live) } }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .dynamicTypeSize(...DynamicTypeSize.accessibility3)
    }

    /// The largest line: the patch name ("Patch 1.5.6"); a card with no release shows the game's name.
    static func headline(_ card: DeckCard) -> String {
        card.release?.displayName ?? card.game.name.gluingTrailingNumeral
    }

    /// Above the patch name: the game and the UTC day, comma separated (no dot separators). Nil for a card with no release,
    /// whose headline is already the game.
    static func eyebrow(_ card: DeckCard) -> String? {
        guard card.release != nil else { return nil }
        let name = card.game.name.gluingTrailingNumeral
        return card.date.map { "\(name), \(AppModel.tileDay($0))" } ?? name
    }

    /// "Out on PS5" (ember text), the PS5 version chip when there is one, and the change count. The version is always the PS5 one: the deck holds
    /// only releases live on PS5, and `versionChip` comes from the PS5 release's own name.
    static func chips(_ card: DeckCard, now: Date = .now) -> [(text: String, live: Bool)] {
        var list: [(text: String, live: Bool)] = []
        if let r = card.release {
            // "Out on PS5", then the PS5 version as its own chip, only when the PS5 row has one (Card B, no dot separators).
            // "Likely on PS5" when assumed (bug-152); "Out on PC" or "Announced", not ember, once 30 days old (bug-167).
            list.append((PS5StatusLines.liveWords(r, now: now), r.staleLikely(now: now) == nil))
            // A build-list number says "Reported as 01.006.000" (Iris on #619); an official one stays bare.
            if let v = PS5StatusLines.buildChip(r) { list.append((v, false)) }
            // The day is in the eyebrow (Iris, 19 Nov).
            let n = r.noteCount
            if n > 0 { list.append((n == 1 ? "1 change" : "\(n) changes", false)) }
        } else if let w = card.noReleaseWhen {
            list.append((w, false))
        }
        return list
    }

    private func chip(_ text: String, live: Bool) -> some View {
        Text(text.keepingVersionsTogether).font(PlayscribeFont.caption.weight(.semibold)).monospacedDigit()
            // Over-art rule (#619, Iris): only "New update" is filled. "Out on PS5" is a label like the others, ink with ember text.
            .foregroundStyle(live ? PlayscribeColor.onDarkAccent : PlayscribeColor.onDarkText)
            .padding(.horizontal, 8).padding(.vertical, 3).frame(minHeight: 24)
            .background { Color.clear.artLabel(in: RoundedRectangle(cornerRadius: 6, style: .continuous)) }
            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(PlayscribeColor.vellum100.opacity(0.25), lineWidth: 1))
    }
}

/// The Playscribe lockup on the cover (placeholder until Terry picks a wordmark): the book glyph scales with the word, so
/// at accessibility sizes it is not a tiny mark beside a large name (Iris, #467). Capped at AX3 like the plate.
struct CoverLockup: View {
    @Environment(AppModel.self) private var model
    @ScaledMetric(relativeTo: .subheadline) private var glyph: CGFloat = 22
    var body: some View {
        HStack(spacing: 6) {
            BrandMark(size: glyph, lit: BrandMark.isLit(totalUnread: model.totalUnread))
            // One word never breaks mid-letter ("Playscrib / e" at AX5): one line, whole.
            Text(Brand.name).font(PlayscribeFont.subheadline.weight(.semibold)).foregroundStyle(PlayscribeColor.onDarkText)
                .lineLimit(1).fixedSize(horizontal: true, vertical: false)
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility3)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Brand.name)
    }
}

/// The caption's step-down rule (imp-cover-measure-controls-bottom): the caption keeps the largest size whose box does not intersect a control.
enum CoverCaptionFit {
    /// The sizes the caption may take at accessibility sizes, largest first.
    static let caps: [DynamicTypeSize] = [.accessibility3, .accessibility2, .accessibility1, .xxxLarge, .large]
    /// True when the caption's box overlaps any control's frame by more than a hairline (touching edges is not a collision).
    static func collides(plate: CGRect, controls: [CGRect]) -> Bool {
        controls.contains { c in
            let i = plate.intersection(c)
            return !i.isNull && i.width > 1 && i.height > 1
        }
    }
}

/// Where the top controls are, read from the window the way UIKit drew them (the bar's buttons are the system's, so SwiftUI has no
/// frame for them), in window points.
enum CoverControls {
    static func frames() -> [CGRect] {
        guard let window = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
            .flatMap(\.windows).first(where: \.isKeyWindow) else { return [] }
        var out: [CGRect] = []
        func walk(_ v: UIView) {
            if !v.isHidden, v.alpha > 0.01, String(describing: type(of: v)).contains("BarButton") {
                let f = v.convert(v.bounds, to: window)
                if f.width > 0, f.height > 0 { out.append(f) }
            }
            v.subviews.forEach(walk)
        }
        walk(window)
        return out
    }
}

/// The cover's pages (every deck card, newest first, at most 5) with the dots on the leading edge. The dots ARE
/// the deck's: they follow the same selection, so there is no second pager (Iris condition 4). The rail is the
/// caller's overlay (Iris condition 2: every Library control, 44 pt, on a scrim); `railWidth` keeps the plate clear of it.
struct FrontCover: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var cards: [DeckCard]
    var railWidth: CGFloat = 0
    /// The container's safe area, when the cover is drawn under it as the Library's first block (the geometry here then reads
    /// no inset where the cover runs under the bars).
    var safeAreaOverride: EdgeInsets?
    @State private var current: String?
    /// The page under the finger when a swipe began, and whether its tick has played (bug-180).
    @State private var swipeStart: String?
    @State private var swipeFired = false
    @Environment(\.dynamicTypeSize) private var typeSize
    private var more: Int { model.latestDeckOverflow }

    var body: some View {
        let shown = Array(cards.prefix(AppModel.deckLimit))
        // Each page is exactly the cover's full size, safe areas included: the Closed status bar runs down the trailing
        // edge, and a safe-area-relative page left an 84 pt column there with the next page peeking (Mac 8c9f2fc).
        GeometryReader { g in
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 0) {
                    ForEach(shown) { card in
                        FrontCoverPage(card: card, bottomRoom: shown.count > 1 ? CoverLeaves.rowRoom + (typeSize.isAccessibilitySize && more > 0 ? CoverMoreChip.axRowHeight : 0) : 0, railInset: railWidth,
                                       safeArea: safeAreaOverride ?? g.safeAreaInsets, lead: card.id == shown.first?.id)
                            .frame(width: g.size.width, height: g.size.height)
                            .id(card.id)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.paging)
            .scrollPosition(id: $current)
            // Haptics as the deck's (bug-180): the player's own swipe ticks once when it lands on another page.
            .onScrollPhaseChange { old, phase in
                if phase == .tracking || phase == .interacting, HapticThrottle.swipeBegins(oldIsIdle: old == .idle, oldIsMoving: old == .decelerating || old == .animating) {
                    swipeStart = current; swipeFired = false
                }
                if phase == .idle {
                    if HapticThrottle.swipeShouldFire(from: swipeStart, on: current, alreadyFired: swipeFired) { Haptics.cardSettled() }
                    swipeStart = nil; swipeFired = false
                }
            }
            // The dots: one horizontal row along the foot, 8 pt under the lockup, centred (bug-182, Iris).
            .overlay(alignment: .bottom) {
                if shown.count > 1 {
                    let dots = CoverLeaves(cards: shown, current: current ?? shown.first?.id, backed: TrailerLoopState.shared.playing) { id in
                        withAnimation(reduceMotion ? .easeInOut(duration: 0.2) : .snappy) { current = id }
                    }
                    // The dots centred, the "+N more updates" chip trailing; at accessibility sizes the chip takes its own row under the dots (bug-183).
                    Group {
                        if typeSize.isAccessibilitySize, more > 0 {
                            VStack(alignment: .trailing, spacing: 0) { dots.frame(maxWidth: .infinity); CoverMoreChip(count: more) }
                        } else {
                            // Dots centred, chip at the trailing edge, as Open landscape (Nadia, bug-208). A hidden twin of the chip on the leading
                            // side keeps the dots centred; where the row is too narrow for both (Closed portrait), the dots start at the lockup's edge
                            // instead, so the third dot never runs into "+N" (Terry, beta 7). Centred only with 24 pt clear on each side (Iris).
                            ViewThatFits(in: .horizontal) {
                                if more > 0 {
                                    HStack(spacing: 24) { CoverMoreChip(count: more).hidden().accessibilityHidden(true); dots.frame(maxWidth: .infinity); CoverMoreChip(count: more) }
                                }
                                HStack(spacing: 8) { dots.padding(.leading, -12); Spacer(minLength: 0); if more > 0 { CoverMoreChip(count: more) } }
                            }
                        }
                    }
                    // The rail is the caller's overlay down the trailing edge: the row stops short of it, so the chip is never under it.
                    .padding(.leading, 20)
                    .padding(.trailing, 20 + railWidth + (safeAreaOverride ?? g.safeAreaInsets).trailing)
                    .padding(.bottom, (safeAreaOverride ?? g.safeAreaInsets).bottom + 4)
                }
            }
        }
        .onAppear { if current == nil { current = model.deckSelection.flatMap { id in shown.first { $0.id == id }?.id } ?? shown.first?.id } }
        .onChange(of: current) { _, new in
            model.deckSelection = new
            // The page changed under the player's own swipe: tick now, not only once the scroll has gone idle.
            if HapticThrottle.swipeShouldFire(from: swipeStart, on: new, alreadyFired: swipeFired) { swipeFired = true; Haptics.cardSettled() }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(shown.count > 1
            ? "Cover, page \((shown.firstIndex { $0.id == (current ?? shown.first?.id) } ?? 0) + 1) of \(shown.count)" : "Cover")
    }
}

/// The cover's page indicator: PageEdge's dots in one horizontal row along the cover's foot, as every deck draws them (bug-182,
/// Iris: the vertical column of #616 is gone). 6 pt dots 10 pt apart, the current one in ember, every other one the deck's dark unlit
/// grey (unread is carried by the "New update" label and VoiceOver; mixed white and grey read as random, Iris on #616). View only, as the
/// deck's: the pages swipe, and VoiceOver reads one adjustable element ("Update 2 of 5") that steps one page.
struct CoverLeaves: View {
    var cards: [DeckCard]
    var current: String?
    /// Over a trailer loop the footage can be bright (Iris, #584: the marks fell to 2:1), so the row gets a dark capsule
    /// that keeps every mark at 3:1 or better (WCAG 1.4.11). Still and Key-art motion keep the bare marks over the shade.
    var backed = false
    var select: (String) -> Void
    /// The deck's unlit dot in dark (#47434C); the cover is always dark.
    static let unlit = UIColor(hex: 0x47434C)
    /// The room the row takes under the lockup: the lockup keeps 8 pt clear of the row's 44 pt height plus its 4 pt lift.
    static let rowRoom: CGFloat = 28

    var body: some View {
        let lit = PageEdge.lit(cards: cards, current: current, visible: 1)
        HStack(spacing: PageEdge.gap) {
            ForEach(Array(cards.enumerated()), id: \.element.id) { index, card in
                Circle()
                    .fill(lit.contains(index) ? PlayscribeColor.onDarkAccent : Color(Self.unlit))
                    .frame(width: PageEdge.dot, height: PageEdge.dot)
                    .shadow(color: .black.opacity(0.6), radius: 2)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background {
            if backed {
                // The ink label on art (Iris, over-art-materials): 75%, as every label over art.
                Color.clear.artLabel(in: Capsule())
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.4), value: backed)
        .frame(minWidth: 44, minHeight: 44)
        // The VoiceOver element is the 44 pt row, not the dots' bounds (the deck indicator's #588 audit finding).
        .contentShape(.accessibility, Rectangle())
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(PageEdge.label)
        .accessibilityValue(PageEdge.spoken(lit: lit, count: cards.count))
        .accessibilityIdentifier("coverIndicator")
        .accessibilityAdjustableAction { direction in
            let delta = direction == .increment ? 1 : direction == .decrement ? -1 : 0
            if delta != 0, let id = PageEdge.step(cards: cards, current: current, visible: 1, by: delta) { select(id) }
        }
    }
}

/// The cover's "+N more updates" chip (bug-183): on the dark foot, so the on-dark set; opens the Updates list as the deck's chip does.
struct CoverMoreChip: View {
    @Environment(AppModel.self) private var model
    var count: Int
    static let rowHeight: CGFloat = 44
    /// At accessibility sizes the chip wraps to two lines on its own row (about 75 pt at AX5): the lockup leaves room for both, so the dots
    /// never ride up over "Playscribe" (Closed portrait AX5, bug-208 still).
    static let axRowHeight: CGFloat = 88

    var body: some View {
        Button { model.nav.tab = .updates } label: {
            HStack(spacing: 4) {
                Text("+\(count) more updates").multilineTextAlignment(.trailing)
                Image(systemName: "chevron.right").accessibilityHidden(true)
            }
            .font(PlayscribeFont.subheadline.weight(.semibold)).foregroundStyle(PlayscribeColor.onDarkAccent)
            .frame(minHeight: Self.rowHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .tappableFrame()
        .accessibilityLabel("\(count) more updates, opens the Updates list")
        .accessibilityIdentifier("coverMoreChip")
    }
}

/// A rail button for the cover: 44 pt glass, solid under Reduce Transparency, so bright art never hides it (Iris condition 2).
struct CoverRailButton: View {
    var title: String
    var symbol: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(PlayscribeColor.onDarkText)
                .frame(width: 44, height: 44)
                // A control floating over the cover: the same glass as the rail (over-art rule, #619). The cover is dark in
                // both modes, so the glass is too, and the glyph keeps the on-dark set (HeroGroundTests).
                .floatingControl(in: Circle())
                .environment(\.colorScheme, .dark)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .tappableFrame()
        .accessibilityLabel(title)
    }
}

/// Internal preview of the cover in the Closed pose (until 0.7 wires it into the Library): full bleed on every edge, a
/// Close button on the rail. The 40 pt Library peek (Iris condition 1) comes with the Library wrap, not this preview.
struct FrontCoverPreviewScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        DuoReader { duo in
            if FrontCoverPreview.shows(pose: duo.pose) {
                content
            } else {
                PlayscribeColor.heroGround.ignoresSafeArea()
                    .onAppear { FrontCoverPreview.shared.closeForPose(model) }
            }
        }
    }

    @ViewBuilder private var content: some View {
        VStack(spacing: 0) {
            if model.latestDeck.isEmpty {
                Text("No updates in the deck. Try -qaRoute cover with a demo library.")
                    .font(PlayscribeFont.body).foregroundStyle(PlayscribeColor.onDarkTextSecondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ZStack(alignment: .topTrailing) {
                    FrontCover(cards: model.latestDeck, railWidth: 44 + 12)
                        .ignoresSafeArea()
                    // A sibling inside the safe area, so the rail clears the status bar and the outer camera (G-6).
                    CoverRailButton(title: "Close preview", symbol: "xmark") { dismiss() }
                        .padding(.trailing, 12).padding(.top, 8)
                    #if INTERNAL
                    // UI tests read the loop state here (6a item 1): the cover itself is one element and never says its mode.
                    // Only on -qaRoute launches, so a VoiceOver tester on an internal build never meets it.
                    if AppModel.isQALaunch {
                    Text("qa-cover-loop: \(TrailerLoopState.shared.playing ? "playing" : "off")")
                        .font(.system(size: 1)).opacity(0.01).allowsHitTesting(false)
                        .accessibilityIdentifier("qaCoverLoop")
                    }
                    #endif
                }
            }
        }
        .background(PlayscribeColor.heroGround)
        // Iris (#467): white text on the shade in both modes, so the status bar is light content over the cover whatever
        // the system appearance. StatusBarTone is told (darkCoverUp); a preferred scheme here stayed on the Settings sheet under it, which
        // came back dark in light appearance with a black clock on it (bug-306).
        .environment(\.colorScheme, .dark)
    }
}

/// Settings: the cover's motion mode. Live from 0.7.0 (s-07-cover-go-live); only the "Show the front cover" preview button stays
/// internal. Words are Ezra's (5 Dec): Trailer loop is not offered until a game has a loop (TrailerLoopRule), and the footer
/// never mentions it.
struct CoverMotionSection: View {
    @Environment(\.duo) private var duo
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(AppModel.self) private var model
    @AppStorage(CoverMotion.key) private var stored: CoverMotion = CoverMotion.defaultMode

    var body: some View {
        Section {
            // Trailer loop is offered only once a game has a loop to play (Iris, #584); a stored Trailer loop with none
            // shows as Key-art motion, which is what the cover does then.
            let loops = TrailerLoopRule.available(in: model.games.values)
            let modes = CoverMotion.allCases.filter { $0.isBuilt && ($0 != .trailer || loops) }
            // Reduce Motion forces Still (CM-1): the row says so and cannot be changed meanwhile.
            Picker("Cover motion", selection: Binding(
                get: { reduceMotion ? .still : (modes.contains(stored) ? stored : .keyArt) }, set: { stored = $0 })) {
                ForEach(modes) { Text($0.label).tag($0) }
            }
            .frame(minHeight: 52)
            .disabled(reduceMotion)
            .accessibilityHint("Changes how the front cover moves")
            .accessibilityValue(reduceMotion ? "Still. Reduce Motion is on" : (modes.contains(stored) ? stored : .keyArt).label)
            .accessibilityIdentifier("coverMotion")
            #if INTERNAL
            // Closed only (Iris, #467): the cover is the closed device's front.
            if FrontCoverPreview.available && FrontCoverPreview.shows(pose: duo.pose) {
                Button("Show the front cover") { FrontCoverPreview.shared.open = true }
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("showFrontCover")
            }
            #endif
        } header: {
            Text("Front cover")
        } footer: {
            Text("When the Duo is closed, the Library opens on a cover of your latest updates. Key-art motion pauses in Low Power Mode. Reduce Motion keeps the cover still.")
        }
    }
}
