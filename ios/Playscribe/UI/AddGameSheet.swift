import os
import SwiftUI

/// The Add UI's state, carried across a form switch while Add stays open (AppModel.addDraft).
struct AddDraft {
    var status: OwnershipStatus
    var query: String
    var picked: [String: CatalogGame]
    var pickOrder: [String]
    var method: AddMethod?
    var matches: [AddMatch]?
    var custom: Bool
    var customName: String
    var customPlatform: Platform
    var letter: String?
    var play: PlayStatus = .unset
}

/// Add a game (A-1 to A-9). Manual add only: PlayStation account import is a later milestone and
/// nothing here asks for credentials.
struct AddGameSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var systemDismiss
    @Environment(\.panelClose) private var panelClose
    /// In Tabletop the sheet is the lower-half panel, which is not presented, so it closes itself.
    private func dismiss() { if let panelClose { panelClose() } else { systemDismiss() } }
    @Environment(\.duo) private var duo
    @State private var status: OwnershipStatus = .owned
    /// s-09-play-status: asked on add for Owned games only; unset unless the player chose (we ask, never guess).
    @State private var play: PlayStatus = .unset
    /// Counts each time the play answers fold into one row (bug-235).
    @State private var folds = 0
    @State private var query = ""
    /// bug-223 (Sam): when the person last typed; a field just typed in is never let go by the re-ask.
    @State private var lastTyped: Date?
    @State private var debounced = ""
    /// Tabletop: first-letter filter instead of typing (the keyboard never opens there).
    @State private var letter: String?
    @State private var hintShown = false
    /// The last AX Tabletop scroll trigger, to tell a fold (only the keyboard changed) from a new letter or search.
    @State private var lastAXScroll: AXScrollKey?
    @State private var custom = false
    @State private var customName = ""
    @State private var customPlatform: Platform = .ps5
    /// bug-148: the known game a typed name matched, offered before saving it as typed.
    @State private var typedMatch: CatalogGame?
    /// GR-7: games picked so far; kept while the query changes.
    @State private var picked: [String: CatalogGame] = [:]
    @State private var pickOrder: [String] = []
    /// nil shows the entry sheet; `matches` non-nil shows the shared results list.
    @State private var method: AddMethod?
    @State private var matches: [AddMatch]?
    /// Keyboard height while it is up (Iris, 0.5.0 Tabletop sheets: if the lower half minus the
    /// keyboard leaves under 200 pt, hide the title and keep Done and search only).
    @State private var keyboardHeight: CGFloat = 0
    @Environment(\.dynamicTypeSize) private var typeSize
    /// bug-closed-ax5-keyboard-results (Jun, Iris on #932): Closed at AX sizes with the keyboard up has no room for one result row
    /// under the title, the Owned/Wishlist/Watching segment and the section header, so while typing they step aside and the
    /// results lead. They return the moment the keyboard goes away; nothing is dropped from the sheet.
    /// Open portrait at AX sizes too (imp-open-portrait-ax-typing-compact, Iris on #969): only the first row's cover and circle showed above the bar.
    /// Book too (bug-add-bar-covers-result-closed-ax5-book, Quinn on #947): its trailing panel is about as short above the keyboard.
    /// bug-131 (Jun, beta 3): the same at standard size once a game is picked. The "Add N games" bar then rides the keyboard and the
    /// header still left only the top of the first result above it, so a tap in that row's middle landed on the bar. Same rule, any size.
    private var typingCompact: Bool {
        (duo.pose == .closed || duo.pose == .book || (duo.pose == .flat && typeSize.isAccessibilitySize)) && (typeSize.isAccessibilitySize || !picked.isEmpty) && keyboardHeight > 0 && !custom && matches == nil && method == .typeIt
    }
    /// imp-book-add-sheet-ax-width (Iris, design/book-add-sheet-ax/spec.md): in Book at AX sizes the Add sheet takes both pages. The
    /// host (AddPanel) then gives this view the whole container; the sheet puts itself on the right page, and while Type it shows,
    /// the left page carries Back/Close, the title, Owned/Wishlist/Watching, the search field and the other methods. Std is unchanged.
    private var bookAX: Bool { duo.pose == .book && typeSize.isAccessibilitySize && duo.division != nil }
    private var twoPage: Bool { bookAX && !custom && matches == nil && method == .typeIt }
    /// The right page's section header steps aside while typing, as in Closed (#934, #947).
    private var headerStepsAside: Bool { typingCompact || (twoPage && keyboardHeight > 0) }
    @FocusState private var searchFocused: Bool
    /// A-1: the field has had focus at least once in this sheet, so a later "not wanted" is the person's own choice.
    @State private var searchFocusedOnce = false
    private var draftKey: String {
        "\(status)|\(query)|\(pickOrder)|\(String(describing: method))|\(matches?.count ?? -1)|\(custom)|\(customName)|\(customPlatform)|\(letter ?? "")|\(play)"
    }
    /// Tabletop Type it (gate #597, Mac 3030955b: two rows under the 56 pt header): the header row goes, as in the 0.2.0 design,
    /// and Back and Close sit in the search row, so the lower half shows three results.
    private var tabletopTypeIt: Bool { duo.pose == .tabletop && !custom && matches == nil && method == .typeIt }
    /// bug-tabletop-ax5-add-panel-no-results (Iris spec, tabletop-ax-add-panel): at accessibility sizes in Tabletop only Back and Close
    /// pin (one 52 pt row, no title) and the rest (menu, Search, the letter strip, the results header, the results) scrolls in std order, so
    /// a result row can be reached whatever the size. Std keeps its header and search row as they were.
    private var axTabletop: Bool { duo.pose == .tabletop && typeSize.isAccessibilitySize && !custom }
    private var titleHidden: Bool {
        guard duo.pose == .tabletop, keyboardHeight > 0 else { return false }
        let lowerHalf = duo.size.height - (duo.division?.maxY ?? duo.size.height / 2)
        return lowerHalf - keyboardHeight < 200
    }

    var body: some View {
        if bookAX { bookAXLayout } else { sheet }
    }

    private var sheet: some View {
        NavigationStack {
            Group {
                if custom { customForm }
                else if let matches {
                    AddResultsView(matches: matches, status: status, picked: picked, toggle: tap) { self.matches = nil }
                } else if let method {
                    switch method {
                    case .typeIt: list
                    case .sayIt: SayItView(find: { showMatches(AddMatcher.titles(from: $0)) }, typeInstead: { self.method = .typeIt })
                    case .camera: CameraAddView(find: { showMatches($0, sureOnly: true) }, typeInstead: { self.method = .typeIt }, photoInstead: { self.method = .photo })
                    case .photo: PhotoAddView(find: { showMatches($0, sureOnly: true) }, typeInstead: { self.method = .typeIt })
                    default: list
                    }
                } else { AddEntryView { method = $0 } }
            }
            // Kept as it changes (not on disappear): the new form can appear before the old one is gone.
            .onChange(of: draftKey) { _, _ in
                guard model.addSheetOpen else { return }
                model.addDraft = AddDraft(status: status, query: query, picked: picked, pickOrder: pickOrder, method: method,
                                          matches: matches, custom: custom, customName: customName, customPlatform: customPlatform, letter: letter, play: play)
            }
            .onAppear {
                // bug-230: a sheet built in Tabletop starts with no keyboard, whatever the pose before it had up.
                if duo.pose == .tabletop {
                    keyboardHeight = 0
                    KeyboardState.firstResponderInput?.resignFirstResponder()
                }
                KeyboardState.startTracking()
                // bug-223: a sheet built while the keyboard is up gets no willShow of its own; start from the keyboard's real height.
                if duo.pose != .tabletop, KeyboardState.keyboardShown { keyboardHeight = KeyboardState.keyboardHeight }
                if let d = model.addDraft {
                    status = d.status; query = d.query; debounced = d.query; picked = d.picked; pickOrder = d.pickOrder
                    method = d.method; matches = d.matches; custom = d.custom; customName = d.customName
                    customPlatform = d.customPlatform; letter = d.letter; play = d.play
                    // Not consumed: a fold can build two or three sheets in a row (Mac log, 2be7e23: onAppear at 12.88 s and again at
                    // 14.02 s), and the one that stays must still find the draft. It is dropped when Add opens or closes.
                }
                if let m = model.addSheetMethod { method = m; model.addSheetMethod = nil }
                // A rebuilt sheet (form switch, pose settling) gives the keyboard back if the person had it up.
                if model.addKeyboardWanted && method == .typeIt { model.addSearchFocus = true }
                if model.addSearchFocus {
                    model.addSearchFocus = false
                    askForFocus()
                }
            }
            .navigationTitle(titleHidden || typingCompact || twoPage || duo.pose == .tabletop ? "" : sheetTitle)
            // The keyboard is up from willShow (or didShow, if this sheet was built after the show: Open after a fold), follows its
            // height through frame changes, and is down on willHide or a zero-height frame. No screen-height test: after a fold
            // UIScreen and even the scene's size lag the keyboard's own frame (Duo scenario runs: Open AX5 read
            // the scene as 466 pt with the keyboard top at 601, so the keyboard counted as hidden).
            // bug-230 (Jun, 002d3c82 largest text): Tabletop has no text field (#973), so no keyboard of its own. A show or frame change
            // still in flight from the pose before the fold reached a sheet rebuilt in Tabletop and left kb=265 behind, and with a
            // keyboard "up" Tabletop hid the Add bar (it expects the keyboard's toolbar), so one game picked showed no Add button.
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { note in
                let end = (note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect) ?? .zero
                keyboardHeight = Self.keyboardHeight(after: .willShow, end: end.height, current: keyboardHeight, pose: duo.pose)
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardDidShowNotification)) { note in
                let end = (note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect) ?? .zero
                keyboardHeight = Self.keyboardHeight(after: .didShow, end: end.height, current: keyboardHeight, pose: duo.pose)
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)) { note in
                let end = (note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect) ?? .zero
                keyboardHeight = Self.keyboardHeight(after: .changeFrame, end: end.height, current: keyboardHeight, pose: duo.pose)
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in keyboardHeight = 0 }
            // bug-136: a pill waits while the keyboard is up (AppModel.addKeyboardUp).
            .onChange(of: keyboardHeight > 0) { _, up in model.addKeyboardUp = up }
            // Iris (bug-tabletop-std-add-keyboard-up-rows-below-bar, revised 14 Dec): Tabletop has no text field ("typing needs the flat
            // screen"), so a keyboard left up from another pose goes down when the pose becomes Tabletop. The typed text stays as the
            // query, the picks stay, the panel shows its rows and the Add bar as on main, and unfolding does not refocus the field.
            .onChange(of: duo.pose) { _, pose in
                guard pose == .tabletop else { return }
                searchFocused = false
                KeyboardState.firstResponderInput?.resignFirstResponder()
                // No field in Tabletop, so no keyboard: a hide that never arrives (the CI sim draws none) must not leave its height behind.
                keyboardHeight = 0
            }
            // Internal runs only (-qaRoute): the state behind the Tabletop frame, for the Duo scenario's UI tree.
            .overlay(alignment: .topLeading) {
                if ProcessInfo.processInfo.arguments.contains("-qaRoute") {
                    Color.clear.frame(width: 1, height: 1)
                        .accessibilityElement()
                        .accessibilityLabel("addstate pose=\(String(describing: duo.pose)) kb=\(Int(keyboardHeight)) picked=\(picked.count) q=\(query.count) sys=\(Int(KeyboardState.keyboardHeight))")
                    // bug-246 diagnostic: the container height a keyboard leaves (dh) and the keyboard-free one (fh), in its own short element
                    // (sim-use cuts labels at about 60 characters).
                    Color.clear.frame(width: 1, height: 1)
                        .accessibilityElement()
                        .accessibilityLabel("addgeo dh=\(Int(duo.size.height)) fh=\(Int(duo.fullHeight))")
                }
            }
            .onDisappear { model.addKeyboardUp = false }
            // bug-247: not cleared on disappear (a fold builds two sheets and the old one goes last); the next sheet sets it at once.
            .onChange(of: custom, initial: true) { _, c in model.addCustomOpen = c }
            .onChange(of: query) { _, _ in if searchFocused { lastTyped = .now } }
            .onChange(of: searchFocused) { _, f in
                // Wanted is set when the field takes focus. It is NOT cleared when focus is lost: a sheet that is rebuilt or
                // re-presented loses focus on the way out, sometimes well before onDisappear (the launch re-presentation at
                // about 6 s, ccf69f3 timeline: focus false while the sheet is still sliding away), and that must not count as the person putting the keyboard away. Only what the person does clears it.
                if f && model.addSheetOpen { model.addKeyboardWanted = true }
                if f { searchFocusedOnce = true }
                // A-1: focus lost while the keyboard is still wanted (nothing the person did cleared it: a tap outside, a scroll, Return or
                // another method all do) is the sheet settling after a fold, a rotation or the launch. Ask for it back. The short wait
                // lets a tap-outside or scroll that caused the loss clear "wanted" first, so this never fights the person.
                if !f, model.addKeyboardWanted, model.addSheetOpen, method == .typeIt {
                    Task {
                        try? await Task.sleep(for: .milliseconds(400))
                        if !searchFocused, model.addKeyboardWanted, model.addSheetOpen, method == .typeIt { askForFocus() }
                    }
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .keyboardPutAwayByTap)) { _ in model.addKeyboardWanted = false }
            // bug-223: the keyboard can go down with the focus state left saying true (no change, so the onChange above never asks).
            // A hide while the keyboard is still wanted asks again after the same short wait; a tap outside, a scroll, Return, a pick
            // or another method clear "wanted" first, and Tabletop never asks.
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
                guard model.addKeyboardWanted, model.addSheetOpen, method == .typeIt, duo.pose != .tabletop else { return }
                Task {
                    try? await Task.sleep(for: .milliseconds(400))
                    if model.addKeyboardWanted, model.addSheetOpen, method == .typeIt, duo.pose != .tabletop,
                       !KeyboardState.keyboardShown { askForFocus() }
                }
            }
            .onScrollPhaseChange { _, phase in if phase == .interacting { model.addKeyboardWanted = false } }
            .onSubmit(of: .text) { model.addKeyboardWanted = false }
            // Leaving Type it for Say it, a photo or the camera is the person moving on; the keyboard is not wanted back.
            .onChange(of: method) { _, m in if m != .typeIt { model.addKeyboardWanted = false } }
            .toolbarTitleDisplayMode(.inline)
            // Tabletop (0.2.0 gate): the empty nav bar cost about 100 pt of the lower half, so the
            // bar is hidden and Close sits in the search row instead; three rows then fit.
            .toolbar((duo.pose == .tabletop && !custom) || twoPage ? .hidden : .automatic, for: .navigationBar)
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    if !picked.isEmpty && !custom && duo.pose == .tabletop { addPickedButton(height: 44).frame(maxWidth: .infinity) }
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if duo.pose == .tabletop {
                        Button { dismiss() } label: { Text("Done").frame(minWidth: 44, minHeight: 44).contentShape(Rectangle()) }.accessibilityIdentifier("close")
                    } else {
                        Button { dismiss() } label: { Label("Close", systemImage: "xmark") }
                    }
                }
                if method != nil && !custom {
                    ToolbarItem(placement: .navigation) {
                        Button { if matches != nil { matches = nil } else { method = nil } } label: { Label("Back", systemImage: "chevron.backward") }
                    }
                }
            }
            .safeAreaInset(edge: .top, spacing: 0) { tabletopHeader }
            // bug-136: an alert while Add is up shows its pill here, inside the bar below (so above it and the keyboard).
            .safeAreaInset(edge: .bottom, spacing: 0) { SheetPill() }
            // One confirm bar pinned to the bottom of the sheet (Terry, 0.2.0): no scrolling back
            // up to add. The sheet's bottom is the lower half in Tabletop and clear of the hinge.
            .safeAreaInset(edge: .bottom) {
                // bug-121 (Jun, beta 2): outside Tabletop the pinned bar stays while the keyboard is up. The system lifts it above the
                // keyboard and lays the list out above it, so no result sits under the button. The keyboard toolbar's button floated over the list and
                // sat on a row's second line. Tabletop keeps the keyboard toolbar's button (#810): its lower half has no room for a 72 pt bar.
                if !picked.isEmpty && !custom && (keyboardHeight == 0 || duo.pose != .tabletop) { addPickedBar }
            }
            // bug-246 (Quinn, tabadd x3 on 0d7678d): after a fold from Closed with the keyboard up, the system can keep a keyboard frame,
            // and this NavigationStack applies it to its own content: the bar above sat 272 pt up the panel (y 622) though the panel
            // itself ignores the keyboard (LowerHalfPanel), because that modifier does not reach inside the hosted stack. Tabletop has
            // no text field (#973), so its content ignores the keyboard here too, outside the bottom insets so they read no keyboard.
            // Not the custom-game form, whose fields still need lifting above a real keyboard (Max).
            .ignoresSafeArea(.keyboard, edges: duo.pose == .tabletop && !custom ? .bottom : [])
            // bug-246 diagnostic (internal QA routes only): the bottom inset this stack's content gets, and the system keyboard height.
            .background {
                if ProcessInfo.processInfo.arguments.contains("-qaRoute") {
                    GeometryReader { p in
                        Color.clear.frame(width: 1, height: 1)
                            .accessibilityElement()
                            .accessibilityLabel("addinset b=\(Int(p.safeAreaInsets.bottom)) sys=\(Int(KeyboardState.keyboardHeight))")
                    }
                }
            }
        }
        // Trailing placement on the inner display keeps the sheet's bar vertical and in the
        // lower-trailing region when folded; the outer display uses the system default.
        .presentationPlacement(duo.pose == .closed ? .automatic : .trailing)
        .task(id: query) {
            try? await Task.sleep(for: .milliseconds(250))
            if !Task.isCancelled { debounced = query }
        }
    }

    private func addPickedButton(height: CGFloat) -> some View {
        Button(action: addPicked) {
            Text("Add \(picked.count) game\(picked.count == 1 ? "" : "s")")
                .font(PlayscribeFont.headline)
                .foregroundStyle(PlayscribeRole.onAction)
                .frame(maxWidth: .infinity, minHeight: height)
                .background(PlayscribeRole.action, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("addPicked")
    }

    /// The pinned confirm bar: a 56 pt button in a 72 pt strip, slimmed to a 44 pt button in a 52 pt strip while the keyboard is
    /// up, so it covers less of the results (Iris on #924; 44 pt is the HIG minimum target).
    private var addPickedBar: some View {
        let slim = keyboardHeight > 0
        return addPickedButton(height: slim ? 44 : 56)
            // The bar's label at AX5 was a 90 pt strip over the list (Jun, item 19): one step down while the keyboard is up.
            .dynamicTypeSize(...(slim && typeSize.isAccessibilitySize ? DynamicTypeSize.accessibility1 : DynamicTypeSize.accessibility5))
            .padding(.horizontal, 16)
            .frame(minHeight: slim ? 52 : 72)
            .background(.bar)
            .tappableFrame()
    }

    private var sheetTitle: String {
        custom ? "Add your own game" : matches != nil ? "Found games" : method == nil ? "Add games" : method!.title
    }

    /// Tabletop (Quinn, Iris, ca940e5): the nav bar is hidden to keep the lower half roomy, so the
    /// title, Back and Close live in this row: 24 pt under the fold band, Close 44 pt at the
    /// trailing edge. Nothing here is above the fold (G-4).
    @ViewBuilder private var tabletopHeader: some View {
        if duo.pose == .tabletop && !custom && (!tabletopTypeIt || axTabletop) {
            HStack(spacing: 8) {
                if method != nil {
                    Button { if matches != nil { matches = nil } else { method = nil } } label: {
                        Image(systemName: "chevron.backward").frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                    }
                    .accessibilityLabel("Back")
                    .accessibilityIdentifier("back")
                    .tappableFrame()
                }
                if !titleHidden && !axTabletop { Text(sheetTitle).font(PlayscribeFont.title3).lineLimit(1) }
                Spacer(minLength: 0)
                Button { dismiss() } label: {
                    Image(systemName: "xmark").frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                }
                .accessibilityLabel("Close")
                .accessibilityIdentifier("close")
                .tappableFrame()
            }
            .padding(.horizontal, 16)
            .frame(height: axTabletop ? 52 : 56)
            .background(PlayscribeRole.bg)
        }
    }

    /// bug-163 (Jun, beta 5): "Playing it now?" (and "What stopped you?" once a break is picked) sat above the search box, so with the
    /// keyboard up in Closed no result showed: the box rode at y 330 and the first row began under the keyboard. While the person
    /// types, in every pose and size, the search box leads and the results sit right under it. The question returns the moment the keyboard
    /// goes away, which the first pick also does (bug-103), so it is asked after a game is chosen. What was already picked stays.
    /// The field's own focus counts too: a sheet rebuilt after a fold (Book at AX5 in the Duo scenario) never gets a keyboard
    /// notification, so keyboardHeight reads 0 while the keyboard is up and the question pushed the field under it. Tabletop has no field.
    private var typingResults: Bool { (keyboardHeight > 0 || searchFocused) && duo.pose != .tabletop && !custom && matches == nil && method == .typeIt }

    /// "Playing it now?" under the status choice: Owned only, and out of the way while the keyboard is up (typingResults).
    @ViewBuilder private var playRow: some View {
        if status == .owned && !typingCompact && !typingResults { PlayStatusRows(play: $play, foldsWhenAnswered: true, onFold: { folds += 1 }) }
    }

    private var statusPicker: some View {
        // The segmented control's labels stay caption size at AX sizes (Iris, #959): there it is a menu button that reads the choice
        // in the sheet's own type, as Tabletop's is.
        Group {
            if typeSize.isAccessibilitySize {
                Menu {
                    Picker("Add as", selection: $status) {
                        ForEach(OwnershipStatus.allCases) { Text($0.label).tag($0) }
                    }
                } label: {
                    HStack(spacing: 8) {
                        Text("Add as \(status.label)").font(PlayscribeFont.headline).lineLimit(2).multilineTextAlignment(.leading)
                        Image(systemName: "chevron.up.chevron.down").font(PlayscribeFont.footnote)
                        Spacer(minLength: 0)
                    }
                    .frame(minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .foregroundStyle(PlayscribeRole.action)
                .accessibilityIdentifier("statusMenu")
            } else {
                Picker("Add as", selection: $status) {
                    ForEach(OwnershipStatus.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
            }
        }
    }

    /// A-3: one row per IGDB id; the curated record (with art) wins; added games go last.
    private var results: [CatalogGame] {
        if duo.pose == .tabletop, let letter {
            let all = PS5Index.shared.titles(startingWith: letter)
            return all.filter { model.entry($0.id) == nil } + all.filter { model.entry($0.id) != nil }
        }
        let q = debounced.trimmingCharacters(in: .whitespaces)
        let curated = model.fixtures.games
        let curatedByIGDB = Dictionary(curated.compactMap { g in g.igdbID.map { ($0, g) } }, uniquingKeysWith: { a, _ in a })
        var seen = Set<String>()
        var seenIGDB = Set<Int>()
        var out: [CatalogGame] = []
        func take(_ g: CatalogGame) {
            let g = g.igdbID.flatMap { curatedByIGDB[$0] } ?? g
            if seen.contains(g.id) { return }
            if let i = g.igdbID, seenIGDB.contains(i) { return }
            seen.insert(g.id)
            if let i = g.igdbID { seenIGDB.insert(i) }
            out.append(g)
        }
        if q.count >= 2 {
            curated.filter { PS5Index.fold($0.name).contains(PS5Index.fold(q)) }.forEach(take)
            PS5Index.shared.search(q).forEach(take)
            return out.filter { model.entry($0.id) == nil } + out.filter { model.entry($0.id) != nil }
        }
        // Popular on PS5, excluding games already in the library (A-2).
        model.popularOnPS5(limit: 40).forEach(take)
        return Array(out.filter { model.entry($0.id) == nil }.prefix(20))
    }

    /// Std keeps main's view exactly: the scroll-to-results wrapper exists only at accessibility sizes in Tabletop. Wrapping the List in
    /// a ScrollViewReader at every size changed the std Tabletop panel (Iris on #957: only the Add bar showed, 6cbd2a28).
    @ViewBuilder private var list: some View {
        if axTabletop {
            ScrollViewReader { proxy in
                listCore
                    // Spec (tabletop-ax-add-panel): a letter or a search brings the results to the top of the panel, so the results lead
                    // and the menu, Search and the strip are one swipe up; the keyboard coming up does the same (Iris: the first
                    // result's top shows under the pinned row). A short wait so the rows exist; the target is the first result row (a
                    // List section header id is not a scroll target, 3c1ca715). Reduce Motion: no animation (Motion.moving).
                    .task(id: AXScrollKey(letter: letter, query: debounced.count >= 2 ? debounced : "", keyboard: keyboardHeight > 0)) {
                        try? await Task.sleep(for: .milliseconds(400))
                        if Task.isCancelled { return }
                        // Iris (27 Dec, after Quinn's flick read on #1137: from Open one flick fell 70-90 pt short of the search row at
                        // AX5): from AX3, when the panel opens or the keyboard comes or goes (a fold), the list opens at its top with
                        // the search row and the player's own words, and the results are one flick down. A letter or a search still
                        // brings the results to the top. AX1 and AX2 are unchanged.
                        let key = AXScrollKey(letter: letter, query: debounced.count >= 2 ? debounced : "", keyboard: keyboardHeight > 0)
                        let prev = lastAXScroll; lastAXScroll = key
                        if Self.searchLeads(previous: prev, now: key, typeSize: typeSize) {
                            withAnimation(Motion.moving(.snappy)) { proxy.scrollTo(Self.searchRowID, anchor: .top) }
                        } else if let first = results.first?.id { withAnimation(Motion.moving(.snappy)) { proxy.scrollTo(first, anchor: .top) } }
                    }
                    .onChange(of: folds) { bringSearchRowUp(proxy) }
            }
        } else if typeSize.isAccessibilitySize && duo.pose != .tabletop {
            // bug-218 (Jun, beta 8, Closed AX5: after a pick the sheet returned to its top and "Add 1 game" sat over the search box, the
            // picked game out of view). A pick brings the search row to the top of what is left above the bar, so the box and the
            // results under it show and a second game can be typed at once. Not at standard sizes, whose layout is unchanged.
            ScrollViewReader { proxy in
                listCore
                    .onChange(of: pickOrder.count) { old, new in
                        guard new > old else { return }
                        bringSearchRowUp(proxy)
                    }
                    .onChange(of: folds) { bringSearchRowUp(proxy) }
            }
        } else {
            listCore
        }
    }

    /// Accessibility sizes: the search row to the top of the list, once the bar or the folded answers have laid out and the keyboard has
    /// gone. bug-235: the answers fill more than a screen there; when they folded, the page stayed where the last one had been, deep in
    /// the games, with the folded row out of sight above (Closed AX5, run 53145888380).
    private func bringSearchRowUp(_ proxy: ScrollViewProxy) {
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(350))
            withAnimation(Motion.moving(.snappy)) { proxy.scrollTo(Self.searchRowID, anchor: .top) }
        }
    }

    struct AXScrollKey: Hashable { var letter: String?; var query: String; var keyboard: Bool }

    /// AX Tabletop from AX3: the search row leads on opening and when only the keyboard changed (a fold); a new letter or search
    /// brings the results up as before (Iris, 27 Dec).
    static func searchLeads(previous: AXScrollKey?, now: AXScrollKey, typeSize: DynamicTypeSize) -> Bool {
        guard typeSize >= .accessibility3 else { return false }
        guard let previous else { return true }
        return previous.letter == now.letter && previous.query == now.query
    }

    private var listCore: some View {
        List {
            CardSections {
                Section {
                    if duo.pose == .tabletop {
                        // Tabletop (0.2.0 gate): the status control sits beside the search field in one row so
                        // at least three results stay visible in the lower half.
                        VStack(alignment: .leading, spacing: 4) {
                            // Iris (27 Dec, #1138): from AX3 the search box has its own full-width row under "Add as", so the typed
                            // words show whole ("e…" beside the menu at AX5). AnyLayout keeps the controls' identity across sizes.
                            let searchOwnRow = axTabletop && typeSize >= .accessibility3
                            let row = searchOwnRow ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
                            row {
                                if axTabletop {
                                    EmptyView()   // Back and Close are the pinned row above
                                } else if tabletopTypeIt {
                                    Button { method = nil } label: {
                                        Image(systemName: "chevron.backward").font(PlayscribeFont.headline)
                                            .frame(width: 44, height: 44).contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .foregroundStyle(PlayscribeRole.action)
                                    .accessibilityLabel("Back")
                                    .accessibilityIdentifier("back")
                                    .tappableFrame()
                                } else {
                                    Button { dismiss() } label: {
                                        Image(systemName: "xmark").font(PlayscribeFont.headline)
                                            .frame(width: 44, height: 44).contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .foregroundStyle(PlayscribeRole.action)
                                    .accessibilityLabel("Close")
                                    .tappableFrame()
                                }
                                Picker("Add as", selection: $status) {
                                    ForEach(OwnershipStatus.allCases) { Text($0.label).tag($0) }
                                }
                                .pickerStyle(.menu)
                                .fixedSize()
                                .frame(minHeight: 44)
                                TabletopSearchButton(letter: letter, prompt: "Search PS5 games", typed: query, hintShown: $hintShown)
                                if tabletopTypeIt && !axTabletop {
                                    Button { dismiss() } label: {
                                        Image(systemName: "xmark").font(PlayscribeFont.headline)
                                            .frame(width: 44, height: 44).contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .foregroundStyle(PlayscribeRole.textPrimary)
                                    .accessibilityLabel("Close")
                                    .accessibilityIdentifier("close")
                                    .tappableFrame()
                                }
                            }
                            TabletopSearchHint(shown: hintShown)
                            // Spec: a single-letter index does not grow past the AX1 size; the circles stay 44 pt or more.
                            TabletopLetterStrip(letter: $letter).dynamicTypeSize(...DynamicTypeSize.accessibility1)
                        }
                        .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                        .id(Self.searchRowID)
                        playRow
                    } else if !twoPage {
                        // bug-235 (Iris): search is the job of Add, so it leads under the status; the play questions follow it.
                        if !typingCompact { statusPicker }
                        searchField
                        playRow
                    }
                    // Offline state 7: rows keep their placeholder covers; say why.
                    if case .failed(offline: true) = model.checkState {
                        Label("Covers need a connection", systemImage: "wifi.slash")
                            .font(PlayscribeFont.footnote).foregroundStyle(PlayscribeRole.textSecondary)
                    }
                }
                let rows = results
                Section {
                    if rows.isEmpty {
                        Text("No PS5 game matches ‘\(debounced)’").foregroundStyle(PlayscribeRole.textSecondary)
                        Button("Add ‘\(debounced)’ yourself") { customName = debounced; custom = true }.hitTarget()
                    }
                    ForEach(rows) { g in AddRow(game: g, status: status, selected: picked[g.id] != nil) { tap(g) } }
                        // bug-156 theme 1 (Jun, items 19 and 20): at AX5 with the keyboard up one row was taller than the space above the
                        // "Add 1 game" bar, so no whole name showed. Rows read at AX2 while the keyboard is up; they return to the full size with it.
                        .dynamicTypeSize(...(keyboardHeight > 0 && typeSize.isAccessibilitySize ? DynamicTypeSize.accessibility2 : DynamicTypeSize.accessibility5))
                } header: {
                    if !headerStepsAside {
                        Text(letter != nil && duo.pose == .tabletop ? "Starting with \(letter ?? "")" : debounced.count >= 2 ? "Best matches" : "Popular on PS5")
                    }
                }
                Section {
                    Button { customName = query; custom = true } label: {
                        Label("Add a game that isn’t listed", systemImage: "plus")
                    }
                    .hitTarget()
                } footer: {
                    Text("PlayStation account import is planned for a later version. \(Brand.name) never asks for your PlayStation password.")
                }
            }
        }
        // Tabletop: compact section spacing and a 4 pt top margin, so the third result clears the panel bottom (gate #597).
        .listSectionSpacing(duo.pose == .tabletop ? .compact : .default)
        .modifier(TabletopTopMargin(on: duo.pose == .tabletop))
        // Terry, 8 Nov: the keyboard could not be put away. Scrolling dismisses it, and so does a tap outside the field and rows.
        .dismissesKeyboardOnOutsideTap()
    }

    // MARK: Book at AX sizes: both pages (imp-book-add-sheet-ax-width)

    /// The container is the whole inner display. The right page is the sheet as it always was (24 pt clear of the division band, 16 pt
    /// from the trailing rail); the left page mirrors it clear of the band on the other side. Nothing crosses the band.
    private var bookAXLayout: some View {
        let d = duo.division ?? .zero
        let rightW = max(0, duo.size.width - 16 - (d.maxX + 16))
        let leftW = max(0, d.minX - 24 - 16)
        return ZStack {
            if twoPage { PlayscribeRole.bg.ignoresSafeArea() }
            HStack(spacing: 0) {
                if twoPage { leftPage.frame(width: leftW).padding(.leading, 16) }
                Spacer(minLength: 0)
                sheet
                    .frame(width: rightW)
                    .background(PlayscribeRole.bg)
                    .clipShape(RoundedRectangle(cornerRadius: twoPage ? 0 : 20, style: .continuous))
                    .padding(.trailing, duo.safeArea.trailing + 16)
            }
        }
    }

    /// Left page: Back and Close, then one scroll with the title, Owned/Wishlist/Watching, the search field and, while nothing is
    /// typed, the other ways to add. The keyboard lifts the page; the top row and the field stay above it.
    private var leftPage: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Button { method = nil } label: {
                    Image(systemName: "chevron.backward").font(PlayscribeFont.headline).frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                }
                .accessibilityLabel("Back").accessibilityIdentifier("back").tappableFrame()
                Spacer(minLength: 0)
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(PlayscribeFont.headline).frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                }
                .accessibilityLabel("Close").accessibilityIdentifier("close").tappableFrame()
            }
            .buttonStyle(.plain).foregroundStyle(PlayscribeRole.action)
            .frame(height: 52)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(sheetTitle).font(PlayscribeFont.title3).accessibilityAddTraits(.isHeader)
                    statusPicker
                    searchField
                    playRow
                    if debounced.count < 2 && keyboardHeight == 0 {
                        ForEach(AddMethod.available.filter { $0 != .typeIt }) { m in
                            Button { method = m } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    Image(systemName: m.symbol).font(.title3).foregroundStyle(PlayscribeRole.action)
                                    Text(m.title).font(PlayscribeFont.headline).fixedSize(horizontal: false, vertical: true)
                                    Text(m.detail).font(PlayscribeFont.footnote).foregroundStyle(PlayscribeRole.textSecondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("\(m.title), \(m.detail.lowercasedFirst)")
                            .tappableFrame()
                        }
                    }
                }
                .padding(.bottom, 16)
            }
            .dismissesKeyboardOnOutsideTap()
        }
    }

    /// "Search 9,756 PS5 games": the app's text is English, so the count is grouped with a comma under every device region; the
    /// region's own separator printed "9.756" (bug-168, Jun's Takashi).
    nonisolated static func searchPrompt(_ count: Int) -> String {
        "Search \(count.formatted(.number.locale(Locale(identifier: "en_GB")))) PS5 games"
    }

    /// The search row: a List row on one page, the left page's scroll when Book takes both pages.
    private var searchField: some View {
        // The whole row takes focus, not just the UITextField's own frame: a tap in the row padding did nothing once the
                        // field lost its tap gesture (86f771c Mac log: taps at x=20 and x=36 outside the field frame never focused it).
                        // The tap gesture is on a clear view BEHIND the field, not on the field: a tap on the field itself goes to the
                        // UITextField (caret as before) and only a tap in the padding reaches the background. Hidden from VoiceOver so
                        // the row stays one "Search" field. Row insets are moved inside so no dead strip is left.
                        TextField(AddGameSheet.searchPrompt(PS5Index.shared.count), text: $query)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                            .accessibilityIdentifier("addSearchField")
                            .submitLabel(.search)
                            .focused($searchFocused)
                            .frame(minHeight: 44)
                            .padding(.horizontal, 20)
                            // 15 pt a side restores the row height the List's default insets gave (main: card 133 pt; with 4 pt it was 112,
                            // Mac 2198fa7; 14.5 was 1 pt short, Mac 9cebaa9), with the whole row still the tap target.
                            .padding(.vertical, 15)
                            .frame(maxWidth: .infinity)
                            // The row is the field; its border sits 8 pt inside the row so it frames the text, not the cell edge.
                            .controlBorder(.searchField, in: RoundedRectangle(cornerRadius: 12, style: .continuous).inset(by: 8))
                            .background {
                                Color.clear
                                    .contentShape(Rectangle())
                                    .onTapGesture { searchFocused = true }
                                    .accessibilityHidden(true)
                            }
                            .keepsKeyboardOnTap()   // a tap in this row's padding while typing must not dismiss the keyboard it just asked for
                            .listRowInsets(EdgeInsets())
                            .id(Self.searchRowID)
    }

    static let searchRowID = "addSearchRow"

    enum KeyboardEvent { case willShow, didShow, changeFrame }

    /// The keyboard height the sheet keeps after a keyboard notification. Up from willShow (or didShow, if this sheet was built after
    /// the show), follows frame changes while up, down on a zero-height frame. Always 0 in Tabletop, which has no text field (#973):
    /// a show still in flight from the pose before the fold must not leave a height behind (bug-230).
    static func keyboardHeight(after event: KeyboardEvent, end: CGFloat, current: CGFloat, pose: Pose) -> CGFloat {
        if pose == .tabletop { return 0 }
        switch event {
        case .willShow: return end
        case .didShow: return current == 0 && end > 0 ? end : current
        case .changeFrame: return end == 0 ? 0 : (current > 0 ? end : current)
        }
    }

    /// A-1: asks for the search field's focus until UIKit really has it. The field appears only after the method switch, and the sheet
    /// can still be settling well after it shows (Open portrait at 600 ms, 7161347 gate; a busy CI runner after 5 s, ui run 51885124730),
    /// so it asks every 500 ms for up to 20 s, and stops as soon as the person puts the keyboard away or leaves Type it.
    /// bug-223: one look of the re-ask loop. Held: the field is focused and the keyboard is drawn, or the person typed in the last
    /// 5 s (a hardware keyboard draws little or none, Sam), or the let-go cap is spent. Let go: a field is first responder with no
    /// keyboard drawn and no typing (the old sheet's field after a fold, or this one's after a hide); at most `letGoCap` per re-ask.
    enum FocusStep: Equatable { case held, letGoAndAsk, ask }
    static let letGoCap = 2
    static func focusStep(focused: Bool, firstResponder: Bool, keyboardShown: Bool, typedRecently: Bool, letGos: Int) -> FocusStep {
        if firstResponder && (keyboardShown || typedRecently) { return focused ? .held : .ask }
        if firstResponder { return letGos < letGoCap ? .letGoAndAsk : (focused ? .held : .ask) }
        return .ask
    }

    private func askForFocus() {
        Task {
            // bug-223: a fold can hold two sheets for about a second (onAppear twice, 2be7e23), and the field that answers "first
            // responder" can be the old sheet's, on its way out. One good look is not enough: focus must hold 3 s in a row first.
            var held = 0, letGos = 0
            for _ in 0..<40 {
                try? await Task.sleep(for: .milliseconds(500))
                // Once the field has had focus, "wanted" is set; the person putting the keyboard away clears it, and that ends the asking.
                if model.addKeyboardWanted == false && KeyboardState.fieldIsFirstResponder == false && searchFocusedOnce { break }
                if duo.pose == .tabletop { break }   // Tabletop never types (typing needs the flat screen)
                if !model.addSheetOpen || method != .typeIt { break }
                let typed = lastTyped.map { Date.now.timeIntervalSince($0) < 5 } ?? false
                switch Self.focusStep(focused: searchFocused, firstResponder: KeyboardState.fieldIsFirstResponder,
                                      keyboardShown: KeyboardState.keyboardShown, typedRecently: typed, letGos: letGos) {
                case .held:
                    held += 1
                    if held >= 6 { return }
                    continue
                case .letGoAndAsk:
                    letGos += 1
                    KeyboardState.firstResponderInput?.resignFirstResponder()
                case .ask:
                    break
                }
                // SwiftUI can say "focused" while the field never became first responder (hand check 1de7e9e): toggle and ask again.
                held = 0
                searchFocused = false
                try? await Task.sleep(for: .milliseconds(60))
                searchFocused = true
            }
        }
    }

    private var customForm: some View {
        Form {
            CardSections {
                Section { statusPicker }
                if status == .owned { Section { PlayStatusRows(play: $play, foldsWhenAnswered: true) } }
                Section {
                    TextField("Game name", text: $customName).frame(minHeight: 44)
                        // Inside a Form row: the border sits 8 pt outside the text on each side, so the text does not move.
                        .controlBorder(.textField, in: RoundedRectangle(cornerRadius: 10, style: .continuous), horizontalOutset: 8)
                    Picker("Platform", selection: $customPlatform) {
                        ForEach([Platform.ps5, .xboxSeries, .switch2, .pc], id: \.self) { Text($0.label).tag($0) }
                    }
                } footer: {
                    // bug-148: "until coverage exists" promised a day that never comes for a game added by hand.
                    Text("\(Brand.name) won’t invent patch information for a game you add yourself.")
                }
                if let g = typedMatch {
                    // bug-148 (Iris, pick B): a name the feed knows (Upcoming, release day) offers the real game first. In the form, not
                    // a system alert: the alert's glass fill left our label at 3.68:1 and at AX5 it ran off the left edge (01519b1 stills).
                    Section {
                        // The one filled button (Iris): our own fill keeps the label at 4.5:1 in light and dark.
                        Button { add(g) } label: { Text("Add \(g.name)").frame(maxWidth: .infinity, minHeight: 44) }
                            .buttonStyle(.borderedProminent).buttonBorderShape(.roundedRectangle(radius: 14))
                            .foregroundStyle(PlayscribeRole.onAction)
                            .hitTarget()
                            .accessibilityIdentifier("addTypedMatch")
                        Button("Add as typed") { addAsTyped() }
                            .accessibilityIdentifier("addAsTyped")
                        Button("Back to list") { custom = false }
                    } header: {
                        Text("Did you mean \(g.name)?").textCase(nil)
                            .accessibilityAddTraits(.isHeader)
                            .accessibilityIdentifier("didYouMean")
                    } footer: {
                        DateText(g.ps5AvailabilityLine + ".")
                    }
                } else {
                    Section {
                        Button("Add as \(status.label)") {
                            // bug-157: a name the library or the catalogue already holds never becomes a second, custom tile.
                            switch model.typedGameMatch(customName) {
                            case .inLibrary(let g): model.showAlreadyInLibrary(g); dismiss(); return
                            case .catalogue(let g): add(g); return
                            case nil: break
                            }
                            if let g = CatalogGame.typedMatch(customName, in: UpcomingStore.shared.games + UpcomingStore.shared.releasedRecently), model.entry(g.id) == nil {
                                typedMatch = g
                                AccessibilityNotification.Announcement("Did you mean \(g.name)?").post()
                            } else {
                                addAsTyped()
                            }
                        }
                        .disabled(customName.trimmingCharacters(in: .whitespaces).isEmpty)
                        .accessibilityIdentifier("addCustomSave")
                        Button("Back to list") { custom = false }
                    }
                }
            }
        }
        // A changed name asks again.
        .onChange(of: customName) { typedMatch = nil }
        // The match step needs the Upcoming and release-day games, which only the Upcoming tab loads otherwise.
        .task { if UpcomingStore.shared.games.isEmpty { await UpcomingStore.shared.load() } }
    }

    /// Every method lands here: sure matches not yet in the library are pre-ticked, the rest wait.
    /// `sureOnly` (photos): a picture is full of other words, so unsure lines are dropped unless
    /// nothing at all matched.
    private func showMatches(_ titles: [String], sureOnly: Bool = false) {
        var found = AddMatcher.match(titles, curated: model.fixtures.games)
        if sureOnly, found.contains(where: \.sure) { found = found.filter(\.sure) }
        for m in found { if let g = m.best, model.entry(g.id) == nil, picked[g.id] == nil { toggle(g) } }
        matches = found
        if found.isEmpty { Haptics.warning() }
    }

    /// The custom form's game, as typed (title case when typed all lowercase, bug-148).
    private func addAsTyped() {
        add(CatalogGame(id: "custom-\(Int(Date.now.timeIntervalSince1970))", name: CatalogGame.titleCased(customName),
                        platforms: [customPlatform], coverage: .none, custom: true))
    }

    private func add(_ g: CatalogGame) {
        model.addGames([g], status: status, play: play)
        dismiss()
    }

    /// A person's own tick (not the pre-ticked sure matches).
    private func tap(_ g: CatalogGame) {
        Haptics.selection()
        let first = picked.isEmpty
        toggle(g)
        // bug-103 (Jun, beta 1): the first pick brings up the "Add n game" bar. With the keyboard up the list is a few rows tall, and
        // the bar sat over the only result, so the next tap on it added the game and closed the sheet. The keyboard goes away with
        // the first pick (the person is done typing), which gives the list its height back; the field takes it again on a tap.
        if first, !picked.isEmpty, keyboardHeight > 0 || searchFocused {
            model.addKeyboardWanted = false
            searchFocused = false
        }
    }

    private func toggle(_ g: CatalogGame) {
        if picked[g.id] != nil { picked[g.id] = nil; pickOrder.removeAll { $0 == g.id } } else { picked[g.id] = g; pickOrder.append(g.id) }
    }

    private func addPicked() {
        model.addGames(pickOrder.compactMap { picked[$0] }, status: status, play: play)
        dismiss()
    }
}

struct AddRow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    var game: CatalogGame
    var status: OwnershipStatus
    var selected = false
    var onAdd: () -> Void

    var body: some View {
        let added = model.entry(game.id) != nil
        // One mark per row: the circle on the right becomes a tick (no badge on the cover).
        let mark = Image(systemName: added ? "checkmark" : selected ? "checkmark.circle.fill" : "circle")
            .font(.title3)
            .foregroundStyle(added ? .secondary : PlayscribeRole.action)
            .frame(width: 44, height: 44)
        Button(action: onAdd) {
            // imp-book-add-sheet-ax-width (Iris, #959): at AX sizes the cover and the mark share a top line and the title takes the
            // row's whole width underneath, so no word breaks mid-word in a narrow column ("Mode / rn / Warfa / re 4").
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) { CoverView(game: game, cornerRadius: 4).frame(width: 40); Spacer(minLength: 8); mark }
                    Text(game.name.gluingTrailingNumeral).font(PlayscribeFont.subheadline.weight(.semibold))
                        .lineLimit(8).minimumScaleFactor(0.6).fixedSize(horizontal: false, vertical: true)
                    DateText(added ? "In library" : subtitle).font(PlayscribeFont.caption).foregroundStyle(PlayscribeRole.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
                .contentShape(Rectangle())
            } else {
            HStack(spacing: 12) {
                CoverView(game: game, cornerRadius: 4).frame(width: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(game.name.gluingTrailingNumeral).font(PlayscribeFont.subheadline.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
                    DateText(added ? "In library" : subtitle).font(PlayscribeFont.caption).foregroundStyle(PlayscribeRole.textSecondary)
                }
                Spacer(minLength: 8)
                mark
            }
            .frame(minHeight: 64)
            .contentShape(Rectangle())
            }
        }
        .keepsKeyboardOnTap()
        .buttonStyle(.plain)
        .disabled(added)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(added ? "\(game.name), in your library" : "\(game.name), \(model.cantGetUpdates(game) ? AppModel.cantGetSearchLine : subtitle)")
        .accessibilityIdentifier("addRow")
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .tappableFrame()
    }

    private var subtitle: String {
        // bug-165 (Iris): said before adding, so nobody adds a game expecting updates or alerts that never come. Still pickable.
        if model.cantGetUpdates(game) { return AppModel.cantGetCaption }   // mf-07 (Ezra): one label everywhere; VoiceOver adds "for this game"
        return switch game.coverage {
        case .full: "Full PS5 update coverage"
        case .partial: "Latest official posts"
        case .none: game.ps5DateLine ?? "Release date TBA"
        }
    }
}

/// F-1: the empty Library is the onboarding screen.
/// First run (Iris, 0.2.0): never blank. The brand's header art, one line on what Playscribe does,
/// one ember button and six popular PS5 games to tap. Tabletop: art and headline on the standing
/// half (display only), the button and covers on the flat half.
struct OnboardingView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.duo) private var duo
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.railWidth) private var railWidth

    /// Content width of the left page in Book (clear of the fold), nil in other poses.
    private var pageWidth: CGFloat? {
        guard duo.pose == .book, let fold = duo.division else { return nil }
        return max(0, fold.minX - 24 - 32)
    }

    /// The page scrolls to its foot when a toast shows: the inset alone only shrinks the viewport, so a page that fits would leave the
    /// caption where the toast lands (d8dbafa, Closed).
    @State private var scroll = ScrollPosition()
    private func toastShown(_ now: Bool) {
        guard now else { return }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(80))   // after the inset has laid out
            withAnimation(Motion.moving(.snappy)) { scroll.scrollTo(edge: .bottom) }
        }
    }

    /// Room for the toast at the foot of the page while one shows, so the footer caption scrolls clear of it (Iris, #431: the
    /// Added toast sat over "PlayStation account import is planned..."). Not tappable, and zero when no toast shows.
    private var toastRoom: some View {
        Color.clear.frame(height: model.toast == nil ? 0 : model.messageInset).allowsHitTesting(false)
            .animation(Motion.moving(.snappy), value: model.toast == nil)
    }

    var body: some View {
        if duo.pose == .tabletop {
            ArrangementView {
                OnboardingStage().allowsHitTesting(false).accessibilitySortPriority(2)   // view only, still read first
            } secondary: {
                // The trailing rail sits over the lower half: keep the actions clear of it (0.2.0 gate).
                ScrollView { OnboardingActions().padding(16) }
                    .scrollPosition($scroll)
                    .contentMargins(.trailing, railWidth, for: .scrollContent)
                    .safeAreaInset(edge: .bottom, spacing: 0) { toastRoom }
                    .onChange(of: model.toast != nil) { _, now in toastShown(now) }
            }
            .arrangementViewStyle(.split)
        } else {
            HStack(alignment: .top, spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        // VoiceOver reads the headline first, then the cover strip and actions (r054-first-run-voiceover-order).
                        OnboardingStage().frame(height: (duo.pose == .closed ? 220 : 280) + (typeSize.isAccessibilitySize ? 120 : 0))   // four AX headline lines fit
                            .accessibilitySortPriority(2)
                        OnboardingActions(pageWidth: pageWidth, bookLeft: pageWidth != nil).padding(.horizontal, 16)
                            .accessibilitySortPriority(1)
                    }
                    .padding(.bottom, 24)
                }
                .scrollPosition($scroll)
                // Book: the left page is its own scroll view, so its top edge effect is a lighter slab with a hard right edge over the
                // hero (Iris, 6a31718). No effect there: nothing tinted can have an edge (the seam would also show on a hand scroll).
                .scrollEdgeEffectHidden(duo.pose == .book, for: .top)
                .safeAreaInset(edge: .bottom, spacing: 0) { toastRoom }
                .onChange(of: model.toast != nil) { _, now in toastShown(now) }
                // Book: one page wide, so nothing crosses the fold (0.2.0 gate, first-run Library).
                .frame(width: pageWidth.map { $0 + 32 })
                if let fold = duo.division, duo.pose == .book {
                    // The right page is never blank (Iris, book-first-run): Popular on PS5 as a grid,
                    // 24 pt clear of the hinge.
                    let start = fold.maxX + 24
                    let width = max(0, duo.size.width - railWidth - start - 16)
                    OnboardingRightPage(width: width)
                        .frame(width: width)
                        .padding(.leading, max(0, start - (fold.minX - 24 - 32 + 32)))
                    Spacer(minLength: 0)
                } else {
                    Spacer(minLength: 0)
                }
            }
            .overlay(alignment: .topLeading) {
                if FoldAuditSwitch.enabled {
                    let fold = duo.division.map { "fold \(Int($0.minX))-\(Int($0.maxX))" } ?? "no fold"
                    let label = "library-duo pose: \(duo.pose.rawValue); \(fold); width \(Int(duo.size.width)); onboarding page \(Int(pageWidth ?? -1))"
                    Text(label).font(.system(size: 1)).opacity(0.01).allowsHitTesting(false)
                        .accessibilityIdentifier("libraryDuo").accessibilityLabel(label)
                }
            }
        }
    }
}

struct OnboardingStage: View {
    @Environment(AppModel.self) private var model
    private var welcomeDone: Bool { model.data.welcomeDone ?? false }
    @Environment(\.duo) private var duo
    @Environment(\.dynamicTypeSize) private var typeSize
    /// The stage's bottom edge in screen space, before any clearance is applied.
    @State private var bottom: CGFloat = 0

    /// Tabletop: the stage ends at least 24 pt above the division band, never across it (the
    /// headline's accessibility frame is the stage, so the stage itself must clear). The frame is
    /// read in screen space: the old local-height check ignored the stage's own top offset (0.2.0 gate).
    private var clearance: CGFloat {
        guard duo.pose == .tabletop, let d = duo.division, bottom > 0 else { return 0 }
        return max(0, bottom - (d.minY - 24))
    }

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            if typeSize.isAccessibilitySize {
                // The default header's sparkle is part of the art and lands on a headline line at AX (Iris, 517d94f), so accessibility
                // sizes get the art's own colours without it.
                LinearGradient(colors: [Color(hex: "#1b1d24"), Color(hex: "#0b0d12")], startPoint: .top, endPoint: .bottom)
            } else {
                ArtView(asset: nil, game: nil)
            }
            LinearGradient(colors: [.clear, .black.opacity(0.7)], startPoint: .center, endPoint: .bottom)
            // The stage is dark art in both modes, so the headline keeps the light ink: the role turned it dark on dark in light mode
            // (Mac at c4b07144, first run).
            let headline = welcomeDone ? "Follow a game to get its PS5 patch notes in one place." : "Add your games to see their PS5 updates"
            Group {
                // AX: at most four lines, and any ellipsis lands at a word boundary, never mid-word ("Follow a game to g...", Quinn, 6a31718).
                if typeSize.isAccessibilitySize {
                    // bug-218 (Jun, beta 6 and 8: "Add your games to see their PS5…" cut at AX5, no add button on the first screen): the
                    // stage's frame is fixed, so the headline's own size is capped at AX1 (as the comeback stage is at AX3) and every
                    // word shows, in at most five lines. The add button then sits on the first screen.
                    WholeWordText(text: headline, font: PlayscribeFont.title, lines: 5, color: PlayscribeColor.textPrimary)   // fixed-ground: the dark stage
                        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                } else {
                    Text(headline).font(PlayscribeFont.title).foregroundStyle(PlayscribeColor.textPrimary)   // fixed-ground: the dark stage
                }
            }
            .padding(20)
        }
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .combine)
        .padding(.bottom, clearance)
        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).maxY } action: { new in
            // The padding shrinks the stage inside this frame, so the frame's bottom is unchanged.
            bottom = new
        }
        .padding(.horizontal, 16)
    }
}

struct OnboardingActions: View {
    @Environment(AppModel.self) private var model
    @Environment(\.duo) private var duo
    /// Book: the width of one page; only whole covers that fit are shown.
    var pageWidth: CGFloat?
    /// Book left page: the covers and the footer move to the right page.
    var bookLeft = false

    var body: some View {
        if !(model.data.welcomeDone ?? false) {
            welcome
        } else {
            plain
        }
    }

    /// 0.5.0 guided welcome (first run only): the four ways to add, then Skip for now.
    private var welcome: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Tell Playscribe what you play and it keeps their PS5 updates in one place.")
                .font(PlayscribeFont.body).foregroundStyle(PlayscribeRole.textSecondary)
            ForEach(AddMethod.available) { m in
                Button {
                    model.data.welcomeDone = true
                    model.addSheetMethod = m
                    model.addSheetOpen = true
                } label: {
                    HStack(spacing: 14) {
                        Image(systemName: m.symbol).font(.title3).frame(width: 32)
                            .foregroundStyle(PlayscribeRole.action)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(m.title).font(PlayscribeFont.headline)
                            Text(m.detail).font(PlayscribeFont.footnote).foregroundStyle(PlayscribeRole.textSecondary)
                        }
                        Spacer(minLength: 0)
                    }
                    .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(m.title), \(m.detail.lowercasedFirst)")
                .tappableFrame()
            }
            Button("Skip for now") { model.data.welcomeDone = true }
                .font(PlayscribeFont.headline)
                .frame(maxWidth: .infinity, minHeight: 44)
                .accessibilityHint("Goes to your empty Library")
                .tappableFrame()
        }
    }

    private var plain: some View {
        VStack(alignment: .leading, spacing: 16) {
            Button { model.addSheetOpen = true } label: {
                Text("Add your first game")
                    .font(PlayscribeFont.headline)
                    .foregroundStyle(PlayscribeRole.onAction)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .background(PlayscribeRole.action, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(.plain)
            .tappableFrame()
            if !bookLeft { Text("Popular on PS5").font(PlayscribeFont.headline) }
            let size: CGFloat = duo.pose == .closed ? 96 : 108
            let fit = pageWidth.map { max(1, Int(($0 + 10) / (size + 10))) } ?? 6
            if !bookLeft {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    // bug-077: during the tour, only games whose newest PS5 update has notes.
                    ForEach(model.tourActive ? model.tourPopular(limit: fit) : model.popularOnPS5(limit: fit)) { g in
                        PopularCover(game: g, width: size, height: (size * 4 / 3).rounded())
                    }
                }
            }
            .edgeFade(40)
            Text("PlayStation account import is planned for a later version.")
                .font(PlayscribeFont.footnote).foregroundStyle(PlayscribeRole.textSecondary)
            }
        }
    }
}

/// Book first-run, right page: Popular on PS5 as a 3-column grid of 3:4 tiles (10 pt gap), scrolling,
/// with the account-import line at the foot. Tapping a cover opens the game; the tick at its top right adds it (r053-tap-opens-tick-adds).
struct OnboardingRightPage: View {
    @Environment(AppModel.self) private var model
    var width: CGFloat

    var body: some View {
        let tile = max(40, ((width - 20) / 3).rounded(.down))
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Popular on PS5").font(PlayscribeFont.title3)
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(tile), spacing: 10, alignment: .top), count: 3), alignment: .leading, spacing: 10) {
                    ForEach(model.tourActive ? model.tourPopular(limit: 18) : model.popularOnPS5(limit: 18)) { g in
                        PopularCover(game: g, width: tile, height: (tile * 4 / 3).rounded())
                    }
                }
                Text("PlayStation account import is planned for a later version.")
                    .font(PlayscribeFont.footnote).foregroundStyle(PlayscribeRole.textSecondary)
            }
            .padding(.top, 16).padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
    }
}


/// A cover in the first-run "Popular on PS5" strip and the Book right-page grid (r053-tap-opens-tick-adds, Iris): a tap on the cover
/// opens the game and never adds it; adding is the deliberate tick at the bottom right (44 pt hit target, on the cover's outer corner, so
/// it is never near the hinge). An upcoming game ticked in goes in as Wishlist (addGames). Opening is silent; the pop plays on the add.
struct PopularCover: View {
    @Environment(AppModel.self) private var model
    var game: CatalogGame
    var width: CGFloat
    var height: CGFloat

    /// Optimistic state (Iris, #431): the tick answers on the press, before the add runs.
    private enum Phase { case idle, adding }
    @State private var phase: Phase = .idle
    /// True while a finger is down on the tick (a button's action only fires on release; Iris wants the check on the press).
    @State private var pressing = false

    var body: some View {
        let inLibrary = model.entry(game.id) != nil
        let marked = inLibrary || phase == .adding || pressing   // the check and the quiet word show on the press itself
        let word = game.isUpcoming ? "Wishlist" : "Added"
        // The word shares the bottom edge with the disc: on a narrow cover (the ~95 pt strip, AX5) the check alone says it, and
        // VoiceOver still reads the label (Quinn, #431).
        let showsWord = width >= 125
        ZStack(alignment: .bottomTrailing) {
            // While an add is in flight (and once added) the cover cannot open the game: a second tap must not fall through.
            Button { coverTapped(inLibrary: inLibrary) } label: {
                TileCover(game: game).frame(width: width, height: height)
                    .overlay(alignment: .bottomLeading) {
                        if marked && showsWord {
                            Text(word)
                                .font(PlayscribeFont.caption.weight(.semibold))
                                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                                .lineLimit(1).minimumScaleFactor(0.7)
                                .foregroundStyle(PlayscribeRole.onAction)
                                .padding(.horizontal, 8).padding(.vertical, 3)
                                .background(PlayscribeRole.action, in: Capsule())
                                .padding(.leading, 6).padding(.bottom, 6)
                                .accessibilityHidden(true)
                        }
                    }
            }
            .buttonStyle(.plain)
            // 6b step 1 with an empty Library: the first Popular on PS5 cover (opening it browses, it never adds).
            .tourAnchor(.openGame)
            // Not `.disabled`: a disabled plain button dims to about 35 percent (Quinn's brightness check, 1ea80f2). A tap on a marked
            // cover simply does nothing.
            // The cover keeps one label and hint before and after the tick (it opens the game either way); the tick says "in your
            // library" (Iris).
            .accessibilityLabel(game.name)
            .accessibilityHint("Opens the game")
            .tappableFrame()

            Button(action: tick) {
                Image(systemName: marked ? "checkmark.circle.fill" : "plus.circle.fill")
                    // A fixed-size glyph in a fixed 44 pt plate: Dynamic Type must not grow it past the plate (Quinn, #431).
                    .font(.system(size: 22, weight: .semibold))
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(PlayscribeRole.onAction, PlayscribeRole.action)
                    // Iris: a 1.5 pt dark ring keeps the disc legible over any cover art.
                    .background(Circle().fill(Color.black.opacity(0.8)).frame(width: 25, height: 25))
                    // The disc sits 8 pt from the corner; only the glyph moves, so the 44 pt hit frame stays inside the cover.
                    .offset(x: width >= 44 ? 3 : 0, y: height >= 44 ? 3 : 0)
                    .frame(width: min(44, width), height: min(44, height))
                    .contentShape(Rectangle())
            }
            .buttonStyle(TickPressStyle(pressing: $pressing))
            // Not `.disabled` either (it dims the plate); the action ignores a tap once the game is in or being added.
            .accessibilityLabel(marked ? "\(game.name), in your library" : "Add \(game.name)")
            // Inert once added: spoken as text, not as a button.
            .accessibilityRemoveTraits(marked ? .isButton : [])
            .accessibilityAddTraits(marked ? .isStaticText : [])
            .accessibilityIdentifier("popularAdd")
            .tappableFrame()
        }
        .frame(width: width, height: height)
        .onChange(of: marked) { _, now in if now { logPressToCheck() } }
        #if INTERNAL
        .onChange(of: pressing) { _, now in if now { pressStamp = CACurrentMediaTime() } }
        #endif
    }

    #if INTERNAL
    @State private var pressStamp: CFTimeInterval = 0
    #endif
    /// INTERNAL: the Mac cannot shoot a held press inside 100 ms (Quinn's check), so the app timestamps the press and the frame the
    /// "Added" word is built, and logs the gap (state to view; not the display's own latency).
    private func logPressToCheck() {
        #if INTERNAL
        guard pressStamp > 0 else { return }
        let ms = Int((CACurrentMediaTime() - pressStamp) * 1000)
        pressStamp = 0
        Logger(subsystem: "co.codeconnectors.playscribe", category: "add").info("press to check: \(ms) ms (\(game.name, privacy: .public))")
        #endif
    }

    private func coverTapped(inLibrary: Bool) {
        #if INTERNAL
        Logger(subsystem: "co.codeconnectors.playscribe", category: "add")
            .info("cover tap: \(game.name, privacy: .public) inLibrary=\(inLibrary) phase=\(phase == .adding ? "adding" : "idle") hold=\(model.firstRunHold) opens=\(inLibrary || phase == .idle)")
        #endif
        if inLibrary || phase == .idle { model.browseGame(game) }
    }

    private func tick() {
        guard phase == .idle, model.entry(game.id) == nil else { return }
        #if INTERNAL
        Logger(subsystem: "co.codeconnectors.playscribe", category: "add").info("tick: \(game.name, privacy: .public) add begins")
        #endif
        phase = .adding                                    // renders before anything below runs
        model.holdFirstRun()                               // the strip stays under the finger for a moment
        Task { @MainActor in
            // One run-loop turn so the pressed state, check and word are on screen before the add's synchronous work.
            try? await Task.sleep(for: .milliseconds(30))
            model.addGame(game, status: .owned)           // an upcoming game goes in as Wishlist; the pop plays here only
            if model.entry(game.id) == nil {               // rolled back: say so, restore the tick
                phase = .idle
                model.show(Toast(text: "Couldn’t add \(game.name.gluingTrailingNumeral)"))
            }
        }
    }
}

/// The tick's pressed state: it dims and shrinks on the press, and reports the press so the cover shows the check and "Added" on the
/// same frame (a cancelled press, the finger sliding off, clears it again).
private struct TickPressStyle: ButtonStyle {
    @Binding var pressing: Bool
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.86 : 1)
            .opacity(configuration.isPressed ? 0.7 : 1)
            .animation(.easeOut(duration: 0.08), value: configuration.isPressed)
            .onChange(of: configuration.isPressed) { _, now in pressing = now }
    }
}

/// A 4 pt top content margin in Tabletop only; every other pose keeps the List's own.
private struct TabletopTopMargin: ViewModifier {
    let on: Bool
    func body(content: Content) -> some View {
        if on { content.contentMargins(.top, 4, for: .scrollContent) } else { content }
    }
}
