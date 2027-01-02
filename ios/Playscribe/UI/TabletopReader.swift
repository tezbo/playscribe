import SwiftUI

/// Tabletop reading (TT-2): the standing half shows one section of the release at a time in
/// large type over the game's art; the flat half holds the chapter switcher, the outline,
/// Previous and Next, and the rail. Nothing scrolls on the standing half.
struct ReaderSection: Identifiable, Hashable {
    var id: String
    var title: String
    /// A second line under the title, smaller: the overview's headline, under the patch name.
    var subtitle: String? = nil
    var body: String
}

/// A key change without a "Heading: text" split, cleaned for the reader (Iris, 0.2.0 spec): leading
/// bullets and numbers are stripped; a "Fixed:" or "Added:" style prefix becomes the group (it feeds
/// the New / Fixed / Balance grouping in 0.5.0); the title is the first sentence, at most seven
/// words, cut at a word boundary with an ellipsis only when something was cut. Never "Change N".
enum ReaderTitle {
    struct Parsed: Equatable { var group: String?; var title: String; var body: String }

    static let groups = ["new", "added", "add", "fixed", "fix", "balance", "balanced", "changed", "improved", "updated", "other"]

    static func parse(_ text: String, maxWords: Int = 7) -> Parsed {
        var t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // Leading bullets, then a list number such as "3." or "3)".
        t = String(t.drop { "•-–—*\u{00B7} \t".contains($0) }) // dot-ok: strips a pasted bullet from imported text, never shown
        if let r = t.range(of: #"^\d+[.)]\s+"#, options: .regularExpression) { t.removeSubrange(r) }
        // A group prefix such as "Fixed:".
        var group: String?
        if let colon = t.firstIndex(of: ":") {
            let head = t[..<colon].trimmingCharacters(in: .whitespaces)
            if groups.contains(head.lowercased()) {
                group = head.prefix(1).uppercased() + head.dropFirst().lowercased()
                t = String(t[t.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
            }
        }
        guard !t.isEmpty else { return Parsed(group: group, title: "What changed", body: "") }
        let body = t.prefix(1).uppercased() + t.dropFirst()
        // First sentence: a full stop, "!" or "?" followed by a space or the end ("1.1" is not one).
        var sentence = Substring(t)
        var i = t.startIndex
        while i < t.endIndex {
            if ".!?".contains(t[i]) {
                let next = t.index(after: i)
                if next == t.endIndex || t[next] == " " { sentence = t[..<i]; break }
            }
            i = t.index(after: i)
        }
        let words = sentence.split(separator: " ")
        let cut = words.count > maxWords
        let head = words.prefix(maxWords).joined(separator: " ")
            .trimmingCharacters(in: CharacterSet(charactersIn: " ,;:-–—"))
        let title = head.prefix(1).uppercased() + head.dropFirst()
        return Parsed(group: group, title: cut ? title + "…" : title, body: body)
    }
}

extension AppModel {
    /// True when `name` already carries `version` as a whole word ("Update 9.9" and "9.9"), as the version chip's rule does
    /// (`Release.versionChip(beside:)`): outer punctuation is ignored, the dots inside the number are not.
    nonisolated static func nameCarriesVersion(_ name: String, version: String?) -> Bool {
        guard let v = version?.trimmingCharacters(in: .whitespaces), !v.isEmpty else { return false }
        let words = name.replacingOccurrences(of: "\u{2060}", with: "").split(whereSeparator: { $0 == " " || $0 == "\u{00A0}" })
        return words.contains { $0.trimmingCharacters(in: .punctuationCharacters) == v }
    }

    /// The release the Reader shows: the focused one, else the newest On PS5 release.
    func readerRelease(_ gameID: String) -> Release? {
        // QA "no-notes" hides the whole history, so the stage agrees with the lower half (it showed a real release headline over "No updates yet").
        if qaNoReleases || isMissingSelection(gameID) { return nil }
        if let id = focusReleaseID, let r = release(gameID, id) { return r }
        // J-1: the release picked in the list, as on every other Page.
        return selectedRelease(gameID) ?? releases(gameID).first
    }

    private static let qaLongBody = "A long overview for checking the Tabletop stage. The first sentence is short. The second sentence runs on a little further so the cap has something to cut. The third sentence adds a good deal more detail about balance changes, performance work, new options and fixes across every mode. The fourth sentence keeps going to be sure the whole text is far longer than four lines on the stage, so that the Full text row appears in the lower half."

    /// Overview, each key change, Changes, then PS5 facts and video.
    func readerSections(_ r: Release) -> [ReaderSection] {
        // The patch name leads in the largest type and the headline sits under it, as on the update page (Iris, 0.5.6: the
        // Dawnwalker stage led with its headline, not "Update 1.1"). A blank name gives way to the headline.
        let name = r.displayName.trimmingCharacters(in: .whitespaces)
        let headline = (r.isPS5Listed ? r.ps5Headline : r.headline)?.trimmingCharacters(in: .whitespaces)
        let title = name.isEmpty ? (headline?.isEmpty == false ? headline! : "Update") : name
        let subtitle = headline.flatMap { $0.isEmpty || $0 == title ? nil : $0 }
        var out = [ReaderSection(id: "overview", title: title, subtitle: subtitle, body: qaLongText ? Self.qaLongBody : (r.summary ?? ""))]
        for (i, k) in r.whatsNew(ps5Page: r.isPS5Listed).enumerated() {
            let parts = k.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            let parsed = ReaderTitle.parse(k)
            if parsed.group == nil, parts.count == 2 {
                // "Heading: text": the heading is the title.
                out.append(ReaderSection(id: "key-\(i)", title: parts[0], body: parts[1].prefix(1).uppercased() + parts[1].dropFirst()))
            } else {
                out.append(ReaderSection(id: "key-\(i)", title: parsed.title, body: parsed.body))
            }
        }
        // Greetings and the spoiler warning are not changes; spoiler lines stay out of the standing
        // half until the game's spoiler switch is on (R-5), which is the same switch as the Page's.
        let changes = r.notes.flatMap(\.items).filter { !ChangeKind.isPreamble($0.text) && !(r.isPS5Listed && $0.isPCOnly) }
        if !changes.isEmpty {
            let shown = spoilersShown(r.gameID)
            let first = changes.filter { shown || $0.spoiler != true }.prefix(3).map { LinkedText.clean($0.text) }
            let hidden = changes.filter { $0.spoiler == true }.count
            var body = changes.count == 1 ? "1 listed change" : "\(changes.count) listed changes"
            if !first.isEmpty { body += ", including: " + first.joined(separator: " ") }
            if hidden > 0 && !shown { body += ". \(hidden) hidden for spoilers." }
            // bug-299: every change of every kind, so never titled by one kind. The id stays: reading places use it (bug-099).
            out.append(ReaderSection(id: "fixes", title: "Changes", body: body))
        }
        var facts = ["Status: Released",
                     "PS5 version: " + (r.ps5Version.map { PS5StatusLines.isReportedBuild(r) ? "reported as \($0)" : $0 } ?? "not published yet")]
        if let size = r.ps5?.sizeBytes {
            facts.append("Download: " + ByteCountFormatter.string(fromByteCount: size.value, countStyle: .decimal) + (size.verification == .reported ? " (reported)" : ""))
        }
        if let v = r.video { facts.append("Video: \(v.label)" + (v.duration.map { ", \($0)" } ?? "")) }
        // Never "On your PS5": the app cannot know what a player has installed (Terry).
        out.append(ReaderSection(id: "facts", title: "On PS5", body: facts.joined(separator: "\n")))
        return out
    }
}

/// The stage's body is capped (Iris): at most `limit` characters, cut at the end of a sentence, else at a word
/// boundary with an ellipsis; the full text is one tap away in the lower half (TabletopReaderControls).
enum ReaderBody {
    static let limit = 170
    static func stage(_ body: String) -> String {
        guard body.count > limit else { return body }
        let head = String(body.prefix(limit))
        if let end = head.lastIndex(where: { ".!?".contains($0) }), head.distance(from: head.startIndex, to: end) > limit / 3 {
            return String(head[...end])
        }
        let cut = head.lastIndex(of: " ").map { String(head[..<$0]) } ?? head
        return cut + "…"
    }
    /// The headline: at most `titleLimit` characters, cut at a word boundary with an ellipsis, so it never ends mid-word.
    static let titleLimit = 56
    /// The overview's headline sits in the plate's own two lines at standard sizes (one at accessibility sizes, cut on a whole word
    /// by WholeWordText), about 70 characters a line in the stage's width. Cutting it at the patch name's 56 left a line
    /// half empty ("Introduced Brittle Ice, a fragile ice block that cracks…" with room beside it, Jun beta 3 still 17), so
    /// its character ceiling is the two lines and the line cap does the rest.
    static let headlineLimit = 130
    /// bug-tabletop-update-page-headline-cut (Jun, Takashi): at accessibility sizes the stage drew the headline on one line
    /// ("Power to Thrusters trait lasts for 15s…") with 100 pt of empty stage above the plate. It starts on three whole-word
    /// lines and the plate fit (ReaderPlateFit) steps it to two and then one only when the room needs it, after the body line, the
    /// update name and the title.
    static let axHeadlineLines = 3
    static func title(_ t: String, limit: Int = titleLimit) -> String {
        guard t.count > limit else { return t }
        let head = String(t.prefix(limit))
        let cut = head.lastIndex(of: " ").map { String(head[..<$0]) } ?? head
        return cut.trimmingCharacters(in: .punctuationCharacters.union(.whitespaces)) + "…"
    }
    /// VoiceOver: "2 of 5", for a section's place in the update.
    static func position(_ index: Int, of count: Int) -> String { "\(index + 1) of \(count)" }
    static func isCapped(_ body: String) -> Bool { stage(body) != body }
    static func isCapped(title t: String, body: String) -> Bool { title(t) != t || isCapped(body) }
}

struct TabletopReaderStage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.duo) private var duo
    @Environment(\.dynamicTypeSize) private var typeSize
    /// The stage's bottom edge in screen space; the text ends 24 pt above the division.
    @State private var stageBottom: CGFloat = 0
    /// The stage's height for the text block, and the plate's fit level (ReaderPlateFit), 0 = the full plate.
    @State private var stageRoom: CGFloat = 0
    @State private var plateLevel = 0
    @State private var plateHeight: CGFloat = 0
    @State private var stageWidth: CGFloat = 0

    /// The room right of the text panel (16 pt margin, up to 560 pt, 24 pt gap, 16 pt margin): the tile is 240 pt at most and
    /// is left out below 140 pt, so it never sits under the text.
    private var trailerTileWidth: CGFloat {
        let room = stageWidth - 16 - 560 - 24 - 16
        // Accessibility sizes: the label is larger, so the poster gets smaller rather than the tile being cut by the stage.
        return room >= 140 ? min(typeSize.isAccessibilitySize ? 160 : 240, room) : 0
    }
    var gameID: String

    /// The stage's text block on its ink plate (see the body): eyebrow, PS5 status, title, the overview's headline and one body
    /// cut. `titleLines` and `subtitleLines` let the body pick the first version that fits the stage.
    @ViewBuilder
    private func readerPlate(_ section: ReaderSection, release: Release?, titleLines: Int, subtitleLines: Int, dropsBody: Bool = false, nameLines: Int? = nil) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            // Eyebrow: the game and the date; the release itself is the title below.
            // At accessibility sizes the name is one line cut on a whole word ("The Blood of…"), never "The Blood of Daw…", and the date keeps its place.
            let eyebrow = release.flatMap { model.dayOneNote($0) } != nil ? FreshCopy.dayOne : model.gameDisplayName(gameID)
            HStack(spacing: 8) {
                // r060 day-one (Iris): a day-one patch's eyebrow says so on the visit it is new; the game name is in the lower half.
                if typeSize.isAccessibilitySize {
                    // bug-156 item 14 (Iris): up to two lines, broken at whole words ("The Blood of / Dawnwalker"); the date moves to the
                    // status line below, so this line is the name alone.
                    WholeWordText(text: eyebrow, font: PlayscribeFont.subheadline.weight(.semibold), lines: 2, color: PlayscribeRole.action)
                } else {
                    Text(eyebrow)
                }
                // Near-white at 80%, not the accent's .secondary: that was dim brown on the scrim, 3.6:1 (Quinn, #526).
                if let r = release, !typeSize.isAccessibilitySize {
                    Text((r.isPS5Listed ? r.ps5Date : r.latestDate).dayMonthOrYear)
                        .foregroundStyle(PlayscribeColor.textPrimary.opacity(0.8)).fixedSize()
                }
            }
            .font(PlayscribeFont.subheadline.weight(.semibold))
            .foregroundStyle(PlayscribeRole.action)
            // One phrase ("Enshrouded, 5 November") instead of two stops. At accessibility sizes the date is drawn on the status
            // line, so it is spoken here still.
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(release.map { r in "\(eyebrow), \((r.isPS5Listed ? r.ps5Date : r.latestDate).dayMonthOrYear)" } ?? eyebrow)
            .accessibilityAddTraits(.isStaticText)
            // bug-161 (Iris): on a section page (not the overview, whose title is the name) the update's name sits right under the
            // eyebrow, in full ink at the eyebrow's weight (the patch name stays the most prominent line), whole words only: two
            // lines at accessibility sizes, one otherwise. VoiceOver reads it through the release title element below, so it is hidden here.
            if let r = release, section.id != "overview", !r.displayName.trimmingCharacters(in: .whitespaces).isEmpty {
                WholeWordText(text: r.displayName.trimmingCharacters(in: .whitespaces), font: PlayscribeFont.subheadline.weight(.semibold),
                              lines: nameLines ?? (typeSize.isAccessibilitySize ? 2 : 1), color: PlayscribeRole.textPrimary)
                    .accessibilityHidden(true)
                    .accessibilityIdentifier("stageUpdateName")
            }
            // Pose parity (gate #592, Card B): the stage says the update's PS5 state, as the update page does in every
            // other pose, with the PS5 number only when the PS5 row has one (never a PC number). Two words apart, never a dot.
            // At accessibility sizes it is one short line, "Out on PS5  01.004.000", capped at AX3 so the half-height stage
            // keeps the eyebrow (fccccaa); VoiceOver reads the full wording either way.
            if let r = release {
                // bug-161 (Iris): a name that already carries the PS5 version ("Update 9.9") takes it off the status line.
                let status: PS5StatusLines = {
                    var s = PS5StatusLines(r)
                    if section.id != "overview", AppModel.nameCarriesVersion(r.displayName, version: r.ps5Version) { s.version = nil }
                    return s
                }()
                Group {
                    if typeSize.isAccessibilitySize {
                        // A reported build is longer ("Reported as 01.006.000", Iris on #619): it drops below the status rather
                        // than being cut. Each line stays one line.
                        let chip = status.version != nil ? PS5StatusLines.buildChip(r) : nil
                        // bug-156 item 14 (Iris): the date follows the version on this line, the same 8 pt gap the eyebrow had,
                        // no dot; under it when the row is too wide.
                        // bug-167: an old likely update shows "Out on PC" or "Announced" here, and the date that follows is that day.
                        let stale = r.staleLikely()
                        let date = (stale?.day ?? (r.isPS5Listed ? r.ps5Date : r.latestDate)).dayMonthOrYear
                        let words = stale?.lead ?? status.primary
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 8) {
                                HStack(spacing: 12) {
                                    Text(words).font(PlayscribeFont.subheadline.weight(.semibold))
                                    // Iris: two bare numbers run together, so a version that the date follows ends with a comma.
                                    if let n = chip { Text(n.keepingVersionsTogether + ",").font(PlayscribeFont.subheadline).monospacedDigit() }
                                }
                                Text(date).font(PlayscribeFont.subheadline.weight(.semibold)).foregroundStyle(PlayscribeColor.textPrimary.opacity(0.8)).fixedSize()
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                Text(words).font(PlayscribeFont.subheadline.weight(.semibold))
                                if let n = chip { Text(n.keepingVersionsTogether).font(PlayscribeFont.subheadline).monospacedDigit() }
                                Text(date).font(PlayscribeFont.subheadline.weight(.semibold)).foregroundStyle(PlayscribeColor.textPrimary.opacity(0.8))
                            }
                        }
                        .lineLimit(1)
                        .dynamicTypeSize(...DynamicTypeSize.accessibility3)
                    } else {
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 12) {
                                Text(status.primary).font(PlayscribeFont.subheadline.weight(.semibold))
                                if let v = status.version { Text(v).font(PlayscribeFont.subheadline).monospacedDigit() }
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                Text(status.primary).font(PlayscribeFont.subheadline.weight(.semibold))
                                if let v = status.version { Text(v).font(PlayscribeFont.subheadline).monospacedDigit() }
                            }
                        }
                    }
                }
                .foregroundStyle(PlayscribeRole.textPrimary.opacity(0.92))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(status.spoken)
                // Text, not "Other": the audit treats an untyped element as something to press and flagged this 18 pt line as a too-small
                // hit area (Tabletop, d194c511). The 1 x 1 release title below passes for the same reason.
                .accessibilityAddTraits(.isStaticText)
                .accessibilityIdentifier("ps5Status")
                // Read with the status above (status.spoken), so hidden here. Capped at AX3 like the status line.
                if let n = status.note {
                    Text(n).font(PlayscribeFont.subheadline).foregroundStyle(PlayscribeRole.textPrimary.opacity(0.92))
                        .fixedSize(horizontal: false, vertical: true)
                        .dynamicTypeSize(...DynamicTypeSize.accessibility3)
                        .accessibilityHidden(true)
                }
            }
            // The release name for VoiceOver (and J-4). On the overview the title is the name itself, so this element is
            // the heading and the drawn title is not read twice.
            let namesRelease = section.title == release?.displayName
            Color.clear.frame(width: 1, height: 1)
                .accessibilityElement()
                .accessibilityLabel(release?.displayName ?? "")
                .accessibilityAddTraits(namesRelease ? [.isStaticText, .isHeader] : .isStaticText)
                .accessibilityIdentifier("releaseTitle")
            // Whole words only (G-8): the stage plate ends on a word and "…", never a cut word.
            WholeWordText(text: ReaderBody.title(section.title), font: PlayscribeFont.title, lines: titleLines, color: nil)
                // The stage caps the title; VoiceOver reads all of it, as a heading.
                .accessibilityLabel(section.title)
                .accessibilityAddTraits(.isHeader)
                .accessibilityHidden(namesRelease)
            // bug-136 (Iris): the notes arrived while this update was open, under the title. Quiet secondary text on the plate.
            if let r = release, namesRelease, model.showsNotesJustAdded(r) {
                Text(AppModel.notesJustAddedLine).font(PlayscribeFont.subheadline).foregroundStyle(PlayscribeRole.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("notesJustAdded")
            }
            // The overview's headline, secondary: smaller than the patch name, never larger (Iris, 0.5.6).
            if let sub = section.subtitle {
                WholeWordText(text: ReaderBody.title(sub, limit: ReaderBody.headlineLimit), font: PlayscribeFont.headline, lines: subtitleLines, color: PlayscribeColor.textPrimary.opacity(0.92))
                    .accessibilityLabel(sub)
                    .accessibilityIdentifier("readerHeadline")
            }
            WholeWordText(text: ReaderBody.stage(section.body), font: PlayscribeFont.body, lines: typeSize.isAccessibilitySize ? 1 : 4,
                          color: PlayscribeRole.textPrimary.opacity(0.92))
                // At accessibility sizes the plate first tries one body line (bug-156 item 14, Iris); when the plate is then taller
                // than the room it steps down and the first step drops the line (`dropsBody`), so it is never half-cut. The
                // text stays in the accessibility tree either way and the full text is one tap away.
                .frame(height: typeSize.isAccessibilitySize && dropsBody ? 0 : nil)
                .clipped()
                .accessibilityLabel(section.body)
                .accessibilityIdentifier("readerBody")
        }
        // Iris (same rule as #232, every Tabletop stage): the whole block sits on one ink panel, the ArtLabel ink (75%; Iris, #619: ember at 70% fell to 4.3:1 on white art), 12 pt
        // radius and padding, so the text keeps 4.5:1 over any art, logo or banner. Left on the 16 pt margin,
        // up to 560 pt wide, its bottom edge 24 pt above the division; it grows upward only.
        // The plate is dark in both modes, so its text keeps the dark roles (0.6 tokens).
        .environment(\.colorScheme, .dark)
        .padding(12)
        .frame(maxWidth: 560, alignment: .leading)
        .artLabel(in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .tourSpot(.plate, when: release.map { model.tourTipShowing(for: $0.id) } ?? false)
    }

    var body: some View {
        let release = model.readerRelease(gameID)
        let sections = release.map(model.readerSections) ?? []
        let index = min(model.readerIndex[gameID] ?? 0, max(0, sections.count - 1))
        ZStack {
            // The same art as the Page in every other pose (default header when none loads),
            // shaded towards the text side for legibility.
            ArtView(asset: model.backdrop(gameID, chapter: .updates, tall: false), game: model.game(gameID))
                .overlay(LinearGradient(colors: [.black.opacity(0.85), .black.opacity(0.35)], startPoint: .leading, endPoint: .trailing))
                .ignoresSafeArea()
                // Measure the art layer: its size never depends on the text, so the clearance cannot feed back into
                // layout (the update loop in e6d8ab5). Ignore sub-half-point changes.
                .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).maxY } action: { new in
                    if abs(new - stageBottom) > 0.5 { stageBottom = new }
                }
            // The text block sits in an overlay on a view that takes exactly the stage's proposed size, so however tall the block is
            // it cannot grow the stage, and the art layer measured above cannot move with it. A sibling in the ZStack could: a block
            // taller than the upper half (AX5, whole-word text that ignores the proposed height) grew the ZStack, which moved the
            // art's bottom edge, which changed the clearance padding, which grew the block again, with the stage body (and its
            // note parsing) re-run each time (hang at 2dbcd13, Mac sample). The block grows upward and is clipped by the stage.
            Color.clear
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { h in
                    if abs(h - stageRoom) > 0.5 { stageRoom = h; plateLevel = 0 }
                }
                .overlay(alignment: .bottomLeading) { if let section = sections[safe: index] {
                // Iris (#619, tabletop-*-reader-ax5): the plate never clips. A ViewThatFits picked a version that did not fit
                // (41e69f7b: "Out on PS5 01.006.000" cut at the stage's top), because WholeWordText's line cap is measured only
                // once it is drawn, so an undrawn candidate measured wrong. So the plate is drawn at its own full height and
                // measured, and while it is taller than the room above the fold it steps down one level (ReaderPlateFit): title
                // to one line, then the headline to one line, then the plate's type capped. Nothing is dropped (same content
                // in every pose). The stage takes no touches, so it cannot scroll. VoiceOver and the full text keep everything.
                let fit = ReaderPlateFit.levels[min(plateLevel, ReaderPlateFit.levels.count - 1)]
                readerPlate(section, release: release, titleLines: fit.titleLines ?? (typeSize.isAccessibilitySize ? 2 : 4),
                            subtitleLines: fit.subtitleLines ?? (typeSize.isAccessibilitySize ? ReaderBody.axHeadlineLines : 2), dropsBody: fit.dropsBody,
                            nameLines: fit.nameLines)
                    .dynamicTypeSize(...fit.typeCap)
                    .fixedSize(horizontal: false, vertical: true)
                    // Keyed on the level too, so a step that leaves the height unchanged (a title already on one line) is
                    // measured again and steps on.
                    .onGeometryChange(for: ReaderPlateFit.Measure.self) { ReaderPlateFit.Measure(level: plateLevel, height: $0.size.height) } action: { m in
                        plateHeight = m.height
                        let next = ReaderPlateFit.next(level: m.level, plateHeight: m.height, room: stageRoom - duo.clearance(forBottom: stageBottom))
                        if next != plateLevel { plateLevel = next }
                    }
                    .onChange(of: section.id) { plateLevel = 0 }
                    .onChange(of: model.notesJustAdded) { plateLevel = 0 }
                    .onChange(of: typeSize) { plateLevel = 0 }
                .padding(.horizontal, 16)
                .padding(.bottom, duo.clearance(forBottom: stageBottom))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                .id(section.id)
                .transition(.opacity)
            } }
            // Clip the block, not the ZStack: the art above draws under the status bar on purpose.
            .clipped()
            // R-11 (bug-tabletop-trailer-tile-missing, Iris): the game's trailer poster, whole and uncropped, with a play glyph for
            // orientation only. The stage takes no touches; "Play trailer" in the lower half is the control. Drawn only where it
            // fits beside the text panel, on the same bottom line, 24 pt or more above the fold; at large text it scales down.
            if let g = model.game(gameID), let v = GameBasicsView.trailers(g).first, trailerTileWidth > 0 {
                Color.clear.overlay(alignment: .bottomTrailing) {
                    StageTrailerTile(youtubeID: v.youtubeId, width: trailerTileWidth)
                        .padding(.trailing, 16)
                        .padding(.bottom, duo.clearance(forBottom: stageBottom))
                }
                .clipped()
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { w in if abs(w - stageWidth) > 0.5 { stageWidth = w } }
        // Internal runs only (-qaRoute): where the plate fit ended (bug-tabletop-update-page-headline-cut diagnostic), for the Duo scenario's UI tree.
        .overlay(alignment: .topLeading) {
            if ProcessInfo.processInfo.arguments.contains("-qaRoute") {
                Color.clear.frame(width: 1, height: 1)
                    .accessibilityElement()
                    .accessibilityLabel("platefit level=\(plateLevel) plate=\(Int(plateHeight)) stageRoom=\(Int(stageRoom)) clearance=\(Int(duo.clearance(forBottom: stageBottom))) stageBottom=\(Int(stageBottom)) size=\(String(describing: typeSize))")
            }
        }
        .animation(.easeInOut(duration: 0.2), value: index)
        // Its parts stay separate elements, so the release title is findable (J-4).
        .accessibilityElement(children: .contain)
    }
}

struct TabletopReaderControls: View {
    @Environment(AppModel.self) private var model
    @Environment(\.railWidth) private var railWidth
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var gameID: String

    var body: some View {
        let sections = model.readerRelease(gameID).map(model.readerSections) ?? []
        let index = min(model.readerIndex[gameID] ?? 0, max(0, sections.count - 1))
        VStack(alignment: .leading, spacing: 10) {
            SectionBar(gameID: gameID)
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 2) {
                        ForEach(Array(sections.enumerated()), id: \.element.id) { i, s in
                            Button { go(i) } label: {
                                HStack {
                                    Text(s.title).font(PlayscribeFont.subheadline.weight(i == index ? .semibold : .regular)).lineLimit(1)
                                    Spacer()
                                    Text("\(i + 1)").font(PlayscribeFont.caption).foregroundStyle(PlayscribeRole.textSecondary)
                                }
                                .padding(.horizontal, 12)
                                .frame(minHeight: 44)
                                .background(i == index ? PlayscribeRole.chipFill : .clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(s.title)
                            .accessibilityValue(ReaderBody.position(i, of: sections.count))
                            .accessibilityAddTraits(i == index ? .isSelected : [])
                            .tappableFrame()
                            .id(i)
                        }
                    }
                }
                .onChange(of: index) { _, i in withAnimation(reduceMotion ? nil : .default) { proxy.scrollTo(i, anchor: .center) } }
            }
            HStack(spacing: 12) {
                pageButton("Previous", "chevron.backward", enabled: index > 0) { go(index - 1) }
                pageButton("Next", "chevron.forward", enabled: index < sections.count - 1) { go(index + 1) }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 12)
        .padding(.trailing, railWidth)
        .background(PlayscribeRole.surface)
    }

    private func go(_ i: Int) {
        model.readerIndex[gameID] = i
        if let r = model.readerRelease(gameID), i > 0, model.isUnread(r) { model.markRead(r.id) }
        // The page is on the stage, away from the button just pressed: say which section it is now.
        let sections = model.readerRelease(gameID).map(model.readerSections) ?? []
        if let s = sections[safe: i] {
            UIAccessibility.post(notification: .announcement, argument: "\(s.title), \(ReaderBody.position(i, of: sections.count))")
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
        .accessibilityLabel(title + " section")
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.4)
        .tappableFrame()
    }
}

extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}

/// The Tabletop stage's trailer tile: the poster at 16:9, uncropped, a play glyph for orientation, and "Trailer" under it on
/// the stage's ink panel. View only. VoiceOver reads one element, "Trailer"; the action is "Play trailer" in the lower half.
struct StageTrailerTile: View {
    var youtubeID: String
    var width: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            AsyncImage(url: URL(string: "https://i.ytimg.com/vi/\(youtubeID)/mqdefault.jpg")) { $0.resizable().aspectRatio(16 / 9, contentMode: .fit) } placeholder: { PlayscribeRole.surface }
                .frame(width: width, height: width * 9 / 16)
                .background(PlayscribeRole.surface)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay {
                    Image(systemName: "play.fill").font(.title2).foregroundStyle(.white)
                        .padding(12).artLabel(in: Circle()) // A label on art, not a control: the stage is view-only (over-art rule, role 2).
                }
            Text("Trailer").font(PlayscribeFont.subheadline.weight(.semibold)).foregroundStyle(PlayscribeRole.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(width: width, alignment: .leading)
        .environment(\.colorScheme, .dark)
        .padding(8)
        .artLabel(in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Trailer")
        .accessibilityAddTraits(.isStaticText)
        .accessibilityIdentifier("stageTrailerTile")
    }
}

/// How the Tabletop reader's plate steps down until it fits the room above the fold (Iris, #619). Each level keeps every line of
/// content (eyebrow, PS5 status, title, the overview's headline): the title is cut first, then the headline, then the plate's
/// text size is capped. Pure, so the stepping is unit-tested (ReaderPlateFitTests); the heights come from the drawn plate.
nonisolated enum ReaderPlateFit {
    nonisolated struct Level: Equatable, Sendable {
        /// nil: the pose's own cap (title 2 lines at accessibility sizes, else 4; headline 1, else 2).
        var titleLines: Int?
        var subtitleLines: Int?
        var typeCap: DynamicTypeSize
        /// bug-156 item 14: at accessibility sizes the plate first tries one body line under the title; the first step down drops
        /// it again, so the line is only ever drawn whole and never pushes the title, status or eyebrow out of the room.
        var dropsBody: Bool = false
        /// bug-161: the update name on a section page is 2 lines at accessibility sizes (1 otherwise); the step after the body is
        /// to draw it on one line, before the title is cut.
        var nameLines: Int? = nil
    }

    nonisolated struct Measure: Equatable, Sendable { var level: Int; var height: CGFloat }

    static let levels: [Level] = [
        Level(titleLines: nil, subtitleLines: nil, typeCap: .accessibility5),
        Level(titleLines: nil, subtitleLines: nil, typeCap: .accessibility5, dropsBody: true),
        Level(titleLines: nil, subtitleLines: nil, typeCap: .accessibility5, dropsBody: true, nameLines: 1),
        Level(titleLines: 1, subtitleLines: nil, typeCap: .accessibility5, dropsBody: true, nameLines: 1),
        Level(titleLines: 1, subtitleLines: 2, typeCap: .accessibility5, dropsBody: true, nameLines: 1),
        // bug-tabletop-update-page-headline-cut (diagnostic cc87803, Dawnwalker at AX5: the fit ended on its last level, plate 230 pt in a
        // 267 pt room, so a second headline line would have fit at that size): the type is capped before the headline loses its second
        // line, so the headline is cut only when two lines do not fit even at the smallest cap.
        Level(titleLines: 1, subtitleLines: 2, typeCap: .accessibility3, dropsBody: true, nameLines: 1),
        Level(titleLines: 1, subtitleLines: 2, typeCap: .accessibility1, dropsBody: true, nameLines: 1),
        Level(titleLines: 1, subtitleLines: 1, typeCap: .accessibility1, dropsBody: true, nameLines: 1),
    ]

    /// The level to draw next: one step down while the drawn plate is taller than the room (half a point of slack), never past
    /// the last level, never back up (a new section, text size or stage size starts again at 0). No room measured yet: stay.
    static func next(level: Int, plateHeight: CGFloat, room: CGFloat) -> Int {
        guard room > 0, plateHeight > room + 0.5 else { return level }
        return min(level + 1, levels.count - 1)
    }
}
