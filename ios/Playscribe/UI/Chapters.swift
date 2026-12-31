import SwiftUI

/// R-7 (0.5.6): Companion, the World and Tips entries in one section, with a World / Tips filter only when the game has both
/// kinds. In Tabletop the section sits on the view-only standing half (G-4), so the filter is in the lower half under the
/// section bar (ContentsView) and drives what the stage shows.
struct EntriesChapter: View {
    @Environment(AppModel.self) private var model
    @Environment(\.duo) private var duo
    var gameID: String

    var body: some View {
        // companion-scaffold (Nadia, 29 Nov): the guide groups in a fixed order, then Trophies and Maps, then the Sources footer.
        let links = model.game(gameID)?.igdbID.flatMap { GameInfoStore.shared.basics[$0] }?.links
        let info = model.game(gameID)?.igdbID.flatMap { GameInfoStore.shared.basics[$0] }
        let slots = CompanionModel.build(entries: model.companionEntries(gameID), links: links, info: info, premise: model.companionKind(gameID) != .companion)
        // Tabletop: the stage can't scroll and is view only, so the premise and the guide entries are read in the lower panel's scroll
        // (CompanionWorldRows) and the stage shows the game's art, as Gallery does (s-world-lite-03).
        let lowerPanel = duo.pose == .tabletop && slots.contains { switch $0 { case .premise, .guide: true; default: false } }
        return VStack(alignment: .leading, spacing: 14) {
            // At a glance is the first block, above the World / Tips filter, in every pose (Iris, 7 Dec). Not tappable: on Tabletop's stage too.
            // Tabletop: the stage can't scroll, so a fact the fold cuts is lost; the lower panel carries the block instead (CompanionGlanceRows).
            if duo.pose != .tabletop {
                ForEach(slots, id: \.self) { slot in
                    if case .glance(let facts) = slot { CompanionGlance(facts: facts) }
                }
            }
            if lowerPanel { GalleryStage(gameID: gameID) }
            if duo.pose != .tabletop {
                ForEach(slots, id: \.self) { slot in
                    if case .premise(let text) = slot { CompanionPremise(text: text) }
                }
            }
            if duo.pose != .tabletop { CompanionFilter(gameID: gameID) }
            ForEach(slots, id: \.self) { slot in
                if !lowerPanel, case .guide(let g) = slot {
                    SectionHeader(title: g.group.title).id("sec-\(g.group.rawValue)")
                    ForEach(g.entries) { EntryCard(entry: $0).id("entry-\($0.id)") }
                }
            }
            // Trophies and Maps as one pair, 4 pt apart, each row 44 pt (Iris, #690). Tabletop: the standing half is view only
            // (G-4), so these rows are in the lower half instead (CompanionLinkRows).
            let rows = slots.filter { switch $0 { case .guide, .sources, .glance: false; default: true } }
            if duo.pose != .tabletop, !rows.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(rows, id: \.self) { CompanionLinkRow(slot: $0) }
                }
            }
            // Tabletop: the footer is the last row of the lower panel (CompanionSourcesRows); the stage keeps the art and title only, as the fold
            // cut "Game database" at AX5 (Iris on #1107, the same case as #1102, #1104 and #1091).
            if duo.pose != .tabletop {
                ForEach(slots, id: \.self) { slot in
                    if case .sources(let names) = slot { CompanionSourcesFooter(names: names) }
                }
            }
        }
        // Opened straight on Companion (a route, a bookmark), What's new never loaded the game's feed links.
        .task(id: gameID) { if let id = model.game(gameID)?.igdbID { await GameInfoStore.shared.load(igdbID: id) } }
    }
}

/// companion-igdb-base-b, Iris 7 Dec (design/companion-at-a-glance/spec.md): the game's base facts, the first block in Companion. Standard
/// sizes: label leading in secondary, value trailing in primary, a hairline between rows (none after the last). From AX1 the label
/// stacks above the value, both leading, and values wrap on whole words. Not tappable, no chevrons; one VoiceOver element per row.
struct CompanionGlance: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    var facts: [CompanionModel.Fact]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionHeader(title: "At a glance")
            ForEach(Array(facts.enumerated()), id: \.offset) { i, f in
                row(f).padding(.vertical, 10)
                if i < facts.count - 1 { Divider() }
            }
        }
        .accessibilityIdentifier("companionGlance")
    }

    @ViewBuilder private func row(_ f: CompanionModel.Fact) -> some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
        layout {
            Text(f.label).font(PlayscribeFont.subheadline).foregroundStyle(PlayscribeRole.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            if !typeSize.isAccessibilitySize { Spacer(minLength: 8) }
            VStack(alignment: typeSize.isAccessibilitySize ? .leading : .trailing, spacing: 2) {
                Text(f.value).font(PlayscribeFont.subheadline).foregroundStyle(PlayscribeRole.textPrimary)
                    .multilineTextAlignment(typeSize.isAccessibilitySize ? .leading : .trailing)
                    .fixedSize(horizontal: false, vertical: true)
                if let d = f.detail {
                    Text(d).font(PlayscribeFont.footnote).foregroundStyle(PlayscribeRole.textSecondary)
                        .multilineTextAlignment(typeSize.isAccessibilitySize ? .leading : .trailing)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(CompanionModel.spoken(f))
    }
}

/// companion-scaffold: a Trophies or Maps row, named by the destination's brand ("Trophies on PlayStation Trophies"), never an
/// address (V-3 link-row exception). Our own list or map (tier 1) has no source yet, so it is not drawn.
struct CompanionLinkRow: View {
    var slot: CompanionModel.Slot

    var body: some View {
        if let row {
            Link(destination: row.url) {
                Label(row.title, systemImage: "arrow.up.right.square")
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .font(PlayscribeFont.subheadline)
            .foregroundStyle(PlayscribeRole.action)
            .tappableFrame()
            .accessibilityHint("Opens in browser")
            .accessibilityIdentifier(identifier)
        }
    }

    private var row: CompanionModel.LinkRow? {
        switch slot {
        case .trophies(.link(let r)), .maps(.link(let r)): r
        default: nil
        }
    }

    private var identifier: String { slot.isTrophies ? "companionTrophies" : "companionMaps" }
}

extension CompanionModel.Slot {
    var isTrophies: Bool { if case .trophies = self { true } else { false } }
}

/// Tabletop's lower panel: Companion's At a glance, first in its scroll, so every fact can be reached at any text size (the stage above
/// the fold is view only and cannot scroll). Not tappable.
struct CompanionGlanceRows: View {
    @Environment(AppModel.self) private var model
    var gameID: String

    var body: some View {
        if model.section(gameID) == .companion {
            let facts = CompanionModel.facts(model.game(gameID)?.igdbID.flatMap { GameInfoStore.shared.basics[$0] })
            if !facts.isEmpty { CompanionGlance(facts: facts) }
        }
    }
}

/// s-world-lite-03: "Setting and premise", the game database's summary of the game. Plain wrapped text, not tappable; whole words at any size.
struct CompanionPremise: View {
    var text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionHeader(title: CompanionModel.premiseHeading)
            Text(CompanionModel.premiseIntro).font(PlayscribeFont.subheadline).foregroundStyle(PlayscribeRole.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Text(text).font(PlayscribeFont.body).foregroundStyle(PlayscribeRole.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("companionPremise")
    }
}

/// Tabletop's lower panel, after At a glance: the premise and every guide entry, in the panel's scroll so each can be reached at any
/// text size (the stage above the fold is view only and cannot scroll; same fault as News, bug-220). Spoiler entries stay hidden until tapped.
struct CompanionWorldRows: View {
    @Environment(AppModel.self) private var model
    var gameID: String

    var body: some View {
        if model.section(gameID) == .companion {
            let info = model.game(gameID)?.igdbID.flatMap { GameInfoStore.shared.basics[$0] }
            let slots = CompanionModel.build(entries: model.companionEntries(gameID), links: nil, info: info, premise: model.companionKind(gameID) != .companion)
            VStack(alignment: .leading, spacing: 14) {
                ForEach(slots, id: \.self) { slot in
                    switch slot {
                    case .premise(let text): CompanionPremise(text: text)
                    case .guide(let g):
                        SectionHeader(title: g.group.title).id("sec-\(g.group.rawValue)")
                        ForEach(g.entries) { EntryCard(entry: $0).id("entry-\($0.id)") }
                    default: EmptyView()
                    }
                }
            }
        }
    }
}

/// Tabletop's lower half, under the section bar: Companion's Trophies and Maps rows, which can't sit on the view-only stage.
struct CompanionLinkRows: View {
    @Environment(AppModel.self) private var model
    var gameID: String

    var body: some View {
        if model.section(gameID) == .companion {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(model.companionLinkSlots(gameID), id: \.self) { CompanionLinkRow(slot: $0) }
            }
        }
    }
}

/// Tabletop's lower half, last in Companion's content and before the page's basics: the Sources footer, in the panel's scroll where the fold
/// cannot cut it (s-world-lite-03; the stage above the fold is view only and cannot scroll).
struct CompanionSourcesRows: View {
    @Environment(AppModel.self) private var model
    var gameID: String

    var body: some View {
        if model.section(gameID) == .companion {
            let info = model.game(gameID)?.igdbID.flatMap { GameInfoStore.shared.basics[$0] }
            let links = info?.links
            let slots = CompanionModel.build(entries: model.companionEntries(gameID), links: links, info: info, premise: model.companionKind(gameID) != .companion)
            ForEach(slots, id: \.self) { slot in
                if case .sources(let names) = slot { CompanionSourcesFooter(names: names) }
            }
        }
    }
}

/// companion-scaffold, V-3 Companion exception (Terry, 13 Nov): the source of each block shown on this page, and nothing else.
struct CompanionSourcesFooter: View {
    var names: [String]

    var body: some View {
        if !names.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text("Sources").font(PlayscribeFont.footnote.weight(.semibold))
                // One per line (Quinn and Iris, #690): a comma run let a long brand split mid-word at AX5.
                ForEach(names, id: \.self) { name in
                    Text(name).font(PlayscribeFont.footnote).fixedSize(horizontal: false, vertical: true)
                }
            }
            .foregroundStyle(PlayscribeRole.textSecondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 8)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("companionSources")
        }
    }
}

struct EntryCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.viewOnlyStage) private var viewOnly
    var entry: BookEntry

    var body: some View {
        let marked = model.isBookmarked(kind: .entry, id: entry.id)
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(entry.title).font(PlayscribeFont.headline)
                if entry.verification == "illustrative" { Tag(text: "Illustrative", role: PlayscribeRole.tagTextSpec) }
                Spacer()
                // Tabletop's stage is view only: no glyph at all here; the rail's Bookmarks menu does it (design, #521).
                if !viewOnly && GameSections.myBookEnabled {
                    Button { model.toggleBookmark(kind: .entry, id: entry.id, gameID: entry.gameID) } label: {
                        Image(systemName: marked ? "bookmark.fill" : "bookmark").hitTarget()
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(marked ? "Remove bookmark: \(entry.title)" : "Bookmark \(entry.title)")
                    .tappableFrame()
                }
            }
            if entry.spoiler {
                SpoilerText(text: entry.body, gameID: entry.gameID, key: "entry:\(entry.id)")
            } else if !entry.body.isEmpty {
                // A feed tip is one line, all title (s-07-tips-app-wire): no empty body line under it.
                Text(entry.body)
            }
        }
        .padding(14)
        .background(PlayscribeRole.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

/// A Gallery item's picture: its bundled asset, or for a feed video (bug-195/196, no bundled still) YouTube's own thumbnail.
struct GalleryThumb: View {
    var item: GalleryItem
    var body: some View {
        if !item.asset.isEmpty { Image(item.asset).resizable().scaledToFill() }
        else if let id = item.youtubeID {
            AsyncImage(url: URL(string: "https://i.ytimg.com/vi/\(id)/mqdefault.jpg")) { $0.resizable().scaledToFill() } placeholder: { PlayscribeRole.surface }
        } else { PlayscribeRole.surface }
    }
}

/// One picture to choose as the game's backdrop, with its name. At accessibility sizes the name sits under the picture and wraps by
/// whole words; on the picture it was cut mid-word ("Cath…", bug-288). Below them it stays on the picture, on two lines when long.
struct GalleryPicture: View {
    var item: GalleryItem
    var picked: Bool
    @Environment(\.dynamicTypeSize) private var typeSize

    /// The narrowest column a picture takes: at accessibility sizes one a row in Closed, two in a wide column.
    nonisolated static func minWidth(_ size: DynamicTypeSize) -> CGFloat { size.isAccessibilitySize ? 280 : 150 }

    var body: some View {
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 6) {
                Color.clear.aspectRatio(16 / 9, contentMode: .fit)
                    .overlay { Image(item.asset).resizable().scaledToFill() }
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                // The tick trails, level with the first line: every name starts at the picture's edge, chosen or not (Iris).
                HStack(alignment: .top, spacing: 8) {
                    WordFitText(text: item.title, font: PlayscribeFont.caption2.weight(.semibold)).foregroundStyle(PlayscribeRole.textPrimary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    // In a text, so it is as tall as a line of the name.
                    if picked { Text(Image(systemName: "checkmark.circle.fill")).foregroundStyle(PlayscribeRole.action).accessibilityHidden(true) }
                }
                .font(PlayscribeFont.caption2.weight(.semibold))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        } else {
            Image(item.asset).resizable().scaledToFill()
                .frame(height: 96).frame(maxWidth: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay(alignment: .bottomLeading) {
                    ViewThatFits(in: .horizontal) {
                        plate(name.fixedSize(), in: Capsule())
                        // Two lines: the picture's own corners, so the ends never crowd the letters (Iris).
                        plate(name.fixedSize(horizontal: false, vertical: true), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .padding(6)
                }
        }
    }

    /// The label-on-art ground: on frosted glass a name fell to 2.9:1 at usual size (Iris on #1194).
    private func plate(_ label: some View, in shape: some Shape) -> some View {
        label.padding(6).artLabel(in: shape)
    }

    private var name: some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            if picked { Image(systemName: "checkmark.circle.fill") }
            Text(item.title).multilineTextAlignment(.leading)
        }
        .font(PlayscribeFont.caption2.weight(.semibold))
        .foregroundStyle(PlayscribeColor.onDarkText)
    }
}

/// One Videos row: the thumbnail, with a play badge when it plays in the app (Iris on #551), and the title.
struct GalleryVideoRow: View {
    var item: GalleryItem
    var playable: Bool
    var body: some View {
        HStack(spacing: 12) {
            GalleryThumb(item: item).frame(width: 96, height: 54)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay {
                    if playable {
                        Image(systemName: "play.fill")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(.white)   // fixed-ground: the black disc behind it
                            .frame(width: 32, height: 32)
                            .background(.black.opacity(0.6), in: Circle())
                            .accessibilityHidden(true)
                    }
                }
            WordFitText(text: item.title, font: PlayscribeFont.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .contentShape(Rectangle())
    }
}

struct GalleryChapter: View {
    @Environment(AppModel.self) private var model
    @Environment(\.viewOnlyStage) private var viewOnly
    @Environment(\.dynamicTypeSize) private var typeSize
    var gameID: String

    var body: some View {
        let items = model.gallery(gameID)
        let art = items.filter { $0.kind == .artwork }
        let videos = items.filter { $0.kind == .video }
        let picked = model.data.selectedArtwork[gameID]
        if viewOnly, !items.isEmpty {
            // Tabletop (Terry's Duo, 21 Nov: the stage was a dead copy of the list below it). The play rows are in the lower
            // half, so the stage shows the game's art and name (GalleryStage).
            GalleryStage(gameID: gameID)
        } else {
            list(items: items, art: art, videos: videos, picked: picked)
        }
    }

    private func list(items: [GalleryItem], art: [GalleryItem], videos: [GalleryItem], picked: String?) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            if items.isEmpty { GalleryEmpty(gameID: gameID) }
            if !art.isEmpty { Text("Choose a picture to use as this game’s backdrop.").font(PlayscribeFont.footnote).foregroundStyle(PlayscribeRole.textSecondary) }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: GalleryPicture.minWidth(typeSize)), spacing: 10, alignment: .top)], spacing: typeSize.isAccessibilitySize ? 20 : 10) {
                ForEach(art) { item in
                    Button { model.selectArtwork(gameID, item.id) } label: { GalleryPicture(item: item, picked: picked == item.id) }
                    .buttonStyle(.plain)
                    .accessibilityLabel(item.alt)
                    .accessibilityAddTraits(picked == item.id ? .isSelected : [])
                    .tappableFrame()
                    .id("gal-\(item.id)")
                }
            }
            if !videos.isEmpty {
                SectionHeader(title: "Videos")
                ForEach(videos) { v in
                    if v.youtubeID != nil {
                        // Plays in the app's own player (R-11), never handed to YouTube (Terry, 19 Nov).
                        Button { model.playGalleryVideo(v) } label: { GalleryVideoRow(item: v, playable: true) }
                            .buttonStyle(.plain)
                            .accessibilityLabel("\(v.title), video")
                            // The same id as Tabletop's lower-panel row, so QA finds a Gallery video in every pose (Iris on #554).
                            // Not on Tabletop's view-only stage, where the lower panel's row carries it.
                            .accessibilityIdentifier(viewOnly ? "" : "galleryPlay-\(v.id)")
                            .tappableFrame()
                    } else {
                        // Nothing to play: not a button (Iris on #551), so a tap never does nothing.
                        GalleryVideoRow(item: v, playable: false)
                    }
                }
            }
        }
    }
}

/// TT-1, R-10 and R-11: the Gallery on Tabletop's view-only stage (Iris, reflection-0.6 spec section 6; Terry's Duo, 21 Nov: the
/// stage was a list that looked tappable and wasn't, and the same videos were listed again below). The stage is a picture: the
/// game's art at 16:9 with its name, never a list. Every video and picture is a row in the lower half (`TabletopGalleryList`).
struct GalleryStage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.duo) private var duo
    /// The card's top edge in the container's space, where the division is reported.
    @State private var top: CGFloat = 0
    @State private var width: CGFloat = 0
    var gameID: String

    /// Clear of the fold under the card.
    static let foldGap: CGFloat = 12

    /// The tallest the card may be so it ends above the fold; never under 90 pt.
    static func maxHeight(top: CGFloat, foldTop: CGFloat?) -> CGFloat {
        guard let foldTop else { return .infinity }
        return max(90, foldTop - top - foldGap)
    }

    var body: some View {
        let game = model.game(gameID)
        // One card, the name on it (Mac at 7f61fac9: a name under the card was cut by the fold at std and gone at AX5). The card
        // is 16:9, made smaller when the stage is short, so it always ends above the fold.
        Color.clear
            .frame(maxWidth: .infinity)
            .frame(height: min(width * 9 / 16, Self.maxHeight(top: top, foldTop: duo.division?.minY)))
            .overlay { ArtView(asset: model.backdrop(gameID, chapter: .gallery, tall: false), game: game) }
            .overlay(alignment: .bottomLeading) {
                if let game {
                    Text(game.name.gluingTrailingNumeral)
                        .font(PlayscribeFont.title3.weight(.semibold))
                        .foregroundStyle(.white)   // fixed-ground: art under its scrim
                        .lineLimit(2)
                        .minimumScaleFactor(0.6)
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(LinearGradient(colors: [.black.opacity(0), .black.opacity(0.75)], startPoint: .top, endPoint: .bottom))
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named(DuoContext.space)).minY } action: { top = $0 }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(game?.name ?? "")
            .allowsHitTesting(false)
    }
}

/// A game with no pictures or videos (Terry, 0.2.0 build 5, Fortnite): say so, and offer the official website when there is one.
/// No "Find trailers online" (0.6.0, Iris and Nadia): it was a YouTube search, and every video now plays in our own player
/// (Terry, 20 Nov), so a game with no trailer simply has no trailer row.
struct GalleryEmpty: View {
    @Environment(AppModel.self) private var model
    @Environment(\.duo) private var duo
    var gameID: String

    var body: some View {
        let game = model.game(gameID)
        let links = game?.igdbID.flatMap { GameInfoStore.shared.basics[$0] }?.links
        VStack(alignment: .leading, spacing: 8) {
            if duo.pose == .tabletop {
                // The stage is view-only and cannot scroll: one sentence, no headline and no grey stand-in rows that look like
                // buttons, so it fits in three lines at AX5 (Mac, 0a7830d). The controls are on the Links panel; the rail shows an
                // ellipsis, not the word "More", so the line names what the person sees (Iris, 12 Nov).
                Text("No pictures or videos here yet.").font(PlayscribeFont.subheadline).foregroundStyle(PlayscribeRole.textSecondary)
            } else {
                Text("No pictures or videos here yet").font(PlayscribeFont.headline)
                if let url = links?.official {
                    Link(destination: url) { Label("Official website", systemImage: "arrow.up.right.square").frame(minHeight: 44).contentShape(Rectangle()) }
                        .tappableFrame()
                        .font(PlayscribeFont.subheadline).foregroundStyle(PlayscribeRole.action)
                }
            }
        }
        .accessibilityElement(children: .contain)
    }
}

struct MyBookChapter: View {
    @Environment(AppModel.self) private var model
    var gameID: String
    @State private var editing: String?
    @State private var editText = ""

    var body: some View {
        let marks = model.data.bookmarks.filter { $0.gameID == gameID }
        let notes = model.data.notes.filter { $0.gameID == gameID }
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(title: "Bookmarks").id("mybook-marks")
            if marks.isEmpty { Text("Bookmark an update or an entry and it appears here.").foregroundStyle(PlayscribeRole.textSecondary) }
            ForEach(marks, id: \.id) { b in
                let title = b.kind == .release ? model.release(gameID, b.id)?.displayName : model.bookEntry(id: b.id)?.title
                HStack {
                    Button {
                        if b.kind == .release { model.openGame(gameID, chapter: .updates, releaseID: b.id) }
                        else if let e = model.bookEntry(id: b.id) { model.openEntry(e) }
                    } label: {
                        Label(title ?? "Removed item", systemImage: b.kind == .release ? "list.bullet.rectangle.portrait" : "bookmark")
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .tappableFrame()
                    Button { model.toggleBookmark(kind: b.kind, id: b.id, gameID: gameID) } label: { Image(systemName: "xmark").hitTarget() }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Remove bookmark: \(title ?? "item")")
                }
            }

            SectionHeader(title: "Notes").id("mybook-notes")
            TextField("Write a note: a build to try, where you left off…",
                      text: Binding(get: { model.nav.noteDraft[gameID] ?? "" }, set: { model.nav.noteDraft[gameID] = $0 }),
                      axis: .vertical)
                .lineLimit(3...8)
                .textFieldStyle(.roundedBorder)
                .controlBorder(.textField, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
            Button("Save note") {
                let text = (model.nav.noteDraft[gameID] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else { return }
                model.saveNote(Note(id: "n-\(Int(Date.now.timeIntervalSince1970 * 1000))", gameID: gameID, text: text, updatedAt: .now))
                model.nav.noteDraft[gameID] = ""
            }
            .buttonStyle(.borderedProminent).foregroundStyle(PlayscribeRole.onAction)
            .disabled((model.nav.noteDraft[gameID] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .hitTarget()

            ForEach(notes) { n in
                VStack(alignment: .leading, spacing: 8) {
                    if editing == n.id {
                        TextField("Edit note", text: $editText, axis: .vertical).textFieldStyle(.roundedBorder)
                            .controlBorder(.textField, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                        HStack {
                            Button("Cancel") { editing = nil }.hitTarget()
                            Button("Save") {
                                var copy = n
                                copy.text = editText.isEmpty ? n.text : editText
                                copy.updatedAt = .now
                                model.saveNote(copy)
                                editing = nil
                            }
                            .buttonStyle(.borderedProminent).foregroundStyle(PlayscribeRole.onAction).hitTarget()
                        }
                    } else {
                        Text(n.text)
                        HStack {
                            Text(n.updatedAt.formatted(date: .abbreviated, time: .shortened)).font(PlayscribeFont.caption).foregroundStyle(PlayscribeRole.textSecondary)
                            Spacer()
                            Button { editing = n.id; editText = n.text } label: { Image(systemName: "pencil").hitTarget() }
                                .accessibilityLabel("Edit note")
                            Button { model.deleteNote(n.id) } label: { Image(systemName: "trash").hitTarget() }
                                .accessibilityLabel("Delete note")
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(12)
                .background(PlayscribeRole.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .id("note-\(n.id)")
            }
        }
    }
}
