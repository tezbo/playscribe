import SwiftUI

/// One description of a screen's actions, rendered either as system toolbar items or, in
/// tabletop, on the lower trailing rail (Terry's rule: nothing tappable above the fold).
struct ScreenAction: Identifiable {
    enum Kind {
        case button(() -> Void)
        case menu([MenuSection])
    }
    struct MenuSection: Identifiable {
        var id = UUID()
        var title: String?
        var items: [MenuItem]
    }
    struct MenuItem: Identifiable {
        var id: String
        var title: String
        var checked = false
        var destructive = false
        /// bug-185 (product owner, beta 5 on a real Duo): a choice that adds or removes sections of the same menu keeps it open, so
        /// the new rows show at once (Owned brings Play status; Wishlist or Watching takes it away). Every other choice closes it.
        var keepsOpen = false
        /// What VoiceOver reads when it differs from the visible title ("Remove from library" reads with the game's name).
        var spoken: String?
        var action: () -> Void
    }

    var id: String
    var title: String
    var systemImage: String
    var kind: Kind
    /// The action's id plus its menu's item ids, so a bar item is rebuilt when its menu changes.
    var menuIdentity: String {
        // bug-185: a live menu keeps its identity, so choosing Owned does not rebuild the bar item and close the open menu.
        guard case .menu(let sections) = kind, live == nil else { return id }
        return ([id] + sections.flatMap { $0.items.map(\.id) }).joined(separator: "/")
    }
    /// Shown as the current choice: accent colour and a tinted backing, the same in every pose.
    var selected = false
    /// Higher stays visible longer (visibilityPriority).
    var priority: ToolbarItemVisibilityPriority = .automatic
    /// bug-185: a menu read from the model each time it draws, so an open menu shows a choice's new rows at once.
    var live: (@MainActor () -> [MenuSection])?
    /// The menu's sections now: the live ones when there are, else the ones built with the action.
    @MainActor var currentSections: [MenuSection] {
        if let live { return live() }
        if case .menu(let sections) = kind { return sections }
        return []
    }
}

/// A menu's rows read when they draw (bug-185), so the model's changes reach a menu that is open.
struct LiveMenuContent: View {
    var sections: @MainActor () -> [ScreenAction.MenuSection]
    var body: some View { ActionMenuContent(sections: sections()) }
}

extension Array where Element == ScreenAction.MenuSection {
    /// Which items are ticked. Keying a Menu on this rebuilds it when a choice changes, so a toolbar or rail menu never
    /// shows the old tick (Terry, 0.2.0 build 5: Major only reverted to All updates on return).
    var tickKey: String { flatMap(\.items).filter(\.checked).map(\.id).joined(separator: ",") }
    /// Only plain lines, no rows (bug-165: the bell of a game Playscribe can't get PS5 updates for).
    var isNoteOnly: Bool { !isEmpty && allSatisfy { $0.items.isEmpty && $0.title != nil } }
}

/// A row-less menu line: primary body text, wrapping on whole words, never tappable (bug-165, Iris on #1038).
struct MenuNoteLine: View {
    var text: String
    var body: some View {
        Text(text).font(PlayscribeFont.body).foregroundStyle(PlayscribeRole.textPrimary)
            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A bar button whose menu is only plain lines: it opens them in a popover, as primary text with nothing to tap.
struct NoteMenuButton: View {
    var action: ScreenAction
    var lines: [String]
    @State private var showing = false
    var body: some View {
        Button { showing = true } label: { Label(action.title, systemImage: action.systemImage) }
            .popover(isPresented: $showing) {
                VStack(alignment: .leading, spacing: 8) { ForEach(lines, id: \.self) { MenuNoteLine(text: $0) } }
                    .padding(16).frame(width: 320, alignment: .leading)
                    // Held at AX2 like the rail menus, so the line stays whole inside a phone-width popover.
                    .dynamicTypeSize(...DynamicTypeSize.accessibility2)
                    .accessibilityIdentifier("menuNote")
                    .presentationCompactAdaptation(.popover)
            }
    }
}

struct ActionMenuContent: View {
    var sections: [ScreenAction.MenuSection]
    /// A confirmation dialog drops button icons, so the tick is drawn in the title there and also set as the selected trait.
    var inDialog = false
    /// A system menu drops its item icons at accessibility sizes, so the checkmark Label showed no tick for the current choice
    /// (bug-status-menu-ax5-no-check, Closed portrait AX5). There the tick is drawn in the text, as in a dialog; the spoken label stays
    /// the plain title and the selected trait says which is current.
    @Environment(\.dynamicTypeSize) private var typeSize
    /// A system menu's content is built outside this view's environment (the AX5 still showed no tick with the environment alone),
    /// so the app's own content size category is read as well, as quickMenu does.
    private var accessibilityText: Bool { typeSize.isAccessibilitySize || UIApplication.shared.preferredContentSizeCategory.isAccessibilityCategory }
    var body: some View {
        ForEach(sections) { section in
            // bug-165: a section with no items is a plain line (the bell of a game we can't get updates for); a menu shows it as text.
            if section.items.isEmpty, let line = section.title { Text(line) }
            else { Section(section.title ?? "") {
                ForEach(section.items) { item in
                    Button(role: item.destructive ? .destructive : nil, action: item.action) {
                        if item.checked && (inDialog || accessibilityText) { Text("\u{2713} \(item.title)") }
                        else if item.checked { Label(item.title, systemImage: "checkmark") } else { Text(item.title) }
                    }
                    // A system dialog drops the selected trait (Mac, 3bb7345c), so in the dialog the label says it; menus keep the trait.
                    .accessibilityLabel(item.checked && inDialog ? "\(item.title), selected" : (item.spoken ?? item.title))
                    .accessibilityAddTraits(item.checked ? .isSelected : [])
                    .menuActionDismissBehavior(item.keepsOpen ? .disabled : .automatic)
                }
            } }
        }
    }
}

/// Long press opens the status menu; VoiceOver gets the same choices as custom actions. Nothing here is
/// a swipe: swipe Remove lives only on list rows. Attach after the view's own accessibility modifiers.
struct GameQuickActions: ViewModifier {
    @Environment(AppModel.self) private var model
    var game: CatalogGame

    func body(content: Content) -> some View {
        let sections = model.quickMenu(game)
        let inLibrary = model.entry(game.id) != nil
        content
            // bug-120: the menu showing means the player found press and hold, so the Library's inline tip goes.
            // bug-185: the rows are read as the menu draws, so choosing Owned shows Play status in the same open menu.
            .contextMenu { LiveMenuContent(sections: { model.quickMenu(game) }).onAppear { model.pressTipUsed() } }
            .accessibilityActions {
                ForEach(sections.flatMap(\.items)) { item in
                    if !item.checked {
                        Button(item.destructive ? item.title : "\(inLibrary ? "Set to" : "Add as") \(item.title)", action: item.action)
                    }
                }
            }
    }
}

extension View {
    func gameQuickActions(_ game: CatalogGame) -> some View { modifier(GameQuickActions(game: game)) }
}

/// Pressed feedback for rail buttons: a visible dim in every pose (the default plain style showed none).
struct RailPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.45 : 1)
    }
}

/// The rail menus' choices, in a popover that never outgrows the lower half: the list scrolls inside a capped height with a bottom
/// fade while more lies below. A system confirmation dialog grew past the window at AX5 and clipped "Off" and "Remove" (Mac, dc3bc407).
struct RailMenuList: View {
    var title: String
    var sections: [ScreenAction.MenuSection]
    var done: () -> Void
    @State private var contentHeight: CGFloat = 0
    @State private var moreBelow = false
    @Environment(\.duo) private var duo
    /// bug-164 (Jun, Takashi; Iris): a break's Status menu is four sections and about 15 rows, and at 340 pt it scrolled behind the
    /// fade with nothing hinting. The list grows to the window less 24 pt top and bottom (and the pinned title), except in Tabletop,
    /// where it grows only within the lower half so nothing goes above the fold (G-4).
    private var cap: CGFloat { RailMenuList.cap(pose: duo.pose, size: duo.size, division: duo.division, hasTitle: !title.isEmpty) }

    static func cap(pose: Pose, size: CGSize, division: CGRect?, hasTitle: Bool) -> CGFloat {
        guard size.height > 0 else { return 340 }
        let room = pose == .tabletop ? size.height - (division?.maxY ?? size.height / 2) : size.height
        let fit = room - 48 - (hasTitle ? 36 : 0)
        return max(fit, 160)
    }

    static func keepTail(_ t: String) -> String {
        guard let i = t.lastIndex(of: " ") else { return t }
        return t.replacingCharacters(in: i...i, with: "\u{00A0}")
    }

    var body: some View {
        // The title is pinned outside the scroll area so it can never fill the list (Mac, 4318d26: at AX5 it filled all 300 pt and no
        // row showed). Text is held at AX2 inside: the rows stay whole words and the four choices fit without a drag where they can.
        VStack(alignment: .leading, spacing: 0) {
            if !title.isEmpty {
                Text(title).font(PlayscribeFont.footnote).foregroundStyle(PlayscribeRole.textSecondary).lineLimit(1)
                    .padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 4)
                    .accessibilityAddTraits(.isHeader)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(sections) { section in
                        if section.items.isEmpty, let t = section.title {
                            // bug-165 (Iris on #1038): a section with no rows is the whole message, so it reads as primary body text, not a label.
                            MenuNoteLine(text: t).padding(.horizontal, 16).padding(.vertical, 8)
                        } else if let t = section.title, !t.isEmpty {
                            Text(t).font(PlayscribeFont.footnote).foregroundStyle(PlayscribeRole.textSecondary).fixedSize(horizontal: false, vertical: true)
                                .padding(.horizontal, 16).padding(.top, 4).padding(.bottom, 2)
                        }
                        ForEach(section.items) { item in
                            Button(role: item.destructive ? .destructive : nil) { if !item.keepsOpen { done() }; item.action() } label: {
                                HStack(alignment: .firstTextBaseline, spacing: 8) {
                                    // The last two words stay together ("Deliverance II" does not split across lines), except the destructive row, which wraps on plain whole words ("Remove from / library", Iris s-06 option 1); the spoken label stays the plain title.
                                    Text(item.destructive ? item.title : RailMenuList.keepTail(item.title)).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                                        .accessibilityLabel(item.spoken ?? item.title)
                                    Spacer(minLength: 8)
                                    if item.checked { Image(systemName: "checkmark").accessibilityHidden(true) }
                                }
                                .foregroundStyle(item.destructive ? PlayscribeRole.destructive : PlayscribeRole.textPrimary)
                                .padding(.horizontal, 16).padding(.vertical, 6).frame(minHeight: 44).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(item.checked ? .isSelected : [])
                            .accessibilityIdentifier("railMenuRow")
                        }
                    }
                }
                .padding(.bottom, 8)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
            }
            .frame(height: contentHeight > 0 ? min(contentHeight, cap) : 120)
            .scrollBounceBehavior(.basedOnSize)
            // bug-164: the indicator flashes on open, so a list that still scrolls says so (Iris), with the fade below.
            .scrollIndicatorsFlash(onAppear: true)
            .onScrollGeometryChange(for: Bool.self) { g in
                g.contentSize.height - g.contentOffset.y > g.containerSize.height + 1
            } action: { _, more in moreBelow = more }
            .mask(LinearGradient(stops: [.init(color: .black, location: moreBelow ? 0.88 : 1), .init(color: moreBelow ? .clear : .black, location: 1)],
                                 startPoint: .top, endPoint: .bottom))
            .accessibilityIdentifier("railMenuList")
        }
        .frame(width: 320)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }
}

/// The rail list read when it draws (bug-185), like LiveMenuContent.
struct LiveRailMenuList: View {
    var title: String
    var sections: @MainActor () -> [ScreenAction.MenuSection]
    var done: () -> Void
    var body: some View { RailMenuList(title: title, sections: sections(), done: done) }
}

/// A rail button: icon with the title as its accessibility label, 44 pt hit target.
struct RailButton: View {
    var action: ScreenAction
    /// A rail menu is a plain labelled Button that presents a dialog with the same choices. A SwiftUI Menu always exposed a second,
    /// unlabelled button to XCUITest and VoiceOver (Mac frame dumps at f78ee25, 40c142a and cc89583, and no accessibility modifier
    /// removed it), so there is one element here by construction (bug-rail-menu-unlabelled-buttons).
    @State private var choosing = false
    @Environment(\.railPreAction) private var preAction
    var body: some View {
        Group {
            switch action.kind {
            case .button(let run):
                Button { preAction?(); run() } label: { icon }
                    .buttonStyle(RailPressStyle())
            case .menu(let sections):
                Button { preAction?(); choosing = true } label: { icon }
                    .buttonStyle(RailPressStyle())
                    .popover(isPresented: $choosing) {
                        // The status menu's one header is its section line ("In your library as…"), so the pinned title would repeat it.
                        LiveRailMenuList(title: action.id == "status" ? "" : action.title, sections: action.live ?? { sections }) { choosing = false }
                            .presentationCompactAdaptation(.popover)
                    }
                    // A live menu (bug-185) redraws its own rows; rebuilding the button on a new tick would close it.
                    .id(action.live == nil ? sections.tickKey : action.id)
            }
        }
        .accessibilityLabel(action.title)
        // The game's Back keeps the id every pose's back button has (gameBack).
        .accessibilityIdentifier(action.id == "back" ? "gameBack" : "rail.\(action.id)")
        .accessibilityShowsLargeContentViewer { Label(action.title, systemImage: action.systemImage) }
        .tappableFrame()
    }

    private var icon: some View {
        Image(systemName: action.systemImage)
            .font(PlayscribeFont.title3)
            .foregroundStyle(action.selected ? PlayscribeRole.action : PlayscribeRole.textPrimary)
            .frame(width: 44, height: 44)
            // Round buttons like Closed's rail: a glass disc (floating control), tinted when selected.
            .background(Circle().fill(PlayscribeRole.action.opacity(action.selected ? 0.18 : 0)))
            .floatingControl(in: Circle())
            .contentShape(Rectangle())
    }
}

extension AppModel {
    func notifyMenu(_ gameID: String, header: String = "Notify me about") -> [ScreenAction.MenuSection] {
        // bug-165 (Iris): no alert levels for a game Playscribe can't get PS5 updates for, only the plain fact, not tappable.
        if hasNoPatchSource(gameID) { return [.init(title: Self.noAlertsLine, items: [])] }
        let level = notifyLevel(gameID), own = hasOwnNotify(gameID)
        let useDefault = ScreenAction.MenuItem(id: "default", title: "Use default (\(notifyDefault.label))", checked: !own) { [weak self] in
            self?.setNotify(gameID, nil)
        }
        var sections = [ScreenAction.MenuSection(title: header, items: [useDefault] + NotifyLevel.allCases.map { l in
            .init(id: l.rawValue, title: l.label, checked: own && l == level) { [weak self] in
                self?.setNotify(gameID, l)
                // N-2: the bell before a decision opens the system prompt directly.
                if l != .off, NotificationService.shared.authorization == .notDetermined {
                    Task { await NotificationService.shared.requestAuthorization() }
                }
            }
        })]
        if NotificationService.shared.authorization == .denied {
            sections.append(.init(title: "Notifications are off for \(Brand.name)", items: [
                .init(id: "settings", title: "Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                },
            ]))
        }
        return sections
    }

    static let noAlertsLine = "\(Brand.name) can’t get PS5 updates for this game, so there are no alerts."

    /// Status and Remove only. Notifications have their own bell menu (Terry, 0.2.0 build 5: the controller icon showed both).
    func statusMenu(_ gameID: String) -> [ScreenAction.MenuSection] {
        let current = entry(gameID)?.status
        let name = game(gameID)?.name ?? "game"
        var out: [ScreenAction.MenuSection] = [
            .init(title: "Status", items: OwnershipStatus.allCases.map { s in
                .init(id: s.rawValue, title: s.label, checked: s == current, keepsOpen: (s == .owned) != (current == .owned)) { [weak self] in
                    self?.setStatus(gameID, s)
                }
            }),
        ]
        out += playStatusMenu(gameID)
        out.append(
            .init(items: [.init(id: "remove", title: "Remove from library", destructive: true, spoken: "Remove \(name) from library") { [weak self] in self?.removeGame(gameID) }]))
        return out
    }

    /// s-09-play-status: "Play status" for an Owned game (Playing now, Taking a break, Finished, Not set); while on a break, its optional
    /// reason is a second section. No toast: the status line on the page changes right away.
    func playStatusMenu(_ gameID: String) -> [ScreenAction.MenuSection] {
        guard entry(gameID)?.status == .owned else { return [] }
        let now = playStatus(gameID)
        var out: [ScreenAction.MenuSection] = [
            .init(title: "Play status", items: PlayStatus.Choice.allCases.map { c in
                .init(id: "play-\(c.rawValue)", title: c.label, checked: now.choice == c,
                      keepsOpen: Self.followUps(now) != Self.followUps(now.choice == c ? now : now.toggling(c))) { [weak self] in
                    guard let self else { return }
                    self.setPlayStatus(gameID, now.choice == c ? now : now.toggling(c))
                }
            } + [.init(id: "play-unset", title: "Not set", checked: now == .unset, keepsOpen: Self.followUps(now) != Self.followUps(.unset)) { [weak self] in
                self?.setPlayStatus(gameID, .unset)
            }]),
        ]
        if now.choice == .onBreak {
            out.append(.init(title: "What stopped you?", items: BreakReason.allCases.map { r in
                .init(id: "reason-\(r.rawValue)", title: r.label, checked: now.reason == r) { [weak self] in self?.setPlayStatus(gameID, now.choosing(r)) }
            }))
        }
        // s-09-break-since-when (Iris): under the reasons (break) or alone (finished), in the same menu; no new sheet.
        if let question = now.stopQuestion {
            out.append(.init(title: question, items: PlayStatus.StopEstimate.allCases.map { e in
                .init(id: "stop-\(e.rawValue)", title: e.label, checked: now.stopEstimate() == e) { [weak self] in self?.setPlayStatus(gameID, now.choosing(e)) }
            }))
        }
        return out
    }

    /// The follow-up sections a play status brings into the menu (the break's reasons, the stop question), by title.
    nonisolated static func followUps(_ p: PlayStatus) -> [String] {
        (p.choice == .onBreak ? ["What stopped you?"] : []) + (p.stopQuestion.map { [$0] } ?? [])
    }

    /// "Still playing <Game>?" (s-09-play-status): the first unopened update's date when the card is due, else nil. Opened here = read.
    func stillPlayingDue(_ gameID: String, now: Date = .now) -> Date? {
        guard let e = entry(gameID) else { return nil }
        if BuildChannel.showsInternalTools, qaForceStillPlaying, e.playStatus == .playing, e.stillPlayingAsked != true { return now }
        let ups = ps5Releases(gameID).filter { $0.ps5State == .onPS5 && $0.launch != true }.map { (at: $0.ps5Date, opened: data.read[$0.id] != nil) }
        return PlayStatus.stillPlayingDue(status: e.playStatus, asked: e.stillPlayingAsked ?? false, updates: ups, now: now)
    }

    /// Quick actions on a game anywhere it appears (Terry, 0.5.1; Iris's call): in the library it is the status menu
    /// (ticked current, Remove in red); outside it, the ways to add it.
    func quickMenu(_ game: CatalogGame) -> [ScreenAction.MenuSection] {
        if entry(game.id) != nil {
            var menu = statusMenu(game.id)
            // Accessibility text sizes on a short screen (Closed landscape AX3, 20d340f): the system menu ran off the
            // bottom and Remove never showed. Drop the header and the game's name from Remove so every row fits.
            if UIApplication.shared.preferredContentSizeCategory.isAccessibilityCategory {
                for i in menu.indices {
                    menu[i].title = nil
                    for j in menu[i].items.indices where menu[i].items[j].destructive { menu[i].items[j].title = "Remove" }
                }
            }
            return menu
        }
        let options = OwnershipStatus.allCases.filter { !(game.isUpcoming && $0 == .owned) }
        return [.init(title: "Add to your library as…", items: options.map { s in
            .init(id: s.rawValue, title: s.label) { [weak self] in self?.addGame(game, status: s) }
        })]
    }

    /// D-6: the rail holds only actions that visibly do something: Notifications and Status.
    /// Spoilers live inline on the Page; Mark read lives in the Contents next to the unread rows.
    /// The Companion entries the page shows now (the World / Tips filter applied), in the page's order.
    func companionEntries(_ gameID: String) -> [BookEntry] {
        let kind = companionKind(gameID)
        return bookEntries(gameID).filter { (kind == nil || $0.chapter == kind)
            && CompanionModel.sourceLabel(verification: $0.verification) != nil }
            .sorted { ($0.chapter == .world ? 0 : 1) < ($1.chapter == .world ? 0 : 1) }
    }

    /// Tabletop, Companion: bookmarking an entry from the lower half, since the stage above is view only (G-4, design on #521).
    /// One item per entry the stage shows, ticked when bookmarked; nil with no entries. Since the 0.5.6 rail set it is a section
    /// of More, so the rail keeps its four buttons and never scrolls.
    func companionBookmarkAction(_ gameID: String) -> ScreenAction? {
        let entries = companionEntries(gameID)
        guard !entries.isEmpty else { return nil }
        let items = entries.map { e in
            let marked = isBookmarked(kind: .entry, id: e.id)
            return ScreenAction.MenuItem(id: e.id, title: e.title, checked: marked,
                                         spoken: marked ? "Remove bookmark: \(e.title)" : "Bookmark \(e.title)") { [weak self] in
                self?.toggleBookmark(kind: .entry, id: e.id, gameID: gameID)
            }
        }
        return ScreenAction(id: "bookmarks", title: "Bookmarks", systemImage: "bookmark",
                            kind: .menu([ScreenAction.MenuSection(title: "Bookmark an entry", items: items)]))
    }

    /// The game page's Status menu: the status menu with its first header "In your library as…".
    func railStatusMenu(_ gameID: String) -> [ScreenAction.MenuSection] {
        var menu = statusMenu(gameID)
        if !menu.isEmpty { menu[0].title = "In your library as…" }
        return menu
    }

    func gameActions(_ gameID: String, sideBySide: Bool = false, bookmarks: Bool = false) -> [ScreenAction] {
        let name = game(gameID)?.name ?? "this game"
        let level = notifyLevel(gameID)
        var out = [ScreenAction(id: "notify", title: "Notifications", systemImage: level == .off ? "bell.slash" : "bell",
                                kind: .menu(notifyMenu(gameID, header: "Notify me about \(name)")), priority: .high)]
        if let status = entry(gameID)?.status {
            let menu = railStatusMenu(gameID)
            // bug-164 (Iris): the spoken label keeps ownership and adds the play status ("Status: Owned, taking a break").
            out.append(ScreenAction(id: "status", title: "Status: \(status.label)\(playStatus(gameID).spokenClause)", systemImage: status.symbol,
                                    kind: .menu(menu), priority: .high, live: { [weak self] in self?.railStatusMenu(gameID) ?? [] }))
        }
        // 0.5.6 hotfix (Iris): Check for updates, Links, Share and (side by side only) Swap sides live behind More, so the rail is
        // the same four buttons in every pose and never scrolls (Terry, 14 Nov: icons changed between poses and were half hidden).
        out.append(ScreenAction(id: "more", title: "More", systemImage: "ellipsis", kind: .menu(moreMenu(gameID, sideBySide: sideBySide, bookmarks: bookmarks)), priority: .high))
        return out
    }
}

extension AppModel {
    /// Behind More, in Iris's order: Check for updates, Links, Share, then Swap sides while Contents and Page are side by side.
    /// `sideBySide` comes from the view that shows the pages (D-10), not from a stored pose: the stored one is not observed,
    /// so a menu built during launch settling kept Swap sides in Closed (Mac, 909fe8b).
    func moreMenu(_ gameID: String, sideBySide: Bool, bookmarks: Bool = false) -> [ScreenAction.MenuSection] {
        var items: [ScreenAction.MenuItem] = [
            .init(id: "refresh", title: "Check for updates") { [weak self] in
                Task { await self?.checkForUpdates(gameID) }
            },
        ]
        if LinksSheet.hasLinks(self, gameID) {
            items.append(.init(id: "links", title: "Links") { [weak self] in self?.linksSheetOpen = true })
        }
        if let r = readerRelease(gameID), r.isPS5Listed {
            items.append(.init(id: "share", title: "Share", spoken: "Share update") { [weak self] in self?.shareReleaseID = r.id })
        }
        if let r = readerRelease(gameID), r.isPS5Listed, r.copyablePS5Version != nil {
            items.append(.init(id: "copyversion", title: "Copy PS5 version") { [weak self] in self?.copyPS5Version(r) })
        }
        if sideBySide {
            items.append(.init(id: "swap", title: "Swap sides") { [weak self] in self?.swapSidesRequest += 1 })
        }
        // Tabletop, Companion: the stage's cards carry no bookmark glyph, so bookmarking is a section here, in the lower half.
        if bookmarks, GameSections.myBookEnabled, section(gameID) == .companion, let a = companionBookmarkAction(gameID), case .menu(let sections) = a.kind {
            return [.init(items: items)] + sections
        }
        return [.init(items: items)]
    }
}

/// System toolbar items for a list of actions.
struct ActionToolbar: ToolbarContent {
    var actions: [ScreenAction]
    var body: some ToolbarContent {
        // Identity carries the menu's item ids: the system bar keeps a bar item's old menu when only its contents change, so a More
        // built before the pose settled kept lacking Swap sides in Book (Quinn, bookswap-std).
        ForEach(actions, id: \.menuIdentity) { a in
            ToolbarItem(placement: .primaryAction) {
                switch a.kind {
                case .button(let run):
                    Button(action: run) { Label(a.title, systemImage: a.systemImage) }
                        .accessibilityShowsLargeContentViewer()
                        .accessibilityIdentifier("rail.\(a.id)")
                case .menu(let sections) where sections.isNoteOnly:
                    // bug-165 (Iris on #1038): a system menu draws a row-less line greyed out, as if disabled; the note opens in a popover
                    // as primary text instead, still with nothing to tap.
                    NoteMenuButton(action: a, lines: sections.compactMap(\.title))
                        .accessibilityShowsLargeContentViewer()
                        .accessibilityIdentifier("rail.\(a.id)")
                case .menu(let sections):
                    Menu { LiveMenuContent(sections: a.live ?? { sections }) } label: { Label(a.title, systemImage: a.systemImage) }
                        .accessibilityShowsLargeContentViewer()
                        .accessibilityIdentifier("rail.\(a.id)")
                }
            }
            .visibilityPriority(a.priority)
        }
    }
}
