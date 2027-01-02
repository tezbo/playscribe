import SwiftUI
import OSLog

/// Contract v2 §11: a game is the Page (the release being read) and the Contents (the game's
/// chapters, search, releases and actions). The game book is one ArrangementView(.split), so the
/// system lays the two out for every pose: side by side in landscape, stacked in portrait, the
/// fold between them when folded, the Page alone when closed.

/// D-10: Contents on the left, Page on the right by default; "Swap sides" flips them, everywhere,
/// and persists (D-13).
enum ReadingSide {
    static let key = "pageOnLeft"
}

/// D-3: the selected release (or section) with its art band: Book's right page and Tabletop's standing half (R-7, 0.5.6).
struct PageView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.duo) private var duo
    @AppStorage(ReadingSide.key) private var pageOnLeft = false
    @State private var position = ScrollPosition(idType: String.self)
    @State private var liveOffset: CGFloat = 0
    @State private var insetTop: CGFloat = 0
    @State private var marks = ReadingPlace.Marks()
    @Environment(\.viewOnlyStage) private var viewOnly
    var gameID: String

    var body: some View {
        let chapter = model.section(gameID)
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                // Tabletop Gallery: the stage's art card is the one image (Iris on #556 at 6bc9f703: the art band above it showed
                // the same key art a second time, its logo cut off).
                // Book: the Contents page already opens with this art (ContentsView), so the reading page does not repeat it (Terry, 1 Dec).
                if duo.pose != .book, !(viewOnly && chapter == .gallery && !model.gallery(gameID).isEmpty) { PageArtBand(gameID: gameID) }
                // With no band above it, the reading page's first line keeps clear of the top edge (Iris, #724).
                if duo.pose == .book { Color.clear.frame(height: 12).accessibilityHidden(true) }
                StaleHint()
                Group {
                    switch chapter {
                    case .updates:
                        if let r = model.selectedRelease(gameID) {
                            VStack(alignment: .leading, spacing: 16) {
                                ReleasePage(release: r)
                                if let g = model.game(gameID) {
                                    Divider().overlay(PlayscribeRole.hairline)
                                    GameBasicsView(game: g).readingMark("mark-about")
                                }
                            }
                            .pageTurn(key: r.id)
                        } else if model.isMissingSelection(gameID) {
                            // The stage above the fold is view only: Tabletop shows this in the lower half instead.
                            if !viewOnly { MissingUpdateView(gameID: gameID) }
                        } else if let g = model.game(gameID) {
                            NoNotesPage(game: g)
                        }
                    case .news: NewsChapter(gameID: gameID)
                    case .world, .companion: EntriesChapter(gameID: gameID)
                    case .gallery: GalleryChapter(gameID: gameID)
                    case .mybook: MyBookChapter(gameID: gameID)
                    }
                }
                // Reading measure: 55 to 75 characters.
                .frame(maxWidth: 620, alignment: .leading)
                .padding(.leading, duo.hingeInset(20, facingHinge: !pageOnLeft))
                .padding(.trailing, duo.hingeInset(20, facingHinge: pageOnLeft))
            }
            .padding(.bottom, 24)
            .environment(\.readingMarks, marks)
            // The column is exactly what the scroll view proposes (its viewport beside the rail: 382 pt in Closed, 372 in Book) as
            // long as every child can shrink to it. A vertical scroll view centres content wider than its viewport, so one child
            // that could not (the PS4 update + Reported tag row at AX5, 514 pt) pushed the whole page 66 pt left under the screen
            // edge: "atch 5.01", a clipped "9 Oct", the share button behind the rail (Closed AX5, frame dump on 805ceb3). The tags
            // wrap (ReleaseTag) and the two links stack (SourceLinks) now, and a frame dump at e4833ee shows nothing wider than
            // the viewport. Do not pin the column to a measured width instead: a Color probe inside the content measured the
            // frame rail included (466; b8fbaad), and the scroll view's own geometry minus its insets came out 20 to 80 pt short
            // (57227e2); each one moved the page in some pose (R-2).
        }
        .clearsMessages()
        .scrollIndicators(.hidden)
        // D-2, T-5, D-10: the reading position is model state. Closing, opening, rotating or
        // swapping sides rebuilds this view; it comes back where the reader was.
        .scrollPosition($position)
        .tourBringsIntoView(.pageName, gameID: gameID, position: $position, offset: $liveOffset)
        .tourAlertsPinned(gameID: gameID, releaseID: model.section(gameID) == .updates ? model.selectedRelease(gameID)?.id : nil,
                          leadingFacesHinge: !pageOnLeft, trailingFacesHinge: pageOnLeft)
        .accessibilityIdentifier("pageScroll")
        // A stacked Page ends at the Contents' edge: dissolve the last lines instead of cutting
        // them mid-letter under the game title.
        .mask {
            if duo.pose == .closed { Rectangle() } else {
                VStack(spacing: 0) {
                    Rectangle()
                    LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 28)
                }
            }
        }
        // Track the offset locally and persist it only when scrolling settles: writing model
        // state every frame re-rendered the whole page and made long notes lag (Terry, 0.2.0).
        .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: { _, y in
            liveOffset = y
        }
        .onScrollGeometryChange(for: CGFloat.self) { $0.contentInsets.top } action: { _, top in insetTop = top }
        // Saved only when the reader scrolled: a restore's own scroll in a new layout settled at the top and saved that,
        // so the next pose change opened at the top (0.5.6, Mac walk 1c5ebfc steps 5 and 6).
        .onScrollPhaseChange { old, phase in
            guard phase == .idle, old == .interacting || old == .decelerating || old == .animating else { return }
            let key = anchorKey
            model.nav.anchors[ReadingPlace.offsetKey(key)] = String(Int(liveOffset))
            model.nav.anchors[key] = ReadingPlace.current(marks.tops, slack: insetTop + 1).map(ReadingPlace.encode)
                ?? String(Int(liveOffset))
        }
        .onAppear(perform: restore)
        .onChange(of: duo.pose) {
            #if INTERNAL
            NotificationService.shared.qaScheduleLog += "; place pose \(duo.pose) key \(anchorKey) saved \(model.nav.anchors[anchorKey] ?? "none") offset \(model.nav.anchors[ReadingPlace.offsetKey(anchorKey)] ?? "none") selected \(model.nav.selected?[gameID] ?? "none") paged \(model.nav.pagedPush?.ref.releaseID ?? "none")"
            #endif
            restore()
        }
        .onChange(of: duo.isLandscape) { restore() }
        // A new update on the Page starts at its top. A pushed release moved onto the Page by unfolding keeps the section it was
        // read at (RootView copies it here; 0.5.6 hotfix).
        .onChange(of: model.nav.selected?[gameID]) { _, new in
            if let new, ReadingPlace.mark(model.nav.anchors[anchorKey])?.hasPrefix("mark-\(new)-") == true { restore(); return }
            // The update unfolding moved here, read between its title and its first section: no section to return to, so its pixel offset (bug-075).
            if let new, model.nav.pagedPush?.ref.releaseID == new, let a = model.nav.anchors[anchorKey], ReadingPlace.mark(a) == nil, Double(a) != nil { restore(); return }
            position.scrollTo(edge: .top)
        }
        .background(PlayscribeRole.bg)
        .foldAudited()
    }

    private var anchorKey: String { "page-\(gameID)-\(model.section(gameID).rawValue)" }

    private func restore() {
        // The tour's step 1 is about this update's name, so the page starts there, not at the place the fold brought (run 53252175073).
        if let id = model.nav.selected?[gameID], model.tourTipShowing(for: id) { position.scrollTo(edge: .top); return }
        let saved = model.nav.anchors[anchorKey]
        let mark = ReadingPlace.mark(saved)
        let y = (mark == nil ? saved : model.nav.anchors[ReadingPlace.offsetKey(anchorKey)]).flatMap(Double.init) ?? 0
        guard y > 0 || mark != nil else { return }
        // After layout, so the content has its new height. A pixel offset means another place in another layout, so the
        // section the reader was in wins; the offset only stands when this layout has no such section.
        Task { @MainActor in
            if y > 0 { position.scrollTo(y: y) }
            guard let mark else { return }
            try? await Task.sleep(for: .milliseconds(300))
            position.scrollTo(id: mark, anchor: .top)
        }
    }
}

private struct ExtensionUnlessSlim: ViewModifier {
    var slim: Bool
    @ViewBuilder func body(content: Content) -> some View {
        if slim { content } else { content.backgroundExtensionEffect() }
    }
}

/// The art band at the top of the Page, extended under the rail. The faded key-art header is the
/// default (A8, header-fade handoff): key art top-trailing under a left and a bottom fade into
/// ink; a portrait cover alone sits right over a blurred copy of itself; no art at all falls back
/// to the Playscribe landscape.
struct PageArtBand: View {
    @Environment(AppModel.self) private var model
    @Environment(\.duo) private var duo
    var gameID: String
    /// The art drawn on under the rail with the system's extension effect. The one-column page turns it off: there the
    /// effect showed as a blurred smear at the band's trailing edge (design sign on the ab38d5c harness still).
    var extendsUnderRail = true
    /// Closed landscape is wide and short (594 x 432 pt): a fixed 170 pt band took 40% of the screen and the
    /// extension effect stretched catalogue art past it (Terry, 0.5.0 build 6). There it is a slim, clipped band.
    private var slim: Bool { duo.isLandscape && duo.pose == .closed }
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Iris, #529 (std / AX5): Closed portrait 130 / 84, Closed landscape 88 / 52, Open, Open portrait and Book 170 / 110.
    static func height(pose: Pose, landscape: Bool, ax: Bool) -> CGFloat {
        switch pose {
        case .closed: landscape ? (ax ? 52 : 88) : (ax ? 84 : 130)
        default: ax ? 110 : 170
        }
    }
    static func runsUnderRail(pose: Pose, landscape: Bool, ax: Bool) -> Bool { pose == .closed && (landscape || !ax) }
    /// Iris on #1057: 0.3 in a band 130 pt or taller; 0.15 in the shorter ones (Closed landscape 88, the AX bands), where faces
    /// sat on the top edge at 0.3. Index games such as GTA VI have no per-game value, so the band's height decides.
    static func defaultFocusY(bandHeight: CGFloat) -> Double { bandHeight >= 130 ? 0.3 : 0.15 }
    static func cropAnchor(_ game: CatalogGame?, bandHeight: CGFloat = 130) -> UnitPoint {
        #if INTERNAL
        // QA (`-qaHeaderCentre YES`): the old centre crop, for before stills in the same run (bug-189).
        if UserDefaults.standard.bool(forKey: "qaHeaderCentre") { return .center }
        #endif
        return UnitPoint(x: 0.5, y: min(max(game?.headerFocusY ?? defaultFocusY(bandHeight: bandHeight), 0), 1))
    }

    var body: some View {
        let game = model.game(gameID)
        let asset = model.backdrop(gameID, chapter: model.section(gameID), tall: false)
        // bug-197 (product owner, beta 6: Baldur's Gate 3 "was never fixed"): a bundled cover with no bundled key art drew the small
        // cover on a blur even when the index has the game's wide key art. The wide art wins; the cover header is only for a game
        // with no wide art anywhere.
        // A cover the player picked in Gallery stays their pick.
        let wide = game?.heroArtURL != nil && model.data.selectedArtwork[gameID] == nil
        let coverOnly = asset != nil && asset == game?.coverAsset && asset != game?.heroAsset && !wide
        let artAsset = asset != nil && asset == game?.coverAsset && asset != game?.heroAsset && wide ? nil : asset
        let hasArt = asset != nil || game?.heroArtURL != nil || game?.coverURL != nil
        Group {
            if coverOnly || (asset == nil && !wide && game?.coverURL != nil) {
                // Closed: the band runs on under the rail, so the thumbnail keeps clear of that strip (bug-076, Quinn on 381234).
                CoverHeader(game: game, asset: asset)
            } else {
                // bug-189 (Iris): a centre crop of wide key art in this short band cut the heads off (GTA VI's Jason and Lucia,
                // product owner on beta 5); the crop holds 30% down (15% in a short band), or the game's own headerFocusY.
                ArtView(asset: artAsset, game: game, cropAnchor: Self.cropAnchor(game, bandHeight: Self.height(pose: duo.pose, landscape: duo.isLandscape, ax: typeSize.isAccessibilitySize)))
                    .modifier(hasArt ? FadeMask() : FadeMask(enabled: false))
            }
        }
        .frame(height: Self.height(pose: duo.pose, landscape: duo.isLandscape, ax: typeSize.isAccessibilitySize))
        .frame(maxWidth: .infinity)
        .clipped()
        .modifier(ExtensionUnlessSlim(slim: slim || !extendsUnderRail))
        // bug-076 (Iris, Closed): the art runs to the trailing screen edge, behind the rail column, as the update page's does in
        // portrait. The rail's controls keep their own glass; nothing else moves. Other poses keep their band as it was.
        // bug-273: at accessibility sizes the Closed portrait band is so short it ends between the clock and the Wi-Fi ring, and no one glyph
        // colour reads on both, so there it stops at the rail and the clock stands on the page.
        .ignoresSafeArea(.container, edges: Self.runsUnderRail(pose: duo.pose, landscape: duo.isLandscape, ax: typeSize.isAccessibilitySize) ? .trailing : [])
        // Stopped there, its edge lines up with the text and cards under it (Iris): the page's own 20 pt inset.
        .padding(.trailing, duo.pose == .closed && !Self.runsUnderRail(pose: duo.pose, landscape: duo.isLandscape, ax: typeSize.isAccessibilitySize) ? 20 : 0)
        .accessibilityHidden(true)
    }
}

/// Two gradients, no hard edge: left to right from ink to clear at 55%, bottom clear at 55% to ink.
/// Dark only. In light the art shows at full strength with a clean edge: faded into cream it read washed out (Iris on #617).
struct FadeMask: ViewModifier {
    var enabled = true
    @Environment(\.colorScheme) private var scheme
    func body(content: Content) -> some View {
        if scheme == .light {
            content
        } else if enabled {
            content
                .overlay(LinearGradient(stops: [.init(color: PlayscribeRole.bg, location: 0), .init(color: .clear, location: 0.55)],
                                        startPoint: .leading, endPoint: .trailing))
                .overlay(LinearGradient(stops: [.init(color: .clear, location: 0.55), .init(color: PlayscribeRole.bg, location: 1)],
                                        startPoint: .top, endPoint: .bottom))
        } else {
            content.overlay(alignment: .bottom) {
                LinearGradient(colors: [.clear, PlayscribeRole.bg], startPoint: .top, endPoint: .bottom).frame(height: 60)
            }
        }
    }
}

/// Step 3 of the ladder, for a game with no wide art (bug-197, Iris): no blur, no title (the page title sits right below). The
/// band is one flat colour, the cover's dominant hue darkened until light text on it measures at least 4.5:1 (CoverTone), and the
/// cover sits sharp in its centre at the band's height less 16 pt above and below, with a hairline edge and a soft shadow, like a
/// boxed game on a plain shelf. The band is a hero ground: the same in light and dark, with light status content over it.
struct CoverHeader: View {
    var game: CatalogGame?
    var asset: String?
    @State private var image: UIImage?
    @State private var tone: Color?
    static let margin: CGFloat = 16

    var body: some View {
        GeometryReader { geo in
            ZStack {
                (tone ?? PlayscribeColor.heroGround)
                coverView.frame(height: max(0, geo.size.height - Self.margin * 2))
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
        }
        .statusBarArt("cover band")
        .task(id: asset ?? game?.coverURL?.absoluteString ?? "") { await loadTone() }
    }

    @ViewBuilder private var coverView: some View {
        Group {
            if let image { Image(uiImage: image).resizable() }
            else if let asset { Image(asset).resizable() }
            else { PlayscribeColor.onDarkSelectedFill.aspectRatio(3.0 / 4.0, contentMode: .fit) }
        }
        .scaledToFit()
        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(Color.white.opacity(0.18), lineWidth: 0.5))
        .shadow(color: .black.opacity(0.35), radius: 8, y: 3)
    }

    private func loadTone() async {
        var img: UIImage?
        if let asset { img = UIImage(named: asset) }
        else if let url = game?.coverURL { img = await CoverImageCache.shared.load(url, maxPixel: 480) }
        guard let img else { return }
        image = asset == nil ? img : nil
        if let c = CoverTone.dominant(img) { tone = Color(uiColor: CoverTone.band(for: c)) }
    }
}

/// One release on the Page: header, then GR-3's story-first body, with spoilers inline (D-6).
struct ReleasePage: View {
    @Environment(AppModel.self) private var model
    /// Height of the copyable version line's text, to sit the reported note under the text rather than under its 44 pt hit frame.
    @State private var versionTextHeight: CGFloat = 0
    /// polish-reported-note-spacing (Iris, #744 sign): the note sits about half as far under the Reported line as the gap above
    /// Checked (13 pt at std, Closed portrait 29f7471): 2 pt stack spacing plus this.
    @ScaledMetric(relativeTo: .subheadline) private var noteGap: CGFloat = 4
    @Environment(\.duo) private var duo
    var release: Release
    /// bug-106b (Iris, #848): the page shown in place at the top of What's new, under the game title and the section bar. Its patch name
    /// is one step lighter (Title, 28 pt) so the page has one head, and from AX3 the Share button is a leading 44 pt row after the
    /// Checked line instead of standing alone beside a wrapped title.
    var inPlace = false
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Card A: the patch name is the page's largest text, "New" ends its row only while unread, then headline, one row with the
    /// date and read time, one PS5 status block, then the notes. No dot separators, no game line (the art names the game).
    static let nameFont = Font.custom("InstrumentSans-Bold", size: 40, relativeTo: .largeTitle)
    static let inPlaceNameFont = Font.custom("InstrumentSans-Bold", size: 28, relativeTo: .title)
    /// Share sits beside the title unless the type is large: always at standard sizes; in place also through AX2.
    private var shareBesideTitle: Bool { !typeSize.isAccessibilitySize || (inPlace && typeSize < .accessibility3) }

    @ViewBuilder private func nameRow(_ r: Release) -> some View {
        let unread = model.isUnread(r)
        // Whole words always; the name never shrinks below the headline (22 pt).
        VStack(alignment: .leading, spacing: 6) {
            // r054-release-title-cap-std: at most 6 lines at standard sizes, 4 at accessibility sizes (a 40 pt title is tall); whole words
            // and "…", the full title stays in the VoiceOver label (WholeWordText keeps it).
            WholeWordText(text: r.displayName, font: inPlace || typeSize.isAccessibilitySize ? Self.inPlaceNameFont : Self.nameFont, lines: typeSize.isAccessibilitySize ? 4 : 6, color: nil)
                .tourSpot(.pageName, update: r.id)
                .accessibilityAddTraits(.isHeader).accessibilityIdentifier("releaseTitle")
            if unread {
                Text("New").font(PlayscribeFont.caption.weight(.bold)).foregroundStyle(PlayscribeRole.newText)
                    .accessibilityIdentifier("releaseNew")
            }
            // bug-136 (Iris): the notes arrived while this update was open. Quiet: secondary text, no chip, no fill.
            if model.showsNotesJustAdded(r) {
                Text(AppModel.notesJustAddedLine).font(PlayscribeFont.subheadline).foregroundStyle(PlayscribeRole.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("notesJustAdded")
            }
        }
    }


    var body: some View {
        let r = release
        let ps5Page = r.isPS5Listed
        let status = PS5StatusLines.page(r, inPlace: inPlace)
        VStack(alignment: .leading, spacing: 12) {
            // Tabletop only: the header is capped at AX3 when the setting is AX4 or AX5, so the lower half is not all header; the notes
            // below keep the reader's full size (Iris, #529: AX5 still gates).
            VStack(alignment: .leading, spacing: 12) {
            // bug-156 theme 2 (Jun, items 2 and 3): at AX5 a three-line name took about 250 pt and the headline lost its end ("... (previously
            // 10s)"), so no date or PS5 status reached the first screen. The name (28 pt, as in place) and the headline stop growing at AX2 (the date, the
            // status and the notes keep the reader's size) and the headline may run to 5 lines, so its whole sentence shows.
            Group {
            HStack(alignment: .top, spacing: 8) {
                nameRow(r)
                Spacer(minLength: 0)
                if r.isPS5Listed && shareBesideTitle { ShareUpdateButton(release: r) }
            }
            .tourSpot(.pageBlock, update: r.id)
            if let h = ps5Page ? r.ps5Headline : r.headline {
                WholeWordText(text: h, font: PlayscribeFont.title2, lines: typeSize.isAccessibilitySize ? 5 : 3, color: nil)
                    .tourSpot(.pageBlock, update: r.id)
            }
            }
            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
            // No headline in the feed: no subtitle at all, never a filler (bug-078). Date and read time share one row (a gap, not a dot); at AX sizes they stack.
            let dateRow = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) : AnyLayout(HStackLayout(spacing: 12))
            // bug-156 theme 2, second pass: at AX sizes Share no longer takes a row of its own (68 pt with its gaps): it ends the date row,
            // and the date and read time stop at AX2 (Iris: not larger than the headline), so the PS5 status reaches the first screen (lane stills 49670872690: the date
            // was on it, the status still under the fold).
            HStack(alignment: .top, spacing: 8) {
                dateRow {
                    DateText((r.isPS5Listed ? r.ps5Date : r.latestDate).shortDay)
                    if let read = r.readTimeLabel(ps5Page: ps5Page) {
                        Text(read.text).accessibilityLabel(read.spoken)
                    }
                }
                .font(PlayscribeFont.subheadline).foregroundStyle(PlayscribeRole.textSecondary)
                .dynamicTypeSize(...(typeSize.isAccessibilitySize ? DynamicTypeSize.accessibility2 : DynamicTypeSize.accessibility5))
                if r.isPS5Listed && !shareBesideTitle && !inPlace {
                    Spacer(minLength: 0)
                    ShareUpdateButton(release: r)
                }
            }
            .tourSpot(.pageBlock, update: r.id)
            // Closed's update page is a pushed page with no More: the copy glyph sits inline at the end of the version line, beside the
            // number it copies (Iris, #731). Other poses carry Copy PS5 version in More.
            if duo.pose == .closed, status.version != nil, r.copyablePS5Version != nil {
                VStack(alignment: .leading, spacing: 2) {
                    DateText(status.primary).font(PlayscribeFont.subheadline.weight(.semibold))
                        .accessibilityIdentifier("ps5Status")
                    if let v = status.version {
                        Button { model.copyPS5Version(r) } label: {
                            (Text(v.keepingVersionsTogether).foregroundStyle(PlayscribeRole.textSecondary)
                                + Text("\u{00A0}") + Text(Image(systemName: "doc.on.doc")).foregroundStyle(PlayscribeRole.action))
                                .font(PlayscribeFont.subheadline).monospacedDigit()
                                .multilineTextAlignment(.leading)
                                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { versionTextHeight = $0 }
                                .frame(minHeight: 44, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .tappableFrame()
                        .accessibilityLabel("Copy PS5 version \(r.copyablePS5Version ?? "")")
                        .accessibilityIdentifier("copyPS5Version")
                    }
                    if let n = status.note {
                        // The 44 pt frame pads the version text by (44 - text) / 2 below it; lift the note by that, so the gap is the text's.
                        Text(n).font(PlayscribeFont.subheadline).foregroundStyle(PlayscribeRole.textSecondary).fixedSize(horizontal: false, vertical: true)
                            .padding(.top, noteGap - max(0, 44 - versionTextHeight) / 2)
                            // It overlaps the bottom of the copy button's 44 pt frame: read-only text, so taps go to the button (Iris, #749).
                            .allowsHitTesting(false)
                    }
                }
                .copyablePS5Version(r, model: model)
                .tourSpot(.pageBlock, update: r.id)
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    DateText(status.primary).font(PlayscribeFont.subheadline.weight(.semibold))
                    if let v = status.version {
                        if status.versionIsSentence {
                            // A press-only number carries its hedge in the same line ("Version 01.019.000, not confirmed by the
                            // publisher."): it wraps by words and is never cut (copy-reported-update-version-line).
                            Text(v.keepingVersionsTogether).font(PlayscribeFont.subheadline).monospacedDigit().foregroundStyle(PlayscribeRole.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        } else {
                            Text(v.keepingVersionsTogether).font(PlayscribeFont.subheadline).monospacedDigit().lineLimit(1).minimumScaleFactor(typeSize.isAccessibilitySize ? 0.6 : 1).foregroundStyle(PlayscribeRole.textSecondary)
                        }
                    }
                    if let n = status.note { Text(n).font(PlayscribeFont.subheadline).foregroundStyle(PlayscribeRole.textSecondary).fixedSize(horizontal: false, vertical: true).padding(.top, noteGap) }
                }
                .accessibilityElement(children: .ignore).accessibilityLabel(status.spoken)
                .accessibilityAddTraits(.isStaticText)   // read as text, never audited as a control (d194c511)
                .accessibilityIdentifier("ps5Status")
                // Copy the console's own number to paste or check against a PS5: long-press (or the VoiceOver action) on the status block.
                .copyablePS5Version(r, model: model)
                .tourSpot(.pageBlock, update: r.id)
            }
            // Honest-miss state 4: every update page says when it was checked, unless the no-notes text already gives the time.
            if r.isPS5Listed && !HonestMiss.hasNoNotes(r) {
                DateText(model.timeLine(r.gameID)).font(PlayscribeFont.subheadline).foregroundStyle(PlayscribeRole.textSecondary)
                    .accessibilityLabel(model.timeLineSpoken(r.gameID))
                    .accessibilityIdentifier("checkedLine")
                    .tourSpot(.pageBlock, update: r.id)
            }
            if inPlace, r.isPS5Listed, !shareBesideTitle { HStack { ShareUpdateButton(release: r); Spacer(minLength: 0) } }
            }
            .dynamicTypeSize(...(duo.pose == .tabletop ? DynamicTypeSize.accessibility3 : DynamicTypeSize.accessibility5))
            ForYouCard(release: r).tourSpot(.pageBlock, update: r.id)
            if r.notes.contains(where: { $0.items.contains { $0.spoiler == true } }) {
                SpoilerLine(gameID: r.gameID).tourSpot(.pageBlock, update: r.id)
            }
            ReleaseBody(release: r, headerInPage: true)
            // The link row ends the notes (V-3: it names its destination by brand).
            SourceLinks(release: r)
        }
        .modifier(TourBookPromptWait(releaseID: r.id))
        .id(r.id)
    }
}



/// D-6: "Story spoilers hidden" with a Show button, only when the release has spoilers.
struct SpoilerLine: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    var gameID: String
    var body: some View {
        let shown = model.spoilersShown(gameID)
        Button {
            model.setSpoilersShown(gameID, !shown)
            model.show(Toast(text: shown ? "Spoilers hidden" : "Spoilers shown"))
        } label: {
            // At accessibility sizes the label takes the full width in whole words and the Show button sits under it,
            // on its own 44 pt line, so the label never breaks by letter and the button is never cut by the next row.
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 8))
            layout {
                HStack(spacing: 8) {
                    Image(systemName: shown ? "eye" : "eye.slash")
                    Text(shown ? "Story spoilers shown" : "Story spoilers hidden").foregroundStyle(PlayscribeRole.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text(shown ? "Hide" : "Show").fontWeight(.semibold)
                    .frame(minHeight: 44, alignment: .leading)
            }
            .font(PlayscribeFont.subheadline)
            .foregroundStyle(PlayscribeRole.action)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .tappableFrame()
    }
}

/// GR-1: never an empty game.
struct NoNotesPage<Contents: View>: View {
    @Environment(AppModel.self) private var model
    var game: CatalogGame
    /// Closed: the Contents, drawn above About as on a page with notes.
    @ViewBuilder var contents: () -> Contents
    init(game: CatalogGame, @ViewBuilder contents: @escaping () -> Contents = { EmptyView() }) {
        self.game = game
        self.contents = contents
    }
    var body: some View {
        // Terry: a game never opens blank. With no updates, it leads with its release.
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                // bug-156 item 1: at AX5 this line took three lines in title size and pushed the honest-miss line under the
                // bottom edge of Closed's first screen. bug-271: capped alone (at AX1) it read smaller than the lines under it, so the
                // whole block stops at AX3, as the name above it does, and the heading stays the larger.
                DateText(game.ps5AvailabilityLine).font(PlayscribeFont.title3)
                NoUpdatesLine(gameID: game.id)
            }
            .dynamicTypeSize(...DynamicTypeSize.accessibility3)
            contents()
            GameBasicsView(game: game)
        }
    }
}

/// The game's own information: genres, launch trailer, description and story.
/// The game's official website and patch notes (info links); Link opens the default browser.
/// In the Contents, so in Tabletop they're on the flat half.
struct GameLinks: View {
    @Environment(AppModel.self) private var model
    var game: CatalogGame
    /// The row's available width and the width both links need side by side. FlowLayout reported one row's height
    /// when asked with no width and then wrapped when placed, so the second link landed under the chip row
    /// (Open and Book, std, r052-contents-chips-overlap). Here the stack is chosen from measured widths, so the
    /// height always belongs to the layout that is drawn; until measured it is the tall, safe one.
    @State private var available: CGFloat = 0
    @State private var needed: CGFloat = .infinity
    var body: some View {
        let links = game.igdbID.flatMap { GameInfoStore.shared.basics[$0] }?.links
        if links?.official != nil || links?.patchNotes != nil {
            let layout = needed <= available ? AnyLayout(HStackLayout(spacing: 24)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
            layout { items(links) }
                .frame(maxWidth: .infinity, alignment: .leading)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { available = $0 }
                .background(
                    HStack(spacing: 24) { items(links) }
                        .fixedSize()
                        .hidden()
                        .accessibilityHidden(true)
                        .auditActive(false)  // a measure, not a control: its frames must not reach the overlap check
                        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { needed = $0 }
                )
                .font(PlayscribeFont.subheadline)
                .foregroundStyle(PlayscribeRole.action)
        }
    }

    @ViewBuilder private func items(_ links: GameBasics.Links?) -> some View {
        if let url = links?.official {
            Link(destination: url) { Label("Official website", systemImage: "arrow.up.right.square").frame(minHeight: 44).contentShape(Rectangle()) }.tappableFrame()
        }
        if let url = links?.patchNotes {
            Link(destination: url) { Label(LinkHost.patchNotesLabel(url, steamHasPS5Notes: model.steamHasPS5Notes(game.id)), systemImage: "arrow.up.right.square").frame(minHeight: 44).contentShape(Rectangle()) }.tappableFrame().accessibilityHint("Opens in browser")
        }
    }
}

/// Tabletop: the genres under the title in the lower half (Iris, bug-tabletop-game-details-missing), as capsules that open the Library on that genre. Hidden with no genres.
struct GameGenresLine: View {
    var game: CatalogGame
    var body: some View {
        let info = game.igdbID.flatMap { GameInfoStore.shared.basics[$0] }
        let genres = info?.genres ?? game.igdbID.flatMap { UpcomingStore.shared.extras[$0] }?.genres ?? []
        if !genres.isEmpty {
            // s-08: the lower half is where controls live, so each genre is a tappable capsule here (the stage stays view only).
            FlowLayout(spacing: 8) { ForEach(genres, id: \.self) { g in GenreLink(genre: g) } }
        }
    }
}

/// Tabletop's end of the lower panel, after Contents: About (three lines, More in place), the link rows, You might also like.
struct TabletopGameTail: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var open = false
    @State private var storyOpen = false
    var game: CatalogGame
    var body: some View {
        let info = game.igdbID.flatMap { GameInfoStore.shared.basics[$0] }
        let summary = (info?.summary ?? game.igdbID.flatMap { UpcomingStore.shared.extras[$0] }?.summary).map { game.aboutText($0) }
        VStack(alignment: .leading, spacing: 14) {
            if let summary {
                Text("About").font(PlayscribeFont.headline).accessibilityAddTraits(.isHeader)
                if open { LinkedTextView(text: summary).font(PlayscribeFont.body) }
                else { WholeWordText(text: LinkedText.clean(summary), font: PlayscribeFont.body, lines: 3, color: nil) }
                Button(open ? "Less" : "More") {
                    if reduceMotion { open.toggle() } else { withAnimation(.snappy) { open.toggle() } }
                }
                .font(PlayscribeFont.subheadline.weight(.semibold)).frame(minWidth: 44, minHeight: 44).contentShape(Rectangle()).tappableFrame()
                .accessibilityIdentifier("aboutMore")
            }
            // Story, as the Page's About section carries it in every other pose (PP-1: Closed had it, Tabletop did not).
            if let story = info?.storyline {
                Text("Story").font(PlayscribeFont.headline).accessibilityAddTraits(.isHeader)
                if storyOpen { LinkedTextView(text: story).font(PlayscribeFont.body) }
                else { WholeWordText(text: LinkedText.clean(story), font: PlayscribeFont.body, lines: 4, color: nil) }
                Button(storyOpen ? "Less" : "More") {
                    if reduceMotion { storyOpen.toggle() } else { withAnimation(.snappy) { storyOpen.toggle() } }
                }
                .font(PlayscribeFont.subheadline.weight(.semibold)).frame(minWidth: 44, minHeight: 44).contentShape(Rectangle()).tappableFrame()
                .accessibilityIdentifier("storyMore")
            }
            GameLinks(game: game)
            SimilarGamesRow(game: game, limit: 3)
        }
        .padding(.top, 4)
        .task(id: game.igdbID) { if let id = game.igdbID { await GameInfoStore.shared.load(igdbID: id) } }
    }
}

struct GameBasicsView: View {
    /// The game's trailers as About lists them: up to three, one per title (the feed can carry two cuts named "Launch
    /// Trailer"). Also Tabletop's stage tile and "Play trailer" (bug-tabletop-trailer-tile-missing).
    @MainActor static func trailers(_ game: CatalogGame) -> [GameBasics.Video] {
        let info = game.igdbID.flatMap { GameInfoStore.shared.basics[$0] }
        let fallback = game.igdbID.flatMap { UpcomingStore.shared.extras[$0] }
        let videos = info?.videos ?? fallback?.trailerId.map { [GameBasics.Video(youtubeId: $0, name: "Trailer")] } ?? []
        let unique = videos.reduce(into: [GameBasics.Video]()) { out, v in if !out.contains(where: { $0.name == v.name }) { out.append(v) } }
        return Array(unique.prefix(3))
    }

    static let noDetailsLine = "More about this game isn’t available yet."
    /// True when nothing about the game can be shown: no About, no Story, no genres, no trailer, no links.
    static func hasNoDetails(info: GameBasics?, summary: String?, trailers: Int) -> Bool {
        summary == nil && info?.storyline == nil && (info?.genres ?? []).isEmpty && trailers == 0
            && info?.links?.official == nil && info?.links?.patchNotes == nil
    }

    @Environment(\.duo) private var duo
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(AppModel.self) private var model
    var game: CatalogGame
    @State private var storyOpen = false
    private var store: GameInfoStore { .shared }

    var body: some View {
        let info = game.igdbID.flatMap { store.basics[$0] }
        // A game not in the catalogue still opens with what the upcoming feed carries.
        let fallback = game.igdbID.flatMap { UpcomingStore.shared.extras[$0] }
        let genres = info?.genres ?? fallback?.genres ?? []
        let summary = (info?.summary ?? fallback?.summary).map { game.aboutText($0) }
        let videos = Self.trailers(game)
        VStack(alignment: .leading, spacing: 14) {
            if let move = fallback?.move?.line {
                DateText(move).font(PlayscribeFont.subheadline.weight(.semibold)).foregroundStyle(PlayscribeRole.action)
            }
            if !genres.isEmpty {
                // s-08: each genre is a link to the Library filtered to it (status chip on All). Bordered, not filled: only "New update"
                // is filled. Wraps on whole words (Iris: Tabletop AX5 showed only "Role-playing"). The upper stage's line stays plain text.
                FlowLayout(spacing: 8) {
                    ForEach(genres, id: \.self) { g in GenreLink(genre: g) }
                }
            }
            if !videos.isEmpty {
                ForEach(videos, id: \.youtubeId) { v in TrailerRow(video: v, gameID: game.id) }
            }
            // The slot is always reserved: when the details did not load, say so and offer Retry.
            if info == nil, let id = game.igdbID, store.failedShards.contains(id % 100) {
                HStack {
                    Text("Details need a connection").font(PlayscribeFont.subheadline).foregroundStyle(PlayscribeRole.textSecondary)
                    Spacer(minLength: 0)
                    Button { Task { await store.load(igdbID: id) } } label: { Text("Retry").frame(minWidth: 44, minHeight: 44).contentShape(Rectangle()) }
                        .font(PlayscribeFont.subheadline.weight(.semibold)).foregroundStyle(PlayscribeRole.action)
                        .tappableFrame()
                }
                .padding(.horizontal, 14)
                .background(PlayscribeRole.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            // Closed has no Contents panel, so the links sit with the basics.
            if duo.pose == .closed { GameLinks(game: game) }
            if let summary {
                Text("About").font(PlayscribeFont.headline)
                LinkedTextView(text: summary).font(PlayscribeFont.body)
            }
            if let story = info?.storyline {
                Text("Story").font(PlayscribeFont.headline)
                // Collapsed: four lines ending on a whole word (G-8), never "conflicts swe…". Open: the full text with its links.
                if storyOpen { LinkedTextView(text: story).font(PlayscribeFont.body) }
                else { WholeWordText(text: LinkedText.clean(story), font: PlayscribeFont.body, lines: 4, color: nil) }
                Button(storyOpen ? "Less" : "More") { withAnimation(Motion.moving(.snappy)) { storyOpen.toggle() } }
                    .font(PlayscribeFont.subheadline.weight(.semibold)).frame(minWidth: 44, minHeight: 44).contentShape(Rectangle()).tappableFrame()
            }
            // A game with no details is never blank: one line says more is coming.
            if Self.hasNoDetails(info: info, summary: summary, trailers: Self.trailers(game).count),
               !(game.igdbID.map { store.failedShards.contains($0 % 100) } ?? false) {
                Text(Self.noDetailsLine).font(PlayscribeFont.subheadline).foregroundStyle(PlayscribeRole.textSecondary)
                    .accessibilityIdentifier("noDetailsLine")
            }
            SimilarGamesRow(game: game)
        }
        .task(id: game.igdbID) { if let id = game.igdbID { await store.load(igdbID: id) } }
    }
}

/// "You might also like": up to 8 PS5 games related to this one, none already in the library.
/// Hidden when empty; a failed load shows nothing (0.5.0 item 18).
struct SimilarGamesRow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    var game: CatalogGame
    /// Tabletop shows up to 3 (Iris, bug-tabletop-game-details-missing); AX3 and up as a vertical list of 55 pt rows.
    var limit = 8
    @State private var choosing: CatalogGame?

    private var games: [CatalogGame] {
        let inLibrary = Set(model.data.collection.compactMap { model.game($0.gameID)?.igdbID })
        let similar = game.igdbID.flatMap { GameInfoStore.shared.basics[$0] }?.similar ?? []
        return similar.compactMap { s -> CatalogGame? in
            guard s.igdbId != game.igdbID, !inLibrary.contains(s.igdbId),
                  let e = PS5Index.shared.entry(igdb: s.igdbId) else { return nil }
            return PS5Index.shared.game(e)
        }.prefix(limit).map { $0 }
    }

    var body: some View {
        let list = games
        if !list.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("You might also like").font(PlayscribeFont.headline).accessibilityAddTraits(.isHeader)
                if typeSize >= .accessibility3 && limit < 8 {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(list) { g in
                            Button { choosing = g } label: {
                                HStack(spacing: 12) {
                                    TileCover(game: g).frame(width: 42, height: 56)
                                    WholeWordText(text: g.name.gluingTrailingNumeral, font: PlayscribeFont.subheadline, lines: 4)
                                    Spacer(minLength: 0)
                                }
                                .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(g.name)
                            .accessibilityHint("View it, or choose how to add it")
                            // The page's last controls when shown (gate #593: PageEndClearsTabBarTests checks them at the page end).
                            .accessibilityIdentifier("similarGame")
                            .tappableFrame()
                        }
                    }
                } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(list) { g in
                            Button { choosing = g } label: {
                                TileCover(game: g).frame(width: 104, height: 139)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(g.name)
                            .accessibilityHint("View it, or choose how to add it")
                            // The page's last controls when shown (gate #593: PageEndClearsTabBarTests checks them at the page end).
                            .accessibilityIdentifier("similarGame")
                            .tappableFrame()
                        }
                    }
                }
                .edgeFade(40)
                }
            }
            .confirmationDialog((choosing?.name ?? "").gluingTrailingNumeral, isPresented: Binding(get: { choosing != nil }, set: { if !$0 { choosing = nil } }), titleVisibility: .visible) {
                if let g = choosing {
                    // A plain look first (Terry, 0.5.4): opens the game page without filing it anywhere.
                    Button("View game") { model.browseGame(g) }
                    Button("Add to library") { model.addGame(g, status: .owned); model.openGame(g.id) }
                    Button("Add to watchlist") { model.addGame(g, status: .wishlist); model.openGame(g.id) }
                }
                Button("Cancel", role: .cancel) {}
            }
        }
    }
}

/// A game's trailer or Gallery video (not tied to a release). One presentation in every pose, so playback carries through pose
/// changes (P-2). Tabletop uses the same stage and transport as update videos (TT-4, R-11; Iris, 20 Nov): before 20 Nov it opened
/// in the lower-half panel with YouTube's own start screen, a view seen nowhere else (Terry).
struct TrailerView: View {
    @Environment(AppModel.self) private var model
    var videoID: String
    var name: String
    var gameID: String?
    @State private var controller: YouTubeController?
    /// R-13: our own full-bleed mode (Closed and Open).
    @State private var fullScreen = false
    /// Room for a two-line caption under the video, growing with Dynamic Type so a long name at AX5 is never pushed off.
    @ScaledMetric(relativeTo: .headline) private var captionRoom: CGFloat = 64
    var body: some View {
        NavigationStack {
            DuoReader { duo in
                Group {
                    if let controller {
                        if controller.failed {
                            VideoUnavailable(videoID: videoID, title: name, code: controller.errorCode, showsClose: duo.pose == .tabletop) { close() }
                        } else if duo.pose == .tabletop {
                            let game = gameID.flatMap { model.game($0) }
                            TabletopVideoStage(controller: controller,
                                               video: ReleaseVideo(youtubeID: videoID, label: name, duration: nil, posted: "", posterAsset: nil),
                                               game: game, gameName: game?.name ?? "", release: nil, onClose: close)
                        } else if fullScreen && FullBleedVideo.offered(in: duo.pose) {
                            // The video's own title, then the game (Iris's specBands), never the game twice.
                            let gameName = gameID.flatMap { model.game($0)?.name } ?? ""
                            FullBleedVideo(controller: controller, posterAsset: nil, game: gameID.flatMap { model.game($0) },
                                           title: name == gameName || gameName.isEmpty ? name : "\(name), \(gameName)",
                                           division: duo.division, occlusions: duo.occlusions) { fullScreen = false }
                        } else {
                            framed(controller)
                        }
                    }
                }
                .background(Color.black)
                .overlay(alignment: .bottomLeading) { VideoTimeProbe(controller: controller) }
                .onChange(of: [duo.pose == .tabletop, controller != nil, fullScreen], initial: true) {
                    // bug-071: in full screen our band controls drive the player, so YouTube's are off (controls=0).
                    controller?.setNativeControls(duo.pose != .tabletop && !fullScreen)
                }
                .onChange(of: FullBleedVideo.offered(in: duo.pose)) { _, offered in if !offered { fullScreen = false } }
                .toolbarVisibility(duo.pose == .tabletop || fullScreen ? .hidden : .automatic, for: .navigationBar)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(action: close) { Label("Close", systemImage: "xmark") }
                    }
                    if FullBleedVideo.offered(in: duo.pose), controller?.failed == false {
                        ToolbarItem(placement: .primaryAction) { FullBleedVideo.EnterButton { fullScreen = true } }
                    }
                }
            }
        }
        .onAppear { if controller == nil { controller = YouTubeController(videoID: videoID, nativeControls: model.livePose != .tabletop) } }
        .onDisappear { controller?.stop() }
    }

    /// Outside Tabletop (R-11, Iris 13 Nov): the player is 16:9, as wide as the area allows after a two-line caption, centred,
    /// with YouTube's own controls. No mirror outside Tabletop.
    private func framed(_ controller: YouTubeController) -> some View {
        GeometryReader { geo in
            let h = max(0, min(geo.size.width * 9 / 16, geo.size.height - captionRoom))
            VStack(spacing: 0) {
                Color.black.frame(width: h * 16 / 9, height: h)
                    .overlay { InlineVideoSurface(controller: controller, title: name) }
                    .overlay { VideoStartCover(controller: controller, posterAsset: nil, game: gameID.flatMap { model.game($0) }) }
                    .frame(maxWidth: .infinity)
                Text(name).font(PlayscribeFont.headline).foregroundStyle(.white)   // fixed-ground: the black player screen
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 16).padding(.top, 12)
                Spacer(minLength: 0)
            }
        }
        .overlay(alignment: .topLeading) { MirrorAudit(on: false) }
    }

    private func close() {
        controller?.stop()
        model.trailer = nil
    }
}

/// D-4, R-7 (0.5.6): the Contents, in Book and Tabletop (the one-column poses use GamePageColumn).
/// - Book, the left page: the game's art and title, the sections as a table of contents, search, Mark n read, the updates.
/// - Tabletop, the lower half: the section bar first and pinned (Card C), then (Companion) the World / Tips filter, which drives
///   the view-only stage above, then title, search, the section outline with Previous and Next, and the updates.
struct ContentsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.duo) private var duo
    @Environment(\.railWidth) private var railWidth
    @AppStorage(ReadingSide.key) private var pageOnLeft = false
    @State private var position = ScrollPosition(idType: String.self)
    @State private var anchorY: CGFloat = 0
    @State private var tocPinned = false
    /// polish-pose-change-scroll-anchor: the update list's place (a row and the distance into it), shared with the one-column page.
    @State private var marks = ReadingPlace.Marks()
    @State private var insetTop: CGFloat = 0
    @State private var liveOffset: CGFloat = 0
    var gameID: String

    /// polish-pose-change-scroll-anchor (Jun, beta 7: unfolding to Tabletop landed the list at the top of the page): the update list
    /// comes back at the row and the distance into it that the one-column page saved, the way GamePageColumn restores it.
    private func restoreList() {
        // Tabletop, and Book (bug-125: folding between Book and Open held upright keeps the list where the reader left it, Iris).
        guard model.section(gameID) == .updates, duo.pose == .tabletop || duo.pose == .book,
              let place = ReadingPlace.parseRowPlace(model.nav.anchors[ReadingPlace.listKey(gameID)]) else { return }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(150))
            position.scrollTo(id: place.id, anchor: .top)
            try? await Task.sleep(for: .milliseconds(250))
            let now = marks.tops[place.id] ?? 0
            position.scrollTo(y: liveOffset + now - (insetTop + 1) + CGFloat(place.within))
        }
    }

    private var leading: CGFloat { duo.hingeInset(16, facingHinge: pageOnLeft) }
    private var trailing: CGFloat { duo.hingeInset(16, facingHinge: !pageOnLeft) + railWidth }

    var body: some View {
        VStack(spacing: 0) {
            if duo.pose == .tabletop {
                VStack(alignment: .leading, spacing: 8) {
                    SectionBar(gameID: gameID)
                    CompanionFilter(gameID: gameID)
                }
                .padding(.leading, leading)
                .padding(.trailing, trailing)
                .padding(.top, 6)
                .background(PlayscribeRole.surface)
                .zIndex(1)
            }
            ScrollView {
                // Book: the table of contents is pinned under the title once it reaches the top, as the bar is in one column
                // (Card C: the sections never scroll away). Tabletop pins the bar above this scroll instead.
                LazyVStack(alignment: .leading, spacing: 14, pinnedViews: duo.pose == .book ? .sectionHeaders : []) {
                    // Book: the left page opens with the game's art, as the one-column page does.
                    if duo.pose == .book { PageArtBand(gameID: gameID) }
                    if duo.pose == .tabletop, model.section(gameID) == .updates {
                        TabletopUpdateState(gameID: gameID).padding(.leading, leading).padding(.trailing, trailing)
                    }
                    // Tabletop: the video rows come first in the lower panel, above the title and search (Iris order, #511). Inside
                    // the lazy list's body they were never built at AX5, where the head fills the panel (Mac at c072400: no
                    // "Play trailer" to reach).
                    if duo.pose == .tabletop, [.updates, .gallery].contains(model.section(gameID)) {
                        TabletopTrailerRow(gameID: gameID).padding(.leading, leading).padding(.trailing, trailing)
                    }
                    // Tabletop, Companion: the Trophies and Maps rows first in the lower panel's scroll, so a row that wraps at
                    // AX5 grows and pushes the rest down. Pinned under the bar they were held to 44 pt and overlapped (Quinn, 3c8ed67).
                    // Tabletop, News: the whole section, which the fold cut on the stage (Iris on #1102, bug-220).
                    if duo.pose == .tabletop { NewsPanelRows(gameID: gameID).padding(.leading, leading).padding(.trailing, trailing) }
                    if duo.pose == .tabletop { CompanionGlanceRows(gameID: gameID).padding(.leading, leading).padding(.trailing, trailing) }
                    if duo.pose == .tabletop { CompanionWorldRows(gameID: gameID).padding(.leading, leading).padding(.trailing, trailing) }
                    if duo.pose == .tabletop { CompanionLinkRows(gameID: gameID).padding(.leading, leading).padding(.trailing, trailing) }
                    if duo.pose == .tabletop { CompanionSourcesRows(gameID: gameID).padding(.leading, leading).padding(.trailing, trailing) }
                    // Book: the edge that faces the hinge keeps 24 pt clear of the division band (r054-book-gamepage-hinge-inset).
                    ContentsHead(gameID: gameID).padding(.leading, leading).padding(.trailing, trailing)
                        .background(alignment: .bottom) {
                            Color.clear.frame(height: 0)
                                .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named(PinnedSectionHeader.contentSpace)).minY } action: { anchorY = $0 }
                        }
                    Section {
                        ContentsBody(gameID: gameID).padding(.leading, leading).padding(.trailing, trailing)
                    } header: {
                        if duo.pose == .book {
                            // Pinned, the list fades out under it as in one column (Quinn, #521: "Patch 1.7" was sliced).
                            PinnedSectionHeader(gameID: gameID, ink: PlayscribeRole.bg, inset: 0, style: .contents, vertical: 6,
                                                anchorY: anchorY, gap: 14, pinned: $tocPinned,
                                                space: .named(PinnedSectionHeader.contentSpace))
                                .padding(.leading, leading).padding(.trailing, trailing)
                                .background(PlayscribeRole.bg)
                        }
                    }
                }
                .padding(.top, duo.pose == .book ? 0 : 14)
                .padding(.bottom, 14)
                // The header and its anchor are measured here, where the anchor's place survives the list dropping it (bug-125).
                .coordinateSpace(.named(PinnedSectionHeader.contentSpace))
            }
            // Tabletop only, as the Library shelf (#487): scrolled, the list's top edge cut a Contents row through its glyphs at
            // AX5 (Iris, 21efef8 still: "Better targeting, look-on…"). The panel is the surface role, so the edge is too.
            .modifier(ScrolledTopEdge(active: duo.pose == .tabletop, ink: PlayscribeRole.surface))
            .clearsMessages()
            .scrollPosition($position)
            .environment(\.readingMarks, marks)
            .onScrollGeometryChange(for: CGFloat.self) { $0.contentInsets.top } action: { _, top in insetTop = top }
            .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: { _, y in liveOffset = y }
            .onAppear(perform: restoreList)
            .tourBringsIntoView(.row, gameID: gameID, position: $position, offset: $liveOffset)
            .onChange(of: duo.pose) { restoreList() }
            // bug-193 (Terry, beta 6, Book): scrolled down, then another section picked, left the old offset on a page that is now
            // shorter, so the bar and the list were scrolled out of view and the page drew blank. As GamePageColumn does, a section change
            // goes back to the section's top: under the pinned bar once the bar has pinned, else where the page already is.
            .onChange(of: model.section(gameID)) {
                // The offset is read, not the pinned flag: the flag is what read wrong when the page went blank.
                if liveOffset > anchorY { position.scrollTo(y: max(0, anchorY)) }
            }
            // Saved here, restored in the one-column poses, Tabletop and Book (and so Open held upright, bug-125).
            .onScrollPhaseChange { old, phase in
                guard phase == .idle, old == .interacting || old == .decelerating || old == .animating, model.section(gameID) == .updates else { return }
                model.nav.anchors[ReadingPlace.listKey(gameID)] = ReadingPlace.rowPlace(marks.tops, slack: insetTop + 1)
            }
            .accessibilityIdentifier("contentsScroll")
            .scrollIndicators(.hidden)
        }
        // Book: the page colour, so the art fades into it as on the right page; Tabletop's lower half stays ink1.
        .background(duo.pose == .book ? PlayscribeRole.bg : PlayscribeRole.surface)
        .foldAudited()
    }
}

/// R-7 (0.5.6): Companion's World / Tips filter, only when the game has both kinds. On the page in Book and the one-column poses
/// (EntriesChapter); in Tabletop, where Companion sits on the view-only standing half, here in the lower half under the bar.
struct CompanionFilter: View {
    @Environment(AppModel.self) private var model
    var gameID: String

    var body: some View {
        let filters = GameSections.companionFilters(model.sectionContent(gameID))
        if model.section(gameID) == .companion, !filters.isEmpty {
            Picker("Companion shows", selection: Binding(get: { model.companionKind(gameID) ?? filters[0] },
                                                         set: { model.setCompanionKind(gameID, $0) })) {
                ForEach(filters, id: \.self) { Text(GameSections.filterTitle($0)).tag($0) }
            }
            .pickerStyle(.segmented)
            .frame(minHeight: 44)
            .tappableFrame()
            .accessibilityIdentifier("companionFilter")
        }
    }
}

/// Tabletop: the stage above the fold is view only, so the state of the update it shows (E-3, or no notes with the time line)
/// is the lower half's first line, directly under the section tabs and above Play trailer (Iris, #718 nit).
struct TabletopUpdateState: View {
    @Environment(AppModel.self) private var model
    var gameID: String

    var body: some View {
        if model.sourceSearchShown(gameID) {
            // Source on add: first in the lower half, with Retry here and not on the stage (nothing tappable above the fold).
            SourceSearchLine(gameID: gameID)
        } else if model.isMissingSelection(gameID) {
            MissingUpdateView(gameID: gameID)
        } else if let r = model.readerRelease(gameID), HonestMiss.hasNoNotes(r) {
            let unreadable = model.notesUnreadable(gameID)
            let line = unreadable ? HonestMiss.pageUnreadable : HonestMiss.pageLine(r)
            let notHeld = !unreadable && HonestMiss.notHeld(r)
            let detail = unreadable ? HonestMiss.pageUnreadableDetail : notHeld ? HonestMiss.notHeldLink : nil
            VStack(alignment: .leading, spacing: 2) {
                // bug-169: two plain lines for a game whose notes we can never read, in place of the "found yet" one.
                Text(line)
                if let detail { Text(detail) }
                DateText(model.timeLine(gameID))
            }
            .font(PlayscribeFont.subheadline).foregroundStyle(PlayscribeRole.textSecondary)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel([line, detail, model.timeLineSpoken(gameID)].compactMap { $0 }.joined(separator: " "))
            .accessibilityIdentifier("noPatchNotes")
            // bug-344: the page's own links are on the view-only stage, so the one this line names is here too.
            if notHeld { SourceLinks(release: r) }
            NotesLinkRow(gameID: gameID)
        } else if !model.ps5Releases(gameID).isEmpty {
            // Spec: the time line is on every update page. The stage is view only, so in Tabletop it leads the lower half; the list's
            // own line under its newest row is not drawn there (one time line per screen).
            DateText(model.timeLine(gameID)).font(PlayscribeFont.subheadline).foregroundStyle(PlayscribeRole.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityLabel(model.timeLineSpoken(gameID))
                .accessibilityIdentifier("checkedLine")
        }
    }
}

/// The Contents' head in Book and Tabletop: title and status, the game's links (Book), Add to library for a browsed game.
struct ContentsHead: View {
    @Environment(AppModel.self) private var model
    @Environment(\.duo) private var duo
    var gameID: String

    var body: some View {
        let game = model.game(gameID)
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    // r060 day-one (Iris): in Tabletop the install line is the lower half's first line, above the game title,
                    // plain secondary text; the standing half already carries the eyebrow and headline. Gone on the next visit.
                    if duo.pose == .tabletop, let note = model.readerRelease(gameID).flatMap(model.dayOneNote) {
                        Text(note)
                            .font(PlayscribeFont.subheadline)
                            // textSecondary, not .secondary (about 5:1): the one action the player needs (Iris on #506).
                            .foregroundStyle(PlayscribeRole.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("dayOneNote")
                            .accessibilitySortPriority(1)
                    }
                    GameTitleWithStatus(gameID: gameID, name: model.gameDisplayName(gameID))
                }
                Spacer(minLength: 8)
            }
            // Once per page (Terry): in Tabletop the links are on the Links panel instead.
            if duo.pose != .tabletop, let game { GameLinks(game: game) }
            // Tabletop (Iris, bug-tabletop-game-details-missing, #511): genres under the title; About, links and similar games at the end.
            if duo.pose == .tabletop, let game { GameGenresLine(game: game) }
            if model.entry(gameID) == nil, let game {
                Button("Add to library") { model.addGame(game, status: .watching) }
                    .buttonStyle(.borderedProminent).foregroundStyle(PlayscribeRole.onAction).hitTarget()
            }
        }
    }
}

/// The Contents' list: search, Mark n read, (Tabletop) the section outline, the updates.
struct ContentsBody: View {
    @Environment(AppModel.self) private var model
    @Environment(\.duo) private var duo
    var gameID: String

    var body: some View {
        let chapter = model.section(gameID)
        let game = model.game(gameID)
            VStack(alignment: .leading, spacing: 14) {
                // Tabletop, a game with no notes: search, the A to Z strip and Previous/Next have nothing to act on (Quinn, #426),
                // so they are not drawn; the list below says why there is nothing (NoUpdatesLine).
                let tabletopNoNotes = duo.pose == .tabletop && model.ps5Releases(gameID).isEmpty && model.pcOnlyReleases(gameID).isEmpty
                ComebackRow(gameID: gameID)
                if !tabletopNoNotes, model.hasNotesToSearch(gameID) || !model.noteQuery.isEmpty || model.noteLetter != nil { NotesSearchField(gameID: gameID) }
                if model.noteQuery.count >= 2 || (duo.pose == .tabletop && model.noteLetter != nil) {
                    InlineNoteResults(gameID: gameID)
                } else if chapter == .updates {
                    let unread = model.releases(gameID).filter(model.isUnread).count
                    if unread > 0 {
                        Button { model.markAllRead(gameID) } label: {
                            Label("Mark \(unread) read", systemImage: "envelope.open")
                                .font(PlayscribeFont.subheadline.weight(.semibold))
                                .frame(minHeight: 44)
                        }
                        .tappableFrame()
                    }
                    if duo.pose == .tabletop, !tabletopNoNotes {
                        TabletopOutline(gameID: gameID)
                    }
                    ReleaseTimeline(gameID: gameID)
                    if duo.pose == .tabletop, let game { TabletopGameTail(game: game) }
                }
                // Tabletop, Gallery: the stage is view only, so its videos' play rows are in the lower panel, first in the list
                // (ContentsView, R-11; Mac at 1f3ae6f).
            }
    }
}

/// D-10: flips Contents and Page; shown only when they're side by side.
struct SwapSidesButton: View {
    @Binding var pageOnLeft: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var glyph: String { Self.glyph(pageOnLeft: pageOnLeft) }
    static func glyph(pageOnLeft: Bool) -> String { pageOnLeft ? "swap-sides.left" : "swap-sides.right" }
    static func value(pageOnLeft: Bool) -> String { pageOnLeft ? "Reading on left" : "Reading on right" }

    /// D-10: the T-2 spring, or a cross-fade under Reduce Motion (T-4).
    private func swap() {
        withAnimation(reduceMotion ? .easeInOut(duration: 0.25) : .spring(duration: 0.45, bounce: 0.12)) { pageOnLeft.toggle() }
    }
    /// On the rail with the other actions (D-6, D-10): the glyph as the icon, "Swap sides" as the title.
    var body: some View {
        Button(action: swap) {
            Label { Text("Swap sides") } icon: { Image(glyph).renderingMode(.template) }
        }
        .accessibilityIdentifier("swapSides")
        // The toolbar turns this into a bar button, which drops accessibilityValue, so VoiceOver
        // hears the side as part of the label; Voice Control still answers to "Swap sides".
        .accessibilityLabel("Swap sides, \(SwapSidesButton.value(pageOnLeft: pageOnLeft).lowercased())")
        .accessibilityInputLabels(["Swap sides"])
        .accessibilityShowsLargeContentViewer { Label("Swap sides", image: glyph) }
    }
}

/// GR-4 in the Contents: search this game's notes, or all my games.
struct NotesSearchField: View {
    @Environment(AppModel.self) private var model
    @Environment(\.duo) private var duo
    @Environment(\.dynamicTypeSize) private var typeSize
    var gameID: String
    /// At accessibility sizes the placeholder is the short "Search notes" (Iris, r054 Tabletop AX5): "Search this game's n…" was cut
    /// mid-word. Standard sizes keep the scoped wording.
    private var prompt: String {
        if typeSize.isAccessibilitySize { return "Search notes" }
        return model.noteScope == .thisGame ? "Search this game’s notes" : "Search all my games’ notes"
    }
    var body: some View {
        @Bindable var model = model
        if duo.pose == .tabletop {
            // Tabletop: no keyboard; a read-only button and an A to Z strip (Iris, 0.2.0 ruling).
            VStack(alignment: .leading, spacing: 8) {
                TabletopSearch(letter: $model.noteLetter, prompt: prompt, noun: "notes")
                if model.noteLetter != nil {
                    Picker("Search in", selection: $model.noteScope) {
                        ForEach(NoteScope.allCases, id: \.self) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
            }
        } else {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(PlayscribeRole.textSecondary)
                TextField(prompt, text: $model.noteQuery)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .submitLabel(.search)
                    .onSubmit { model.rememberSearch(model.noteQuery) }
                if !model.noteQuery.isEmpty {
                    Button { model.noteQuery = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(PlayscribeRole.textSecondary) }
                        .accessibilityLabel("Clear search")
                }
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .background(PlayscribeRole.chipFill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .controlBorder(.searchField, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            if !model.noteQuery.isEmpty {
                Picker("Search in", selection: $model.noteScope) {
                    ForEach(NoteScope.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
            }
        }
        }
    }
}

struct InlineNoteResults: View {
    @Environment(AppModel.self) private var model
    @Environment(\.duo) private var duo
    var gameID: String
    var body: some View {
        let byLetter = duo.pose == .tabletop ? model.noteLetter : nil
        let hits = byLetter.map { model.noteHits(letter: $0, scope: model.noteScope, gameID: gameID) }
            ?? model.noteHits(model.noteQuery, scope: model.noteScope, gameID: gameID)
        VStack(alignment: .leading, spacing: 6) {
            if !hits.isEmpty {
                Text("\(hits.count) result\(hits.count == 1 ? "" : "s")")
                    .font(PlayscribeFont.caption).foregroundStyle(PlayscribeRole.textSecondary)
                    .accessibilityLabel("\(hits.count) results")
            }
            if hits.isEmpty {
                let none = model.noteScope == .thisGame ? "Nothing in this game’s notes matches" : "Nothing in your games’ notes matches"
                Text(byLetter.map { "No notes start with \($0)" } ?? none)
                    .font(PlayscribeFont.headline)
                if model.noteScope == .thisGame {
                    Button("Search all my games") { model.noteScope = .allGames }.hitTarget()
                }
            }
            ForEach(hits.filter { !$0.pcOnly } + hits.filter(\.pcOnly)) { h in
                Button {
                    model.rememberSearch(model.noteQuery)
                    if h.release.gameID == gameID { model.select(gameID, releaseID: h.release.id) }
                    else { model.openGame(h.release.gameID, chapter: .updates, releaseID: h.release.id) }
                    model.highlight = h.release.id
                    model.noteQuery = ""
                    model.noteLetter = nil
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(NoteHit.bolded(h.line, query: model.noteQuery)).font(PlayscribeFont.subheadline).lineLimit(3)
                        SideBySideUntilAX(spacing: 6) {
                            Text(versionsTogether: h.release.displayName).font(PlayscribeFont.caption)
                            Text(h.pcOnly ? "PC only" : h.section).font(PlayscribeFont.caption).foregroundStyle(PlayscribeRole.textSecondary)
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .tappableFrame()
            }
        }
    }
}

/// D-4: one 44 pt row per release; the selected row highlighted; PC-only last.
struct ReleaseTimeline: View {
    @Environment(AppModel.self) private var model
    @Environment(\.duo) private var duo
    @Environment(\.dynamicTypeSize) private var typeSize
    var gameID: String
    /// bug-106b: the update shown in place above the list; its row is left out, and "Checked" sits under that page.
    var skipping: String? = nil

    var body: some View {
        let selected = model.selectedRelease(gameID)?.id
        let ps5All = model.ps5Releases(gameID)
        // bug-200 (Iris, option b): rows read "Out on PC <date>" or "Announced <date>" (assumed from a PC post, 30+ days old) are not PS5
        // updates the player can install. The newest PS5 update leads; those rows follow, with the PC-only ones, under "PC updates".
        let split = model.timelineSplit(gameID, skipping: skipping)
        let ps5 = split.ps5
        let pc = split.pc
        VStack(alignment: .leading, spacing: 0) {
            if skipping == nil || !(ps5.isEmpty && pc.isEmpty) {
            // bug-194 (Terry, beta 6): the Checked line shares the heading's row, trailing, so it never sits between two updates. It stacks
            // under the heading at accessibility sizes, where the two do not share a line.
            let checkedInHeading = skipping == nil && duo.pose != .tabletop && !ps5All.isEmpty
            let heading = Text("All updates").font(PlayscribeFont.caption).tracking(1).foregroundStyle(PlayscribeRole.textTertiary)
                .accessibilityAddTraits(.isHeader)
            Group {
                if checkedInHeading, typeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: 2) { heading; checkedLine }
                } else if checkedInHeading {
                    HStack(alignment: .firstTextBaseline, spacing: 8) { heading; Spacer(minLength: 8); checkedLine }
                } else {
                    heading
                }
            }
            .padding(.bottom, 4)
            if ps5All.isEmpty, let g = model.game(gameID) {
                DateText(g.ps5AvailabilityLine).font(PlayscribeFont.subheadline)
                // Tabletop's lower half: the Page is the view-only stage above, so this list is where a reader looks for why there
                // is nothing (untracked: "Playscribe isn’t tracking this game’s updates yet."; tracked: "No PS5 updates found yet." and Checked).
                if pc.isEmpty, duo.pose == .tabletop { NoUpdatesLine(gameID: gameID, showsSource: false).padding(.top, 2) }
            }
            // Honest-miss state 2: the newest patch is PC only, said above the list, in secondary text (spec: all poses).
            // PC patches with no PS5 row count here too (bug-320).
            let known = (model.releases(gameID) + model.pcPatches(gameID)).sorted { AppModel.newer($0, $1, by: \.latestDate) }
            if let line = HonestMiss.aboveListLine(known) {
                DateText(line).font(PlayscribeFont.subheadline).foregroundStyle(PlayscribeRole.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.bottom, 8)
                    .accessibilityLabel(HonestMiss.aboveListLine(known, spoken: true) ?? line)
                    .accessibilityIdentifier("pcOnlyLine")
            }
            // Iris, 2 Jan (bug-320): the PS5 updates lead, unless a likely one 30 days old is more than a year newer. The group that follows
            // has its heading; "PC updates" has it in both places, so a PC row never reads as a PS5 one.
            let pcFirst = model.pcUpdatesLead(gameID)
            if pcFirst { pcRows(pc, selected: selected, heading: !pc.isEmpty) }
            if pcFirst, !ps5.isEmpty { groupHeading("PS5 updates", id: "ps5UpdatesHeading") }
            ps5Rows(ps5, all: ps5All, selected: selected)
            if !pcFirst { pcRows(pc, selected: selected, heading: !pc.isEmpty && !ps5.isEmpty) }
            }
        }
    }

    private func groupHeading(_ title: String, id: String) -> some View {
        Text(title).font(PlayscribeFont.caption).tracking(1).foregroundStyle(PlayscribeRole.textTertiary)
            .padding(.top, 14).padding(.bottom, 4)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier(id)
    }

    // One column pushes the update, so no row stands for an open page: plain rows, as in s3.png. Book and Tabletop keep the selected
    // row filled, beside the page that shows it.
    @ViewBuilder private func ps5Rows(_ ps5: [Release], all: [Release], selected: String?) -> some View {
        // bug-143: a run of three or more newest updates with no notes is said once, here; those rows drop their own "No notes".
        // bug-169: a game whose notes we can never read says so from one update up, in place of "found yet".
        let runLine = model.notesUnreadable(gameID) ? HonestMiss.unreadableRunLine(all) : HonestMiss.noNotesRunLine(all)
        let run = runLine == nil ? Set<String>() : Set(HonestMiss.noNotesRun(all).map(\.id))
        if let line = runLine {
            Text(line).font(PlayscribeFont.subheadline).foregroundStyle(PlayscribeRole.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 8)
                .accessibilityIdentifier("noNotesRunLine")
        }
        ForEach(ps5) { r in
            row(r, selected: !duo.oneColumn && r.id == selected, divided: r.id != ps5.first?.id, noNotesSaid: run.contains(r.id))
            // Honest-miss state 4: "Checked 12 min ago." always, on the heading's row above (bug-194), not repeated where a state already gives a time.
        }
    }

    @ViewBuilder private func pcRows(_ pc: [Release], selected: String?, heading: Bool) -> some View {
        if heading { groupHeading("PC updates", id: "pcUpdatesHeading") }
        // The "PC updates" heading is the separator above the first PC row (Iris, #1065).
        ForEach(pc) { row($0, selected: !duo.oneColumn && $0.id == selected, divided: $0.id != pc.first?.id) }
    }

    private var checkedLine: some View {
        DateText(model.timeLine(gameID)).font(PlayscribeFont.caption).foregroundStyle(PlayscribeRole.textSecondary)
            .accessibilityLabel(model.timeLineSpoken(gameID))
            .accessibilityIdentifier("checkedLine")
    }

    private func row(_ r: Release, selected: Bool, divided: Bool, noNotesSaid: Bool = false) -> some View {
        Button {
            // J-1: Book (and Tabletop, where the Page is the standing half) the Page shows it; the one-column poses (Closed, Open
            // both ways) push it as its own screen without selecting it, so Back returns to the update underneath (0.5.6 hotfix).
            // A turn the player chose gets one soft tap in Book, where the page slides in (m-motion-haptics-1-touch).
            if duo.pose == .book, !selected { Haptics.pageTurn() }
            model.listTap(gameID, releaseID: r.id, pushes: duo.oneColumn)
        } label: {
            // s-06: patch name first, headline second, then the date and the PS5 line (UpdateRow.swift).
            UpdateRowLabel(release: r, unread: model.isUnread(r), selected: selected, divided: divided, noNotesSaid: noNotesSaid)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("releaseRow-\(r.displayName)")
        .readingMark("row-\(r.id)")
        .tourSpot(.row, update: r.id)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .tappableFrame()
        .readToggleActions(r)
    }
}

/// TT-2 in the Contents: the section outline with Previous and Next.
/// R-11: "Play trailer", first row of Tabletop's lower panel, for every game (also one with no notes, which has no outline).
struct TabletopTrailerRow: View {
    @Environment(AppModel.self) private var model
    var gameID: String
    var body: some View {
        Group {
            // The Gallery's videos sit on the view-only stage in Tabletop, so their controls live here, one row each (R-11; Mac at
            // 0e1f3e5: tapping "Launch Trailer" on the stage did nothing, as the stage rule says it must).
            let gallery = model.section(gameID) == .gallery ? model.gallery(gameID) : []
            if !gallery.isEmpty {
                TabletopGalleryList(gameID: gameID, items: gallery)
            } else if let g = model.game(gameID), let v = GameBasicsView.trailers(g).first {
                Button { model.trailer = (v.youtubeId, v.name, gameID) } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "play.fill").accessibilityHidden(true)
                        Text("Play trailer").font(PlayscribeFont.subheadline.weight(.semibold))
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                    .foregroundStyle(PlayscribeRole.action)
                    .padding(.horizontal, 10).frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Play trailer")
                .accessibilityIdentifier("playTrailer")
                .tappableFrame()
            }
        }
        // The trailer list comes from the game's basics, which About loads when it appears. About is not on the Tabletop stage,
        // so this row loads them itself, or "Play trailer" and the stage tile never show (Mac, #486 at a2eeb67).
        .task(id: model.game(gameID)?.igdbID) {
            if let id = model.game(gameID)?.igdbID { await GameInfoStore.shared.load(igdbID: id) }
        }
    }
}

/// The Gallery's only list in Tabletop (Iris, reflection-0.6 spec section 6): the stage above is a picture, so every video is a
/// row here, with its thumbnail (72 x 40 pt, play badge), the title in headline and a 44 pt row. Pictures follow under "Photos";
/// tapping one makes it the game's backdrop, as in every other pose.
struct TabletopGalleryList: View {
    @Environment(AppModel.self) private var model
    var gameID: String
    var items: [GalleryItem]
    var body: some View {
        let videos = items.filter { $0.kind == .video && $0.youtubeID != nil }
        let art = items.filter { $0.kind == .artwork }
        let picked = model.data.selectedArtwork[gameID]
        VStack(alignment: .leading, spacing: 2) {
            ForEach(videos) { v in
                Button { model.playGalleryVideo(v) } label: { row(v, badge: "play.fill", selected: false) }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Play \(v.title)")
                    .accessibilityIdentifier("galleryPlay-\(v.id)")
                    .tappableFrame()
            }
            if !art.isEmpty {
                SectionHeader(title: "Photos").padding(.top, 8).padding(.horizontal, 10)
                ForEach(art) { a in
                    Button { model.selectArtwork(gameID, a.id) } label: { row(a, badge: nil, selected: picked == a.id) }
                        .buttonStyle(.plain)
                        .accessibilityLabel(a.alt)
                        .accessibilityHint("Uses it as this game’s backdrop")
                        .accessibilityAddTraits(picked == a.id ? .isSelected : [])
                        .tappableFrame()
                }
            }
        }
    }

    private func row(_ item: GalleryItem, badge: String?, selected: Bool) -> some View {
        HStack(spacing: 12) {
            GalleryThumb(item: item).frame(width: 72, height: 40)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay {
                    if let badge {
                        Image(systemName: badge).font(.system(size: 11, weight: .bold)).foregroundStyle(.white)   // fixed-ground: the black disc behind it
                            .frame(width: 24, height: 24).background(.black.opacity(0.6), in: Circle())
                    }
                }
                .accessibilityHidden(true)
            WordFitText(text: item.title, font: PlayscribeFont.headline)
            Spacer(minLength: 0)
            if selected { Image(systemName: "checkmark.circle.fill").foregroundStyle(PlayscribeRole.action).accessibilityHidden(true) }
        }
        .padding(.horizontal, 10).padding(.vertical, 2)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
    }
}

struct TabletopOutline: View {
    @State private var fullText = false
    @Environment(AppModel.self) private var model
    var gameID: String
    var body: some View {
        let sections = model.readerRelease(gameID).map(model.readerSections) ?? []
        let index = min(model.readerIndex[gameID] ?? 0, max(0, sections.count - 1))
        // The tour's step 1 lights the first heading, the update itself, with its plate on the stage.
        let tour = model.readerRelease(gameID).map { model.tourTipShowing(for: $0.id) } ?? false
        VStack(spacing: 2) {
            ForEach(Array(sections.enumerated()), id: \.element.id) { i, s in
                Button { model.readerIndex[gameID] = i } label: {
                    HStack {
                        Text(s.title).font(PlayscribeFont.subheadline.weight(i == index ? .semibold : .regular)).lineLimit(1)
                            .tourSpot(.outlineName, when: i == 0 && tour)
                        Spacer()
                        Text("\(i + 1)").font(PlayscribeFont.caption).foregroundStyle(PlayscribeRole.textSecondary)
                    }
                    .padding(.horizontal, 10)
                    .frame(minHeight: 44)
                    .background(i == index ? PlayscribeRole.chipFill : .clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .tourSpot(.outlineRow, when: i == 0 && tour)
                .tappableFrame()
            }
            // The stage caps long text (never mid-word); the whole of it is here, in the lower half.
            if let sec = sections[safe: index], ReaderBody.isCapped(title: sec.title, body: sec.body) {
                Button { fullText.toggle() } label: {
                    HStack {
                        Text(fullText ? "Hide full text" : "Full text").font(PlayscribeFont.subheadline.weight(.semibold))
                        Spacer()
                        Image(systemName: fullText ? "chevron.up" : "chevron.down")
                    }
                    .foregroundStyle(PlayscribeRole.action)
                    .padding(.horizontal, 10).frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .tappableFrame()
                .accessibilityIdentifier("readerFullText")
                if fullText {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(sec.title).font(PlayscribeFont.headline)
                        Text(sec.body).font(PlayscribeFont.body)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 10)
                }
            }
            HStack(spacing: 12) {
                pageButton("Previous", "chevron.backward", enabled: index > 0) { model.readerIndex[gameID] = index - 1 }
                pageButton("Next", "chevron.forward", enabled: index < sections.count - 1) { model.readerIndex[gameID] = index + 1 }
            }
            .padding(.top, 6)
        }
    }

    private func pageButton(_ title: String, _ symbol: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(PlayscribeFont.headline)
                .frame(maxWidth: .infinity, minHeight: 52)
                .background(PlayscribeRole.chipFill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.4)
        .tappableFrame()
    }
}

/// J-1: one release as its own screen, pushed from the list in Closed and open portrait.
struct ReleaseDetailView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.duo) private var duo
    @State private var position = ScrollPosition(idType: String.self)
    @State private var insetTop: CGFloat = 0
    @State private var marks = ReadingPlace.Marks()
    /// Holds the pending save of the reading place; a reference box so changing it never re-renders the page.
    @MainActor final class PlaceSaver { var task: Task<Void, Never>? }
    @State private var placeSaver = PlaceSaver()
    @State private var liveOffset: CGFloat = 0
    var gameID: String
    var releaseID: String

    /// Where this pushed release was read (0.5.6): unfolding moves it onto the Page, which picks this up (RootView).
    private func savePlace() {
        let y = liveOffset
        let place = ReadingPlace.current(marks.tops, slack: insetTop + 1).map(ReadingPlace.encode) ?? (y > 0 ? String(Int(y)) : nil)
        if model.nav.anchors[Self.anchorKey(releaseID)] != place { model.nav.anchors[Self.anchorKey(releaseID)] = place }
        let seen = ReadingPlace.firstVisible(marks.tops, slack: insetTop + 1, within: 600).map(ReadingPlace.encode)
        if model.nav.anchors[Self.seenKey(releaseID)] != seen { model.nav.anchors[Self.seenKey(releaseID)] = seen }
        #if INTERNAL
        NotificationService.shared.qaScheduleLog += "; saved place \(place ?? "none") seen \(seen ?? "none") tops \(marks.tops.count)"
        #endif
    }

    static func anchorKey(_ releaseID: String) -> String { "detail-\(releaseID)" }
    /// The first section in view while no section is at the top yet (bug-156: Tabletop lands on it, not on the overview).
    static func seenKey(_ releaseID: String) -> String { "detail-seen-\(releaseID)" }
    /// Set when folding back to one column pushes this release again (AppModel.enterOneColumn): the pushed page comes up at that place,
    /// once. A normal open still starts at the top (bug-075).
    static func restoreKey(_ releaseID: String) -> String { "detail-restore-\(releaseID)" }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                PageArtBand(gameID: gameID)
                // bug-146 (Aiko, defect 10): an alert lands here, and nothing on the page said which game it was about. The game's
                // name sits over the update's own heading, quiet, and VoiceOver reads it as a heading.
                if let name = model.game(gameID)?.name {
                    // One line, ending on a whole word (Iris, 15 Dec).
                    WholeWordText(text: name, font: PlayscribeFont.subheadline.weight(.semibold), lines: 1, color: PlayscribeRole.textSecondary)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(name)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("releaseDetailGame")
                        .dynamicTypeSize(...DynamicTypeSize.accessibility2)   // Iris, #996: at AX5 this line was title-size and repeated Back
                        .padding(.horizontal, 20)
                        .padding(.bottom, -8)
                }
                if let r = model.release(gameID, releaseID) {
                    ReleasePage(release: r).padding(.horizontal, 20)
                } else {
                    // An update the app can't find (a stale link, a share, a feed that dropped it) is never a blank page.
                    MissingUpdateView(gameID: gameID).padding(.horizontal, 20)
                }
            }
            .padding(.bottom, 24)
            .environment(\.readingMarks, marks)
        }
        .scrollPosition($position)
        .tourBringsIntoView(.pageName, gameID: gameID, position: $position, offset: $liveOffset)
        .tourAlertsPinned(gameID: gameID, releaseID: releaseID)
        .onScrollGeometryChange(for: CGFloat.self) { $0.contentInsets.top } action: { _, top in insetTop = top }
        .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: { _, y in
            liveOffset = y
            // Any move of the page keeps the place, not only a finger's or an animated one: a scroll with no phase change
            // (a jump) left none, and unfolding to Tabletop landed on the overview (bug-156, run 49876390994: saved none). Saved a
            // moment after the last move, because the section tops (a plain box) catch up with the offset a frame later: saved
            // on the move itself they were the previous place's (run 49909722549: saved 509, no section).
            placeSaver.task?.cancel()
            placeSaver.task = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(150))
                guard !Task.isCancelled else { return }
                savePlace()
            }
        }
        .onScrollPhaseChange { old, phase in
            guard phase == .idle, old == .interacting || old == .decelerating || old == .animating else { return }
            // The section the reader is in; between the title and the first section there is none, so the pixel offset stands in for
            // it (bug-075: that place was lost, and Book opened the update at its top).
            model.nav.anchors[Self.anchorKey(releaseID)] = ReadingPlace.current(marks.tops, slack: insetTop + 1).map(ReadingPlace.encode)
                ?? (liveOffset > 0 ? String(Int(liveOffset)) : nil)
        }
        .onAppear {
            #if INTERNAL
            NotificationService.shared.qaScheduleLog += "; detail appeared \(releaseID), found \(model.release(gameID, releaseID) != nil), restore \(model.nav.anchors[Self.restoreKey(releaseID)] ?? "none")"
            #endif
            guard let saved = model.nav.anchors[Self.restoreKey(releaseID)] else { return }
            model.nav.anchors[Self.restoreKey(releaseID)] = nil
            let mark = ReadingPlace.mark(saved)
            Task { @MainActor in
                if mark == nil, let y = Double(saved), y > 0 { position.scrollTo(y: y); return }
                guard let mark else { return }
                try? await Task.sleep(for: .milliseconds(300))
                position.scrollTo(id: mark, anchor: .top)
            }
        }
        // Closed portrait to landscape rewraps the notes: back to the section, not the old offset.
        .onChange(of: duo.isLandscape) {
            guard let mark = ReadingPlace.mark(model.nav.anchors[Self.anchorKey(releaseID)]) else { return }
            Task { @MainActor in try? await Task.sleep(for: .milliseconds(300)); position.scrollTo(id: mark, anchor: .top) }
        }
        .clearsMessages()
        .background(PlayscribeRole.bg)
        // The patch name is the page's own heading right below the art, so the bar carries no title: at AX5 the system cut it
        // mid-word ("The Grand Autumn Rebalancing, Qu…"). VoiceOver reads the heading; Back keeps the list's name.
        .navigationTitle("")
        .toolbarTitleDisplayMode(.inline)
        // bug-146 (Aiko, defect 10): the system Back here was black with an empty label, as this bar has no title to borrow.
        // Our own (Iris, 15 Dec): the chevron and the name of the screen it returns to, "‹ Blue Prince" (HIG, Going back), one line
        // ending on a whole word; VoiceOver hears "Back to Blue Prince". The chevron alone keeps the 44 pt target.
        .navigationBarBackButtonHidden(true)
        .keepsSwipeBack()
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button { model.closeReleaseDetail() } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.backward").font(PlayscribeFont.body.weight(.semibold))
                            .frame(minWidth: 28, minHeight: 44)
                        WholeWordText(text: model.releaseDetailBackName(gameID), font: PlayscribeFont.body, lines: 1, color: PlayscribeRole.textPrimary)
                            .frame(maxWidth: max(80, duo.size.width * 0.45), alignment: .leading)
                    }
                    .foregroundStyle(PlayscribeRole.textPrimary)
                    .contentShape(Rectangle())
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Back to \(model.releaseDetailBackName(gameID))")
                .accessibilityAddTraits(.isButton)
                // The id the system's own Back had, so every pose's tests and tools still find it.
                .accessibilityIdentifier("BackButton")
            }
        }
        .accessibilityIdentifier("releaseDetail")
        .foldAudited()
    }
}

/// The game's name with its status glyph inline (Iris, 0.2.0): a tick in a circle for Owned, a
/// bookmark for Wishlist, an eye for Watching. Tapping the glyph opens the status choice.
struct GameTitleWithStatus: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    var gameID: String
    var name: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            titleRow
            // bug-198 (Iris): the status is a word under the title, nothing to tap (the rail's Status button changes it). Owned shows
            // no word; its play status line below says more.
            if let status = model.entry(gameID)?.status, status != .owned {
                let upcoming = model.game(gameID).map { $0.isUpcoming || $0.releasePrecision == .tbd || $0.releaseState() == .periodPassed } ?? false
                Text(status == .wishlist && upcoming ? "On your watchlist" : status.label)
                    .font(PlayscribeFont.subheadline).foregroundStyle(PlayscribeRole.textSecondary)
                    .dynamicTypeSize(...DynamicTypeSize.accessibility3)
                    .accessibilityIdentifier("statusLine")
            }
            // s-09-play-status: only what the player told us; an unset game shows no line, as today.
            if let e = model.entry(gameID), e.status == .owned, e.playStatus != .unset {
                DateText(e.playStatusLine).font(PlayscribeFont.subheadline).foregroundStyle(PlayscribeRole.textSecondary)
                    .dynamicTypeSize(...DynamicTypeSize.accessibility3)   // as the title: at AX5 the line was nearly as tall as the name
                    .accessibilityIdentifier("playStatusLine")
            }
            if let since = model.stillPlayingDue(gameID) ?? (model.stillPlayingAsking == gameID ? .now : nil) { StillPlayingCard(gameID: gameID, name: name, since: since) }
        }
    }

    private var titleRow: some View {
        // Accessibility sizes: the title wraps on whole words and the status glyph sits inline right after the last word,
        // wrapping with it (Iris on #289: never on a line of its own, and "Deliverance" is never cut mid-word).
        // The title text stops growing at AX3: at AX5 one long word is wider than a Closed portrait column.
        if typeSize.isAccessibilitySize { return AnyView(inlineTitleRow) }
        return AnyView(HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(name.gluingTrailingNumeral).font(PlayscribeFont.title2).lineLimit(2)
                .fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                .dynamicTypeSize(...DynamicTypeSize.accessibility3)
        })
    }

    private var inlineTitleRow: some View {
        let words = name.gluingTrailingNumeral.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
        return WordFlow(hSpacing: 8, vSpacing: 0) {
            ForEach(Array(words.enumerated()), id: \.offset) { _, w in
                Text(w).font(PlayscribeFont.title2).accessibilityHidden(true)
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility3)
        .background(Color.clear.accessibilityElement().accessibilityLabel(name).accessibilityAddTraits(.isHeader))
    }
}


/// J-11: the game's links as sheet rows, Tabletop only (the inline row stays in every other pose).
struct LinksSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.panelClose) private var panelClose
    var gameID: String

    struct Row: Identifiable { var id: String; var title: String; var url: URL }

    private var rows: [Row] { Self.rows(model, gameID) }

    static func rows(_ model: AppModel, _ gameID: String) -> [Row] {
        var out: [Row] = []
        if let game = model.game(gameID) {
            let links = game.igdbID.flatMap { GameInfoStore.shared.basics[$0] }?.links
            if let u = links?.official { out.append(Row(id: "official", title: "Official website", url: u)) }
            if let u = links?.patchNotes { out.append(Row(id: "notes", title: LinkHost.patchNotesLabel(u, steamHasPS5Notes: model.steamHasPS5Notes(gameID)), url: u)) }
        }
        if let r = model.readerRelease(gameID), let u = r.links?.steamNotes { out.append(Row(id: "steam", title: LinkHost.label("Read full notes", u), url: u)) }
        return out
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Links").font(PlayscribeFont.title3).accessibilityAddTraits(.isHeader)
                Spacer()
                Button { if let panelClose { panelClose() } else { model.linksSheetOpen = false } } label: {
                    Image(systemName: "xmark.circle.fill").font(PlayscribeFont.title3).frame(width: 44, height: 44)
                }
                .foregroundStyle(PlayscribeRole.textSecondary)
                .accessibilityLabel("Close links")
                .tappableFrame()
            }
            .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 4)
            ForEach(rows) { row in
                Link(destination: row.url) {
                    HStack {
                        Text(row.title).font(PlayscribeFont.body)
                        Spacer()
                        Image(systemName: "arrow.up.right.square")
                    }
                    .padding(.horizontal, 20)
                    .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .foregroundStyle(PlayscribeRole.action)
                .accessibilityLabel("\(row.title), opens in browser")
                .tappableFrame()
            }
            Spacer(minLength: 0)
        }
        .background(PlayscribeRole.surface)
        // One log line per opened row, so a QA run can confirm the tap reached the system (#493: the simulator showed black).
        .environment(\.openURL, OpenURLAction { url in
            Logger(subsystem: "co.codeconnectors.playscribe", category: "links").info("links open: \(url.host() ?? "?", privacy: .public)")
            return model.openLink(url) ? .handled : .systemAction
        })
    }

    static func hasLinks(_ model: AppModel, _ gameID: String) -> Bool { !rows(model, gameID).isEmpty }
}


/// Words flowing left to right and wrapping at the proposed width; a word wider than the width gets its own line.
/// One subview per word (the caller uses ForEach), so the last one can carry an inline glyph.
struct WordFlow: Layout {
    var hSpacing: CGFloat = 8
    var vSpacing: CGFloat = 0
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        place(proposal.width ?? .infinity, subviews).size
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (i, p) in place(bounds.width, subviews).points.enumerated() {
            subviews[i].place(at: CGPoint(x: bounds.minX + p.x, y: bounds.minY + p.y), proposal: .unspecified)
        }
    }
    private func place(_ width: CGFloat, _ subviews: Subviews) -> (points: [CGPoint], size: CGSize) {
        var points: [CGPoint] = [], x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0, maxX: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > 0 && x + s.width > width { x = 0; y += row + vSpacing; row = 0 }
            points.append(CGPoint(x: x, y: y))
            x += s.width + hSpacing; row = max(row, s.height); maxX = max(maxX, x - hSpacing)
        }
        return (points, CGSize(width: maxX, height: y + row))
    }
}


/// s-08-library-genre-filter: a genre on a game page, as a capsule that opens the Library on Playing with that genre set and the status
/// chip on All. Outlined in the action colour, never filled; at least 44 pt tall; the name wraps on whole words.
struct GenreLink: View {
    @Environment(AppModel.self) private var model
    var genre: String

    var body: some View {
        Button { model.showLibrary(genre: genre) } label: {
            Text(genre)
                .font(PlayscribeFont.subheadline)
                .foregroundStyle(PlayscribeRole.action)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .frame(minHeight: 44)
                .overlay { Capsule().strokeBorder(PlayscribeRole.action, lineWidth: 1) }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(genre). Shows your \(genre) games")
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("genreLink-\(genre)")
        .tappableFrame()
    }
}

/// One trailer row as About lists it: thumbnail with a play glyph, then the title; plays in the app's own player (R-11). Shared with the
/// comeback page's Gallery (bug-173, Iris: the same rows, not a second pattern).
struct TrailerRow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    var video: GameBasics.Video
    var gameID: String
    /// The identifier prefix: About keeps "trailerPlay-" for QA.
    var idPrefix = "trailerPlay-"

    var body: some View {
        Button { model.trailer = (video.youtubeId, video.name, gameID) } label: {
            // At accessibility sizes the thumbnail sits above the title, so the title has the whole column and a word
            // like "Cinematic" is not cut by letter beside a 112 pt picture (Iris, r054 Closed AX5).
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
            layout {
                AsyncImage(url: URL(string: "https://i.ytimg.com/vi/\(video.youtubeId)/mqdefault.jpg")) { $0.resizable().scaledToFill() } placeholder: { PlayscribeRole.surface }
                    .frame(width: 112, height: 63)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay { Image(systemName: "play.fill").foregroundStyle(.white) }   // fixed-ground: a video thumbnail
                // Whole words only (G-8): a plain lineLimit cut "E3 2018 Open Be…" mid-word (The Crew 2, Closed AX5).
                WholeWordText(text: video.name.gluingTrailingNumeral, font: PlayscribeFont.subheadline, lines: typeSize.isAccessibilitySize ? 4 : 2)
                if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Play \(video.name)")
        // A stable id for QA in every pose but Tabletop, where the lower panel's playTrailer row stands in (Iris on #554).
        .accessibilityIdentifier("\(idPrefix)\(video.youtubeId)")
        .tappableFrame()
    }
}
