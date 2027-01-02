import Foundation
import Observation
import os
import SwiftUI
import UserNotifications

enum AppTab: String, Codable, Hashable {
    case library, updates, news, search
    var title: String {
        switch self {
        case .library: "Library"
        case .updates: "Updates"
        case .news: "News"
        case .search: "Search"
        }
    }
}

enum Chapter: String, Codable, CaseIterable, Hashable, Identifiable {
    case updates, news, world, companion, gallery, mybook
    var id: String { rawValue }
    var title: String {
        switch self {
        case .updates: "What’s new"
        case .news: "News"
        case .world: "World"
        case .companion: "Companion"
        case .gallery: "Gallery"
        case .mybook: "My book"
        }
    }
    var symbol: String {
        switch self {
        case .updates: "list.bullet.rectangle.portrait"
        case .news: "newspaper"
        case .world: "globe.europe.africa"
        case .companion: "lightbulb"
        case .gallery: "photo.on.rectangle"
        case .mybook: "book"
        }
    }
}

enum LibraryFilter: String, Codable, CaseIterable, Hashable, Identifiable {
    case all, owned, wishlist, watching
    var id: String { rawValue }
    var label: String { self == .all ? "All" : OwnershipStatus(rawValue: rawValue)!.label }
    var status: OwnershipStatus? { OwnershipStatus(rawValue: rawValue) }
}

/// s-07-library-sorts (design/library-sorts/spec.md): the Library's four sorts. Raw values of the first and last stay as they were
/// saved, so an older state decodes unchanged.
enum LibrarySort: String, Codable, CaseIterable, Hashable, Identifiable {
    case updated, added, released, name
    var id: String { rawValue }
    /// The menu item: the full words.
    var label: String {
        switch self {
        case .updated: "Recently updated on PS5"
        case .added: "Date added"
        case .released: "Release date"
        case .name: "Name"
        }
    }
    /// The words the always-visible button shows after "Sorted by:".
    var value: String { self == .updated ? "Recently updated" : label }
}

struct Bookmark: Codable, Hashable {
    enum Kind: String, Codable { case release, entry }
    var kind: Kind
    var id: String
    var gameID: String
    var at: Date
}

struct Note: Codable, Hashable, Identifiable {
    var id: String
    var gameID: String
    var text: String
    var updatedAt: Date
}

struct NotifyPref: Codable, Hashable {
    var level: NotifyLevel
}

/// Navigation and reading state. Persisted so later launches restore it (L-2) and kept in one
/// place so every pose change rebuilds views from the same values (P-1).
struct NavState: Codable, Hashable {
    var tab: AppTab = .library
    var gameID: String? {
        // No game open, no games behind it (every path that clears the game also ends its trail).
        didSet { if gameID == nil { gameTrail = nil } }
    }
    /// bug-070 (Terry, 25 Nov): the games opened before this one from inside a game page ("View game" under the recommendations),
    /// oldest first. Back and the edge swipe return to the last of them before leaving for returnTab / the Library. nil: none.
    var gameTrail: [String]?
    /// bug-072: the section each trail game was left on, by trail position, so Back returns to it though a game opened afresh
    /// lands on its newest update. Entries past the trail's length are stale and ignored.
    var trailChapters: [Chapter]?
    var chapter: Chapter = .updates {
        didSet { if let g = gameID { chapters = (chapters ?? [:]).merging([g: chapter]) { $1 } } }
    }
    var expanded: [String: Bool] = [:]
    /// The id of the first visible row per scroll view.
    var anchors: [String: String] = [:]
    var filter: LibraryFilter = .all
    var sort: LibrarySort = .updated
    /// s-08-library-genre-filter: the one genre narrowing the Library (nil: All genres). Optional so older saved state decodes.
    var genre: String?
    var lastGameID: String?
    var noteDraft: [String: String] = [:]
    /// D-2: the release the Page shows, per game. Optional so older saved state still decodes.
    var selected: [String: String]?
    /// J-1: a release pushed as its own screen (Closed and open portrait).
    var detailReleaseID: String?
    /// s-09: the comeback page pushed over the open game (spec part 2). nil: not shown.
    var comebackOpen: Bool?
    /// D-13: the chapter last opened, per game.
    var chapters: [String: Chapter]?
    /// R-7 (0.5.6): the Companion section's World / Tips filter, per game (only used when the game has both kinds).
    var companionKind: [String: BookEntry.Chapter]?
    /// D-1 (0.5.6, Card D): the tab the open game was reached from, when it was not the Library. Back from the game returns
    /// there. nil: Back goes to the Library.
    var returnTab: AppTab?
    /// D-1 (0.5.6, Card D): an update pushed from the Updates tab (Closed, Open portrait). Back returns to the list.
    var updatesRelease: ReleaseRef?
    /// J-1, T-5 (0.5.7 gate): a pushed update that folding to Book or Tabletop moved onto the game's Page, and which tab pushed
    /// it, so going back to one column pushes it again instead of landing on the list.
    var pagedPush: PagedPush?
}

/// An update moved from a push onto the Page (`NavState.pagedPush`).
struct PagedPush: Codable, Hashable {
    var ref: ReleaseRef
    var fromUpdates: Bool
}

/// One update, as a navigation value.
struct ReleaseRef: Codable, Hashable {
    var gameID: String
    var releaseID: String
}

struct PersistedState: Codable {
    var version = 1
    var collection: [CollectionEntry]
    var customGames: [CatalogGame] = []
    var read: [String: Date] = [:]
    var bookmarks: [Bookmark] = []
    /// s-09: per game, the newest update the comeback page last covered (it opens itself again only for a newer one).
    var comebackSeen: [String: String]?
    var notes: [Note] = []
    /// Per-game overrides of the default (Settings, 0.2.0).
    var notify: [String: NotifyPref] = [:]
    /// "Notify me about": the level for every game without its own setting. nil = All updates.
    var notifyDefault: NotifyLevel?
    var spoilersShown: [String: Bool] = [:]
    var revealed: [String: Bool] = [:]
    var simulated: [Release] = []
    var selectedArtwork: [String: String] = [:]
    var nav = NavState()
    var pauseAll = false
    /// Quiet hours (0.5.0, Iris): nil = off, the default. Local scheduling only.
    var quietHours: QuietHours?
    /// nil = on. Off silences the add pop.
    var soundsOff: Bool?
    /// Settings > Appearance (G-11): nil = System, the default; Light or Dark overrides the phone.
    var appearance: AppAppearance?
    /// The PS Plus card and its "Leaving soon" reminder (Terry, 2026-11-05): nil = on. Off hides both.
    var plusCardOff: Bool?
    /// The PS Plus "Leaving soon" reminder (0.5.0): nil = on.
    var plusLeavingSoonOff: Bool?
    var notificationCardShows = 0
    var notificationCardDismissed = false
    /// "Help keep my games up to date" (0.5.4): true while the switch is on, nil otherwise. Off by default; the one-time card
    /// or the Settings switch turns it on. The relay record exists only while this is true.
    var keepCurrent: Bool?
    /// True once the one-time card was answered (Turn on, Not now or a swipe): it never shows again; Settings is the way back.
    var keepCurrentCardDismissed: Bool?
    /// N-1 re-ask: how many times "Not now" was chosen, and until when the card rests. Optional so older saved state decodes.
    var notificationAsks: Int?
    var notificationSnoozedUntil: Date?
    /// How often the "press and hold" Library tip has shown (it stops after two). Optional so older saved state still decodes.
    var pressTipShows: Int?
    /// Releases already announced by a notification, so a release never pushes twice (N-3).
    var notified: [String: Date] = [:]
    /// Releases already seen On PS5, so only newly confirmed ones notify (V-1). nil until first run.
    var knownOnPS5: Set<String>?
    /// N-11: releases already announced quietly as Reported on PS5.
    var knownReported: Set<String>?
    /// Upcoming date moves already announced ("igdbId:movedAt"), so one change alerts once.
    var notifiedMoves: Set<String>?
    /// When the app was last opened (A6): the catch-up card lists what arrived after it.
    var lastOpenedAt: Date?
    /// Known issues the person follows, and those already alerted as fixed (0.5.0 item 19).
    var followedIssues: Set<String>?
    var alertedIssues: Set<String>?
    /// The first-run welcome was used or skipped; the plain empty Library shows after that.
    var welcomeDone: Bool?
    /// 6b: the intro tour was taken, finished or skipped. It never replays by itself; Settings has "Replay tour".
    var tourDone: Bool?
    /// s-tour-b-04: the pose tips already shown, once per install ("bookPrompt", "book", "tabletop").
    var poseTipsSeen: [String]?
    /// s-tour-b-05: the outer cover's notice was accepted once, so the Settings switch never shows it a second time.
    var outerNoticeAccepted: Bool?
    /// s-081-delete-my-data: set by Delete my data. The relay gets no new record (no token, no list) until the player adds a game.
    var relayHeldAfterDelete: Bool?
}

struct Toast: Equatable {
    var text: String
    var undo: (@MainActor () -> Void)?
    /// The button's label: "Undo" by default, "Open My book" on a new bookmark.
    var actionLabel = "Undo"
    var token = UUID()
    /// How long the toast stays; nil uses the default (2.6 s, or 8 s with an action).
    var seconds: Double?
    static func == (a: Toast, b: Toast) -> Bool { a.token == b.token }
}

/// One application model shared by every presentation: outer, inner, folded, any orientation.
@Observable
final class AppModel {
    var data: PersistedState {
        didSet {
            scheduleSave()
            // A direct write of the saved Library anchor (QA routes, Back, a reset) wins over a live search anchor.
            if libraryAnchorLive != nil, oldValue.nav.anchors["library"] != data.nav.anchors["library"] { libraryAnchorLive = nil }
        }
    }

    // Transient
    /// The Library search text (r053, r054). Not in `data`: a keystroke there rewrote the saved file and invalidated every view
    /// that reads `data` (deck, cards, rail, every tile), and the grid was rebuilt per keystroke on top, so a typed name took
    /// 3 to 6 s to show its tile on the Mac (d194c511). Here only the field and the Library body read it. Memory only, so a cold
    /// launch starts with an empty search and the full Library (r053) and a fold or unfold, which keeps the model, keeps the text.
    var libraryQuery = ""
    /// The Library page's scroll position (`scrollPosition(id:)`). A tile ("lib-<id>") or nil is the saved anchor in `data`, so a
    /// relaunch or Back lands where it was. The search field and title ids the page scrolls to while typing are held here instead:
    /// written to `data`, the nil-then-field pair the field's task writes on every key (to bring the field above the keyboard)
    /// cost two saves and two redraws of every `data` reader per keystroke (r054, d194c511). A cold launch drops them anyway.
    var libraryAnchor: String? {
        get {
            if let live = libraryAnchorLive { return live }
            return data.nav.anchors["library"]
        }
        set {
            if let id = newValue, !id.hasPrefix("lib-") {
                if data.nav.anchors["library"] != nil { data.nav.anchors["library"] = nil }
                if libraryAnchorLive != id { libraryAnchorLive = id }
            } else {
                if data.nav.anchors["library"] != newValue { data.nav.anchors["library"] = newValue }
                if libraryAnchorLive != nil { libraryAnchorLive = nil }
            }
        }
    }
    private var libraryAnchorLive: String?

    /// The Library's reading place through a pose change (bug-075 ac_scroll): the card or tile row at the top, how far into it, and the
    /// `poseKey` it was read in. Memory only and not observed: a write per scroll settle into `data` rewrote the file and redrew every
    /// `data` reader (r054, bug-056), and a saved place would otherwise come back on a cold launch. The model is shared by every view
    /// tree, so it crosses Tabletop's.
    struct LibraryPlace: Equatable { var place: ReadingPlace.RowPlace; var poseKey: String }
    @ObservationIgnored var libraryPlace: LibraryPlace?

    /// What a pose change does with the saved place: the row to return to, only when the page was read in another pose.
    static func placeToRestore(_ saved: LibraryPlace?, poseKey: String) -> ReadingPlace.RowPlace? {
        guard let saved, saved.poseKey != poseKey else { return nil }
        return saved.place
    }
    var toast: Toast?
    /// Height the pill and toasts take at the bottom of the screen (0 when none): the Library reserves it as a bottom inset.
    var messageInset: CGFloat = 0
    /// Frame of the pill and toasts in global coordinates, nil while none shows. A Library page that the frame overlaps ends
    /// its scroll view 12 pt above its top edge.
    var messageFrame: CGRect?
    /// Frame, in global coordinates, of a card pinned at the bottom of the screen (the first alerts offer), nil while none
    /// shows. The pill and toasts sit 8 pt above it wherever they overlap it sideways (bug-158, Iris).
    var pinnedCard: (id: UUID, frame: CGRect)?
    var pinnedCardFrame: CGRect? { pinnedCard?.frame }
    /// The tab Search was opened from, so Search can go back to it (Terry, 0.2.0 build 5).
    var searchReturnTab: AppTab = .library
    func leaveSearch() { if nav.tab == .search { nav.tab = searchReturnTab == .search ? .library : searchReturnTab } }
    var pill: (gameID: String, releaseID: String)?
    /// s-notes-arrived: the pill says "Notes added" instead of "New on PS5".
    var pillIsNotesArrived = false
    var addSheetOpen = false {
        didSet {
            if addSheetOpen && !oldValue { addIsSystemSheet = livePose != .tabletop && !liveRightPage }
            // bug-136: a pill tapped over Add parks its picks; the next open restores them, any other open starts clean.
            if addSheetOpen != oldValue {
                if addSheetOpen { addDraft = parkedAddDraft; parkedAddDraft = nil } else { addDraft = nil }
                addKeyboardWanted = false
                if !addSheetOpen { addKeyboardUp = false; releaseHeldPill() }
            }
        }
    }
    /// bug-136 (Iris, 12 Dec), N-7: over Add the pill waits while someone is choosing, then shows for 4 s. Choosing is Add's keyboard up
    /// (the pill would cover the row about to be tapped), or the Tabletop Add panel at accessibility sizes (that panel is only its
    /// header and bar, so the pill would cover Back, Add as and Search). Set by AddGameSheet.
    var addKeyboardUp = false {
        didSet { if !addKeyboardUp && oldValue { releaseHeldPill() } }
    }
    @ObservationIgnored var heldPill: (gameID: String, releaseID: String, notesArrived: Bool)?
    /// Injected in tests; the system's text size otherwise.
    @ObservationIgnored var accessibilityTextSize: () -> Bool = { UIApplication.shared.preferredContentSizeCategory.isAccessibilityCategory }
    var pillWaitsForAdd: Bool {
        addSheetOpen && (addKeyboardUp || (livePose == .tabletop && accessibilityTextSize()))
    }
    private func releaseHeldPill() {
        guard !pillWaitsForAdd, let held = heldPill else { return }
        heldPill = nil
        showPill(gameID: held.gameID, releaseID: held.releaseID, notesArrived: held.notesArrived)
    }
    /// What the Add UI held when its form switched (sheet, right-page panel or Tabletop panel) while still open, so the typed
    /// query and the picks come back in the new form. Cleared whenever Add opens or closes.
    @ObservationIgnored var addDraft: AddDraft?
    /// bug-247: the Add sheet is on its custom-game form (observed, unlike the draft), whose fields can raise a real keyboard in Tabletop.
    var addCustomOpen = false
    /// bug-257: a text field that raises the keyboard has focus (Library search, the tour's pick-screen search). Only then does the
    /// Tabletop shell give way to the keyboard.
    var keyboardFieldFocused = false
    /// bug-257: the keyboard edges a Tabletop split ignores: none while a field is in use, else the bottom.
    static func splitKeyboardEdges(fieldFocused: Bool) -> Edge.Set { fieldFocused ? [] : .bottom }
    /// bug-136: Add's draft kept across a close that a pill tap caused (see openPill).
    @ObservationIgnored var parkedAddDraft: AddDraft?
    /// bug-136 (Iris): while Add or Settings is up, the N-7 pill shows on that sheet (SheetPill), not on the page under it.
    var pillOnSheet: Bool { addSheetOpen || settingsOpen }
    /// The pill's tap: close Add or Settings if one is up (keeping Add's picks for the next open), then open the update.
    func openPill(gameID: String, releaseID: String) {
        if addSheetOpen { parkedAddDraft = addDraft }
        settingsOpen = false
        openRelease(gameID: gameID, releaseID: releaseID)
    }
    /// True while the person has the Add search field up and has not put the keyboard away. A form switch (fold, unfold) rebuilds
    /// AddGameSheet and its field resigns on the way out; this survives that, so the rebuilt sheet asks for the keyboard again.
    /// Cleared whenever Add opens or closes, and when the person puts the keyboard away (tap outside, scroll, Return).
    @ObservationIgnored var addKeyboardWanted = false
    /// How the Add UI was presented when it opened: the system sheet, or the right-page panel. Kept while it is open, because at
    /// launch the pose resolves closed, then Open landscape, then Open portrait, and following the raw pose dismissed and
    /// re-presented the sheet mid-focus, which killed the search field's keyboard (a98e710 Mac log, testPinnedAddBar).
    var addIsSystemSheet = false
    /// QA (route add/scan): the camera scan shows a fixed feed, since simulators have no camera.
    var simulatedScan = false
    /// `-qaRoute add/say/<idle|listening|heard|stopped|nothing|denied>`: Say it in that state, no microphone (#578 stills).
    var simulatedSay: String?
    /// Opens the Add games sheet straight on this method (first-run welcome rows).
    var addSheetMethod: AddMethod?
    /// QA: route add/keyboard focuses the Add search field so the keyboard is up.
    var addSearchFocus = false
    var settingsOpen = false
    /// 6b intro tour: the welcome card is up, or the step showing (nil: no tour).
    var tourWelcome = false
    var tourStep: TourStep? {
        didSet {
            if tourStep == .openGame { tourCounts = true }
            if tourStep == nil { tourCounts = false }
        }
    }
    /// bug-319 (Jun: "2 of 2" with no 1 before it): the step card counts only when this tour showed its first step.
    private(set) var tourCounts = false
    /// bug-338: a replay shows one of the player's own updates without reading it; the unread mark comes back when the tour moves on.
    var tourKeepsUnread: String?
    /// bug-339 (Iris): after Done the outer cover notice waits for "That’s the tour." to go, and for the player to be on the Library with
    /// nothing open over it (`outerNoticeReady`).
    var outerNoticeOwed = false
    /// s-tour-b-01: the pick-games screen is up (the tour's first screen, before step 1).
    var tourPicking = false
    /// s-tour-b-02: "Add N games" found the first picked game's newest update and is opening it (history may still be loading).
    var tourOpening = false
    /// s-tour-b-02: the release whose page shows the one-line tip "This is the newest PS5 update." (nil: none showing).
    var tourTipRelease: String? { didSet { if tourTipRelease != nil { tourCounts = true } } }   // the tip is step 1 of 2 (bug-339)
    /// s-tour-b-02: the tour goes on once the person is back in the Library (Back from the page).
    var tourResumeUpdates = false
    /// mf-02: "Add N games" found no first update to open, so the tour had no tip, alerts card or pose prompt to give. Set then; when the tour
    /// is finished the Closed Book prompt follows (the alerts offer is the Library's own N-1 offer, `alertsOfferPending`).
    var tourDeadEnd = false
    /// mf-02: a dead-end tour was finished with Done and its Closed Book prompt has not had its turn yet (see `bookPromptReady`).
    var bookPromptAfterTour = false
    /// The pose the container reads now (DuoReader, via `poseChanged`), for prompts the model offers on its own.
    var lastPose: Pose = .closed
    /// s-tour-b-03: the release whose page carries the in-context alerts card (nil: none), and whether the person just turned alerts on.
    var tourAlertsRelease: String?
    var tourAlertsOn = false
    /// s-tour-b-04: the pose prompt or tip showing now (nil: none). Overlay in RootView; shown once per install each.
    var poseTip: PoseTip?
    /// QA (INTERNAL, `tour/pose/<book|tabletop>`): the tip a still waits for. The route starts in Closed, which takes the tip away; folding to
    /// its pose brings it back, so a still shot after the fold shows it.
    var qaPoseTipWanted: PoseTip?
    /// QA (INTERNAL, `tour/first`): the tour tip stays up past its 12 s, for a still shot a minute later.
    var qaHoldTourTip = false
    /// QA (INTERNAL, mf-02): `tour/deadend/…` lets the dead-end tour's Book prompt show in a QA launch, which holds back every prompt otherwise.
    var qaTourDeadEnd = false
    /// s-tour-b-05: the outer cover notice sheet, and where it was opened from (nil: closed).
    var outerNotice: OuterNoticeSource?
    /// s-tour-b-05: the camera was refused, so the notice reads Ezra's refused-camera words instead (the switch is off).
    var outerNoticeDenied = false
    /// QA (INTERNAL, `tour/pick/selected`): how many tiles start picked, for the "Add N games" stills.
    var qaTourPicked = 0
    /// The tab content's safe-area insets, from the Library (bug-081): says whether the tab bar runs along the bottom or the side.
    var tabBarInsets: TabBarInsets?
    var player: (gameID: String, releaseID: String)?
    /// A game's trailer from its basics, or a Gallery video (no release). The game gives the Tabletop stage its key art.
    var trailer: (videoID: String, name: String, gameID: String?)?
    var highlight: String?
    /// QA (INTERNAL): keeps the Library's tile highlight (which fades after 1 s) so a still can show it.
    var qaHoldHighlight = false
    /// GR-4: the in-book and Search tab note query, and its scope. Kept across pose changes (P-1).
    var noteQuery = ""
    /// Tabletop: first-letter filter for the notes search (the keyboard never opens there).
    var noteLetter: String?
    /// D-13: the notes-search scope persists.
    var noteScope: NoteScope = NoteScope(rawValue: UserDefaults.standard.string(forKey: "noteScope") ?? "") ?? .thisGame {
        didSet { UserDefaults.standard.set(noteScope.rawValue, forKey: "noteScope") }
    }
    var recentSearches: [String] = []
    /// The Latest updates deck's current card (not persisted); Tabletop's page edge drives the standing half with it.
    var deckSelection: String?
    /// Tabletop's Links sheet (J-11).
    var linksSheetOpen = false
    /// s-09-play-status: the game whose "Still playing?" card is on its reason step (the break is already set, so the card is no longer due).
    var stillPlayingAsking: String?
    /// QA (INTERNAL, route playstatus/<game>/still): a game set to Playing now shows its "Still playing?" card without three real unopened updates.
    var qaForceStillPlaying = false
    /// More > Share (0.5.6 hotfix): the update whose card the share sheet is showing.
    var shareReleaseID: String?
    /// More > Swap sides (D-10, 0.5.6 hotfix): each bump flips Contents and Page.
    var swapSidesRequest = 0
    /// The verification tag whose explainer is open (0.5.0).
    var tagExplainer: Verification?
    /// N-9: the follow-list card's "What is sent" sheet, the full wording, one tap from the choice (Iris, #455).
    var keepCurrentDetailsOpen = false
    var libraryTab: LibraryTab = .playing
    /// GR-7: games just added together, highlighted in the Library.
    var highlightSet: Set<String> = []
    /// First-run: keeps the Popular strip on screen for a moment after the first tick, so the covers do not vanish under the
    /// finger (Iris, #431). Only the tick sets it; adding from the Add sheet goes straight to the Library.
    var firstRunHold = false
    func holdFirstRun() {
        guard data.collection.isEmpty else { return }
        firstRunHold = true
        Task { [weak self] in
            var hold = 1200.0   // ms
            #if INTERNAL
            // QA: `-qaFirstRunHold <seconds>` stretches the hold so a tap during it can be driven and timed by hand (Quinn).
            let qa = UserDefaults.standard.double(forKey: "qaFirstRunHold")
            if qa > 0 { hold = qa * 1000 }
            #endif
            try? await Task.sleep(for: .milliseconds(hold))
            self?.firstRunHold = false
            #if INTERNAL
            Logger(subsystem: "co.codeconnectors.playscribe", category: "add").info("first-run hold ended (library swap)")
            #endif
        }
    }
    /// Order games were just added in, for the pop stagger.
    var addedOrder: [String] = []
    /// Set when a deep link asks the journal to bring a release to the top.
    var focusReleaseID: String?
    var focusToken = 0
    var showDebugOverlay = false
    /// QA (route "many-updates"): pad the deck with copies of its cards (distinct ids) up to 12, so the Open
    /// portrait "+N more updates" chip shows whatever the library holds.
    var qaPadDeck = false
    /// QA (routes "one-update", "two-update") and tests: how many fresh unread updates the demo has; 0 is the normal demo.
    var qaUpdateCount = 0
    /// QA (route "cover"): keep every card in the deck, read ones too, instead of only the `qaUpdateCount` fresh ones.
    var qaKeepReadCards = false
    /// r060 day-one: the day-one patch this visit to a game opened while it was still unread. Opening or picking an update
    /// reads it at once (R-6a), before its page appears, so the page asks this for its one-line note.
    var dayOneVisit: String?
    /// QA (route `cover/<game>`): the fresh update is this game's newest, so its page leads the cover.
    var qaFreshGame: String?
    /// QA routes with fresh updates: the updates the person has read since the route (open, Mark read, Mark n read, catch-up),
    /// so reading one clears it as in the real app. Kept apart from the store, which the reset's sweep also writes.
    var qaReads: Set<String> = []
    var qaSingleUpdate: Bool {
        get { qaUpdateCount > 0 && !qaKeepReadCards }
        set { qaUpdateCount = newValue ? 1 : 0 }
    }
    /// QA: the internal route last applied (host of the URL), shown on the Library probe so the Mac can
    /// confirm a `-qaRoute` took effect.
    var qaRoute: String?
    /// QA (route `video-blocked/<game>/<release>[/<code>]`): the update video's player reports this IFrame error (R-12).
    var qaVideoError: Int?
    /// QA (route `no-notes/<game>`): the deck ignores every release, so a game with a release date shows as a no-release hero.
    var qaNoReleases = false
    /// QA (route `launch-only/<game>`): every release that is not a launch marker is hidden, so the game's only entry is its Launch
    /// marker (bug-061: the page must open on it, not blank).
    var qaLaunchOnly = false
    /// QA (route `no-notes/<game>/untracked`): the feed is treated as not tracking any game, for the untracked line.
    var qaUntracked = false
    /// QA (route `no-notes/<game>/nosource`): the game reads as having no source Playscribe can read (bug-150, the Call of Duty games).
    var qaNoSource = false
    /// QA (bug-221): games treated as flagged `ps5Unreadable` by the feed.
    var qaPS5Unreadable: Set<String> = []
    /// QA (route `no-notes-run/<game>/<n>/unreadable`): the game reads as notesReadable false (bug-169, Fortnite).
    var qaNotesUnreadable: Set<String> = []
    /// QA (route `tile-lines`, bug-315): the caption each Library tile shows in place of its game's own.
    var qaTileCaptions: [String: TileCaptionParts] = [:]
    /// QA (`.../link` on that route): the game's notesLink (s-notes-link-row-in-app), a fixed https page.
    var qaNotesLink: [String: URL] = [:]
    /// Source on add (s-07-source-on-add-app): games added this session that the feed had no page for, being read now.
    var sourceSearches: [String: SourceSearch] = [:]
    @ObservationIgnored var sourceSearchTasks: [String: Task<Void, Never>] = [:]
    /// bug-094: the quick-actions tip is offered once per launch. A pose change (an unfold) rebuilds the Library and re-runs its
    /// task, which showed the tip again over the content the player was reading. Not persisted.
    @ObservationIgnored var pressTipOffered = false
    /// bug-120: the tip shows as a line under the Library tiles while this is on (set where the toast used to show).
    var pressTipVisible = false
    /// QA (INTERNAL, `-qaTips YES`): what asked for the tip and what ended it, read from the outline as #qaPressTip (bug-120 stills).
    var qaPressTipTrail: [String] = []
    /// bug-120: when the tip last showed, so a pose change in the launch settle does not end it.
    @ObservationIgnored var pressTipShownAt: Date?
    /// QA (INTERNAL): games the feed is pretended to say it could not reach (state 3), whatever the live index says.
    var qaUnreachable: [String: FeedClient.Unreachable] = [:]
    /// QA (INTERNAL, `-qaRoute long-text`): a long overview body, to show the Tabletop stage cap and the Full text row.
    var qaLongText = false
    /// QA: the newest On PS5 update of the first `qaUpdateCount` different games are the only unread ones. Chosen
    /// when first asked (not at launch, when releases may not be merged yet), so a later feed refresh or the 72 hour
    /// rule cannot take them away.
    @ObservationIgnored private var qaFreshCache: Set<String>?
    private func qaFreshIDs() -> Set<String> {
        if let ids = qaFreshCache { return ids }
        var newestPerGame: [Release] = []
        for entry in data.collection where qaFreshGame == nil || entry.gameID == qaFreshGame {
            let best = releases(entry.gameID).filter { $0.ps5State == .onPS5 }.max { $0.ps5Date < $1.ps5Date }
            if let best { newestPerGame.append(best) }
        }
        newestPerGame.sort { $0.ps5Date > $1.ps5Date }
        let ids = Set(newestPerGame.prefix(qaUpdateCount).map(\.id))
        qaFreshCache = ids
        return ids
    }
    /// The pose being laid out right now, written by RootView as it renders. Lets navigation
    /// bindings tell a user's Back from a container being torn down by a pose change. Not observed.
    @ObservationIgnored var livePose: Pose = .closed {
        didSet { if livePose != oldValue { handBrowserOffIfPoseDisallows() } }
    }
    /// The last index.json fetch, reused for a minute (FeedIndexGate).
    @ObservationIgnored var indexGate = FeedIndexGate()
    /// s-07-in-app-browser: the web page in the in-app browser sheet, nil when none is shown.
    var browserPage: BrowserPage?
    /// A page opened in Closed or Open stays in the app through any pose but Tabletop (V-3a). Settling in Tabletop with it open
    /// closes it and hands the page to the default browser, because its controls would sit above the fold (G-4). Book keeps it
    /// full screen (Iris, 6 Dec): the handoff can only send the first URL, so the reader would lose their place. RootView writes
    /// livePose while rendering, so this runs later, and only once the pose has settled: unfolding Closed to Open passes the
    /// hinge through Tabletop angles, and a passing pose must not take the page away. Tests shorten the settle time.
    @ObservationIgnored var browserHandOffSettle: Duration = AppModel.defaultHandOffSettle
    /// One line per open, handoff check and handoff, so a QA run can tell which pose sent a page to the system.
    static let browserLog = Logger(subsystem: "co.codeconnectors.playscribe", category: "browser")
    /// 0.8 s. QA (internal builds, `-qaHandOffSettle <seconds>`): a longer settle, because the simulator's fold helper can rest
    /// in a wrong orientation for 5 s before it corrects it, and that passing pose must not count in a still.
    static var defaultHandOffSettle: Duration {
        #if INTERNAL
        let qa = UserDefaults.standard.double(forKey: "qaHandOffSettle")
        if qa > 0 { return .milliseconds(Int(qa * 1000)) }
        #endif
        return .milliseconds(800)
    }
    private func handBrowserOffIfPoseDisallows() {
        guard let page = browserPage, !InAppBrowser.keepsOpenPage(in: livePose) else { return }
        let settle = browserHandOffSettle
        Self.browserLog.notice("browser: \(self.livePose.rawValue, privacy: .public) with a page open, checking again in \(settle.description, privacy: .public)")
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: settle)
            guard let self, self.browserPage == page else { return }
            guard !InAppBrowser.keepsOpenPage(in: self.livePose) else {
                Self.browserLog.notice("browser: settled in \(self.livePose.rawValue, privacy: .public), page kept")
                return
            }
            Self.browserLog.notice("browser: settled in \(self.livePose.rawValue, privacy: .public), handing the page to the system")
            self.browserPage = nil
            await UIApplication.shared.open(page.url)
        }
    }
    /// Book, or Open in landscape: two pages side by side, so the Add sheet is a right-page panel, not a system sheet.
    @ObservationIgnored var liveRightPage = false
    /// Something the Tabletop lower-half panel shows (in other poses, a sheet) is open.
    var lowerPanelUp: Bool { addSheetOpen || settingsOpen || linksSheetOpen || tagExplainer != nil || keepCurrentDetailsOpen }
    /// bug-257: Add closing in Tabletop ends editing app-wide; never while Add is open (typing may go on) and never in another pose.
    static func endsEditingAfterAdd(pose: Pose, addWasOpen: Bool, addOpen: Bool) -> Bool {
        pose == .tabletop && addWasOpen && !addOpen
    }
    /// bug-257 trace: the sizes RootView laid out last (live, keyboard-free height, the tree's), written while rendering. Not observed.
    @ObservationIgnored var liveSizes = ""
    /// bug-257 trace (INTERNAL, #qaArrange): pose changes, panel open and close and keyboard notifications, each with liveSizes, the
    /// system keyboard height and whether a text input is first responder. Last 20.
    var arrangeTrail: [String] = []
    static let arrangeLog = Logger(subsystem: "co.codeconnectors.playscribe", category: "arrange")
    private let arrangeClock = ContinuousClock.now
    func traceSizes(_ event: String, settle: Bool = false) {
        let ms = Int((ContinuousClock.now - arrangeClock) / .milliseconds(1))
        let line = "\(ms) \(event) pose=\(livePose.rawValue) \(liveSizes) kb=\(Int(KeyboardState.keyboardHeight)) fr=\(KeyboardState.firstResponderInput.map { String(describing: type(of: $0)) } ?? "none") \(KeyboardState.insetsTrace)"
        Self.arrangeLog.notice("arrange \(line, privacy: .public)")
        #if INTERNAL
        arrangeTrail.append(line)
        if arrangeTrail.count > 20 { arrangeTrail.removeFirst(arrangeTrail.count - 20) }
        #endif
        guard settle else { return }
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(800))
            self?.traceSizes("\(event) +0.8s")
        }
    }
    /// Tabletop Reader: the section shown per game (TT-2). Transient.
    var readerIndex: [String: Int] = [:]
    var feedStatus: FeedStatus = .idle
    /// Releases from the feed, merged over the curated fixtures.
    var feedReleases: [Release] = [] { didSet { rebuildMerged() } }
    private(set) var allReleasesMerged: [Release] = [] { didSet { mergedByGame = Dictionary(grouping: allReleasesMerged, by: \.gameID) } }
    /// The merged releases by game, so one game's list reads only its own releases: `data.simulated + allReleasesMerged` copied every
    /// release in the feed for each of the Library's per-game reads, a main-thread stall on a pop (bug-pop-start-stall).
    private(set) var mergedByGame: [String: [Release]] = [:]

    let fixtures = Fixtures.shared
    private let storeURL: URL
    private var saveTask: Task<Void, Never>?
    private var clock: Date = .now

    init(storeURL: URL = AppModel.defaultStoreURL) {
        self.storeURL = storeURL
        if let raw = try? Data(contentsOf: storeURL),
           let decoded = try? JSONCoding.decoder.decode(PersistedState.self, from: raw) {
            data = decoded
            // r053-search-text-persists-relaunch (Nadia, Iris): a cold launch starts with an empty search and the full Library.
            // The text a person typed last time is not restored (`libraryQuery` is memory only); the selected game, scroll position
            // and live filters are. A fold or unfold keeps the model alive, so the text typed in this launch survives it.
            // Quinn (#430): a Library scroll anchor that is not a game tile ("lib-<id>") would scroll an unfiltered relaunch to the
            // search field (the app killed while it was focused). Keep tile anchors only.
            if let a = data.nav.anchors["library"], !a.hasPrefix("lib-") { data.nav.anchors["library"] = nil }
            // bug-072: a cold launch never resumes on a section from an earlier session; an open game shows its newest update.
            data.nav.chapter = .updates
            data.nav.chapters = nil
            // bug-338: a library saved with the same game twice shows it once.
            LibraryDuplicates.mend(&data)
            // s-081-delete-my-data: after Delete my data the relay hears nothing until a game is added, across launches too.
            if storeURL == AppModel.defaultStoreURL { PushRegistrar.held = data.relayHeldAfterDelete == true }
        } else {
            // A real first launch starts empty, on onboarding: demo games never appear in a
            // player's library. QA launches (-qaRoute, other than first-run) still seed the demo set;
            // real installs never pass -qaRoute.
            let args = ProcessInfo.processInfo.arguments
            if args.contains("-qaRoute") && !args.contains("first-run") {
                data = PersistedState(collection: Fixtures.shared.seedCollection)
            } else {
                data = PersistedState(collection: [])
            }
            // No saved state, so a fresh install: a relay key still in the Keychain belongs to an earlier install. Its record
            // is deleted before this launch makes any relay call (PushRegistrar.dropStaleKey; Quinn's #455 stale-key capture).
            if storeURL == AppModel.defaultStoreURL, PushRegistrar.appCallsEnabled { PushRegistrar.dropStaleKey() }
        }
        // A6: remember the previous open for the catch-up card, then stamp this one.
        catchUpSince = data.lastOpenedAt
        data.lastOpenedAt = .now
        rebuildMerged()
    }

    /// The previous launch's open time (nil on a first launch); the catch-up card's cut-off.
    @ObservationIgnored var catchUpSince: Date?
    /// The card is shown once per launch; marking read or dismissing hides it.
    var catchUpHidden = false

    /// Unread On PS5 updates that arrived since the last open, newest first.
    var catchUpItems: [(game: CatalogGame, release: Release)] {
        guard !catchUpHidden, let since = catchUpSince else { return [] }
        let cutoff = Date.now.addingTimeInterval(-72 * 3600)
        return data.collection.flatMap { c -> [(CatalogGame, Release)] in
            guard let g = game(c.gameID) else { return [] }
            return ps5Releases(c.gameID).filter { isUnread($0) && $0.ps5Date > since && $0.alertDate > cutoff }.map { (g, $0) }
        }
        .sorted { $0.1.ps5Date > $1.1.ps5Date }
        .map { (game: $0.0, release: $0.1) }
    }

    func markCatchUpRead() {
        let ids = catchUpItems.map(\.release.id)
        for id in ids { data.read[id] = .now; qaReads.insert(id) }
        catchUpHidden = true
        NotificationService.shared.updateBadge(badgeCount)
    }

    /// Full per-game histories (games/<id>.json), keyed by the app's game id.
    var gameReleases: [String: [Release]] = [:] { didSet { rebuildMerged(); refreshComebackPage() } }
    @ObservationIgnored var historyStamps: [String: String] = [:]
    /// The games the feed's index.json lists (the tracked set); nil until an index has been seen, from the cache or the network.
    var feedIndexGames: [FeedClient.Index.Game]?
    #if INTERNAL
    /// QA: what the comeback route measured, shown to the screen dump (bug-214 parity).
    var qaComebackNote = ""
    #endif
    /// Known issues per game from games/<id>.json.
    var gameIssues: [String: [KnownIssue]] = [:]
    /// Companion tips per game from games/<id>.json, as the feed sent them; CompanionTip.entries filters them for showing.
    var gameTips: [String: [CompanionTip]] = [:]
    /// mf-01: content launches the feed names, per game (games/<id>.json `contentLaunches`); read by the break page.
    var gameLaunches: [String: [ContentLaunch]] = [:] { didSet { refreshComebackPage() } }
    /// QA (INTERNAL, `comeback/<game>/launch`): an invented launch, kept apart so a feed refresh can't drop it before the stills.
    var qaGameLaunches: [String: [ContentLaunch]] = [:]
    /// QA (INTERNAL, `companion-tips/<game>`): the route's tips, kept apart from `gameTips` so a feed refresh that lands after
    /// the route (it rewrites `gameTips` from games/<id>.json) can't drop them before the stills.
    var qaGameTips: [String: [CompanionTip]] = [:]

    private func rebuildMerged() {
        let curated = Dictionary(fixtures.releases.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var seen = Set<String>()
        var out: [Release] = []
        // A game's own history is the fullest copy; latest.json fills in the rest.
        let histories = gameReleases.values.flatMap { $0 }
        let historyIDs = Set(histories.map(\.id))
        for f in histories + feedReleases.filter({ !historyIDs.contains($0.id) }) {
            out.append(curated[f.id].map { $0.merged(withFeed: f) } ?? f)
            seen.insert(f.id)
        }
        out += fixtures.releases.filter { !seen.contains($0.id) }
        // A refresh that brings nothing new must not tell every reader it changed (bug-library-redraw-on-feed-refresh).
        if out != allReleasesMerged { allReleasesMerged = out }
    }

    static var defaultStoreURL: URL {
        let dir = URL.applicationSupportDirectory
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appending(path: "playscribe-state.json")
    }

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled else { return }
            self?.saveNow()
            // Only the app's own model speaks for this device; a model on a scratch store (tests, previews) never does.
            if let self, self.storeURL == AppModel.defaultStoreURL, PushRegistrar.appCallsEnabled {
                self.tellRelay(token: NotificationService.shared.deviceToken)
            }
        }
    }

    /// What a save tells the relay about this phone. Returns the work, for tests.
    @discardableResult
    func tellRelay(token: String?) -> Task<Void, Never>? {
        // The first game after Delete my data: a phone with alerts registers with its list and the hourly choice in one record, and
        // nothing else is sent beside it (the keep-current call would make a second record, Quinn on #1159).
        if releaseRelayHoldIfNeeded(), let token {
            return PushRegistrar.register(token: token, follows: follows, quietHours: data.quietHours, hourly: data.keepCurrent == true)
        }
        guard data.keepCurrent == true else { return PushRegistrar.syncFollows(follows, pushOnly: true) }
        // With the keep-current switch on, the first follow also makes the relay record (ids only). A push device gets only its hourly flag
        // from that, so its list goes after it (one at a time: the relay rewrites the whole record on each).
        let first = PushRegistrar.syncKeepCurrent(true, follows: follows)
        return Task {
            await first?.value
            await PushRegistrar.syncFollows(self.follows, pushOnly: true)?.value
        }
    }

    /// Delete my data failed: whatever changed while its hold was on goes now, a switch turned off included. The app's own model only.
    func tellRelayAfterFailedDelete() {
        guard storeURL == AppModel.defaultStoreURL, PushRegistrar.appCallsEnabled else { return }
        if data.keepCurrent != true { PushRegistrar.syncKeepCurrent(false, follows: follows) }
        tellRelay(token: nil)
    }

    func saveNow() {
        guard let raw = try? JSONCoding.encoder.encode(data) else { return }
        try? raw.write(to: storeURL, options: .atomic)
    }

    /// Re-evaluates time-gated releases (simulated arrivals).
    func tick() { clock = .now }

    // MARK: - Selectors

    var nav: NavState {
        get { data.nav }
        set { data.nav = newValue }
    }

    /// Games opened from Upcoming without being filed anywhere. Memory only: never in the library or the saved data.
    var browsedGames: [String: CatalogGame] = [:]

    /// The id the app keeps a game under when it is opened by an id the catalogue lacks (a feed id from a route, an alert or
    /// a search hit): the library or catalogue game with the same IGDB id if there is one (never a second copy, Quinn #445),
    /// else the PS5 index game, browsed under its own "igdb-N" id so a later add files it the way the Add sheet does and its
    /// feed history re-keys to it by IGDB id (`refreshHistories`). The IGDB id comes from the feed index, else an exact title
    /// match on the id's words in the PS5 index (never a near miss). nil: nothing known, the id stands.
    func canonicalGameID(_ gameID: String) -> String? {
        var igdb = feedIndexGames?.first(where: { $0.id == gameID })?.igdbId
        // A shared link (or widget row) from a device that kept the game as "igdb-N" names it that way (bug-108).
        if igdb == nil, gameID.hasPrefix("igdb-") { igdb = Int(gameID.dropFirst(5)) }
        if igdb == nil {
            let name = gameID.replacingOccurrences(of: "-", with: " ")
            igdb = PlusCard.resolve(PlusMonth.Game(name: name, gameId: nil), tracked: { _ in nil })?.igdbID
        }
        guard let igdb else { return nil }
        if let known = games.values.first(where: { $0.igdbID == igdb }) { return known.id }
        guard let e = PS5Index.shared.entry(igdb: igdb) else { return nil }
        let g = PS5Index.shared.game(e)
        browsedGames[g.id] = g
        return g.id
    }

    /// bug-157: a name typed into "Add it yourself" that already means a game. The library comes first (a second tile for the same
    /// name is never made), then the catalogue's one game of that name (added as the real game, with its updates). A name that matches
    /// nothing, or two catalogue games, is nil and adds as typed.
    enum TypedGameMatch: Equatable {
        case inLibrary(CatalogGame)
        case catalogue(CatalogGame)
    }
    func typedGameMatch(_ typed: String) -> TypedGameMatch? {
        let key = CatalogGame.matchKey(typed)
        guard !key.isEmpty else { return nil }
        if let g = data.collection.lazy.compactMap({ self.game($0.gameID) }).first(where: { CatalogGame.matchKey($0.name) == key }) {
            return .inLibrary(g)
        }
        let found = fixtures.games.filter { CatalogGame.matchKey($0.name) == key && entry($0.id) == nil }
        return found.count == 1 ? .catalogue(found[0]) : nil
    }

    /// bug-157: the typed name is already in the library. Nothing is added; the game's tile is the one that shows, with a toast.
    func showAlreadyInLibrary(_ g: CatalogGame, toastSeconds: Double? = nil) {
        nav.filter = .all
        highlight = g.id
        highlightSet = [g.id]
        nav.anchors["library"] = "lib-\(g.id)"
        show(Toast(text: Self.alreadyInLibraryText(g.name.gluingTrailingNumeral), seconds: toastSeconds))
    }
    /// Ezra's words (24 Dec): the game is named, a full sentence.
    static func alreadyInLibraryText(_ name: String) -> String { "\(name) is already in your library." }

    /// Opens a game page without adding it to the library (opening is not a watchlist action).
    func browseGame(_ game: CatalogGame) {
        let game = libraryGame(game)
        if entry(game.id) == nil { browsedGames[game.id] = game }
        openGame(game.id)
    }

    var games: [String: CatalogGame] {
        var map = Dictionary(uniqueKeysWithValues: fixtures.games.map { ($0.id, $0) })
        for g in browsedGames.values { map[g.id] = g }
        for g in data.customGames { map[g.id] = g }
        for (id, g) in map where g.hasVagueDate { map[id] = withProof(g) }
        return map
    }

    /// bug-308: what the app knows about a game dated only to a month, a quarter or a year. The Library keeps the game as it was added, so an
    /// exact day that the index has since learnt is taken from there; a live PS5 update that isn't only likely proves the game is out.
    private func withProof(_ game: CatalogGame) -> CatalogGame {
        var g = game
        if let n = g.igdbID, let e = PS5Index.shared.entry(igdb: n) {
            let known = PS5Index.shared.game(e)
            if known.releasePrecision == .day, known.releaseDate != nil {
                g.releaseDate = known.releaseDate; g.releasePrecision = .day
                return g
            }
        }
        if releases(g.id).contains(where: { $0.ps5State == .onPS5 && !$0.isLikelyOnPS5 }) { g.seenOnPS5 = true }
        return g
    }

    func game(_ id: String) -> CatalogGame? { games[id] }

    /// The library's entry for a game. An "igdb-<n>" id finds the bundled game's entry too: they are one game (bug-338).
    func entry(_ gameID: String) -> CollectionEntry? {
        if let e = data.collection.first(where: { $0.gameID == gameID }) { return e }
        guard let id = LibraryDuplicates.bundledID(gameID) else { return nil }
        return data.collection.first { $0.gameID == id }
    }

    /// Every visible release for a game, newest first. Pending releases are never shown.
    /// s-09: what the comeback page shows for a game, from the player's own play status (we ask, never guess): a break or a finish,
    /// with live PS5 updates since that day. nil when there is nothing to show (no update since, or a finished game whose updates add
    /// nothing new).
    func comebackContent(_ gameID: String) -> ComebackContent? {
        let since: Date, finished: Bool, lead: ComebackLead, reason: String?
        switch playStatus(gameID) {
        case let .onBreak(r, s): since = s; finished = false; lead = r == .bug ? .fixes : r == .stuck ? .balance : .new; reason = r?.comebackLine
        case let .finished(s): since = s; finished = true; lead = .new; reason = nil
        default: return nil
        }
        var summary = ComebackSummary(releases: releases(gameID), since: since, finished: finished, launches: (gameLaunches[gameID] ?? []) + (qaGameLaunches[gameID] ?? []))
        summary.notesUnreadable = notesUnreadable(gameID)
        guard !summary.isEmpty, !finished || summary.addsSomething else { return nil }
        return ComebackContent(summary: summary, lead: lead, reasonLine: reason)
    }

    /// s-09 comeback alert: the words for a release's alert when its game is on a break or finished, or nil for the standard words.
    /// The release may not be due yet when the alert is scheduled, so it is counted with the game's updates either way. A finished
    /// game keeps the standard words unless something new arrived, as its page does.
    func comebackAlertBody(for release: Release, gameID: String, name: String) -> String? {
        let since: Date, finished: Bool, reason: BreakReason?
        switch playStatus(gameID) {
        case let .onBreak(r, s): since = s; finished = false; reason = r
        case let .finished(s): since = s; finished = true; reason = nil
        default: return nil
        }
        var all = releases(gameID)
        if !all.contains(where: { $0.id == release.id }) { all.append(release) }
        let summary = ComebackSummary(releases: all, since: since, finished: finished)
        guard summary.updates.contains(where: { $0.id == release.id }), !finished || summary.addsSomething else { return nil }
        return NotificationService.comebackBody(game: name, update: release, summary: summary, reason: reason)
    }

    /// What the notification service extension needs to word pushed alerts (ComebackAlertSnapshot): every Owned game on a break or
    /// finished, its day, reason and the live PS5 updates known since. Nothing here leaves the device.
    var comebackAlertSnapshot: ComebackAlertSnapshot {
        var games: [String: ComebackAlertSnapshot.Game] = [:]
        for e in data.collection {
            let since: Date, finished: Bool, reason: BreakReason?
            switch playStatus(e.gameID) {
            case let .onBreak(r, s): since = s; finished = false; reason = r
            case let .finished(s): since = s; finished = true; reason = nil
            default: continue
            }
            let summary = ComebackSummary(releases: releases(e.gameID), since: since, finished: finished)
            games[e.gameID] = .init(since: ComebackSummary.day(since), finished: finished, reason: reason?.rawValue,
                                    updates: summary.updates.map(\.id), addsSomething: summary.addsSomething)
        }
        return ComebackAlertSnapshot(games: games)
    }

    /// Writes the snapshot when it changed (after a feed refresh, on going to the background, and on a play status change).
    func publishComebackAlertSnapshot() {
        let snap = comebackAlertSnapshot
        let stored = ComebackAlertSnapshot.load()
        guard snap != stored else { return }
        let status = snap.save()
        #if INTERNAL
        // CI (comebackpush): did the write land where the extension reads it? Game ids are public feed ids.
        Logger(subsystem: "co.codeconnectors.playscribe.notify", category: "comeback")
            .notice("app wrote snapshot: \(snap.games.keys.sorted().joined(separator: ","), privacy: .public); keychain \(status, privacy: .public); reads back \(ComebackAlertSnapshot.load() == snap, privacy: .public) via \(ComebackAlertSnapshot.lastRead, privacy: .public)")
        #endif
    }

    /// The comeback page opens itself from the alert, tile or New update card once per new update: after it has shown (or "Still on a
    /// break"), only the game page's "Since your break" row reopens it until the next update.
    func comebackDue(_ gameID: String) -> Bool {
        guard let c = comebackContent(gameID), let newest = c.summary.updates.first?.id else { return false }
        return data.comebackSeen?[gameID] != newest
    }

    /// Opens the comeback page over the open game and records the newest update it covers.
    func openComeback(_ gameID: String) {
        guard nav.gameID == gameID, let c = comebackContent(gameID) else { return }
        nav.detailReleaseID = nil
        comebackPage = c
        nav.comebackOpen = true
        if let newest = c.summary.updates.first?.id { data.comebackSeen = (data.comebackSeen ?? [:]).merging([gameID: newest]) { $1 } }
    }

    /// After an alert, tile or New update card opened a game: the comeback page instead, when one is due.
    func openComebackIfDue(_ gameID: String) {
        if comebackDue(gameID) { openComeback(gameID) }
    }

    /// The page's content as it opened: "Jump back in" changes the play status, and the page stays as it was until it is left.
    var comebackPage: ComebackContent?

    func closeComeback() { nav.comebackOpen = nil; comebackPage = nil }

    /// bug-214 parity: the page is a snapshot, so a game's history arriving after it opened (a slow first launch) never reached it:
    /// one update counted where three are held. A late history re-counts the open page from the same break (its day and kind, never
    /// the play status, which "I’m playing again" may have changed); a page whose count is unchanged is left alone.
    func refreshComebackPage() {
        guard var c = comebackPage, nav.comebackOpen == true, let gameID = nav.gameID else { return }
        var s = ComebackSummary(releases: releases(gameID), since: c.summary.since, finished: c.summary.finished,
                                launches: (gameLaunches[gameID] ?? []) + (qaGameLaunches[gameID] ?? []))
        s.notesUnreadable = notesUnreadable(gameID)
        guard s.updates != c.summary.updates || s.launches != c.summary.launches || s.notesUnreadable != c.summary.notesUnreadable, !s.isEmpty, !s.finished || s.addsSomething else { return }
        c.summary = s
        comebackPage = c
    }

    /// "I’m playing again" (was "Jump back in"): the game is Playing again; the page offers Undo (bug-173).
    func comebackJumpBackIn(_ gameID: String) { setPlayStatus(gameID, .playing) }

    /// bug-173 "See what’s new": the newest update in range, as its own page; the play status is not touched.
    func comebackSeeWhatsNew(_ gameID: String) {
        guard let newest = comebackPage?.summary.updates.first?.id else { closeComeback(); return }
        closeComeback()
        openRelease(gameID: gameID, releaseID: newest)
    }

    func releases(_ gameID: String) -> [Release] {
        let now = clock
        return (data.simulated.filter { $0.gameID == gameID } + (mergedByGame[gameID] ?? []))
            // A release only the press reports shows on the game page and in its list, as "Reported on PS5" (V-4, the data model,
            // and "Reported as X on PS5"): never on the hero, never unread, never an alert (isUnread, latestOnPS5 and the deck
            // take On PS5 only). bug-178: hiding them left Astro Bot, GT7 and 12 more games reading "No PS5 updates found yet".
            .filter { $0.gameID == gameID && $0.ps5State != .pending && ($0.arrivesAt ?? .distantPast) <= now && (!qaLaunchOnly || $0.launch == true) }
            .sorted { Self.newer($0, $1, by: \.latestDate) }
    }

    /// Newest first by a date, ties broken by when the update was announced, then by id, so equal PS5 dates
    /// (a launch batch) never leave an old patch in front of the latest (Terry, 0.2.0 build 5: Enshrouded opened on patch 1).
    static func newer(_ a: Release, _ b: Release, by date: KeyPath<Release, Date>) -> Bool {
        if a[keyPath: date] != b[keyPath: date] { return a[keyPath: date] > b[keyPath: date] }
        if a.announcedAt != b.announcedAt { return a.announcedAt > b.announcedAt }
        return a.id > b.id
    }

    func release(_ gameID: String, _ releaseID: String) -> Release? {
        releases(gameID).first { $0.id == releaseID } ?? pcPatches(gameID).first { $0.id == releaseID }
    }

    func ps5Releases(_ gameID: String) -> [Release] {
        // QA (INTERNAL): "no-notes/<game>" hides the whole update history, so the hero, the tile and the game page agree.
        if qaNoReleases { return [] }
        return releases(gameID).filter(\.isPS5Listed).sorted { Self.newer($0, $1, by: \.ps5Date) }
    }

    /// True when one of the game's PS5 updates links a Steam post, so Steam's news carries its PS5 notes (bug-126).
    func steamHasPS5Notes(_ gameID: String) -> Bool {
        ps5Releases(gameID).contains { $0.links?.steamNotes != nil }
    }

    /// bug-200 (Iris, option b): the update list's two groups. PS5 updates the player can install lead, newest first; rows read as
    /// "Out on PC <date>" or "Announced <date>" (assumed from a PC post, 30+ days old) join the PC-only rows after them, by date.
    func timelineSplit(_ gameID: String, skipping: String? = nil) -> (ps5: [Release], pc: [Release]) {
        let all = ps5Releases(gameID).filter { $0.id != skipping }
        let ps5 = all.filter { $0.staleLikely() == nil }
        let pc = (pcOnlyReleases(gameID).filter { $0.id != skipping } + all.filter { $0.staleLikely() != nil }).sorted { Self.newer($0, $1, by: \.listDate) }
        return (ps5, pc)
    }

    /// bug-320 (Quinn on the live feed, Iris 2 Jan: Destiny 2 opened on a PS4 update of 2018, Diablo IV on October 2023): once the newest
    /// update only assumed on PS5, 30 days on, is more than a year newer than the newest row of the PS5 group, "PC updates" comes first and
    /// the PS5 rows follow. Nothing shorter: a PC hotfix three days newer would displace Spider-Man 2's PS5 update. A patch with no PS5 row
    /// never counts, however new: Ghost of Tsushima and Hogwarts Legacy keep their PS5 updates first (Iris and Quinn).
    func pcUpdatesLead(_ gameID: String) -> Bool {
        let split = timelineSplit(gameID)
        guard let ps5 = split.ps5.first, let pc = split.pc.first(where: \.isPS5Listed) else { return false }
        return pc.listDate.timeIntervalSince(ps5.ps5Date) > 365 * 86_400
    }

    /// The game's list from its first row down, in the order the page shows it.
    func listOrder(_ gameID: String) -> [Release] {
        let split = timelineSplit(gameID)
        return pcUpdatesLead(gameID) ? split.pc + split.ps5 : split.ps5 + split.pc
    }

    /// What the tour may open a game on. Nothing where PC updates lead its list: the tour says "This is the newest update."
    func tourReleases(_ gameID: String) -> [Release] { pcUpdatesLead(gameID) ? [] : releases(gameID) }

    /// bug-217: the newest update the app holds for a game with no confirmed PS5 update: a PC-only row ("Out on PC") or a likely row 30
    /// days old (its own stale words). One story for the tile, the list and the game page. Launch markers are history, not updates.
    func newestPCStory(_ gameID: String) -> (lead: String, day: Date)? {
        let all = releases(gameID).filter { $0.launch != true }
        let pc = all.filter { !$0.isPS5Listed }.map { (lead: "PC update", day: $0.latestDate) }
        let stale = all.compactMap { r in r.staleLikely().map { (lead: $0.lead, day: $0.day) } }
        return (pc + stale).max { $0.day < $1.day }
    }

    /// bug-319 (Jun, Gran Turismo 7): whether any of the game's updates has notes to search. With none there is no notes search field.
    /// Key changes count: the page shows them as the update's notes and search finds them (Kingdom Come: Deliverance II has only those).
    func hasNotesToSearch(_ gameID: String) -> Bool {
        releases(gameID).contains { r in r.notes.contains { !$0.items.isEmpty } || !(r.keyChanges ?? []).isEmpty }
    }

    /// bug-318 (Jun: Hogwarts Legacy's tile spoke of January 2025 when its newest PC patch is December 2026): the one update behind a
    /// "Seen on PC only" tile, for its words and its VoiceOver label alike. `newestPCStory` decides whether the tile says so; this names
    /// the newest such update, the one the game page's list puts first under it.
    func tilePCStory(_ gameID: String) -> (lead: String, day: Date)? {
        guard let listed = newestPCStory(gameID) else { return nil }
        guard let unlisted = pcPatches(gameID).first?.latestDate, unlisted > listed.day else { return listed }
        return (lead: "PC update", day: unlisted)
    }

    /// bug-320: patches live on PC that the feed gives no PS5 row at all, newest first. `releases()` leaves them out, because they are not
    /// PS5 updates and never count as new, alert or date a tile's PS5 line. The game page lists them under "PC updates" only.
    func pcPatches(_ gameID: String) -> [Release] {
        (data.simulated.filter { $0.gameID == gameID } + (mergedByGame[gameID] ?? []))
            .filter { r in r.isPCPatch && (r.arrivesAt ?? .distantPast) <= clock && !qaLaunchOnly }
            .sorted { Self.newer($0, $1, by: \.latestDate) }
    }

    /// Every update that is not a PS5 one: those `releases()` holds (not planned for PS5) and the PC patches with no PS5 row (bug-320).
    func pcOnlyReleases(_ gameID: String) -> [Release] {
        if qaNoReleases { return releases(gameID).filter { !$0.isPS5Listed } }
        return (releases(gameID).filter { !$0.isPS5Listed } + pcPatches(gameID)).sorted { Self.newer($0, $1, by: \.latestDate) }
    }

    /// The update a game's page opens on: the first row of its list (bug-340: Elden Ring opened on Patch 1.17, seen on PC only, beside a
    /// list that starts at 1.14). With no PS5 update to lead, the newest under "PC updates" where one of them was once thought likely on
    /// PS5; nil for a game with PC patches alone, whose page leads with the game itself and the list.
    func leadRelease(_ gameID: String) -> Release? { ps5Releases(gameID).isEmpty ? nil : listOrder(gameID).first }

    func isUnread(_ r: Release) -> Bool {
        // QA routes pick which updates start unread, and opening one still reads it (cover/kcd2 stayed "New update" after
        // Patch 1.5.6 was opened, Mac at cf4a8c0): the route chooses the starting state, never overrides a read.
        // Only the person's own reads count here (qaReads): the reset's 72 hour sweep marks the route's fresh updates read in the
        // store too (Mac at 09eeddb: cover/kcd2 lost KCD's lead), and must not.
        // A launch marker is history, never new (bug-061): no badge, Continue, catch-up or unread dot.
        if r.launch == true { return false }
        if qaUpdateCount > 0 { return r.ps5State == .onPS5 && qaFreshIDs().contains(r.id) && !qaReads.contains(r.id) }
        // bug-207: a row read as "Out on PC" or "Announced" (30+ days, never confirmed on PS5) is history, not new: no badge count, no dot.
        return r.ps5State == .onPS5 && r.staleLikely() == nil && data.read[r.id] == nil
    }

    func unreadCount(_ gameID: String) -> Int { releases(gameID).filter(isUnread).count }

    func latestOnPS5(_ gameID: String) -> Release? {
        // bug-200 (Jun, beta 6): a row read as "Out on PC <date>" or "Announced <date>" (assumed from a PC post, 30+ days old, never
        // confirmed on PS5) is not the game's newest PS5 update: Hogwarts Legacy's tile read "Updated Jan 2025" while its newest
        // PS5 row was 5 Jun 2024. Such rows stay in the history, but never date the tile or the sort.
        ps5Releases(gameID).first { $0.ps5State == .onPS5 && $0.staleLikely() == nil }
    }

    /// The game's newest press-reported PS5 update (not a PS4 one) when it is newer than `latest`, the date its page leads with.
    func newestReportedPS5(_ gameID: String, after latest: Release?) -> Release? {
        guard let r = ps5Releases(gameID).first(where: { $0.ps5State == .reported && $0.ps4 != true && $0.staleLikely() == nil }) else { return nil }
        guard let latest else { return r }
        return r.ps5Date > latest.ps5Date ? r : nil
    }

    func notifyLevel(_ gameID: String) -> NotifyLevel { data.notify[gameID]?.level ?? notifyDefault }
    var notifyDefault: NotifyLevel { data.notifyDefault ?? .all }
    func hasOwnNotify(_ gameID: String) -> Bool { data.notify[gameID] != nil }
    /// Library games with their own setting, for Settings' plain list.
    var notifyOverrides: [(game: CatalogGame, level: NotifyLevel)] {
        libraryRows.compactMap { r in data.notify[r.id].map { (r.game, $0.level) } }
    }

    /// App icon badge (N-8): unread On PS5 releases for games whose notifications are not Off.
    var badgeCount: Int {
        data.collection.filter { notifyLevel($0.gameID) != .off }.reduce(0) { $0 + unreadCount($1.gameID) }
    }

    var totalUnread: Int { data.collection.reduce(0) { $0 + unreadCount($1.gameID) } }

    struct LibraryRow: Identifiable, Hashable {
        var game: CatalogGame
        var status: OwnershipStatus
        var addedAt: Date
        var unread: Int
        var latest: Release?
        /// Marcus, c689dd1a: a press-reported PS5 update newer than `latest` (Gran Turismo 7's August update): the page leads with it,
        /// so the tile and the sort read it too, as "Reported on PS5 <date>". Never unread, never an alert, never the hero.
        var reported: Release?
        var id: String { game.id }
        var updatedKey: UpdatedKey {
            UpdatedKey(latest: [latest?.ps5Date, reported?.ps5Date].compactMap { $0 }.max(), releaseDate: game.releaseDate?.isoDay, name: game.name,
                       periodPassed: game.releaseState() == .periodPassed)
        }
    }

    var libraryRows: [LibraryRow] {
        let all = games
        return data.collection.compactMap { c in
            guard let g = all[c.gameID] else { return nil }
            let latest = latestOnPS5(c.gameID)
            return LibraryRow(game: g, status: c.status, addedAt: c.addedAt, unread: unreadCount(c.gameID), latest: latest,
                              reported: newestReportedPS5(c.gameID, after: latest))
        }
    }

    /// What "Recently updated on PS5" sorts on (r053-sort-recent-updated).
    struct UpdatedKey: Equatable {
        var latest: Date?      // the newest On PS5 update's date; nil when the game has none
        var releaseDate: Date? // the game's own release date, the one its tile pill shows when there is no update
        var name: String
        var periodPassed = false   // bug-308: its month, quarter or year has ended and nothing says it is out: not out yet
    }

    /// Two groups (bug-145, Iris's call, Jun's beta 4 item 86). A game's date is its newest On PS5 update or, if it has none, its release
    /// date when that is not in the future; those games come first, newest date first, so a game out today leads at today's date,
    /// matching its tile's "Released 14 Dec". Then games not out yet (soonest first, undated last). Then by name.
    /// The sort used to fall back to the date the game was ADDED (r053-sort-recent-updated); the three groups that replaced it put every
    /// no-update game under every updated one, so Silver Palace, out that day, sat below games updated in Feb 2025.
    static func updatedFirst(_ a: UpdatedKey, _ b: UpdatedKey, now: Date = .now) -> Bool {
        func date(_ k: UpdatedKey) -> Date? { k.latest ?? (k.periodPassed ? nil : k.releaseDate).flatMap { CatalogGame.releaseState(day: $0, precision: nil, now: now) != .upcoming ? $0 : nil } }
        let (da, db) = (date(a), date(b))
        switch (da, db) {
        case let (x?, y?): if x != y { return x > y }
        case (_?, nil): return true
        case (nil, _?): return false
        default:
            switch (a.releaseDate, b.releaseDate) {
            case let (x?, y?) where x != y: return x < y
            case (_?, nil): return true
            case (nil, _?): return false
            default: break
            }
        }
        return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
    }

    /// A Library name matches what was typed with or without its punctuation and spaces ("assassins creed", "spiderman", bug-115).
    static func nameMatches(_ name: String, _ key: String) -> Bool {
        let n = DisplayText.searchKey(name)
        return n.contains(key) || (key.count >= 4 && PS5Index.squashed(n).contains(PS5Index.squashed(key)))
    }

    func shownRows() -> [LibraryRow] {
        let q = DisplayText.searchKey(libraryQuery.trimmingCharacters(in: .whitespaces))
        let genre = activeGenre
        let rows = libraryRows.filter { r in
            (nav.filter.status == nil || r.status == nav.filter.status) && (q.isEmpty || Self.nameMatches(r.game.name, q))
                && (genre == nil || Self.genres(of: r.game).contains(genre!))
        }
        return Self.sortedRows(rows, by: nav.sort)
    }

    // MARK: - Genre filter (s-08-library-genre-filter, design/library-sorts/spec.md)

    /// A game's genres: its info page's, else the Upcoming feed's. Empty until that data has loaded.
    static func genres(of game: CatalogGame) -> [String] {
        guard let n = game.igdbID else { return [] }
        return GameInfoStore.shared.basics[n]?.genres ?? UpcomingStore.shared.extras[n]?.genres ?? []
    }

    /// The genres in the current view (the status chip applied, the search text not), A to Z, each with its game count.
    /// "All genres" is the menu's own first item and is not in this list.
    static func genreCounts(_ rows: [LibraryRow], genresOf: (CatalogGame) -> [String] = { genres(of: $0) }) -> [(genre: String, count: Int)] {
        var counts: [String: Int] = [:]
        for r in rows { for g in Set(genresOf(r.game)) { counts[g, default: 0] += 1 } }
        return counts.map { (genre: $0.key, count: $0.value) }
            .sorted { $0.genre.localizedStandardCompare($1.genre) == .orderedAscending }
    }

    func genreCountsInView() -> [(genre: String, count: Int)] {
        Self.genreCounts(libraryRows.filter { nav.filter.status == nil || $0.status == nav.filter.status })
    }

    /// True once every library game's genre data is here, so "no game has this genre" can be told from "not loaded yet".
    var genreDataReady: Bool {
        libraryRows.allSatisfy { r in
            guard let n = r.game.igdbID else { return true }
            return GameInfoStore.shared.basics[n] != nil || UpcomingStore.shared.extras[n] != nil
        }
    }

    /// The genre in force: the chosen one, unless the data has loaded and no game in the library has it any more (it then
    /// reads as All genres, and `resetGenreIfGone` clears the saved choice).
    var activeGenre: String? {
        guard let g = nav.genre else { return nil }
        if genreDataReady && !libraryRows.contains(where: { Self.genres(of: $0.game).contains(g) }) { return nil }
        return g
    }

    func resetGenreIfGone() { if nav.genre != nil && activeGenre == nil { nav.genre = nil } }

    /// Library tab ready: loads the info shard of every library game, so the genre menu has its genres.
    func loadLibraryGenres() async {
        for n in Set(libraryRows.compactMap(\.game.igdbID)) where GameInfoStore.shared.basics[n] == nil {
            await GameInfoStore.shared.load(igdbID: n)
        }
        resetGenreIfGone()
    }

    /// A game page's genre link: the Library on Playing with this genre and the status chip on All (spec).
    func showLibrary(genre: String) {
        nav.filter = .all
        nav.genre = genre
        libraryQuery = ""
        libraryTab = .playing
        showLibrary()
    }

    /// The four orders. Every tie falls back to Name (then id, so equal names keep one order from launch to launch).
    static func sortedRows(_ rows: [LibraryRow], by sort: LibrarySort, now: Date = .now) -> [LibraryRow] {
        func byName(_ a: LibraryRow, _ b: LibraryRow) -> Bool {
            switch a.game.name.localizedStandardCompare(b.game.name) {
            case .orderedAscending: true
            case .orderedDescending: false
            case .orderedSame: a.id < b.id
            }
        }
        switch sort {
        case .name:
            return rows.sorted(by: byName)
        case .updated:
            // Unchanged from r053 (three groups); its last tie-break is the name.
            return rows.sorted { Self.updatedFirst($0.updatedKey, $1.updatedKey, now: now) }
        case .added:
            return rows.sorted { $0.addedAt != $1.addedAt ? $0.addedAt > $1.addedAt : byName($0, $1) }
        case .released:
            // Newest first; a game with no date goes last.
            return rows.sorted { a, b in
                switch (a.game.releaseDate?.isoDay, b.game.releaseDate?.isoDay) {
                case let (x?, y?) where x != y: return x > y
                case (_?, nil): return true
                case (nil, _?): return false
                default: return byName(a, b)
                }
            }
        }
    }

    /// The Continue tile (B-4): the game with the most recent unread On PS5 release.
    var continueItem: (game: CatalogGame, release: Release)? {
        let candidates = data.collection.compactMap { c -> (CatalogGame, Release)? in
            guard let g = game(c.gameID), let r = ps5Releases(c.gameID).first(where: isUnread) else { return nil }
            return (g, r)
        }
        return candidates.max { $0.1.ps5Date < $1.1.ps5Date }.map { ($0.0, $0.1) }
    }

    /// The game whose art fronts the Library: Continue first, then the last opened game (L13).
    var featuredGame: CatalogGame? {
        if let c = continueItem { return c.game }
        let ids = [nav.lastGameID].compactMap { $0 } + data.collection.map(\.gameID)
        return ids.lazy.compactMap { id in self.entry(id) != nil ? self.game(id) : nil }.first
    }

    /// The game's Companion entries: the hand-written ones (book.json) and the feed's tips that may show (s-07-tips-app-wire).
    /// A tip shows only while the game's history holds its release with a live official or reported PS5 row (CompanionTip.entries).
    func bookEntries(_ gameID: String) -> [BookEntry] {
        fixtures.book.filter { $0.gameID == gameID } + feedWorldEntries(gameID) + feedTipEntries(gameID)
    }

    /// The feed's World entries for the game (`info/<n>.json` `world`, s-world-lite-03). A game with hand-written World entries
    /// (Dawnwalker's book.json) keeps those alone, so nothing shows twice.
    func feedWorldEntries(_ gameID: String) -> [BookEntry] {
        guard !fixtures.book.contains(where: { $0.gameID == gameID && $0.chapter == .world }),
              let n = game(gameID)?.igdbID, let world = GameInfoStore.shared.basics[n]?.world else { return [] }
        return world.compactMap { $0.entry(gameID: gameID) }
    }

    /// The feed's tips for the game, as Companion entries. Checked against the game's own history (reported rows included, which
    /// `releases()` hides) and the simulated updates a QA route adds.
    func feedTipEntries(_ gameID: String) -> [BookEntry] {
        let tips = (gameTips[gameID] ?? []) + (qaGameTips[gameID] ?? [])
        guard !tips.isEmpty else { return [] }
        let history = (gameReleases[gameID] ?? []) + data.simulated.filter { $0.gameID == gameID }
        return CompanionTip.entries(gameID: gameID, tips: tips, releases: history)
    }

    /// Every Companion entry the app can show for these games (search, bookmarks).
    func bookEntries(in gameIDs: Set<String>) -> [BookEntry] {
        fixtures.book.filter { gameIDs.contains($0.gameID) } + gameIDs.sorted().flatMap { feedWorldEntries($0) + feedTipEntries($0) }
    }

    /// A Companion entry by id, hand-written or a feed tip of a library game; nil once a tip is gone.
    func bookEntry(id: String) -> BookEntry? {
        fixtures.book.first { $0.id == id } ?? bookEntries(in: Set(data.collection.map(\.gameID))).first { $0.id == id }
    }

    /// R-7 (0.5.6): what the game has, for which sections show (GameSections).
    func sectionContent(_ gameID: String) -> GameSections.Content {
        // Illustrative entries never ship (companion-scaffold); they don't count toward the section either.
        let entries = bookEntries(gameID).filter { CompanionModel.sourceLabel(verification: $0.verification) != nil }
        let news = NewsStore.shared
        return GameSections.Content(
            worldEntries: entries.filter { $0.chapter == .world }.count,
            tipEntries: entries.filter { $0.chapter == .companion }.count,
            companionLinks: companionLinkSlots(gameID).count + (CompanionModel.facts(game(gameID)?.igdbID.flatMap { GameInfoStore.shared.basics[$0] }).isEmpty ? 0 : 1)
                + (CompanionModel.premiseLine(game(gameID)?.igdbID.flatMap { GameInfoStore.shared.basics[$0] }) == nil ? 0 : 1),
            newsCount: news.loaded.contains(gameID) && !news.failed.contains(gameID) ? (news.items[gameID] ?? []).count : nil,
            galleryItems: gallery(gameID).count)
    }

    /// Companion's Trophies and Maps slots for the game (companion-scaffold): the tiers that resolved, from the feed's links.
    func companionLinkSlots(_ gameID: String) -> [CompanionModel.Slot] {
        let links = game(gameID)?.igdbID.flatMap { GameInfoStore.shared.basics[$0] }?.links
        return CompanionModel.build(entries: [], links: links).filter {
            switch $0 { case .trophies, .maps: true; default: false }
        }
    }

    /// R-7: the game page's sections, in order; empty ones hidden.
    func chapters(_ gameID: String) -> [Chapter] {
        GameSections.visible(sectionContent(gameID), current: nav.gameID == gameID ? GameSections.canonical(nav.chapter) : nil)
    }

    /// The section the game page shows: the stored one (World reads as Companion) when it shows, else What's new.
    func section(_ gameID: String) -> Chapter { GameSections.resolve(nav.chapter, in: chapters(gameID)) }

    /// The kind the Companion section lists, or nil for every entry (the game has one kind, so no filter shows).
    func companionKind(_ gameID: String) -> BookEntry.Chapter? {
        GameSections.companionKind(nav.companionKind?[gameID], sectionContent(gameID))
    }

    func setCompanionKind(_ gameID: String, _ kind: BookEntry.Chapter) {
        nav.companionKind = (nav.companionKind ?? [:]).merging([gameID: kind]) { $1 }
    }

    /// Opens a Companion entry (a bookmark, a search hit): the game's Companion section, filtered to the entry's kind,
    /// scrolled to it.
    func openEntry(_ e: BookEntry) {
        if nav.gameID != e.gameID { openGame(e.gameID, chapter: .companion) } else { nav.chapter = .companion }
        setCompanionKind(e.gameID, e.chapter)
        nav.anchors[Self.bookKey(e.gameID, .companion)] = "entry-\(e.id)"
    }

    /// A Gallery video row was tapped (R-11): it plays in the app's own trailer player, in every pose, so Tabletop gets the
    /// transport and the reflection. Before 19 Nov the row opened its youtube.com link, which the system handed to the YouTube app
    /// (Terry: "the dawn walker ones all open in YouTube").
    /// R-11: a YouTube link opened anywhere in the app (news, notes, Links) plays in our player. True when it did; anything else
    /// goes to the system as before.
    /// Every link the app opens (R-11, s-07-in-app-browser): a YouTube video plays in our player; a web page opens in the in-app
    /// browser when the pose allows it, full screen (bug-187). True when the app handled it; false hands
    /// it to the system.
    @discardableResult
    func openLink(_ url: URL) -> Bool {
        if playVideoLink(url) { return true }
        guard InAppBrowser.opens(url, pose: livePose) else {
            Self.browserLog.notice("browser: \(self.livePose.rawValue, privacy: .public) sends the page to the system")
            return false
        }
        browserPage = BrowserPage(url: url)
        Self.browserLog.notice("browser: opened in the app in \(self.livePose.rawValue, privacy: .public)")
        return true
    }

    @discardableResult
    func playVideoLink(_ url: URL, title: String = "Video") -> Bool {
        guard let id = YouTubeLink.id(from: url) else { return false }
        trailer = (id, title, nav.gameID)
        return true
    }

    func playGalleryVideo(_ item: GalleryItem) {
        guard item.kind == .video, let id = item.youtubeID else { return }
        trailer = (id, item.title, item.gameID)
    }

    func gallery(_ gameID: String) -> [GalleryItem] {
        let items = fixtures.gallery.filter { $0.gameID == gameID }
        if !items.isEmpty { return items }
        guard let g = game(gameID) else { return [] }
        var out: [GalleryItem] = []
        if let h = g.heroAsset { out.append(GalleryItem(id: "\(gameID)-hero", gameID: gameID, kind: .artwork, asset: h, title: "Key art", alt: "\(g.name) key art")) }
        if let c = g.coverAsset { out.append(GalleryItem(id: "\(gameID)-cover", gameID: gameID, kind: .artwork, asset: c, title: "Cover", alt: "\(g.name) cover")) }
        // bug-195/196 (product owner, beta 6: GTA VI had no Gallery): the feed's official videos for every game the bundled gallery lacks,
        // the launch trailer first, as the game's basics list them. They play in our player (R-11).
        let videos = g.igdbID.flatMap { GameInfoStore.shared.basics[$0]?.videos } ?? []
        out += videos.map { v in
            GalleryItem(id: "\(gameID)-yt-\(v.youtubeId)", gameID: gameID, kind: .video, asset: "", title: v.name, alt: "\(g.name): \(v.name)",
                        href: "https://www.youtube.com/watch?v=\(v.youtubeId)")
        }
        return out
    }

    /// The artwork behind the game book: the reader's pick, else the chapter's art.
    func backdrop(_ gameID: String, chapter: Chapter, tall: Bool) -> String? {
        if let picked = data.selectedArtwork[gameID], let item = gallery(gameID).first(where: { $0.id == picked }) {
            return item.asset
        }
        guard let g = game(gameID) else { return nil }
        if let art = g.chapterArt?[chapter.rawValue] ?? g.chapterArt?["default"], art.count == 2 {
            return tall ? art[1] : art[0]
        }
        return tall ? (g.coverAsset ?? g.heroAsset) : (g.heroAsset ?? g.coverAsset)
    }

    // MARK: - Navigation

    func openGame(_ gameID: String, chapter: Chapter? = nil, releaseID: String? = nil) {
        // A game the catalogue does not hold yet (a feed id from a route, an alert or a search hit) opens as the game the
        // app already keeps for it, or the PS5 index game browsed (never added), so its page has a title, basics and the
        // Add to library control instead of opening blank (Quinn, #442: gamepage/alan-wake-2 in Closed).
        // bug-338: an "igdb-<n>" id of a bundled game opens the bundled game.
        let gameID = LibraryDuplicates.bundledID(gameID) ?? (game(gameID) == nil ? (canonicalGameID(gameID) ?? gameID) : gameID)
        var n = nav
        let sameGame = n.gameID == gameID
        // D-1 (0.5.6, Card D): Back from the game goes to where it was opened from. Sections are siblings, so switching one
        // never adds history; a second game opened from inside the Library keeps the Library as its way back.
        if n.tab != .library { n.returnTab = n.tab } else if n.gameID == nil { n.returnTab = nil }
        // bug-070: a game opened from inside another game's page stacks on it, so Back returns to that game. From another tab the
        // Library's open game is not where the reader came from, so the trail starts afresh.
        if n.tab == .library, let current = n.gameID, !sameGame {
            let trail = n.gameTrail ?? []
            n.trailChapters = Array((n.trailChapters ?? []).prefix(trail.count)) + [n.chapter]
            n.gameTrail = trail + [current]
        } else if n.tab != .library {
            n.gameTrail = nil
        }
        n.tab = .library
        if !sameGame {
            n.detailReleaseID = nil
            // bug-175 (Jun, Leah): a word typed into one game's notes search followed her into every game she opened. A search belongs
            // to the visit: a different game opens with an empty field (the scope choice is a setting and stays).
            noteQuery = ""
            noteLetter = nil
            // bug-106 (Iris): each opening lands at the top of the newest update. A game opened afresh keeps none of its reading
            // places from an earlier visit (the page, the update list, a pushed update); only the Library keeps its place (#696),
            // and Back within a visit never comes through here (closeGame, bug-070).
            let sections = Chapter.allCases.map(\.rawValue)
            var mine: Set<String> = ["list-\(gameID)"]
            for c in sections { mine.formUnion(["column-\(gameID)-\(c)", "page-\(gameID)-\(c)", "page-\(gameID)-\(c)#y", "book-\(gameID)-\(c)"]) }
            for id in releases(gameID).map(\.id) { mine.formUnion(["detail-\(id)", "detail-restore-\(id)"]) }
            n.anchors = n.anchors.filter { !mine.contains($0.key) }
        }
        n.gameID = gameID
        n.lastGameID = gameID
        // bug-072 (Terry, 25 Nov): opening a game afresh lands on its newest update (R-1), never on the section it was left on in an
        // earlier visit. `chapters` only serves Back within a visit (closeGame); it is no longer a way in.
        // R-7 (0.5.6): World is part of Companion; a routed World opens Companion.
        n.chapter = GameSections.canonical(chapter ?? (sameGame ? n.chapter : .updates))
        if let releaseID {
            n.selected = (n.selected ?? [:]).merging([gameID: releaseID]) { $1 }
            n.expanded["rel:\(releaseID)"] = true
            n.anchors[Self.bookKey(gameID, .updates)] = "rel-\(releaseID)"
        } else if !sameGame, let first = leadRelease(gameID) {
            // R-1 (Terry, 14 Nov: Cyberpunk opened on Patch 2.31, an earlier pick, not Update 2.5): a game opened afresh shows
            // its newest update; a pick only lasts for the visit.
            n.selected?[gameID] = nil
            // R-1: newest On PS5 release expanded, at the top.
            if n.expanded["rel:\(first.id)"] == nil { n.expanded["rel:\(first.id)"] = true }
        }
        nav = n
        readerIndex[gameID] = 0
        // R-6a: opening a specific update (a notification, an Updates row, a deep link) reads it at once, on every path;
        // the 1 s on-screen rule only covers an update the reader lands on without picking it. Mark as unread undoes it.
        // Opening the game itself (a tile, the hero) reads the update it lands on: the newest, expanded at the top (R-1).
        // r060 day-one: opening reads the update, so remember first whether this visit shows the day-one line (a new visit
        // starts with none, so the line is gone on the next one).
        dayOneVisit = nil
        if n.chapter == .updates, let r = releaseID.flatMap({ release(gameID, $0) }) ?? selectedRelease(gameID), isUnread(r) {
            if isDayOneAlert(r) { dayOneVisit = r.id }
            markRead(r.id)
        }
        // N-7: the pill goes only when the page it points to is the one now showing.
        if let p = pill, isViewing(p.gameID, p.releaseID) { pill = nil }
        focusReleaseID = releaseID
        focusToken += 1
    }

    /// True when the update page for this release is the one on screen: its game is open and the release is the one
    /// the Page shows or the pushed detail screen.
    func isViewing(_ gameID: String, _ releaseID: String) -> Bool {
        if nav.tab == .updates, let u = nav.updatesRelease { return u == ReleaseRef(gameID: gameID, releaseID: releaseID) }
        guard nav.tab == .library, nav.gameID == gameID else { return false }
        if nav.detailReleaseID != nil { return nav.detailReleaseID == releaseID }
        return section(gameID) == .updates && selectedRelease(gameID)?.id == releaseID
    }

    /// D-2/D-3: the release the Page shows: the one picked, else the newest On PS5 release.
    /// Honest-miss E-3: the update the reader asked for (a stored or pushed id) isn't in the history. The Page then says so; it never
    /// shows a different release in its place (Iris, #718).
    func isMissingSelection(_ gameID: String) -> Bool {
        if nav.gameID == gameID, let id = nav.detailReleaseID, release(gameID, id) == nil { return true }
        if let id = nav.selected?[gameID], release(gameID, id) == nil { return true }
        return false
    }

    func selectedRelease(_ gameID: String) -> Release? {
        if isMissingSelection(gameID) { return nil }
        if let id = nav.selected?[gameID], let r = release(gameID, id) { return r }
        // With no PS5 release the Page leads with the game's release and basics, not a PC patch.
        return leadRelease(gameID)
    }

    /// D-4: picking a release in the Contents changes the Page in place; no navigation.
    func select(_ gameID: String, releaseID: String) {
        nav.selected = (nav.selected ?? [:]).merging([gameID: releaseID]) { $1 }
        readerIndex[gameID] = 0
        if let r = release(gameID, releaseID), isUnread(r) {
            if isDayOneAlert(r) { dayOneVisit = r.id }
            markRead(r.id)
        }
    }

    /// J-1: a tap on an All updates row. Side by side (and Tabletop) the Page shows the release in place; where pushing is the
    /// layout (Closed, open portrait) the release is pushed as its own screen.
    /// Pushed, the Page underneath keeps its release, so Back returns to the update the reader was on (Terry, 14 Nov: Back
    /// showed the pushed update again, with the full page); opening it still reads it (R-6a).
    func listTap(_ gameID: String, releaseID: String, pushes: Bool) {
        guard pushes else { return select(gameID, releaseID: releaseID) }
        if let r = release(gameID, releaseID), isUnread(r) { markRead(r.id) }
        nav.detailReleaseID = releaseID
    }

    static func bookKey(_ gameID: String, _ chapter: Chapter) -> String { "book-\(gameID)-\(chapter.rawValue)" }

    /// Back from the game page (rail, toolbar, swipe): leaves the game for where it was opened from (D-1, Card D).
    func closeGame() {
        // bug-070: back to the game this one was opened from, on the chapter it was left on, before leaving the games.
        if var trail = nav.gameTrail, let previous = trail.popLast() {
            nav.detailReleaseID = nil
            nav.gameID = previous
            nav.gameTrail = trail.isEmpty ? nil : trail
            nav.lastGameID = previous
            nav.chapter = GameSections.canonical(nav.trailChapters.flatMap { $0.indices.contains(trail.count) ? $0[trail.count] : nil } ?? nav.chapters?[previous] ?? .updates)
            return
        }
        let back = nav.returnTab
        nav.gameID = nil
        nav.detailReleaseID = nil
        nav.comebackOpen = nil
        nav.returnTab = nil
        if let back { nav.tab = back }
    }

    /// J-1: leaving the one-column poses for Book or Tabletop (the standing half is view only, G-4). A pushed update (Library or
    /// Updates tab) moves onto the game's Page with its reading place, and Back still leads where it did.
    func leaveOneColumn() {
        if let u = nav.updatesRelease {
            nav.updatesRelease = nil
            if nav.tab == .updates {
                openGame(u.gameID, chapter: .updates, releaseID: u.releaseID)
                nav.pagedPush = PagedPush(ref: u, fromUpdates: true)
            }
        }
        if let id = nav.detailReleaseID, let gameID = nav.gameID {
            nav.pagedPush = PagedPush(ref: ReleaseRef(gameID: gameID, releaseID: id), fromUpdates: false)
            // The section of the pushed release being read goes with it onto the Page (0.5.6, Mac walk step 5).
            let pageKey = "page-\(gameID)-\(Chapter.updates.rawValue)"
            nav.anchors[pageKey] = nav.anchors[ReleaseDetailView.anchorKey(id)]
            nav.anchors[ReadingPlace.offsetKey(pageKey)] = nil
            select(gameID, releaseID: id)
            // Tabletop pages through sections instead of scrolling: the reader lands on the section that holds the place (bug-099).
            if let r = release(gameID, id) {
                readerIndex[gameID] = Self.readerSectionIndex(forAnchor: Self.readerPlace(anchor: nav.anchors[pageKey], seen: nav.anchors[ReleaseDetailView.seenKey(id)]), sections: readerSections(r).map(\.id))
            }
        }
        nav.detailReleaseID = nil
    }

    /// bug-156: a reader who scrolled into the body but has no section at the top yet (a pixel offset) lands on the first section
    /// in view, so unfolding to Tabletop shows a change, not the overview. At the top (no offset) nothing changes.
    static func readerPlace(anchor: String?, seen: String?) -> String? {
        guard ReadingPlace.mark(anchor) == nil, let a = anchor, let y = Double(a), y > 0, let seen else { return anchor }
        return seen
    }

    /// bug-099: where a reading place in the scrolling update page falls in Tabletop's sections. The grouped notes are the
    /// "fixes" section, the game basics are "facts"; above the first group (or with no place) it stays on the overview.
    static func readerSectionIndex(forAnchor anchor: String?, sections: [String]) -> Int {
        guard let mark = ReadingPlace.mark(anchor) else { return 0 }
        let id = mark == "mark-about" ? "facts" : "fixes"
        return sections.firstIndex(of: id) ?? 0
    }

    /// An Updates-tab push waiting for the tab to be on screen (`enterOneColumn`); not persisted.
    var pendingUpdatesRelease: ReleaseRef?

    /// Pushes the waiting Updates-tab update, if the Updates tab is still the one showing.
    func applyPendingUpdatesPush() {
        guard let ref = pendingUpdatesRelease else { return }
        pendingUpdatesRelease = nil
        if nav.tab == .updates, pushesReleases { nav.updatesRelease = ref }
    }

    /// J-1, T-5 (0.5.7 gate, Mac walk step 5): back to one column (Closed, Open portrait), the update that folding moved onto
    /// the Page is pushed again where it was, so every pose shows the same content. Only while the Page still shows it: a
    /// different pick, section or game, or Back, in Book or Tabletop is the reader's own move and stands.
    func enterOneColumn() {
        guard let p = nav.pagedPush else { return }
        nav.pagedPush = nil
        let g = p.ref.gameID
        guard nav.tab == .library, nav.gameID == g, section(g) == .updates, nav.selected?[g] == p.ref.releaseID else { return }
        if p.fromUpdates && nav.returnTab == .updates {
            // Pushed from the Updates tab: back on the Updates tab's push, so Back returns to the list (D-1).
            // The tab first; the push once the Updates tab is on screen (applyPendingUpdatesPush). Setting both in the same
            // update showed a blank pushed page in Closed (Mac at 22ad66b: a Back button over no content, three runs).
            nav.gameID = nil
            nav.returnTab = nil
            nav.tab = .updates
            pendingUpdatesRelease = p.ref
        } else {
            // The reading place goes back with it (the Page's anchor to the pushed page's).
            let pageKey = "page-\(g)-\(Chapter.updates.rawValue)"
            if let a = nav.anchors[pageKey] {
                nav.anchors[ReleaseDetailView.anchorKey(p.ref.releaseID)] = a
                nav.anchors[ReleaseDetailView.restoreKey(p.ref.releaseID)] = a   // the pushed page comes up there once (bug-075)
            }
            nav.detailReleaseID = p.ref.releaseID
        }
    }

    /// J-8, J-1: a Latest updates card opens its update. Where pushing is the layout (Closed, Open) the update page is
    /// pushed over the game's What's new, so Back returns there and then to the Library; side by side the Page shows it in
    /// place. Before #592 the card only selected the update, which in one column left the game's list on screen (Mac at
    /// abe2921e and v0.5.9: testCardAndLeafTaps landed on Dawnwalker's What's new, not Update 1.2). Opening it reads it (R-6a).
    func openFromDeck(_ gameID: String, releaseID: String) {
        openGame(gameID, chapter: .updates, releaseID: releaseID)
        if pushesReleases, let g = nav.gameID, release(g, releaseID) != nil { nav.detailReleaseID = releaseID }
    }

    /// D-1 (0.5.6, Card D, Nadia 13 Nov): an Updates-tab row pushes the update page over the list in Closed and Open
    /// portrait, so Back returns to the list in one step, at the same scroll. Side by side and in Tabletop it opens the
    /// game with that update on the Page. Opening it reads it (R-6a).
    func openFromUpdates(_ r: Release) {
        guard pushesReleases else { openGame(r.gameID, chapter: .updates, releaseID: r.id); return }
        nav.updatesRelease = ReleaseRef(gameID: r.gameID, releaseID: r.id)
        if isUnread(r) { markRead(r.id) }
        if let p = pill, isViewing(p.gameID, p.releaseID) { pill = nil }
    }

    /// The Back control's label: the screen it returns to, "Back to Updates" or "Back to Library" (Iris, 0.5.6 rail set; HIG:
    /// the previous screen's title). Glyph only on the rail, with this as its label, in every pose.
    var backTitle: String {
        if let previous = nav.gameTrail?.last { return "Back to \(game(previous)?.name ?? "previous game")" }
        return "Back to \((nav.returnTab ?? .library).title)"
    }

    /// bug-146: Back on a pushed update names where it goes: the Updates list it was opened from, or the game's page under it.
    func releaseDetailBackName(_ gameID: String) -> String {
        nav.tab == .updates ? AppTab.updates.title : game(gameID)?.name ?? AppTab.library.title
    }

    /// bug-146: Back from a pushed update, as the system Back popped it: to the Updates list, or to the game's page.
    func closeReleaseDetail() {
        if nav.tab == .updates { nav.updatesRelease = nil } else { nav.detailReleaseID = nil }
    }

    /// J-1, R-7: the one-column poses (Closed, Open portrait) push an update as its own page; Book, Open held upright (two pages,
    /// bug-125) and Tabletop show it in place on the Page.
    var pushesReleases: Bool { livePose == .closed || (livePose == .flat && !liveRightPage) }

    /// Deep link from a notification or URL (N-6, N-9).
    func openRelease(gameID: String, releaseID: String) {
        let gameID = alertGameID(gameID)
        tick()
        // bug-146 (Aiko, defect 11): opened (pill, banner, link), its alerts leave Notification Centre even when it was already read.
        NotificationService.shared.removeDelivered(releaseIDs: [releaseID])
        player = nil
        addSheetOpen = false
        if release(gameID, releaseID) == nil {
            // bug-089 (E-3, Iris): the update asked for is the selection even while it is missing, so the Page in every pose says
            // so (Loading update, then Can’t load updates with Retry) and never shows the newest update in its place.
            openGame(gameID, chapter: .updates, releaseID: releaseID)
            // Closed and Open portrait show an update as its own pushed page, so the missing one is pushed too: that page says E-3
            // (the game page under it is a list, which would otherwise show every update but the one asked for; Quinn, #739).
            if pushesReleases { nav.detailReleaseID = releaseID }
            // A cold launch from a notification can beat the game's history: fetch it, then re-resolve
            // before deciding the update is gone.
            Task {
                await refreshHistories([gameID])
                if release(gameID, releaseID) != nil { openPushed(gameID, releaseID) }
            }
        } else {
            openPushed(gameID, releaseID)
        }
    }

    /// bug-079: a notification tap opens the screen it is about, cold or warm, in every pose (NotificationRoute). No banner.
    func open(_ route: NotificationRoute) {
        // Whatever sheet was up (Settings, links) goes, so the screen the alert is about is what shows.
        settingsOpen = false
        linksSheetOpen = false
        switch route {
        case let .release(gameID, releaseID):
            openRelease(gameID: gameID, releaseID: releaseID)
            // s-09: a game on a break opens its comeback page instead (spec part 2).
            openComebackIfDue(alertGameID(gameID))
        case let .game(gameID):
            tick()
            player = nil
            addSheetOpen = false
            nav.tab = .library
            nav.returnTab = nil
            nav.gameTrail = nil
            openGame(gameID)
            nav.returnTab = nil
        case .plusCard:
            showLibrary()
            // Iris: shown even if the card is off in Settings, for this visit only (the tap is the player asking for it).
            plusCardForced = true
            plusCardFocus = true
        case .library:
            showLibrary()
            libraryAnchor = nil
        }
    }

    private func showLibrary() {
        tick()
        player = nil
        addSheetOpen = false
        nav.tab = .library
        nav.returnTab = nil
        nav.gameTrail = nil
        nav.gameID = nil
    }

    /// bug-079: the PS Plus card shows for this Library visit even when switched off, after its notification was tapped.
    var plusCardForced = false
    /// bug-079: set by a PS Plus notification tap; the Library scrolls the PS Plus card to its top, then clears it.
    var plusCardFocus = false
    /// Tabletop's Sort and Genre lists (and Book's at accessibility sizes) open inline; each opening bumps this and the Library scrolls the controls to the top so the
    /// list shows whole (AX5: the lower half is shorter than the controls and the list together).
    var libraryListOpenTick = 0

    /// N-6 (0.5.6, Card D): a notification or link opens the update page itself. Back goes to the game's What's new, then
    /// the Library, whatever tab was showing.
    private func openPushed(_ gameID: String, _ releaseID: String) {
        nav.tab = .library
        nav.returnTab = nil
        nav.gameTrail = nil
        openGame(gameID, chapter: .updates, releaseID: releaseID)
        nav.returnTab = nil
        if pushesReleases { nav.detailReleaseID = releaseID }
    }

    func handle(url: URL) {
        // playscribe://release/<gameID>/<releaseID>, or the shared universal link
        // https://playscribe.codeconnectors.co/r/<gameID>/<releaseID>
        if url.scheme == "https", url.host() == ShareText.host {
            let p = url.pathComponents.filter { $0 != "/" }
            if p.count == 3, p[0] == "r" { openRelease(gameID: p[1], releaseID: p[2]) }
            else if p.count == 2, p[0] == "g" { openGame(p[1]) }
            return
        }
        guard url.scheme == "playscribe" else { return }
        let parts = url.pathComponents.filter { $0 != "/" }
        if url.host() == "release", parts.count == 2 {
            openRelease(gameID: parts[0], releaseID: parts[1])
        } else if url.host() == "game", let id = parts.first {
            openGame(id)
        }
        #if INTERNAL
        // Internal routes so QA can script every screen in every pose with `simctl openurl`.
        // The Release configuration also defines INTERNAL, so a TestFlight or App Store build
        // (which carries a receipt) must still ignore them: any app or web page could send the URL.
        guard BuildChannel.showsInternalTools else { return }
        qaRoute = url.host()
        switch url.host() {
        case "add":
            addSheetOpen = true
            if parts.first == "scan" { addSheetMethod = .camera; simulatedScan = true }
            if parts.first == "keyboard" { addSheetMethod = .typeIt; addSearchFocus = true }
            // add/picked[/<query>] (bug-121, Jun beta 2): Type it with one game already picked and a second search typed (`+` for a space,
            // default "elden ring"), keyboard up: the "Add 1 game" button rides the keyboard's toolbar over the results.
            if parts.first == "picked", let g = fixtures.games.first {
                addSheetMethod = .typeIt; addSearchFocus = true; addKeyboardWanted = true
                let q = (parts.count > 1 ? parts[1] : "elden+ring").replacingOccurrences(of: "+", with: " ")
                addDraft = AddDraft(status: .owned, query: q, picked: [g.id: g], pickOrder: [g.id], method: .typeIt, matches: nil,
                                    custom: false, customName: "", customPlatform: .ps5, letter: nil)
            }
            // add/type (gate #592): Type it without focusing the field, as a tap on Type it in the chooser does (Tabletop shows
            // letters, not the keyboard). Plain "add" opens the chooser.
            if parts.first == "type" { addSheetMethod = .typeIt }
            // add/break (s-09-play-status): Type it, no keyboard, with "Taking a break" chosen so the reason row shows.
            if parts.first == "break" {
                addSheetMethod = .typeIt
                addDraft = AddDraft(status: .owned, query: "", picked: [:], pickOrder: [], method: .typeIt, matches: nil,
                                    custom: false, customName: "", customPlatform: .ps5, letter: nil,
                                    play: .onBreak(reason: nil, since: Date(timeIntervalSince1970: 1_786_000_000)))
                // add/break/stop (s-09-break-since-when): the tallest case, a reason and "About 3 months ago" chosen.
                if parts.count > 1, parts[1] == "stop" {
                    addDraft?.play = .onBreak(reason: .bug, since: PlayStatus.StopEstimate.threeMonths.date(from: .now))
                }
            }
            // add/finished (s-09-break-since-when): Type it, no keyboard, "Finished" with "A year or more" chosen; the row follows the chips.
            if parts.first == "finished" {
                addSheetMethod = .typeIt
                addDraft = AddDraft(status: .owned, query: "", picked: [:], pickOrder: [], method: .typeIt, matches: nil,
                                    custom: false, customName: "", customPlatform: .ps5, letter: nil,
                                    play: .finished(since: PlayStatus.StopEstimate.yearOrMore.date(from: .now)))
            }
            // add/custom/<name> (bug-148): the "Add … yourself" form with that name typed (`+` for a space), as from a search with no match.
            if parts.first == "custom" {
                addSheetMethod = .typeIt
                let name = (parts.count > 1 ? parts[1] : "dome+keeper").replacingOccurrences(of: "+", with: " ")
                addDraft = AddDraft(status: .owned, query: name, picked: [:], pickOrder: [], method: .typeIt, matches: nil,
                                    custom: true, customName: name, customPlatform: .ps5, letter: nil)
            }
            if parts.first == "say" { addSheetMethod = .sayIt; simulatedSay = parts.count > 1 ? parts[1] : "idle" }
        case "cover":   // 0.7 front cover preview (duo-closed-cover): a full deck, or cover/one for a lone update
            // cover/<game> (Iris, focal-point check): that game's newest update leads the deck, unread.
            if parts.first == "one" { resetToOneUpdateDemo() } else { resetToCoverDemo(leading: parts.first) }
            FrontCoverPreview.shared.open = true
            FrontCoverPreview.shared.openedByRoute = true
            settingsOpen = true
        case "settings":
            settingsOpen = true
            if parts.first == "quiet" { data.quietHours = QuietHours() }
            // `settings/outer`: shows the Outer display row, which a real Duo shows only once the system offers the display.
            if parts.first == "outer" { OuterCoverAvailability.shared.seen = true; OuterCoverAvailability.shared.leadsSettings = true }
            // `settings/outer/on`: the Outer cover test's two switches on, for stills (the simulator never runs the camera).
            if parts.first == "outer", parts.dropFirst().first == "on" {
                UserDefaults.standard.set(true, forKey: ReadingCamera.key)
                UserDefaults.standard.set(true, forKey: ReadingCamera.visibleKey)
                if parts.dropFirst(2).first == "test" { OuterCoverAvailability.shared.testLeadsSettings = true }
            }
        case "tag" where parts.count == 1: if let v = Verification(rawValue: parts[0]) { tagExplainer = v }
        case "library":
            nav.tab = .library; nav.gameID = nil
            // QA: `library/upcoming` and `library/playing` pick the Library's Playing / Upcoming switch;
            // `library/upcoming-seeded` also watches five upcoming games (3 out this week, 2 later) so the short sections pack.
            if parts.first == "upcoming-seeded" { resetDemo(); seedUpcomingWatchlist(); libraryTab = .upcoming }
            // `library/upcoming-today` (bug-149): the same, with the soonest game out TODAY (UTC day), the rest 1, 4, 30 and 60 days out.
            else if parts.first == "upcoming-today" { resetDemo(); seedUpcomingWatchlist(offsets: [0, 1, 4, 30, 60]); libraryTab = .upcoming }
            else if let t = parts.first.flatMap(LibraryTab.init(rawValue:)) { libraryTab = t }
        case "updates": nav.tab = .updates
        case "news": nav.tab = .news   // QA: the News tab
        case "search": nav.tab = .search
        case "video" where parts.count == 2: openGame(parts[0], releaseID: parts[1]); player = (parts[0], parts[1])
        // QA: `trailer/<youtubeID>[/<game>]` plays any YouTube video in our trailer player, as a Gallery row does (R-11), e.g. a
        // bright one for the Tabletop reflection's bright-frame check (Iris, #556).
        case "trailer" where !parts.isEmpty:
            if parts.count > 1 { openGame(parts[1]) }
            // Named as a game's fallback Gallery row is ("Trailer"), so the full-screen title reads video, then game (bug-071).
            trailer = (parts[0], parts.count > 1 ? "Trailer" : "Video", parts.count > 1 ? parts[1] : nil)
        case "video-blocked" where parts.count >= 2:
            // R-12: 150 (owner blocks other apps) by default; any other code shows the generic reason.
            qaVideoError = parts.count > 2 ? Int(parts[2]) ?? 150 : 150
            openGame(parts[0], releaseID: parts[1]); player = (parts[0], parts[1])
        case "chapter" where parts.count == 2:
            openGame(parts[0], chapter: Chapter(rawValue: parts[1]))
            // R-7: `chapter/<game>/world` opens Companion on its World filter.
            if parts[1] == Chapter.world.rawValue { setCompanionKind(parts[0], .world) }
        // `first-run/skipped`: the empty Library after "Skip for now" (bug-218: heading in full, add button on the first screen).
        case "first-run": resetToFirstRun(); if parts.first == "skipped" { data.welcomeDone = true }
        // 6b: `tour/<welcome|1|2>[/empty]`, the welcome or a step, with the demo Library or an empty one.
        case "tour":
            if parts.contains("empty") { resetToFirstRun(); data.welcomeDone = true } else { resetDemo() }
            tourWelcome = false
            switch parts.first {
            case "welcome": tourStep = nil; tourWelcome = true
            case "2": startTour(picking: false); showTourStepTwo()
            // bug-352: `tour/page/<igdbID>` is "Open a game" still up over that PS5-index game's own page (17269 Roblox: dark header, no notes).
            case "page":
                startTour(picking: false)
                if let id = parts.dropFirst().first.flatMap({ Int($0) }), let e = PS5Index.shared.entry(igdb: id) { browseGame(PS5Index.shared.game(e)) }
            // s-tour-b-01: `tour/pick[/selected]` (`/empty` leaves the Library empty): the pick-games screen, with none picked or two.
            case "pick": startTour(picking: false); tourStep = nil; tourPicking = true; if parts.contains("selected") { qaTourPicked = 2 }
            // s-tour-b-05: `tour/outer` shows the outer cover notice, as the tour's last step does.
            case "outer": outerNotice = .tour; outerNoticeDenied = parts.contains("denied")   // `tour/outer/denied`: the refused-camera words
            // s-tour-b-04: `tour/pose/<prompt|book|tabletop>` holds that pose prompt or tip on screen (fold the device to its pose).
            case "pose":
                switch parts.dropFirst().first {
                case "book": poseTip = .book; qaPoseTipWanted = .book
                case "tabletop": poseTip = .tabletop; qaPoseTipWanted = .tabletop
                default: poseTip = .bookPrompt
                }
            // s-tour-b-02: `tour/first[/<game>]` is the page "Add N games" opens: that game's newest PS5 update (the first demo game with
            // notes by default), read, with the tip under its status block.
            case "first":
                let id = parts.count > 1 ? parts[1] : (data.collection.first { Self.newestPS5HasNotes(tourReleases($0.gameID)) }?.gameID ?? "")
                if let r = Self.firstTourRelease(releases(id)) { qaHoldTourTip = true; openRelease(gameID: id, releaseID: r.id); tourTipRelease = r.id; tourResumeUpdates = true }
            // mf-02: `tour/deadend/<igdbID>[/done]` is "Add 1 game" through the real path with that PS5-index game (the CI feed has none of its
            // updates): the tour's dead end. `/done` finishes the tour at once, for the Library with the alerts offer and the Book prompt.
            case "deadend":
                resetDemo()
                data = PersistedState(collection: [])
                qaTourDeadEnd = true
                startTour()
                if let id = parts.dropFirst().first.flatMap({ Int($0) }), let e = PS5Index.shared.entry(igdb: id) {
                    finishTourPicking(adding: [PS5Index.shared.game(e)])
                    if parts.contains("done") {
                        Task { @MainActor in
                            try? await Task.sleep(for: .seconds(2))
                            while tourStep != nil { advanceTour() }
                        }
                    }
                }
            default: startTour(picking: false)
            }
        case "demo": resetDemo()
        // QA (INTERNAL, bug-157): `already-in-library` is what typing a name the library holds does: the demo Library with the
        // "Already in your library" toast showing and that game's tile highlighted, nothing added.
        case "already-in-library":
            resetDemo()
            if let g = data.collection.compactMap({ game($0.gameID) }).first { qaHoldHighlight = true; showAlreadyInLibrary(g, toastSeconds: 3600) }   // held for the still
        case "store-set":
            loadStoreSet(plus: parts.first == "plus")
            // "store-set/end": the Library scrolled as far as it goes, to check the last row clears the tab bar.
            if parts.first == "end", let last = StoreSet.gameIDs.last { nav.anchors["library"] = "lib-\(last)" }
        case "one-update": resetToOneUpdateDemo(); if parts.first == "updates" { nav.tab = .updates }   // e.g. two-update/updates: unread rows, Updates tab
        case "two-update": resetToTwoUpdateDemo(); if parts.first == "updates" { nav.tab = .updates }   // e.g. two-update/updates: unread rows, Updates tab
        case "many-updates": resetToManyUpdatesDemo(); if parts.first == "updates" { nav.tab = .updates }   // e.g. two-update/updates: unread rows, Updates tab
        case "three-update": resetToUpdateDemo(count: 3); if parts.first == "updates" { nav.tab = .updates }   // e.g. two-update/updates: unread rows, Updates tab
        case "four-update": resetToUpdateDemo(count: 4); if parts.first == "updates" { nav.tab = .updates }   // e.g. two-update/updates: unread rows, Updates tab
        case "caught-up": resetToCaughtUpDemo()
        // QA (INTERNAL, qa-route-add-game-3-updates): add a game that has three PS5 updates from the last 72 hours, through the
        // real add path, so #480 shows: one "New update" mark on its tile and a badge of 1. `add-game-3-updates/<game>` picks it.
        case "add-game-3-updates": resetToAddGameDemo(gameID: parts.first)
        // QA (INTERNAL): as add-game-3-updates with the "Added ... Undo" toast already gone, so a still shows the pinned alerts offer
        // (and the front cover under it in Closed portrait) instead of the toast holding it back. `add-game-offer/<game>`.
        // `add-game-offer[/<game>]/pill` also holds the N-7 pill, which sits above the pinned offer (bug-158).
        case "add-game-offer":
            let game = parts.first == "pill" ? nil : parts.first
            resetToAddGameDemo(gameID: game); toastClear()
            if parts.contains("pill") { holdQAPill() }
        // QA (INTERNAL, #436): "tile-states" is the one-update demo plus a "Plays on PS5" tile, a "Not on PS5" tile, and the
        // unread game turned into a Wishlist tile, so every tile pill kind shows in the Library.
        case "tile-states":
            resetToOneUpdateDemo()
            insertGame(CatalogGame(id: "qa-plays", name: "Plays As PS4 Quest", platforms: [.ps5], releasePrecision: .day,
                                   playableSince: "2021-03-12", igdbID: 990101, coverage: .none), status: .owned)
            insertGame(CatalogGame(id: "qa-notps5", name: "PC Only Tactics", platforms: [], releasePrecision: .day,
                                   releasedElsewhere: "2012-06-14", releasedElsewhereOn: "PC (Microsoft Windows)", igdbID: 990102, coverage: .none), status: .watching)
            // A TBA tile: no release date anywhere (Quinn, #436).
            insertGame(CatalogGame(id: "qa-tba", name: "To Be Announced Tales", platforms: [.ps5], releasePrecision: .tbd,
                                   igdbID: 990103, coverage: .none), status: .watching)
            if let u = libraryRows.first(where: { $0.unread > 0 }) { setStatus(u.id, .wishlist) }
            // And a read Wishlist tile (Iris: the bookmark colour on a read pill).
            if let r = libraryRows.first(where: { $0.unread == 0 && $0.latest != nil && $0.status != .wishlist }) { setStatus(r.id, .wishlist) }
            nav.tab = .library; nav.gameID = nil
        // QA (INTERNAL, bug-315): "tile-lines" is a Library with one tile for every line a tile can show, so a still proves how each breaks.
        case "tile-lines":
            resetToCaughtUpDemo()
            data = PersistedState(collection: [])
            for (i, p) in Self.everyTileLine.enumerated().reversed() {
                let id = "qa-line-\(i)"
                qaTileCaptions[id] = p
                insertGame(CatalogGame(id: id, name: "Tile \(i + 1)", platforms: [.ps5], releasePrecision: .tbd, igdbID: 990200 + i, coverage: .none),
                           status: .owned)
            }
            nav.sort = .added   // newest first: the order of the list
            showLibrary()
        // QA (INTERNAL): "no-notes/<game>": only that game in the Library with its update history hidden from the deck, so the
        // hero is the no-release card ("No PS5 updates found yet", or the untracked line). The game needs a past release date.
        // QA (INTERNAL, PP-1 guard): "parity/<game>/<tracked|untracked>[/nonotes][/nofeed]" sets the library on purpose, then opens the
        // game's page. tracked = the game is in the collection; untracked = browsed, not in it. nonotes hides the update history;
        // nofeed shows the "Playscribe isn’t tracking this game’s updates yet." line.
        case "parity" where parts.count >= 2:
            resetDemo()
            data = PersistedState(collection: [])
            guard let g = games[parts[0]] else { break }
            if parts[1] == "tracked" { addGames([g], status: .owned) }
            qaNoReleases = parts.contains("nonotes")
            qaUntracked = parts.contains("nofeed")
            if parts[1] == "tracked" { openGame(g.id, chapter: .updates) } else { browseGame(g) }
            nav.detailReleaseID = nil; linksSheetOpen = false
        // "/nosource": the bug-150 line for a game with no readable source ("Playscribe can’t get PS5 updates for this game…").
        // "no-notes-page/<game>[/untracked|/nosource]": the same, then the game's page itself (the pose parity guard needs the page, PP-1).
        // QA (INTERNAL, bug-221): "ps5-unreadable/<game>[/unflagged]": only that game, with a PC-only patch served and no PS5 row, the feed
        // flag set (the "can’t get PS5 updates" line on its hero card and page) or with /unflagged not (an indie Steam game: "No PS5
        // updates found yet"). The PC patch still lists.
        case "ps5-unreadable" where parts.count == 1 || parts.count == 2:
            resetDemo()
            data = PersistedState(collection: [])
            let gameID = parts[0]
            if let g = fixtures.games.first(where: { $0.id == gameID }) { addGames([g], status: .owned) }
            qaNoReleases = true
            if parts.count == 1 { qaPS5Unreadable = [gameID] }
            let now = Date.now
            let live = Field(value: now, verification: Verification.official, sourceID: "simulated", checkedAt: now)
            let pc = Release(
                id: "qa-ps5-unreadable-\(gameID)", gameID: gameID, displayName: "Patch 9.7", kind: .patch, kindBasis: .studio, announcedAt: now,
                notes: [], sourceIDs: [],
                platforms: [PlatformRelease(platform: .pc, status: .live, version: nil, liveAt: live, bundles: [], verification: .official)],
                headline: nil, summary: nil, keyChanges: [], simulated: true, arrivesAt: now)
            data.simulated.removeAll { $0.id == pc.id }
            data.simulated.insert(pc, at: 0)
            tick()
            openGame(gameID, chapter: .updates); nav.detailReleaseID = nil
        case "no-notes", "no-notes-page":
            guard parts.count == 1 || parts.count == 2 else { break }
            resetDemo()
            data = PersistedState(collection: [])
            if let g = fixtures.games.first(where: { $0.id == parts[0] }) { addGames([g], status: .owned) }
            qaNoReleases = true
            qaUntracked = parts.count == 2 && (parts[1] == "untracked" || parts[1] == "nosource")
            qaNoSource = parts.count == 2 && parts[1] == "nosource"
            if url.host() == "no-notes-page" { openGame(parts[0], chapter: .updates); nav.detailReleaseID = nil; linksSheetOpen = false }
        // QA (INTERNAL, bug-061): "launch-only/<game>[/page]": only that game in the Library, its history cut to the Launch marker.
        // The game needs a launch marker (dawnwalker has one). Without /page it stays on the Library; with it the game's page opens.
        case "launch-only" where !parts.isEmpty:
            resetDemo()
            data = PersistedState(collection: [])
            if let g = fixtures.games.first(where: { $0.id == parts[0] }) { addGames([g], status: .owned) }
            qaLaunchOnly = true
            if parts.count > 1, parts[1] == "page" { openGame(parts[0], chapter: .updates); nav.detailReleaseID = nil; linksSheetOpen = false }
        // QA (INTERNAL, s-09-comeback-page): "comeback/<game>[/bug|/waiting|/stuck|/drifted|/other|/finished][/yearormore]" opens that game's comeback page, the break
        // starting the day before its third newest live PS5 update (so three updates count). No reason given: no reason line.
        // bug-173: add "/major", "/hotfix" or "/mixed" for a simulated update of that kind arriving now (Simulate update's stand-in),
        // and "/3months" for a break back-dated three months (When did you stop?, #1018), in any order after the reason.
        // bug-313: a number is a game of the PS5 index by its IGDB id (133004 is Assassin's Creed Valhalla), added as a search tap adds it.
        case "comeback" where !parts.isEmpty:
            let indexed = Int(parts[0]).flatMap { PS5Index.shared.entry(igdb: $0) }.map { PS5Index.shared.game($0) }
            let gameID = indexed?.id ?? parts[0]
            if let indexed, entry(gameID) == nil { addGames([indexed], status: .owned) }
            let extra = Array(parts.dropFirst())
            // `/unsorted` (bug-224): a hotfix whose notes are one unsorted group of 7 changes, as Dawnwalker's Hotfix 1.2.1 in the feed.
            let unsorted = extra.contains("unsorted")
            // mf-01: `/launch` adds an invented free update 40 days back (Sea of Sorrow's shape), for the page's New content section.
            if extra.contains("launch") {
                let day = ISO8601DateFormatter.string(from: .now.addingTimeInterval(-40 * 86_400), timeZone: .gmt, formatOptions: [.withFullDate])
                qaGameLaunches[gameID] = [ContentLaunch(id: "qa-\(gameID)@\(day)", name: "Sea of Sorrow (invented)", kind: .freeUpdate, date: day)]
            }
            if let sim = extra.compactMap(SimKind.init(rawValue:)).first ?? (unsorted || extra.contains("difficulty") ? .hotfix : nil) {
                if entry(gameID) == nil, let g = fixtures.games.first(where: { $0.id == gameID }) { addGames([g], status: .owned) }
                var r = simulatedRelease(gameID: gameID, kind: sim, arrives: .now.addingTimeInterval(-60))
                if unsorted {
                    r.notes = [NoteSection(title: "Changes", items: (1...7).map {
                        NoteItem(text: "Multiple optimization changes to reduce Out of Memory crashes across all platforms (\($0))", spoiler: nil) })]
                }
                // s-082: `/difficulty` adds one line about difficulty at the end of the simulated hotfix, the shape no bundled game has.
                // `/alone` starts the break yesterday, so only that hotfix counts and the line is its one new change.
                if extra.contains("difficulty") {
                    var easy = NoteItem(text: "Added an Easy difficulty, which you can choose at any time (invented)", spoiler: nil)
                    easy.category = "new"
                    r.notes.append(NoteSection(title: "Options", items: [easy]))
                }
                data.simulated.removeAll { $0.gameID == gameID }
                data.simulated.insert(r, at: 0)
            }
            func liveCount() -> Int { releases(gameID).filter { $0.platforms.contains { $0.platform == .ps5 && $0.status == .live } && $0.ps4 != true }.count }
            func sinceDate() -> Date {
                let live = releases(gameID).filter { $0.platforms.contains { $0.platform == .ps5 && $0.status == .live } && $0.ps4 != true }
                    .sorted { $0.announcedAt > $1.announcedAt }
                return extra.contains("yearormore") ? PlayStatus.openEnded
                    : extra.contains("alone") ? Date.now.addingTimeInterval(-86_400)
                    : extra.contains("3months") ? Date.now.addingTimeInterval(-90 * 86_400)
                    : (live.prefix(3).last?.announcedAt ?? .now).addingTimeInterval(-86_400)
            }
            let since = sinceDate()
            let kind = extra.first { ["bug", "waiting", "stuck", "drifted", "other", "finished"].contains($0) } ?? ""
            func applyStatus(_ since: Date) {
                setPlayStatus(gameID, kind == "finished" ? .finished(since: since)
                              : .onBreak(reason: ([String: BreakReason](uniqueKeysWithValues: [("bug", .bug), ("waiting", .waitingForContent), ("stuck", .stuck), ("drifted", .drifted), ("other", .other)]))[kind], since: since), dated: true)
            }
            if entry(gameID) == nil, let g = fixtures.games.first(where: { $0.id == gameID }) { addGames([g], status: .owned) }
            setStatus(gameID, .owned)
            applyStatus(since)
            // bug-214 parity (Iris): the route measures "three updates back" from the releases held when it runs. A first launch holds
            // only the latest feed (one update); a later one holds the cached history (three), so the same route showed different
            // counts. Re-measure as the game's history arrives, for the first 12 s, and log each count.
            let launchCount = liveCount()
            qaComebackNote = "held \(launchCount) live PS5 updates at launch"
            Self.qaLog("comeback route: \(gameID) live PS5 updates held at launch \(launchCount)")
            if !extra.contains("yearormore"), !extra.contains("3months") {
                Task { @MainActor in
                    // Cause (bug-214 parity): histories load only for games already in the Library when the feed refreshes, and this
                    // route adds the game after that refresh, so a first launch never gets its history. Load it, then measure.
                    await refreshHistories([gameID], reuseRecentIndex: true)
                    qaComebackNote = "held \(liveCount()) live PS5 updates after history load, held at launch \(launchCount)"
                    Self.qaLog("comeback route: \(gameID) \(qaComebackNote)")
                    applyStatus(sinceDate()); if nav.comebackOpen == true { openComeback(gameID) }
                    var last = liveCount()
                    for _ in 0..<24 {
                        try? await Task.sleep(for: .milliseconds(500))
                        let n = liveCount()
                        if n != last {
                            last = n
                            Self.qaLog("comeback route: \(gameID) live PS5 updates now \(n); since re-measured")
                            applyStatus(sinceDate()); if nav.comebackOpen == true { openComeback(gameID) }
                        }
                    }
                }
            }
            data.comebackSeen?[gameID] = nil
            openGame(gameID, chapter: .updates)
            openComeback(gameID)
        case "plus-demo": resetDemo(); PlusStore.shared.qaShowDemoMonth()
        // QA (INTERNAL, s-07-library-sorts): "sort/<updated|added|released|name>" is the demo Library with that sort active.
        case "sort" where parts.count == 1:
            resetDemo()
            if let sort = LibrarySort(rawValue: parts[0]) { nav.sort = sort }
            showLibrary()
        // QA (INTERNAL, s-08-library-genre-filter): "genre/<genre>[/<sort>]" is the demo Library with that genre chosen ("+" stands
        // for a space: Role-playing+(RPG)) and optionally a sort. With no genre data loaded (no network) the list is empty, which is
        // the empty state: "No <genre> games in All" and Show all genres.
        case "genre" where !parts.isEmpty:
            resetDemo()
            nav.genre = parts[0].replacingOccurrences(of: "+", with: " ")
            if parts.count > 1, let sort = LibrarySort(rawValue: parts[1]) { nav.sort = sort }
            showLibrary()
        // "pill/likely" (copy-alert-steam-only-likely-on-ps5): first a simulated Dawnwalker update seen only on Steam (assumed), so the
        // held pill reads "New update, likely on PS5: …" and the Library line the same.
        case "pill" where parts.first == "likely":
            let now = Date.now
            let live = Field(value: now, verification: Verification.official, sourceID: "simulated", checkedAt: now)
            let release = Release(
                id: "qa-pill-likely", gameID: "dawnwalker", displayName: "Update 1.3.1", kind: .patch, kindBasis: .studio,
                announcedAt: now, notes: [NoteSection(title: "Fixes", items: [NoteItem(text: "Fixes a crash on first load.")])], sourceIDs: [],
                platforms: [PlatformRelease(platform: .ps5, status: .live, liveAt: live, verification: .assumed)],
                headline: nil, summary: nil, keyChanges: [], simulated: true, arrivesAt: now)
            data.simulated.removeAll { $0.id == release.id }
            data.simulated.insert(release, at: 0)
            tick()
            holdQAPill()
        case "pill": holdQAPill(notesArrived: parts.first == "notes")
        // QA (INTERNAL, B-10): "quick/tip" shows the press-and-hold tip; "quick/undo" removes the first game so the
        // 6 s Undo toast shows. The long-press menu and the yellow Wishlist disc show on the demo library as is.
        case "quick" where parts.first == "tip": resetDemo(); nav.anchors["library"] = "lib-kcd2"; showPressTipIfNeeded(force: true)
        // QA (INTERNAL): "upcoming-demo" opens Library > Upcoming with watched games, one with a long name, so the AX rows can be judged.
        case "upcoming-demo": resetDemo(); seedUpcomingDemo()
        case "quick" where parts.first == "wishlist":
            resetDemo()
            setStatus("kcd2", .wishlist); setStatus("control-resonant", .wishlist)
            nav.anchors["library"] = "lib-kcd2"   // scroll the grid into view, clear of the tab capsule
        case "quick" where parts.first == "undo":
            resetDemo()
            nav.anchors["library"] = "lib-kcd2"
            if let id = data.collection.first(where: { $0.status == .wishlist })?.gameID ?? data.collection.first?.gameID { removeGame(id) }
            // `quick/undo/hold`: the Removed toast stays, so a still can show its action stacking under the text (bug-218).
            // A new token: the 6 s timer of the first toast would otherwise still clear this one.
            if parts.contains("hold"), var t = toast { t.seconds = 3600; t.token = UUID(); show(t) }
        case "long-text": qaLongText = true
        case "plus": nav.tab = .library; nav.gameID = nil; PlusStore.shared.setQA(parts.first ?? "3")
        case "spoiler-demo": openSpoilerDemo(shown: parts.first == "shown")
        case "overlay": showDebugOverlay.toggle(); FoldAuditSwitch.enabled = true
        // QA (INTERNAL, s-07-in-app-browser): "browser" opens a page 30 s after launch, as a link row would, so a script can fold
        // the device first and see that pose's route (full screen, form sheet, or the default browser).
        case "browser":
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(30))
                // Book and Tabletop: openLink declines, so hand the page to the system, as a row's OpenURLAction does.
                if let url = URL(string: "https://example.com/"), self?.openLink(url) == false { await UIApplication.shared.open(url) }
            }
        case "simulate" where parts.count == 2:
            Task {
                // Never wait on the permission prompt for good: f526773, a fresh sim, locked screen: no prompt was presented, the
                // request never returned and nothing was scheduled in 40 s ("qa-schedule: none"). Ask, give the prompt 8 s, then
                // schedule anyway: a pending request is delivered once permission is granted, and the test reports the status.
                // 5000f21 on the Mac: the add ran before permission landed ("auth 0") or failed with "Source is not authorized"
                // even at "auth 2". So read the real status first (the property starts at .notDetermined, not at the truth), ask
                // once, and schedule only when it reads authorized, waiting up to 120 s for a late prompt (r053-deflake-notification-tap).
                await NotificationService.shared.refreshAuthorization()
                if NotificationService.shared.authorization == .notDetermined {
                    Task { _ = await NotificationService.shared.requestAuthorization() }
                }
                var waited = 0
                while NotificationService.shared.authorization == .notDetermined, waited < 240 {
                    try? await Task.sleep(for: .milliseconds(500)); waited += 1
                }
                let ok = NotificationService.shared.authorization == .authorized || NotificationService.shared.authorization == .provisional
                guard ok else {
                    NotificationService.shared.qaScheduleLog = "not scheduled: notification permission is \(NotificationService.shared.authorization.rawValue) after \(waited / 2) s"
                    return
                }
                // QA: earlier runs leave their notifications in Notification Center and on the lock screen; the test taps
                // "the Dawnwalker row", so sweep them first and there is exactly one (e411c788: taps landed on a stale pile).
                UNUserNotificationCenter.current().removeAllDeliveredNotifications()
                simulateUpdate(gameID: parts[0], kind: SimKind(rawValue: parts[1]) ?? .major, delay: 3)
            }
        case "links" where parts.count == 1: openGame(parts[0]); linksSheetOpen = true
        // QA (INTERNAL): "dayone/<game>" is the two-update demo plus an unread day-one patch, live and official on PS5, for that
        // game (added to the library if it is not there), staying on the Library: the deck shows "Day-one patch" beside a normal
        // "New update" card and the game page shows the one-line note. Reading still clears it (qaReads), so the
        // second-visit still shows the line and chip gone (r060-dayone-patch-alert-app, Iris's 7 stills).
        // `dayone/<game>/open` then opens that update on the game page, as a tap on its card does (the Tabletop UI test).
        case "dayone" where parts.count == 1 || (parts.count == 2 && parts[1] == "open"):
            let gameID = parts[0]
            resetToTwoUpdateDemo()
            if !data.collection.contains(where: { $0.gameID == gameID }), let game = fixtures.games.first(where: { $0.id == gameID }) {
                addGames([game], status: .owned)
            }
            let now = Date.now
            let release = Release(
                id: "qa-dayone-\(gameID)", gameID: gameID, displayName: "Day one patch", kind: .dayOne, kindBasis: .studio,
                announcedAt: now, notes: [NoteSection(title: "Fixes", items: [NoteItem(text: "Fixes a crash on first load.")])], sourceIDs: [],
                platforms: [PlatformRelease(platform: .ps5, status: .live,
                                            version: Field(value: "1.001", verification: .official, sourceID: "simulated", checkedAt: now),
                                            liveAt: Field(value: now, verification: .official, sourceID: "simulated", checkedAt: now),
                                            bundles: [], verification: .official)],
                headline: "Stability and performance fixes for launch", summary: "QA fixture. Not a real release.", keyChanges: [],
                simulated: true, arrivesAt: now)
            data.simulated.removeAll { $0.id == release.id }
            data.simulated.insert(release, at: 0)
            // releases() hides anything arriving after the model's clock, which was set before this release existed (CI unit run
            // 43372143693: no day-one card). Move the clock on, and choose the fresh cards again now the release is there.
            tick()
            qaFreshCache = nil
            if parts.count == 2 { openGame(gameID, chapter: .updates, releaseID: release.id) }
        // QA (INTERNAL, r054-closed-ax5-hero-headline-4-lines, J-5d): "long-hero/<game>" stays on the Library with an unread, live and
        // official PS5 update whose headline is the longest real one (Dawnwalker's "Respec with Draught of Mind Rebirth, a new Story
        // mode and larger subtitles"), so it leads the Latest updates hero and the 4-line cap can be shot at rest, no swipes.
        case "long-hero" where parts.count == 1:
            let gameID = parts[0]
            resetToTwoUpdateDemo()
            if !data.collection.contains(where: { $0.gameID == gameID }), let game = fixtures.games.first(where: { $0.id == gameID }) {
                addGames([game], status: .owned)
            }
            let now = Date.now
            let release = Release(
                id: "qa-long-hero-\(gameID)", gameID: gameID, displayName: "Update 1.4", kind: .patch, kindBasis: .studio,
                announcedAt: now, notes: [], sourceIDs: [],
                platforms: [PlatformRelease(platform: .ps5, status: .live,
                                            version: Field(value: "1.004", verification: .official, sourceID: "simulated", checkedAt: now),
                                            liveAt: Field(value: now, verification: .official, sourceID: "simulated", checkedAt: now),
                                            bundles: [], verification: .official)],
                headline: "Respec with Draught of Mind Rebirth, a new Story mode and larger subtitles",
                summary: "QA fixture. Not a real release.", keyChanges: [], simulated: true, arrivesAt: now)
            data.simulated.removeAll { $0.id == release.id }
            data.simulated.insert(release, at: 0)
            tick()
            qaFreshCache = nil
        // QA (INTERNAL): a PS5 update with a very long invented title, to exercise the share-button guard on the release page
        // (r054: a title past 4 lines at AX drops the button to its own row).
        case "long-title" where parts.count == 1:
            let gameID = parts[0]
            let now = Date.now
            let release = Release(
                id: "qa-long-title-\(gameID)", gameID: gameID,
                displayName: "The Grand Autumn Rebalancing, Quality of Life and Stability Update, Including Every Hotfix Since Launch",
                kind: .major, kindBasis: .studio, announcedAt: now, notes: [], sourceIDs: [],
                platforms: [PlatformRelease(platform: .ps5, status: .live,
                                            version: Field(value: "9.9", verification: .official, sourceID: "simulated", checkedAt: now),
                                            liveAt: Field(value: now, verification: .official, sourceID: "simulated", checkedAt: now),
                                            bundles: [], verification: .official)],
                headline: "A long invented title for layout checks", summary: "QA fixture. Not a real release.", keyChanges: [],
                simulated: true, arrivesAt: now)
            data.simulated.removeAll { $0.id == release.id }
            data.simulated.insert(release, at: 0)
            openRelease(gameID: gameID, releaseID: release.id)
        // QA (INTERNAL, bug-265): "samename/<game>" opens an update shaped like Stardew Valley 1.6.15: two sections whose lines are typed both new and
        // fixed, so each title stands under New and under Fixed (R-5a). Opening one group must leave the other shut.
        case "samename" where parts.count == 1:
            let gameID = parts[0]
            let now = Date.now
            let item = { (t: String, c: String) -> NoteItem in var i = NoteItem(text: t); i.category = c; return i }
            let release = Release(
                id: "qa-samename-\(gameID)", gameID: gameID,
                displayName: "Same Names Update", kind: .major, kindBasis: .studio, announcedAt: now,
                notes: [
                    NoteSection(title: "Quality of life changes", items: [item("Added a button to sort the chest by name.", "new"), item("Fixed the cursor jumping in the shop menu.", "fixed")]),
                    NoteSection(title: "Changes for modded players", items: [item("Added a setting for mods to list their own tabs.", "new"), item("Fixed a mod that failed to load its textures.", "fixed")]),
                ],
                sourceIDs: [],
                platforms: [PlatformRelease(platform: .ps5, status: .live,
                                            version: Field(value: "9.9", verification: .official, sourceID: "simulated", checkedAt: now),
                                            liveAt: Field(value: now, verification: .official, sourceID: "simulated", checkedAt: now),
                                            bundles: [], verification: .official)],
                headline: "Quality of life changes", summary: "QA fixture. Not a real release.", keyChanges: [],
                simulated: true, arrivesAt: now.addingTimeInterval(-60))
            nav.expanded = nav.expanded.filter { !$0.key.hasPrefix("cat:\(release.id):") }   // every group shut: open ones are saved between launches
            data.simulated.removeAll { $0.id == release.id }
            data.simulated.insert(release, at: 0)
            tick()
            openRelease(gameID: gameID, releaseID: release.id)
        // QA (INTERNAL, bug-notes-alert-structure-spoilers): "notes-structure/<game>" opens an update whose notes have the post's own
        // sub-headings as groups (a name with a dash, a fixes group) and one group that is all spoiler lines, which reads "Hidden for spoilers".
        case "notes-structure" where parts.count == 1 || (parts.count == 2 && parts[1] == "scrolled"):
            let gameID = parts[0]
            let now = Date.now
            // Already due: an update that arrives a second later is not found by openRelease, which pushes the Missing page first and eats the restore place.
            let due = now.addingTimeInterval(-60)
            let item = { (t: String, spoiler: Bool) in NoteItem(text: t, spoiler: spoiler ? true : nil) }
            let release = Release(
                id: "qa-notes-structure-\(gameID)", gameID: gameID,
                displayName: "Speed Legends Update", kind: .major, kindBasis: .studio, announcedAt: now,
                notes: [
                    NoteSection(title: "Multiplayer Balance – Nik Skandaro", items: [item("Power to Thrusters trait lasts for 15s (previously 10s).", false), item("Keep your Cool trait now works in fourth position or lower.", false)]),
                    NoteSection(title: "Multiplayer Improvements and Fixes", items: [item("Fixed an issue where a player could lose credits in multiplayer.", false), item("Improved the presentation of the tournament results screen.", false)]),
                    NoteSection(title: "Story changes", items: [item("A hidden character now joins the final race.", true), item("The ending cutscene was extended.", true)]),
                ],
                sourceIDs: [],
                platforms: [PlatformRelease(platform: .ps5, status: .live,
                                            version: Field(value: "9.9", verification: .official, sourceID: "simulated", checkedAt: now),
                                            liveAt: Field(value: now, verification: .official, sourceID: "simulated", checkedAt: now),
                                            bundles: [], verification: .official)],
                headline: "Power to Thrusters trait lasts for 15s (previously 10s)", summary: "QA fixture. Not a real release.", keyChanges: [],
                simulated: true, arrivesAt: due)
            data.simulated.removeAll { $0.id == release.id }
            data.simulated.insert(release, at: 0)
            // "/scrolled": the page opens at its first change group, so the sub-headed groups and "Hidden for spoilers" are on screen
            // at every size (the reading place the page restores, as after a pose change).
            // The pushed update page (Closed, Tabletop) restores from `detail-restore-<id>` once; the Page (Open, Book) from `page-<game>-<section>`.
            tick()
            NotificationService.shared.qaScheduleLog += "; notes-structure: found \(self.release(gameID, release.id) != nil)"
            openRelease(gameID: gameID, releaseID: release.id)
            // Set after the open: opening a game afresh drops that game's reading places (bug-106), which is why the keys set before
            // it never reached the page (diagnostic "restore none").
            if parts.count == 2 {
                let place = ReadingPlace.encode("mark-\(release.id)-\(ChangeKind.fixed.rawValue)")
                nav.anchors[ReleaseDetailView.restoreKey(release.id)] = place
                nav.anchors["page-\(gameID)-\(section(gameID).rawValue)"] = place
            }
        // QA (INTERNAL, copy-update-list-year-and-reported): "ps4-update/<game>" opens a PS4 patch on a PS5 row (reported, not official),
        // whose PS5 line reads "PS4 update, plays on PS5", in the game's update list and on its page.
        case "ps4-update" where parts.count == 1:
            let gameID = parts[0]
            let now = Date.now
            var release = Release(
                id: "qa-ps4-update-\(gameID)", gameID: gameID, displayName: "Patch 9.8",
                kind: .patch, kindBasis: .studio, announcedAt: now,
                notes: [NoteSection(title: "Fixes", items: [NoteItem(text: "Fixes a crash on first load.")])], sourceIDs: [],
                platforms: [PlatformRelease(platform: .ps5, status: .live,
                                            version: nil,
                                            liveAt: Field(value: now, verification: .reported, sourceID: "simulated", checkedAt: now),
                                            bundles: [], verification: .reported)],
                headline: "A PS4 patch that plays on PS5", summary: nil, keyChanges: [], simulated: true, arrivesAt: now)
            release.ps4 = true
            data.simulated.removeAll { $0.id == release.id }
            data.simulated.insert(release, at: 0)
            openRelease(gameID: gameID, releaseID: release.id)
        // QA (INTERNAL, honest-miss): "pc-only/<game>[/page]" adds a PC-only patch newer than everything the game has, so the game
        // page says its newest patch is PC only; without `/page` it opens that patch's update page (the PC-only band).
        // "no-notes-update/<game>[/page]" adds a live PS5 update with no notes (state 1), likewise.
        // "/old" (s-notes-alert-app-copy): the update went live four days ago, outside the 72 hour window, so the page shows the plain
        // "No patch notes found" line instead of the "on the way" one.
        // "/not-held" (bug-344): four days old too, with its notes on a publisher's page we link but don't hold.
        case "pc-only" where parts.count == 1 || parts.count == 2, "no-notes-update" where parts.count == 1 || parts.count == 2:
            let gameID = parts[0]
            let pc = url.host() == "pc-only"
            let now = Date.now
            let notHeld = parts.contains("not-held")
            let old = parts.contains("old") || notHeld
            let live = Field(value: old ? now.addingTimeInterval(-4 * 86_400) : now, verification: Verification.official, sourceID: "simulated", checkedAt: now)
            // A PC-only patch: live on PC, and the PS5 row says not planned (a release with no PS5 row at all is hidden from the
            // game's history; ps5State). A PS5 patch: live and official on PS5.
            let platforms = pc
                ? [PlatformRelease(platform: .pc, status: .live, version: nil, liveAt: live, bundles: [], verification: .official),
                   PlatformRelease(platform: .ps5, status: .notPlanned, version: nil, liveAt: nil, bundles: [], verification: .official)]
                : [PlatformRelease(platform: .ps5, status: .live, version: nil, liveAt: live, bundles: [], verification: .official)]
            var release = Release(
                id: "qa-\(url.host() ?? "x")-\(gameID)", gameID: gameID, displayName: pc ? "Patch 9.7" : "Update 9.6",
                kind: .patch, kindBasis: .studio, announcedAt: now, notes: [], sourceIDs: notHeld ? ["ps5-confirmed"] : [],
                platforms: platforms,
                headline: nil, summary: nil, keyChanges: [], simulated: true, arrivesAt: now)
            if notHeld { release.links = Release.Links(steamNotes: nil, ps5Page: URL(string: "https://www.bandainamcoent.com/news")) }
            data.simulated.removeAll { $0.id == release.id }
            data.simulated.insert(release, at: 0)
            tick()   // releases() hides anything arriving after the model's clock
            // `pc-only/<game>/library` (bug-217): the Library, whose tile for the game reads "Out on PC <date>".
            if parts.contains("library") { showLibrary(); nav.anchors["library"] = "lib-\(gameID)" }   // scrolls the grid to that tile
            else if parts.count == 2 && !old { openGame(gameID, chapter: .updates); nav.detailReleaseID = nil }
            else { openRelease(gameID: gameID, releaseID: release.id) }
        // QA (INTERNAL, bug-143): "no-notes-run/<game>[/<n>]" adds n (default 6) live PS5 updates with no notes, an hour apart, newer
        // than everything the game has, then opens its game page: one "No patch notes found yet for the last n PS5 updates." line over rows
        // that leave out their own "No notes".
        // `/unreadable` (bug-169): the same, for a game whose notes no allowed source carries (Fortnite): the honest lines.
        // `/open` with it opens the newest update's page instead of the game page.
        case "no-notes-run" where parts.count >= 1:
            let gameID = parts[0], n = max(1, min(12, Int(parts.count >= 2 ? parts[1] : "6") ?? 6))
            if parts.contains("unreadable") { qaNotesUnreadable.insert(gameID) }
            if parts.contains("link") { qaNotesLink[gameID] = URL(string: "https://www.example.com/news") }
            let now = Date.now
            for i in 0..<n {
                let at = now.addingTimeInterval(-Double(i) * 3_600)
                let live = Field(value: at, verification: Verification.official, sourceID: "simulated", checkedAt: now)
                let release = Release(
                    id: "qa-no-notes-run-\(gameID)-\(i)", gameID: gameID, displayName: "Update 4\(9 - i).00",
                    kind: .patch, kindBasis: .studio, announcedAt: at, notes: [], sourceIDs: [],
                    platforms: [PlatformRelease(platform: .ps5, status: .live, version: nil, liveAt: live, bundles: [], verification: .official)],
                    headline: nil, summary: nil, keyChanges: [], simulated: true, arrivesAt: at)
                data.simulated.removeAll { $0.id == release.id }
                data.simulated.insert(release, at: 0)
            }
            tick()
            // `/updates` (bug-202): the Updates tab instead, where the run folds into one row.
            if parts.contains("updates") { nav.tab = .updates }
            else { openGame(gameID, chapter: .updates); nav.detailReleaseID = parts.contains("open") ? "qa-no-notes-run-\(gameID)-0" : nil }
        // QA (INTERNAL, honest-miss state 3): "unreachable/<game>[/never]" says the feed could not read the game's sources; its time line
        // reads "Couldn’t check for new PS5 updates since <date>." (two days ago; "/never": no date). `/page` opens the game's page.
        case "unreachable" where parts.count >= 1:
            qaUnreachable[parts[0]] = .init(since: parts.contains("never") ? nil : Date.now.addingTimeInterval(-2 * 86_400))
            openGame(parts[0], chapter: .updates)
            tick()
        // QA (INTERNAL, source on add): "source-on-add/<game>/<searching|searching15|nothing|failed|found>[/library]" sets the game's state
        // with no request or polling: searching at 0 s, or already 15 s in (the second line), the 2-minute fallback, the failed request
        // with Retry, or found (the game's own updates). The game page opens, or with /library the Library (tile and deck card). The
        // game's history is hidden and the feed treated as not following it, as an added game outside the registry is.
        case "source-on-add" where parts.count >= 2:
            resetDemo()
            data = PersistedState(collection: [])
            if let g = fixtures.games.first(where: { $0.id == parts[0] }) { addGames([g], status: .owned) }
            qaNoReleases = parts[1] != "found"
            qaUntracked = parts[1] != "found"
            let phase: SourceSearch.Phase = switch parts[1] {
            case "nothing": .nothingFound(checkedAt: .now.addingTimeInterval(-60))
            case "failed": .requestFailed
            case "found": .found
            default: .searching
            }
            // "searching" holds at 0 s (the clock starts in the future, so the second line never shows however long the shot takes);
            // "searching15" is 15 s in, past the 10 s the second line waits for.
            sourceSearches[parts[0]] = SourceSearch(startedAt: .now.addingTimeInterval(parts[1] == "searching15" ? -15 : 3600), phase: phase)
            if !parts.contains("library") { openGame(parts[0], chapter: .updates); nav.detailReleaseID = nil; linksSheetOpen = false }
        // QA (INTERNAL, bug-089): "missing-update/<game>" leaves the game's update page open on a release that isn't there, as a
        // relaunch does when the feed has dropped the release: Loading update after 0.5 s, then "Can’t load updates" with Retry.
        case "missing-update" where parts.count == 1:
            openGame(parts[0], chapter: .updates)
            nav.detailReleaseID = "qa-missing-update"
        // QA (INTERNAL, bug-078): "no-headline/<game>" opens a live PS5 update that has notes and no headline, so the page
        // shows no second line under the title (never a filler such as "Fixes and tuning").
        case "no-headline" where parts.count == 1:
            let gameID = parts[0]
            let now = Date.now
            let release = Release(
                id: "qa-no-headline-\(gameID)", gameID: gameID, displayName: "Patch 9.9",
                kind: .major, kindBasis: .studio, announcedAt: now,
                notes: [NoteSection(title: "Fixes", items: [NoteItem(text: "Fixes a crash on first load.")])], sourceIDs: [],
                platforms: [PlatformRelease(platform: .ps5, status: .live,
                                            version: Field(value: "9.9", verification: .official, sourceID: "simulated", checkedAt: now),
                                            liveAt: Field(value: now, verification: .official, sourceID: "simulated", checkedAt: now),
                                            bundles: [], verification: .official)],
                headline: nil, summary: nil, keyChanges: [], simulated: true, arrivesAt: now)
            data.simulated.removeAll { $0.id == release.id }
            data.simulated.insert(release, at: 0)
            openRelease(gameID: gameID, releaseID: release.id)
        // QA (INTERNAL, 0.5.6 Card B): "ps5-state/<game>/<live|live-version|live-reported|live-assumed|live-pending|announced|not-planned|none>" opens a simulated update in
        // that PS5 state, so every status wording can be shot without the network. live-version carries a PS5 number (01.004.000)
        // and a PC number is on the page's PC row (never shown as PS5's). The name is neutral so no PC number reads as PS5's.
        // "none" (no PS5 row) is `.pending`, which `releases()` hides, so no page opens: that wording is unit-tested only.
        // bug-154: a last part "stale" reads the PS5 status six days ago, so Details shows "Status as of <date>" under Status.
        // bug-167: a last part "old" dates the update 40 days ago, so a likely state reads "Out on PC <date>" or "Announced <date>".
        // "olddiff" is the same with the PC post two days before the PS5 day, so the update page keeps the PC date (Iris on #1039).
        case "ps5-state" where parts.count == 2 || (parts.count == 3 && ["stale", "old", "olddiff", "week"].contains(parts[2])):
            let gameID = parts[0], state = parts[1]
            let now = Date.now
            // bug-206: "week" dates the update 8 days ago, so a likely state adds "Not confirmed by the publisher." (still "Likely on PS5").
            let day = parts.count == 3 && parts[2].hasPrefix("old") ? now.addingTimeInterval(-40 * 86_400)
                : parts.count == 3 && parts[2] == "week" ? now.addingTimeInterval(-8 * 86_400) : now
            let pcDay = parts.count == 3 && parts[2] == "olddiff" ? day.addingTimeInterval(-2 * 86_400) : day
            func text(_ v: String) -> Field<String> { Field(value: v, verification: .official, sourceID: "simulated", checkedAt: now) }
            let liveAt = Field(value: day, verification: .official, sourceID: "simulated",
                               checkedAt: parts.count == 3 && parts[2] == "stale" ? now.addingTimeInterval(-6 * 86_400) : now)
            let pcLiveAt = Field(value: pcDay, verification: .official, sourceID: "simulated", checkedAt: liveAt.checkedAt)
            var platforms = [PlatformRelease(platform: .pc, status: .live, version: text("3.2.1"), liveAt: pcLiveAt, verification: .official)]
            switch state {
            case "live": platforms.append(PlatformRelease(platform: .ps5, status: .live, liveAt: liveAt, verification: .official))
            case "live-version": platforms.append(PlatformRelease(platform: .ps5, status: .live, version: text("01.004.000"), liveAt: liveAt, verification: .official))
            // #623: a PS5 number read from the PS5 build list (reported): "Reported as 01.006.000" on the page, plate and cover.
            case "live-reported":
                let build = Field(value: "01.006.000", verification: .reported, sourceID: PS5StatusLines.buildListSource, checkedAt: now)
                platforms.append(PlatformRelease(platform: .ps5, status: .live, version: build, liveAt: liveAt, verification: .official))
            // bug-152: a live row the publisher hasn't confirmed, "Likely on PS5" with its Details sentence.
            case "live-assumed": platforms.append(PlatformRelease(platform: .ps5, status: .live, liveAt: liveAt, verification: .assumed))
            case "live-pending": platforms.append(PlatformRelease(platform: .ps5, status: .live, liveAt: liveAt, verification: .pending))
            case "announced": platforms.append(PlatformRelease(platform: .ps5, status: .announced, verification: .official))
            case "not-planned": platforms.append(PlatformRelease(platform: .ps5, status: .notPlanned, verification: .official))
            default: break
            }
            let release = Release(
                id: "qa-ps5-state-\(gameID)-\(state)", gameID: gameID, displayName: "Simulated update", kind: .patch, kindBasis: .studio,
                // bug-152: the likely states carry one note, so the page has its Details group (a no-notes page has none).
                announcedAt: day, notes: state.hasPrefix("live-a") || state.hasPrefix("live-p")
                    ? [NoteSection(title: "Fixes", items: [NoteItem(text: "Fixes a crash on first load.")])] : [],
                sourceIDs: [], platforms: platforms,
                headline: "A simulated update for \(state)", summary: "QA fixture. Not a real release.", keyChanges: [],
                simulated: true, arrivesAt: now)
            data.simulated.removeAll { $0.id == release.id }
            data.simulated.insert(release, at: 0)
            openRelease(gameID: gameID, releaseID: release.id)
        // QA (INTERNAL, #618): "hero-art/<igdbID>[/<igdbID>...]": a Library of only those PS5-index games, each with one unread
        // simulated On PS5 update, so the Latest updates hero shows their art with a full caption (headline and two-line summary).
        // For the hero scrim on hard art: 381248 Star Wars: Galactic Racer (near-white art) and 389434 Castlevania: Belmont's Curse
        // (dark art). The art loads from the network, as for any index game. Stays on the Library.
        // A last part "reported" makes each PS5 number a build-list one ("Reported as …" on the cover chip, #623).
        case "hero-art" where !parts.isEmpty:
            let reportedBuilds = parts.last == "reported"
            let ids = reportedBuilds ? Array(parts.dropLast()) : parts
            resetDemo()
            data = PersistedState(collection: [])
            let now = Date.now
            for (n, part) in ids.enumerated() {
                guard let id = Int(part), let e = PS5Index.shared.entry(igdb: id) else { continue }
                let g = PS5Index.shared.game(e)
                insertGame(g, status: .owned)
                let at = now.addingTimeInterval(-Double(n) * 3600)
                let liveAt = Field(value: at, verification: .official, sourceID: "simulated", checkedAt: now)
                let version = reportedBuilds
                    ? Field(value: "01.0\(n + 2)0.000", verification: .reported, sourceID: PS5StatusLines.buildListSource, checkedAt: now)
                    : Field(value: "01.0\(n + 2)0.000", verification: .official, sourceID: "simulated", checkedAt: now)
                let release = Release(
                    id: "qa-hero-art-\(g.id)", gameID: g.id, displayName: "Patch 1.\(n + 2)", kind: .patch, kindBasis: .studio,
                    announcedAt: at, notes: [], sourceIDs: [],
                    platforms: [PlatformRelease(platform: .ps5, status: .live, version: version, liveAt: liveAt, verification: .official)],
                    headline: "New modes, balance changes and stability fixes",
                    summary: "Adds a new weekly challenge, rebalances the late game, and fixes crashes when resuming from rest mode.",
                    keyChanges: [], simulated: true, arrivesAt: at)
                data.simulated.removeAll { $0.id == release.id }
                data.simulated.append(release)
            }
            nav.anchors["library"] = nil
        // QA (INTERNAL, 0.5.6): "index-game/<igdbID>" opens a PS5-index game that the catalogue lacks, browsed, as a search hit or
        // an Upcoming tile would: no catalogue details, so its page shows "More about this game isn’t available yet." (igdb 335660 is My Little Puppy).
        // QA (INTERNAL, bug-093): "add-via-search/<igdbID>[/library]" empties the Library, then adds that PS5-index game through the
        // real addGames path (the live feed, no forced state), as a search tap does. The hero reads "Looking for PS5 updates…" while
        // the history loads, then the newest PS5 update. 135400 is Minecraft. Without /library the game's page opens.
        case "add-via-search" where parts.count >= 1:
            resetDemo()
            data = PersistedState(collection: [])
            if let id = Int(parts[0]), let e = PS5Index.shared.entry(igdb: id) {
                let g = PS5Index.shared.game(e)
                addGames([g], status: .owned)
                if !parts.contains("library") { openGame(g.id, chapter: .updates); nav.detailReleaseID = nil; linksSheetOpen = false }
            }
        case "index-game" where parts.count == 1:
            if let id = Int(parts[0]), let e = PS5Index.shared.entry(igdb: id) { browseGame(PS5Index.shared.game(e)) }
        // QA (INTERNAL): a PS5 update whose headline holds one word wider than the AX5 column, shown in the Updates tab
        // (WholeWordText must cut before that word, never mid-word).
        // QA (INTERNAL): "share-card/<game>/<release>" opens that update and writes its rendered share card, at full size, to
        // Documents/share-cards/<game>-<release>.png (Iris: judge the card, not the share-sheet thumbnail). Pull it with
        // `xcrun simctl get_app_container booted co.codeconnectors.playscribe data`, then Documents/share-cards/.
        case "share-card" where parts.count == 2:
            openGame(parts[0], releaseID: parts[1])
            // An untracked game's history is not loaded on a cold launch (Mac, 9dcb197: Witcher wrote nothing first time):
            // fetch it, then write, exactly as a cold notification tap resolves its release.
            Task {
                if releases(parts[0]).isEmpty { await refreshHistories([parts[0]]) }
                if let r = releases(parts[0]).first(where: { $0.id == parts[1] }) ?? selectedRelease(parts[0]) { writeQAShareCard(r) }
            }
        case "long-word" where parts.count == 1:
            let gameID = parts[0]
            let now = Date.now
            let release = Release(
                id: "qa-long-word-\(gameID)", gameID: gameID, displayName: "Patch 9.9",
                kind: .major, kindBasis: .studio, announcedAt: now, notes: [], sourceIDs: [],
                platforms: [PlatformRelease(platform: .ps5, status: .live,
                                            version: Field(value: "9.9", verification: .official, sourceID: "simulated", checkedAt: now),
                                            liveAt: Field(value: now, verification: .official, sourceID: "simulated", checkedAt: now),
                                            bundles: [], verification: .official)],
                headline: "Reworked Weapon Rebalancing, Counterbalanced Overencumberment and Quality of Life",
                summary: "QA fixture. Not a real release.", keyChanges: [], simulated: true, arrivesAt: now)
            data.simulated.removeAll { $0.id == release.id }
            data.simulated.insert(release, at: 0)
            nav.tab = .updates
        // QA (INTERNAL): the game page itself (Contents in Open portrait and Book, the Page in Closed), never a pushed release.
        // QA (INTERNAL, s-07-tips-app-wire): "companion-tips/<game>" gives the game three feed tips on a simulated update that is live
        // and official on PS5, plus one on an assumed row that must not show, then opens its Companion. Dawnwalker has hand-written
        // World entries too (the World / Tips filter); any other game has tips only (no filter). The longest tip is the 160-character cap.
        case "companion-tips" where parts.count == 1:
            let gameID = parts[0]
            let now = Date.now
            func row(_ v: Verification) -> PlatformRelease {
                PlatformRelease(platform: .ps5, status: .live, liveAt: Field(value: now, verification: v, sourceID: "simulated", checkedAt: now), verification: v)
            }
            func update(_ id: String, _ v: Verification) -> Release {
                Release(id: id, gameID: gameID, displayName: "Update 2.1", kind: .patch, kindBasis: .studio, announcedAt: now,
                        notes: [NoteSection(title: "Changes", items: [NoteItem(text: "Photo mode is in the pause menu.")])], sourceIDs: [],
                        platforms: [row(v)], simulated: true, arrivesAt: now)
            }
            let shown = update("qa-tips-\(gameID)", .official), held = update("qa-tips-held-\(gameID)", .assumed)
            data.simulated.removeAll { $0.id == shown.id || $0.id == held.id }
            data.simulated.insert(contentsOf: [shown, held], at: 0)
            qaGameTips[gameID] = [
                CompanionTip(release: shown.id, text: "Photo mode is in the pause menu."),
                CompanionTip(release: shown.id, text: "Fast travel from any campfire now keeps your horse, your companions and the current weather, so a long ride never resets the night or the storm that you chose."),
                CompanionTip(release: shown.id, text: "Autosaves happen every ten minutes."),
                CompanionTip(release: held.id, text: "Held back: this tip must not show (assumed PS5 row)."),
            ]
            openGame(gameID, chapter: .companion)
            setCompanionKind(gameID, .companion)
            nav.detailReleaseID = nil
            linksSheetOpen = false
        // QA (INTERNAL, s-world-lite-03): `world/<game>/<premise|entries>` opens that game's Companion with an invented premise alone, or with
        // the premise and four World entries (Lore, Locations, Characters, Factions; official and database), no network.
        case "world" where parts.count == 2:
            if let n = game(parts[0])?.igdbID { GameInfoStore.shared.qaSetWorld(igdbID: n, premiseOnly: parts[1] == "premise") }
            openGame(parts[0], chapter: .companion)
            nav.detailReleaseID = nil
            linksSheetOpen = false
        case "gamepage" where parts.count == 1:
            openGame(parts[0], chapter: .updates)
            nav.detailReleaseID = nil
            linksSheetOpen = false
        // QA (INTERNAL): the game page on one section, e.g. gamepage/dawnwalker/gallery (R-11 stills at AX5, where the tabs are a picker).
        case "gamepage" where parts.count == 2:
            openGame(parts[0], chapter: Chapter(rawValue: parts[1]) ?? .updates)
            nav.detailReleaseID = nil
            linksSheetOpen = false
        // QA (INTERNAL): `news-quiet/<game>[/series|/none]` (s-news-quiet-05): that game's News with no network. Default: 12 stories,
        // the newest 75 days old (the dated line, "Older stories", 10 rows). `/none`: no stories ever. `/series` (s-news-quiet-03):
        // the default plus 7 invented series stories ("From the Dawnwalker series", 5 rows, "Show all 7"); `/none/series`: the series
        // under "No stories about <Game> yet."; `/busy` (bug-220): 20 stories from the last 40 days, News as usual.
        case "news-quiet" where parts.count >= 1:
            let none = parts.count > 1 && parts[1] == "none"
            let withSeries = parts.dropFirst().contains("series")
            qaQuietNews(parts[0], none: none, series: withSeries, busy: parts.dropFirst().contains("busy"))
            openGame(parts[0], chapter: .news)
            nav.detailReleaseID = nil
            linksSheetOpen = false
        // QA (INTERNAL): `news-error/<game>` opens that game's News section with every news load failing, for the error line at AX5 (R-7 whole words).
        case "news-error" where parts.count == 1:
            NewsStore.shared.qaAlwaysFail = true
            openGame(parts[0], chapter: .news)
            nav.detailReleaseID = nil
            linksSheetOpen = false
        // QA (INTERNAL): `playstatus/<game>/<playing|break|reason|finished|still>` (s-09-play-status): that game's page with the game Owned and its
        // play status set (reason = a break for a bug or crash since Aug 2026; still = Playing now with the "Still playing?" card showing).
        case "playstatus" where parts.count == 2:
            if entry(parts[0]) == nil, let g = game(parts[0]) { addGames([g], status: .owned) }
            setStatus(parts[0], .owned)
            let aug = Date(timeIntervalSince1970: 1_786_000_000)
            switch parts[1] {
            case "playing": setPlayStatus(parts[0], .playing)
            case "break": setPlayStatus(parts[0], .onBreak(reason: nil, since: aug), dated: true)
            case "reason": setPlayStatus(parts[0], .onBreak(reason: .bug, since: aug), dated: true)
            // bug-164: the other two reasons, for the status line stills.
            case "content": setPlayStatus(parts[0], .onBreak(reason: .waitingForContent, since: aug), dated: true)
            case "drifted": setPlayStatus(parts[0], .onBreak(reason: .drifted, since: aug), dated: true)
            case "finished": setPlayStatus(parts[0], .finished(since: aug), dated: true)
            case "still": setPlayStatus(parts[0], .playing); qaForceStillPlaying = true
            default: break
            }
            openGame(parts[0], chapter: .updates)
            nav.detailReleaseID = nil
            linksSheetOpen = false
        case "close": player = nil; addSheetOpen = false; simulatedScan = false; simulatedSay = nil; settingsOpen = false; linksSheetOpen = false; tagExplainer = nil; keepCurrentDetailsOpen = false; addSearchFocus = false
        case "fill-library" where parts.count == 1:
            // QA: a library of N games (the demo set plus popular PS5 games), for layout tests.
            if let n = Int(parts[0]) {
                let missing = PS5Index.shared.popular(limit: 60).filter { g in !data.collection.contains { $0.gameID == g.id } }
                for g in missing.prefix(max(0, n - data.collection.count)) { insertGame(g, status: .owned) }
                nav.anchors["library"] = nil   // QA: a persisted scroll position from an earlier run must not open the Library at the bottom
            }
        case "side" where parts.count == 1: UserDefaults.standard.set(parts[0] == "left", forKey: ReadingSide.key)
        case "add-game" where parts.count == 1:
            // Adds a game from the PS5 index by IGDB id, as the Add button does (A-5, F-5, N-1).
            if let id = Int(parts[0]), let e = PS5Index.shared.entries.first(where: { $0.i == id }) {
                addGame(PS5Index.shared.game(e), status: .owned)
            }
        case "remove-game" where parts.count == 1: removeGame(parts[0])
        case "alerts", "alerts-denied":
            // QA: the Library with the alerts card showing, undecided or denied (N-1).
            resetDemo()
            NotificationService.shared.qaForcedAuthorization = url.host() == "alerts" ? .notDetermined : .denied
        case "keep-current":
            // QA: the Library with the "Check your games every hour?" card (N-9); `keep-current/on` has the switch on, so
            // Settings shows the row on with its "Last sent" line, and the model's next save sends the real request.
            resetDemo()
            data.keepCurrentCardDismissed = nil
            // The alerts card was answered Not now on an earlier day, so the follow-list card shows alone (one ask per screen).
            data.notificationAsks = 1
            data.notificationSnoozedUntil = Calendar.current.date(byAdding: .day, value: NotificationAsk.snoozeDays, to: .now)
            alertsAnsweredThisSession = false
            // `keep-current/sent`: the card's "What is sent" sheet open; `keep-current/settings`: Settings open, switch off.
            if parts.first == "on" { data.keepCurrent = true }
            if parts.first == "sent" { keepCurrentDetailsOpen = true }
            if parts.first == "settings" { settingsOpen = true }
        case "ask-notifications": Task { await NotificationService.shared.requestAuthorization() }
        default: break
        }
        #endif
    }

    // MARK: - Reading

    func isExpanded(_ key: String, default value: Bool = false) -> Bool { nav.expanded[key] ?? value }

    func setExpanded(_ key: String, _ value: Bool) { nav.expanded[key] = value }

    /// Tabletop's lower-half panels, all closed (a rail tap, J-20). The trailer player is not a panel and stays.
    func closeLowerPanels() {
        addSheetOpen = false
        settingsOpen = false
        linksSheetOpen = false
        tagExplainer = nil
        keepCurrentDetailsOpen = false
    }

    /// A cold launch opens on the Library, not the last screen.
    func startFresh() {
        nav.gameID = nil
        nav.detailReleaseID = nil
        nav.updatesRelease = nil
        nav.tab = .library
        addSheetOpen = false
        settingsOpen = false
    }

    func markRead(_ releaseID: String, _ read: Bool = true) {
        if read { data.read[releaseID] = .now; qaReads.insert(releaseID) } else { data.read[releaseID] = nil; qaReads.remove(releaseID) }
        if read, pill?.releaseID == releaseID { pill = nil }
        NotificationService.shared.updateBadge(badgeCount)
        // bug-146 (Aiko, defect 11): an update read in the app takes its alerts (out, notes added) out of Notification Centre.
        if read { NotificationService.shared.removeDelivered(releaseIDs: [releaseID]) }
    }

    func markAllRead(_ gameID: String) {
        let ids = releases(gameID).filter(isUnread).map(\.id)
        for id in ids { data.read[id] = .now; qaReads.insert(id) }
        NotificationService.shared.updateBadge(badgeCount)
        NotificationService.shared.removeDelivered(releaseIDs: Set(ids))
        show(Toast(text: "\(ids.count) update\(ids.count == 1 ? "" : "s") marked read", undo: { [weak self] in
            guard let self else { return }
            for id in ids { self.data.read[id] = nil; self.qaReads.remove(id) }
            NotificationService.shared.updateBadge(self.badgeCount)
        }))
    }

    func toggleBookmark(kind: Bookmark.Kind, id: String, gameID: String) {
        if data.bookmarks.contains(where: { $0.kind == kind && $0.id == id }) {
            data.bookmarks.removeAll { $0.kind == kind && $0.id == id }
            show(Toast(text: "Bookmark removed"))
        } else {
            data.bookmarks.insert(Bookmark(kind: kind, id: id, gameID: gameID, at: .now), at: 0)
            // The destination is one tap away (Terry, 0.2.0 build 5: "there is no My Book").
            show(Toast(text: "Bookmarked", undo: { [weak self] in self?.openGame(gameID, chapter: .mybook) }, actionLabel: "Open My book"))
        }
    }

    func isBookmarked(kind: Bookmark.Kind, id: String) -> Bool {
        data.bookmarks.contains { $0.kind == kind && $0.id == id }
    }

    func spoilersShown(_ gameID: String) -> Bool { data.spoilersShown[gameID] ?? false }

    func setSpoilersShown(_ gameID: String, _ shown: Bool) { data.spoilersShown[gameID] = shown }

    func isRevealed(_ key: String, gameID: String) -> Bool { spoilersShown(gameID) || data.revealed[key] == true }

    func reveal(_ key: String) { data.revealed[key] = true }

    func saveNote(_ note: Note) {
        if let i = data.notes.firstIndex(where: { $0.id == note.id }) { data.notes[i] = note } else { data.notes.insert(note, at: 0) }
    }

    func deleteNote(_ id: String) {
        guard let note = data.notes.first(where: { $0.id == id }) else { return }
        data.notes.removeAll { $0.id == id }
        show(Toast(text: "Note deleted", undo: { [weak self] in self?.saveNote(note) }))
    }

    func selectArtwork(_ gameID: String, _ itemID: String) { data.selectedArtwork[gameID] = itemID }

    // MARK: - Library

    func addGame(_ game: CatalogGame, status: OwnershipStatus) {
        addGames([game], status: status)
    }

    /// GR-7: add one or more games with a single Undo. A future game defaults to Wishlist (GR-5).
    /// `play` (s-09-play-status): what the player said on the Add sheet; it sticks only to games that end up Owned (an upcoming game goes to Wishlist).
    func addGames(_ list: [CatalogGame], status: OwnershipStatus, play: PlayStatus = .unset) {
        // bug-338: every way of adding lands here, so a game is matched by what it is, not by which id it came with.
        var ids = Set<String>()
        let new = list.map(libraryGame).filter { entry($0.id) == nil && ids.insert($0.id).inserted }
        guard !new.isEmpty else { return }
        #if INTERNAL
        // r053-tap-opens-tick-adds: the Mac saw ~1.5 s between a tick tap and the screen changing. Time each stage so a run says where.
        let clock0 = ContinuousClock.now
        var laps: [String] = []
        func lap(_ name: String) { laps.append("\(name) \((ContinuousClock.now - clock0).formatted(.units(allowed: [.milliseconds], width: .narrow)))") }
        defer { Logger(subsystem: "co.codeconnectors.playscribe", category: "add").info("addGames \(laps.joined(separator: "; "), privacy: .public)") }
        #endif
        for g in new { insertGame(g, status: status == .owned && g.isUpcoming ? .wishlist : status, play: play) }
        // bug-165 (Iris): no alerts promise for a game Playscribe can't get PS5 updates for, so adding only such games skips the offer.
        if showsNotificationCard && !tourActive && new.contains(where: { !cantGetUpdates($0) }) { alertsOfferPending = true }
        #if INTERNAL
        lap("insert")
        #endif
        // Adding a game never floods the badge: whatever it already has before today's news is the past.
        markPastAsRead(new.flatMap { releases($0.id) }, backCatalogue: true, justAdded: true)
        #if INTERNAL
        lap("markPastAsRead")
        #endif
        let added = new.map(\.id)
        nav.filter = .all
        highlight = new.count == 1 ? added[0] : nil
        highlightSet = Set(added)
        addedOrder = added
        nav.anchors["library"] = "lib-\(added[0])"
        for g in new { startSourceSearch(g) }
        for g in new where sourceSearches[g.id] == nil { startHistoryLoad(g) }
        let text = new.count == 1 ? "Added \(new[0].name)" : "Added \(new.count) games"
        // bug-240 (Marcus): the tour's own "Add N games" already says what happened, and the toast sat over the first update's "Got it".
        if !tourPicking { show(Toast(text: text, undo: { [weak self] in added.forEach { self?.removeGame($0, toast: false) } })) }
        #if INTERNAL
        lap("toast")
        #endif
        // The pop costs 140 to 270 ms on the main actor (audio session and player; Mac lap logs, #431), so it plays one beat after
        // the screen has shown the add: the toast, the check and the view swap come first, the pop follows once, on the add only.
        if data.soundsOff != true {
            let count = new.count, quiet = data.quietHours
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(60))
                PopSound.play(count: count, quiet: quiet)
            }
        }
        #if INTERNAL
        lap("sound scheduled")
        #endif
        NotificationService.shared.updateBadge(badgeCount)
        #if INTERNAL
        lap("badge")
        #endif
    }

    private func insertGame(_ game: CatalogGame, status: OwnershipStatus, play: PlayStatus = .unset) {
        guard entry(game.id) == nil else { return }
        let isFirst = data.collection.isEmpty
        if fixtures.games.first(where: { $0.id == game.id }) == nil, !data.customGames.contains(where: { $0.id == game.id }) {
            data.customGames.append(game)
        }
        let owned = status == .owned && play != .unset
        // bug-finish-date-never-given: dated only when the Add sheet's "When did you stop/finish?" was answered (the tap's own moment is not an answer).
        data.collection.insert(CollectionEntry(gameID: game.id, status: status, addedAt: .now, play: owned ? play : nil,
                                               playDated: owned ? play.datedAfterSet(from: .unset, wasDated: false) : nil), at: 0)
        // A-9: Owned follows all updates; Wishlist and Watching follow major ones.
        // New games follow the default; a per-game level is only set from the game's bell.
        if isFirst { data.notificationCardShows = max(data.notificationCardShows, 0) }
    }

    /// QA only: watched, unreleased games (one this week, two later, one with a very long name) and the Upcoming tab selected.
    func seedUpcomingDemo() {
        let day = ISO8601DateFormatter(); day.formatOptions = [.withFullDate]
        func iso(_ days: Int) -> String { day.string(from: Date().addingTimeInterval(Double(days) * 86400)) }
        let samples: [(String, String, Int)] = [("qa-up-1", "The Long Quiet Orchard of Wending Hollow", 3), ("qa-up-2", "Ash and Ember", 40),
                                                ("qa-up-3", "Mortal Shell: Hollow Bells", 90)]
        for (i, s) in samples.enumerated() {
            insertGame(CatalogGame(id: s.0, name: s.1, platforms: [.ps5], releaseDate: iso(s.2), releasePrecision: .day,
                                   igdbID: 990000 + i, coverage: .none), status: .watching)
        }
        libraryTab = .upcoming
        nav.tab = .library; nav.gameID = nil
    }

    /// QA (INTERNAL, route `library/upcoming-seeded`): five watched games dated 1, 2 and 4 days out, then 30 and 60.
    private func seedUpcomingWatchlist(offsets: [Int] = [1, 2, 4, 30, 60]) {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = .gmt
        for (source, days) in zip(upcomingMore.prefix(5), offsets) {
            var g = source
            if let d = cal.date(byAdding: .day, value: days, to: .now) {
                g.releaseDate = d.formatted(Date.ISO8601FormatStyle(timeZone: .gmt).year().month().day())
                g.releasePrecision = .day
            }
            insertGame(g, status: .wishlist)
        }
    }

    /// s-09-play-status: the player's own word on playing a game. Owned games only; `.unset` clears it. No toast: the status line shows it.
    func playStatus(_ gameID: String) -> PlayStatus { entry(gameID)?.playStatus ?? .unset }

    /// bug-finish-date-never-given: `dated` nil works out whether the player answered "When did you stop/finish?" (`PlayStatus.datedAfterSet`); QA routes
    /// that stand for an answer pass true.
    func setPlayStatus(_ gameID: String, _ play: PlayStatus, dated: Bool? = nil, now: Date = .now) {
        guard let i = data.collection.firstIndex(where: { $0.gameID == gameID }), data.collection[i].status == .owned else { return }
        let new: PlayStatus? = play == .unset ? nil : play
        guard data.collection[i].play != new else { return }
        let old = data.collection[i].playStatus
        let isDated = dated ?? play.datedAfterSet(from: old, wasDated: data.collection[i].playDated == true, now: now)
        data.collection[i].playDated = new == nil ? nil : isDated
        data.collection[i].play = new
        Haptics.selection()
        publishComebackAlertSnapshot()
    }

    /// "Still playing?" is asked once per game, ever; any answer or the close button ends it.
    func markStillPlayingAsked(_ gameID: String) {
        guard let i = data.collection.firstIndex(where: { $0.gameID == gameID }) else { return }
        data.collection[i].stillPlayingAsked = true
        if stillPlayingAsking == gameID { stillPlayingAsking = nil }
    }

    func setStatus(_ gameID: String, _ status: OwnershipStatus) {
        guard let i = data.collection.firstIndex(where: { $0.gameID == gameID }), data.collection[i].status != status else { return }
        data.collection[i].status = status
        Haptics.selection()
    }

    /// Quick actions tip (Iris): one line the first two times the Library shows, then never again.
    /// QA (INTERNAL, bug-094): `-qaTips YES` lets the tip run in a `-qaRoute` launch, which otherwise turns it off with the fold audit.
    static var qaTipsOn: Bool {
        #if INTERNAL
        UserDefaults.standard.bool(forKey: "qaTips")
        #else
        false
        #endif
    }

    /// Whether the tip is due: fewer than two shows ever, and not yet offered this launch (bug-094).
    static func pressTipDue(shows: Int?, offeredThisLaunch: Bool) -> Bool { (shows ?? 0) < 2 && !offeredThisLaunch }

    func showPressTipIfNeeded(force: Bool = false) {
        if Self.qaTipsOn { qaTraceTipAsk(force) }
        guard !data.collection.isEmpty, force || Self.pressTipDue(shows: data.pressTipShows, offeredThisLaunch: pressTipOffered),
              toast == nil || force, pill == nil, force || nav.gameID == nil,
              force || ((!FoldAuditSwitch.enabled || Self.qaTipsOn) && !UIAccessibility.isVoiceOverRunning) else { return }
        pressTipOffered = true
        data.pressTipShows = (data.pressTipShows ?? 0) + 1
        // bug-120: inline under the tiles, not a floating toast (it covered the PS Plus card in Book). Iris, option A.
        pressTipVisible = true
        pressTipShownAt = .now
    }

    /// bug-120: how long after the tip shows a pose change is still the launch settling, not a fold. A launch in Book or Tabletop
    /// reads Open (flat) for its first seconds, about 5 s by the add sheet's measure (RootView), and only then its real pose;
    /// the tip shows at 1.5 s, so ending it on that change hid it in every launch into Book or Tabletop (presstip run 48249698126:
    /// visible in Closed and Open, never in Book or Tabletop).
    static let pressTipSettle: TimeInterval = 6

    /// bug-094 with the inline tip: a fold ends it, so an unfold never carries it onto the new layout. A change while the launch
    /// pose is still settling does not.
    func pressTipPoseChanged(_ why: String, now: Date = .now) {
        if let at = pressTipShownAt, now.timeIntervalSince(at) < Self.pressTipSettle {
            if Self.qaTipsOn { qaPressTipTrail.append("kept \(why), settling") }
            return
        }
        pressTipUsed(why)
    }

    /// QA (INTERNAL, `-qaTips YES`): each gate input when the Library asks for the tip, for the #qaPressTip trail.
    private func qaTraceTipAsk(_ force: Bool) {
        qaPressTipTrail.append("ask force=\(force) shows=\(data.pressTipShows ?? 0) offered=\(pressTipOffered) toast=\(toast != nil) pill=\(pill != nil) game=\(nav.gameID != nil) audit=\(FoldAuditSwitch.enabled) vo=\(UIAccessibility.isVoiceOverRunning)")
    }

    /// bug-120: the quick-actions tip's words, shown inline under the Library tiles.
    static let pressTipText = "Press and hold a game to change or remove it"

    /// bug-120: the player pressed and held a game, so the tip has done its job: it goes at once (a fade, or plainly under
    /// Reduce Motion). Also called on a pose change, so an unfold never carries it onto a new layout (bug-094).
    func pressTipUsed(_ why: String = "hold") {
        if Self.qaTipsOn { qaPressTipTrail.append("used \(why) visible=\(pressTipVisible)") }
        guard pressTipVisible else { return }
        if UIAccessibility.isReduceMotionEnabled { pressTipVisible = false }
        else { withAnimation(.easeOut(duration: 0.25)) { pressTipVisible = false } }
    }

    /// nil: use the default.
    func setNotify(_ gameID: String, _ level: NotifyLevel?) {
        data.notify[gameID] = level.map { NotifyPref(level: $0) }
        NotificationService.shared.updateBadge(badgeCount)
    }

    /// B-8: removal is immediate; Undo restores status, notification level, bookmarks and notes.
    func removeGame(_ gameID: String, toast: Bool = true) {
        guard let index = data.collection.firstIndex(where: { $0.gameID == gameID }) else { return }
        let name = game(gameID)?.name ?? "game"
        let saved = (entry: data.collection[index], notify: data.notify[gameID],
                     bookmarks: data.bookmarks.filter { $0.gameID == gameID }, notes: data.notes.filter { $0.gameID == gameID })
        data.collection.remove(at: index)
        data.bookmarks.removeAll { $0.gameID == gameID }
        data.notes.removeAll { $0.gameID == gameID }
        if nav.gameID == gameID { nav.gameID = nil }
        NotificationService.shared.updateBadge(badgeCount)
        guard toast else { toastClear(); return }
        show(Toast(text: "Removed \(name)", undo: { [weak self] in
            guard let self else { return }
            self.data.collection.insert(saved.entry, at: min(index, self.data.collection.count))
            self.data.notify[gameID] = saved.notify
            self.data.bookmarks += saved.bookmarks
            self.data.notes += saved.notes
            NotificationService.shared.updateBadge(self.badgeCount)
        }, seconds: 6))
    }

    // MARK: - Toasts

    func show(_ t: Toast) {
        toast = t
        let token = t.token
        if UIAccessibility.isVoiceOverRunning {
            // Under VoiceOver the toast stays until dismissed, and is announced with its action.
            AccessibilityNotification.Announcement(t.undo == nil ? t.text : "\(t.text), \(t.actionLabel)").post()
            if t.undo != nil { return }
        }
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(t.seconds ?? (t.undo == nil ? 2.6 : 8)))
            if self?.toast?.token == token { self?.toast = nil }
        }
    }

    func toastClear() { toast = nil }

    // MARK: - First run and notification invitation

    /// N-1: the invitation card shows once a game is in the library, until the person decides. "Not now" snoozes it
    /// for a week, three times at most. If iOS notifications are denied it offers Open Settings, on the same schedule.
    var showsNotificationCard: Bool {
        // bug-165 (Iris on #1038): a Library of only games Playscribe can't get PS5 updates for has no alert to promise, so it holds back.
        NotificationAsk.shows(hasGames: data.collection.contains { c in game(c.gameID).map { !cantGetUpdates($0) } ?? true },
                              status: NotificationService.shared.authorization,
                              asks: data.notificationAsks ?? 0, snoozedUntil: data.notificationSnoozedUntil)
    }

    /// The one-time "Check your games every hour?" card (N-9): once a game is in the Library and the alerts card (N-1) has been
    /// answered, on a later Library appearance than the answer, until it is answered itself or the switch is on. One ask per screen.
    var showsKeepCurrentCard: Bool {
        KeepCurrentAsk.shows(hasGames: !data.collection.isEmpty, on: data.keepCurrent == true, dismissed: data.keepCurrentCardDismissed == true,
                             alertsCardShows: showsNotificationCard, alertsAnswered: alertsAnswered, answeredThisSession: alertsAnsweredThisSession)
    }

    /// The alerts card has had an answer: Not now at least once, or the system prompt decided (authorized, denied or provisional).
    private var alertsAnswered: Bool { (data.notificationAsks ?? 0) > 0 || NotificationService.shared.authorization != .notDetermined }

    /// s-notes-offer-alerts-early (Iris, 5 Dec): set when games are added with the alerts card due, so the first offer rides a bottom
    /// inset the player sees at once, in any pose, instead of waiting after the tiles. Not stored: a later launch uses the list card.
    var alertsOfferPending = false

    /// The early offer shows once the tour is over and the Add sheet is shut, until the card is answered. Never with N-9 (one ask).
    var earlyAlertsOfferDue: Bool {
        alertsOfferPending && showsNotificationCard && !alertsAnsweredThisSession && !tourActive && !addSheetOpen
    }

    /// The offer waits for the "Added … Undo" toast to go (Iris, #816): the toast sat on its buttons. The list card stays away meanwhile.
    /// s-tour-b-04 (Iris, 24 Dec): while a Book or Tabletop pose tip shows in the Library's page, the alerts cards wait, so one card shows at a time.
    var poseTipInFlow: Bool { poseTip == .book || poseTip == .tabletop }
    /// After the tour it waits for the outer cover notice too (bug-339): one thing at a time.
    var showsEarlyAlertsOffer: Bool { earlyAlertsOfferDue && toast == nil && !poseTipInFlow && !outerNoticeOwed && outerNotice == nil }
    /// The pinned offer's height while it shows (measured by the offer), so the front cover can leave room for it. Not stored.
    var earlyOfferHeight: CGFloat = 0
    /// bug-136: the update whose notes arrived while it was on screen (see notesArrivedLanded).
    var notesJustAdded: ReleaseRef?

    /// Set when the alerts card is answered in this launch (Turn on or Not now), so the follow-list card waits for the next one.
    var alertsAnsweredThisSession = false
    /// The Library's Turn on alerts was tapped and iPhone's own prompt has not been answered yet.
    var alertsPromptUp = false

    /// The switch (Settings) and the card's Turn on. The relay call is made only by the app's own model (never a scratch store).
    func setKeepCurrent(_ on: Bool) {
        data.keepCurrent = on ? true : nil
        if on { data.keepCurrentCardDismissed = true }
        if storeURL == AppModel.defaultStoreURL, PushRegistrar.appCallsEnabled { PushRegistrar.syncKeepCurrent(on, follows: follows) }
    }

    /// "Not now" or a swipe on the card: it never shows again; Settings is the way back.
    func dismissKeepCurrentCard() { data.keepCurrentCardDismissed = true }

    /// On becoming active: the weekly "still here" for a record without alerts, so the relay can renew its 90-day expiry.
    func keepCurrentStillHere() {
        guard data.keepCurrent == true, storeURL == AppModel.defaultStoreURL, PushRegistrar.appCallsEnabled else { return }
        PushRegistrar.syncKeepCurrent(true, follows: follows)
    }

    /// "Not now", a swipe, or a declined system prompt: ask again in a week (N-1).
    func snoozeNotificationCard() {
        alertsAnsweredThisSession = true
        data.notificationAsks = (data.notificationAsks ?? 0) + 1
        data.notificationSnoozedUntil = Calendar.current.date(byAdding: .day, value: NotificationAsk.snoozeDays, to: .now)
    }

    func resetToFirstRun() {
        // The follow-list record is deleted with the reset (its promise: gone at once when you reset the app).
        if data.keepCurrent == true { setKeepCurrent(false) }
        let held = data.relayHeldAfterDelete
        data = PersistedState(collection: [])
        data.relayHeldAfterDelete = held   // still nothing on the relay until a game is added
        UserDefaults.standard.set(false, forKey: "didOnboard")
        tourStep = nil
        tourPicking = false
        // A reset is a first run again: the welcome offers the tour once the Settings sheet has closed (never on QA launches).
        tourWelcome = !Self.isQALaunch
        toast = nil
        pill = nil
        NotificationService.shared.updateBadge(0)
        // The shared keychain snapshot outlives the app's data: an old break list must never reword a new Library's alerts.
        ComebackAlertSnapshot.empty.save()
    }

    func resetDemo() {
        // Like a reset to first run: an alerts-free follow-list record is deleted, never left on the relay with the switch
        // shown off (Mac at eb42735: `-qaRoute keep-current/settings` turned the switch off and sent no DELETE).
        if data.keepCurrent == true { setKeepCurrent(false) }
        qaPadDeck = false
        qaKeepReadCards = false
        qaUpdateCount = 0
        qaFreshCache = nil
        qaFreshGame = nil
        qaReads = []
        let held = data.relayHeldAfterDelete
        data = PersistedState(collection: fixtures.seedCollection)
        data.relayHeldAfterDelete = held
        UserDefaults.standard.set(true, forKey: "didOnboard")
        NotificationService.shared.updateBadge(badgeCount)
    }

    /// QA (INTERNAL, `-qaRoute pill`): hold the "New on PS5" pill on screen (no 4 s timeout) so a swipe-dismiss
    /// can be tested. Uses the newest On PS5 release in the collection. Nothing user-facing changes.
    func holdQAPill(notesArrived: Bool = false) {
        var newest: Release?
        var gameID = ""
        for entry in data.collection {
            for r in releases(entry.gameID) where r.ps5State == .onPS5 {
                if let n = newest, n.ps5Date >= r.ps5Date { continue }
                newest = r
                gameID = entry.gameID
            }
        }
        guard let r = newest else { return }
        showPill(gameID: gameID, releaseID: r.id, after: 3600, notesArrived: notesArrived)
    }

    /// QA and tests: the full demo library with exactly one fresh, unread On PS5 update (so the Library
    /// hero shows) and every other update read.
    func resetToOneUpdateDemo() {
        resetDemo()
        qaUpdateCount = 1
    }

    /// QA (route "caught-up"): every update read, so the Library has no hero (Book shows the caught-up card).
    func resetToCaughtUpDemo() {
        resetDemo()
        qaUpdateCount = 1
        qaFreshCache = []
    }

    /// QA and tests (route "add-game-3-updates"): the demo library with everything read, then one game added the way a person
    /// adds it, carrying three On PS5 updates from the last 72 hours (60 h, 30 h and 2 h ago). #480 keeps only the newest unread,
    /// so the tile shows one "New update" and the badge reads 1. The game is `gameID` when given (taken out of the library first),
    /// else the first fixture game not in the seed library. Returns the game's id.
    @discardableResult
    func resetToAddGameDemo(gameID: String? = nil, now: Date = .now) -> String? {
        resetDemo()
        let seeded = Set(data.collection.map(\.gameID))
        guard let game = gameID.flatMap({ id in fixtures.games.first { $0.id == id } })
                ?? fixtures.games.first(where: { !seeded.contains($0.id) }) else { return nil }
        data.collection.removeAll { $0.gameID == game.id }
        for e in data.collection { for r in releases(e.gameID) where data.read[r.id] == nil { data.read[r.id] = now } }
        var version = ps5Releases(game.id).first?.ps5Version
        for (i, hours) in [60.0, 30.0, 2.0].enumerated() {
            let at = now.addingTimeInterval(-hours * 3600)
            version = Self.bumpConsoleVersion(version, major: false)
            let release = Release(
                id: "qa-add3-\(game.id)-\(i + 1)", gameID: game.id, displayName: "Hotfix \(i + 1) (QA)", kind: .hotfix, kindBasis: .studio,
                announcedAt: at, notes: [NoteSection(title: "Fixes (QA)", items: [NoteItem(text: "QA fixture. Not a real release.")])],
                sourceIDs: [],
                platforms: [PlatformRelease(platform: .ps5, status: .live,
                                            version: Field(value: version ?? "01.000.001", verification: .official, sourceID: "qa", checkedAt: at),
                                            liveAt: Field(value: at, verification: .official, sourceID: "qa", checkedAt: at),
                                            bundles: [], verification: .official)],
                headline: "QA hotfix \(i + 1) of 3", summary: "QA fixture for adding a game with three recent updates.",
                simulated: true, arrivesAt: at)
            data.simulated.removeAll { $0.id == release.id }
            data.simulated.insert(release, at: 0)
        }
        addGames([game], status: .owned)
        nav.tab = .library; nav.gameID = nil
        NotificationService.shared.updateBadge(badgeCount)
        return game.id
    }

    /// QA and tests (route "two-update"): as the one-update demo with two fresh updates, from different games.
    func resetToTwoUpdateDemo() {
        resetDemo()
        qaUpdateCount = 2
    }

    /// QA (route "many-updates"): every catalog game with an On PS5 update joins the library, so the deck is full
    /// and the Open portrait "+N more updates" chip shows when more than 8 updates qualify.
    func resetToManyUpdatesDemo() {
        resetDemo()
        let have = Set(data.collection.map(\.gameID))
        let more = fixtures.games.filter { !have.contains($0.id) && !ps5Releases($0.id).filter { $0.ps5State == .onPS5 }.isEmpty }
        addGames(more, status: .owned)
        qaPadDeck = true
    }

    /// QA (route "cover", #467): the full deck with the newest update fresh and unread, leading, and the rest read, so the
    /// cover shows NEW UPDATE pages and pages without it. The fresh one is pinned (`qaUpdateCount`): with the plain
    /// many-updates demo, the first feed refresh after a reset marks every update older than 72 hours read, so the
    /// eyebrow came and went with network timing (Mac, Closed landscape AX5, 8597112).
    func resetToCoverDemo(leading gameID: String? = nil) {
        resetToManyUpdatesDemo()
        qaUpdateCount = 1
        qaKeepReadCards = true
        if let gameID, data.collection.contains(where: { $0.gameID == gameID }) { qaFreshGame = gameID }
    }

    /// QA (routes "three-update", "four-update"): `count` fresh updates from different games, so the deck
    /// has that many unread cards.
    func resetToUpdateDemo(count: Int) {
        resetDemo()
        qaUpdateCount = count
    }

    #if INTERNAL
    /// QA (INTERNAL): the share card exactly as the share sheet gets it, written to disk at 1080 x 1350.
    @MainActor private func writeQAShareCard(_ r: Release) {
        guard let png = shareCardImage(for: r)?.pngData() else { return }
        let dir = URL.documentsDirectory.appending(path: "share-cards")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try? png.write(to: dir.appending(path: "\(r.gameID)-\(r.id.replacingOccurrences(of: "/", with: "_")).png"))
    }

    /// The `-qaRoute` / `-qaOverlay` launch arguments. Ignored in a distribution build (one with a
    /// TestFlight or App Store receipt), exactly like the playscribe:// QA routes.
    func applyQALaunch(route: String?, overlay: Bool) {
        guard BuildChannel.showsInternalTools else { return }
        if overlay { showDebugOverlay = true; FoldAuditSwitch.enabled = true }
        // `-qaDemo YES`: start from the demo Library whatever an earlier launch saved, so a test that needs a game tracked (or
        // not) never depends on the test before it. A retried first-run test (empty Library) left Book and Tabletop RailSetTests
        // with no Status on the rail (ui run 45623755710, bug-ui-runner-terminate-flake).
        if UserDefaults.standard.bool(forKey: "qaDemo") { resetDemo() }
        if let route, let url = URL(string: "playscribe://\(route)") { handle(url: url) }
    }

    /// QA (INTERNAL, route "spoiler-demo"): opens a bundled-game patch dated 19 Apr 2025 whose notes
    /// open with a greeting and a spoiler warning, as Blue Prince 1.2 does in the live feed, so the
    /// reader's spoiler switch, counts and year can be stilled in the simulator with no network.
    func openSpoilerDemo(shown: Bool = false) {
        resetDemo()
        guard let gameID = fixtures.games.first?.id else { return }
        let when = Date(timeIntervalSince1970: 1_745_020_800)
        var pcLine = NoteItem(text: "PC only: fixed a window mode crash.")
        pcLine.pcOnly = true
        let items = ["Hello!", "Be advised, the following notes contain spoilers so browse at your own peril:",
                     "Fixed the final door staying shut after the lab sequence.",
                     "Fixed the lab camera lock when the machine is reactivated on later days.",
                     "Fixed the ending letter not appearing for players who skipped the parlour scene.",
                     "Fixed a story note that could be read twice in the archive room.",
                     "Fixed the keeper’s dialogue repeating after the second reveal.",
                     "Fixed the epilogue map not showing the secret room.",
                     "Misc. typo and text format fixes."].map { NoteItem(text: $0) } + [pcLine]
        let release = Release(
            id: "qa-spoiler-demo", gameID: gameID, displayName: "Patch 1.2", kind: .hotfix, kindBasis: .studio, announcedAt: when,
            notes: [NoteSection(title: "Changes", items: items)], sourceIDs: [],
            platforms: [PlatformRelease(platform: .ps5, status: .live,
                                        version: Field(value: "01.002.000", verification: .official, sourceID: "qa", checkedAt: when),
                                        liveAt: Field(value: when, verification: .official, sourceID: "qa", checkedAt: when),
                                        bundles: [], verification: .official)],
            headline: "Patch 1.2 (QA)", summary: "QA fixture for the spoiler warning reader.", simulated: true, arrivesAt: when)
        setSpoilersShown(gameID, shown)
        data.simulated.removeAll { $0.id == release.id }
        data.simulated.insert(release, at: 0)
        tick()
        openRelease(gameID: gameID, releaseID: release.id)
        // Tabletop's standing half pages through sections: land on "Changes", where the spoiler lines are.
        if let i = readerSections(release).firstIndex(where: { $0.id == "fixes" }) { readerIndex[gameID] = i }
    }
    #endif

    // MARK: - Simulated updates (internal builds)

    enum SimKind: String, CaseIterable, Identifiable {
        case hotfix, major, mixed
        var id: String { rawValue }
        var label: String {
            switch self {
            case .hotfix: "Hotfix"
            case .major: "Major update"
            // bug-173: new things and fixes in one update, so the comeback page's fixes path can be judged.
            case .mixed: "Update with fixes"
            }
        }
    }

    /// Creates a clearly labelled simulated PS5 release and schedules its notification.
    func simulateUpdate(gameID: String, kind: SimKind, delay: TimeInterval) {
        let release = simulatedRelease(gameID: gameID, kind: kind, arrives: Date.now.addingTimeInterval(delay))
        data.simulated.insert(release, at: 0)
        NotificationService.shared.schedule(release: release, game: game(gameID), level: notifyLevel(gameID), pauseAll: data.pauseAll, delay: delay, model: self)
        show(Toast(text: "Simulated \(kind.label.lowercased()) arrives in \(Int(delay)) s"))
    }

    /// A clearly labelled simulated PS5 release, live at `arrives` (Simulate update, and the QA feed pulse's new release).
    func simulatedRelease(gameID: String, kind: SimKind, arrives: Date) -> Release {
        let n = data.simulated.count + 1
        let latest = ps5Releases(gameID).first?.ps5Version
        let major = kind != .hotfix
        let version = Self.bumpConsoleVersion(latest, major: major)
        let display = major ? "Update \(n + 1).0 (simulated)" : "Hotfix \(n) (simulated)"
        // Each line carries its category (new or fixed), as the feed's do, so the comeback page lists them (bug-173).
        func items(_ lines: [String], _ category: String) -> [NoteItem] {
            lines.map { var i = NoteItem(text: "\($0) (Simulated)", platforms: nil, ps5ProOnly: false); i.category = category; return i }
        }
        let newLines = ["Added a performance mode option.", "Reduced loading times between areas.", "Map markers can be filtered."]
        let fixLines = ["Fixed a crash when loading a save.", "Fixed autosaves sometimes not appearing in the list.", "Fixed a quest that could not be completed after a reload."]
        let notes: [NoteSection] = switch kind {
        case .major: [NoteSection(title: "Changes (simulated)", items: items(newLines, "new"))]
        case .hotfix: [NoteSection(title: "Fixes (simulated)", items: items(Array(fixLines.prefix(2)), "fixed"))]
        case .mixed: [NoteSection(title: "Changes (simulated)", items: items(newLines, "new")), NoteSection(title: "Fixes (simulated)", items: items(fixLines, "fixed"))]
        }
        let headline: String = switch kind {
        case .major: "Simulated update: performance mode and faster loading"
        case .hotfix: "Simulated hotfix: stability and save fixes"
        case .mixed: "Simulated update: performance mode and a stuck quest fixed"
        }
        let keyChanges: [String] = switch kind {
        case .major: ["a new performance mode option", "faster loading between areas"]
        case .hotfix: ["fixed a crash when loading a save", "fixed missing autosaves"]
        case .mixed: ["a new performance mode option", "fixed a quest that could not be completed", "fixed a crash when loading a save"]
        }
        let release = Release(
            id: "sim-\(gameID)-\(Int(arrives.timeIntervalSince1970))", gameID: gameID, displayName: display,
            kind: major ? .major : .hotfix, kindBasis: .studio, announcedAt: arrives,
            notes: notes,
            sourceIDs: [],
            platforms: [PlatformRelease(platform: .ps5, status: .live,
                                        version: Field(value: version, verification: .official, sourceID: "simulated", checkedAt: arrives),
                                        liveAt: Field(value: arrives, verification: .official, sourceID: "simulated", checkedAt: arrives),
                                        bundles: [], verification: .official)],
            headline: headline,
            summary: "This release was created by Simulate update to test notifications. It is not a real release.",
            keyChanges: keyChanges,
            simulated: true, arrivesAt: arrives
        )
        return release
    }

    static func bumpConsoleVersion(_ v: String?, major: Bool) -> String {
        guard let v else { return major ? "01.001.000" : "01.000.001" }
        var parts = v.split(separator: ".").map { Int($0) ?? 0 }
        while parts.count < 3 { parts.append(0) }
        if major { parts[1] += 1; parts[2] = 0 } else { parts[2] += 1 }
        return String(format: "%02d.%03d.%03d", parts[0], parts[1], parts[2])
    }

    /// N-7: a release that arrived while the app is open: no banner, insert and show a pill.
    /// The id the app keeps an alert's game under. A push names the game by its feed id ("apex-legends"), but a game added from
    /// search is kept as "igdb-N", so the foreground pill found no game and never showed for it (jun-alert-test-push, run
    /// 47742824058: both alerts opened the update when tapped, but no pill showed while the app was open). Same rule as openGame.
    func alertGameID(_ gameID: String) -> String { game(gameID) == nil ? (canonicalGameID(gameID) ?? gameID) : gameID }

    func releaseArrivedInForeground(gameID: String, releaseID: String) {
        let gameID = alertGameID(gameID)
        tick()
        highlight = releaseID
        // N-7: shown on every page except the exact update it points to, other pages of the same game included.
        NotificationService.shared.updateBadge(badgeCount)
        // bug-136 (Iris, 12 Dec): on that exact update nothing new shows, but the app looks again, so the page's Checked line
        // honestly reads "Checked just now" (the push follows the feed run that found the update).
        if isViewing(gameID, releaseID) { Task { [weak self] in await self?.refreshFeed() } }
        // The pill needs the update itself: a release the history doesn't hold yet is fetched first, then the pill shows (one
        // pill, so its 4 s timer starts when it can be seen).
        if release(gameID, releaseID) != nil {
            if !isViewing(gameID, releaseID) { showPill(gameID: gameID, releaseID: releaseID) }
        } else {
            Task { [weak self] in
                await self?.refreshHistories([gameID])
                guard let self, self.release(gameID, releaseID) != nil else { return }
                if !self.isViewing(gameID, releaseID) { self.showPill(gameID: gameID, releaseID: releaseID) }
                NotificationService.shared.updateBadge(self.badgeCount)
            }
        }
    }

    /// s-notes-arrived (N-7): the notes of a release that is already out arrived while the app is open. No banner; the history is
    /// fetched so the page has them, and a pill says so unless that update is on screen. It never changes read state or the badge.
    func notesArrivedInForeground(gameID: String, releaseID: String) {
        let gameID = alertGameID(gameID)
        tick()
        let viewing = isViewing(gameID, releaseID)
        Task { [weak self] in
            // On that exact update the whole feed is checked again, so the Checked line is honest too (bug-136); elsewhere the
            // game's history is enough for the pill's page.
            if viewing { await self?.refreshFeed() } else { await self?.refreshHistories([gameID]) }
            self?.notesArrivedLanded(gameID: gameID, releaseID: releaseID)
        }
    }

    /// The notes are in. Elsewhere: the "Notes added" pill (N-7). On that exact update (bug-136, Iris 12 Dec): no pill; the notes fill
    /// in where they are and one quiet line, "Patch notes added just now", sits under the title until the page is left. VoiceOver
    /// hears "Patch notes added".
    func notesArrivedLanded(gameID: String, releaseID: String) {
        if isViewing(gameID, releaseID) {
            notesJustAdded = ReleaseRef(gameID: gameID, releaseID: releaseID)
            AccessibilityNotification.Announcement(Self.notesJustAddedSpoken).post()
        } else {
            showPill(gameID: gameID, releaseID: releaseID, notesArrived: true)
        }
    }
    static let notesJustAddedLine = "Patch notes added just now"
    /// bug-146: how long the pill stays (VoiceOver: until dismissed).
    static let pillSeconds: Double = 8
    static let notesJustAddedSpoken = "Patch notes added"
    /// The update showing "Patch notes added just now", while it stays on screen.
    func showsNotesJustAdded(_ r: Release) -> Bool { notesJustAdded == ReleaseRef(gameID: r.gameID, releaseID: r.id) }
    /// Called whenever what is on screen may have changed: the line goes once its update is no longer the one being read, and does
    /// not come back on return.
    func dropNotesJustAddedIfLeft() {
        if let n = notesJustAdded, !isViewing(n.gameID, n.releaseID) { notesJustAdded = nil }
    }

    /// The pill's words are the alert's (Terry's pick, 8 Dec 2026): its title, then the game and update, so the pill, VoiceOver and the
    /// banner read alike. "New PS5 update: Game Update 1.1", or "Notes added: Game Update 1.1" for a notes-arrived alert.
    static func pillText(game: String, release: String, notesArrived: Bool, likely: Bool = false) -> String {
        let title = notesArrived ? NotificationService.notesAddedTitle : likely ? Self.likelyPillTitle : NotificationService.alertTitle
        return "\(title): \(NotificationService.updateLabel(game: game, update: release))"
    }
    /// copy-alert-steam-only-likely-on-ps5: the pill has no body, so it carries the state the alert's body gives ("Likely on PS5", bug-152).
    static let likelyPillTitle = "New update, likely on PS5"

    /// The "New on PS5" pill dismisses itself after 8 s (bug-146: 4 s was missed with the phone on a desk; Iris, 0.2.0 gate set 4); a
    /// swipe also dismisses it.
    /// Under VoiceOver it stays until dismissed.
    func showPill(gameID: String, releaseID: String, after seconds: Double = AppModel.pillSeconds, notesArrived: Bool = false) {
        if pillWaitsForAdd {
            heldPill = (gameID, releaseID, notesArrived)
            return
        }
        pill = (gameID, releaseID)
        pillIsNotesArrived = notesArrived
        // bug-146 (Aiko, defect 9): VoiceOver hears the pill's words as it appears, as it does a toast's.
        if let game = game(gameID), let r = release(gameID, releaseID) {
            AccessibilityNotification.Announcement(Self.pillText(game: game.name, release: r.displayName, notesArrived: notesArrived, likely: r.isLikelyOnPS5)).post()
        }
        guard !UIAccessibility.isVoiceOverRunning else { return }
        pillTouched = false
        // The clock stops while a finger is on the pill (Iris, bug-146), so reaching for it never races it.
        Task { [weak self] in
            var left = seconds
            while left > 0 {
                try? await Task.sleep(for: .milliseconds(250))
                guard let self, self.pill?.releaseID == releaseID else { return }
                if !self.pillTouched { left -= 0.25 }
            }
            if self?.pill?.releaseID == releaseID { self?.pill = nil }
        }
    }
    /// bug-146: true while a finger is down on the pill (its button style reports the press); its timer waits meanwhile.
    @ObservationIgnored var pillTouched = false
}

extension AppModel {
    /// bug-218 (Priya): "Popular on PS5" in Add never leads with games the feed has no PS5 updates to read (GTA VI, Roblox): they
    /// keep their order but sort after the games that have updates. The pool is read deeper so the first `limit` slots fill.
    func popularOnPS5(limit: Int) -> [CatalogGame] {
        let pool = PS5Index.shared.popular(limit: limit + 40)
        func noSource(_ g: CatalogGame) -> Bool {
            if hasNoPatchSource(g.id) { return true }
            guard let igdb = g.igdbID else { return false }
            return feedIndexGames?.first { $0.igdbId == igdb }?.patchSource == false && (gameReleases[g.id] ?? []).isEmpty
        }
        let withUpdates = pool.filter { !noSource($0) }
        let without = pool.filter { noSource($0) }
        return Array((withUpdates + without).prefix(limit))
    }

    /// QA (INTERNAL, s-news-quiet-05): the quiet-news fixture, with no network. 12 invented stories, the newest 75 days old, or none;
    /// with `series`, 7 invented stories from "the Dawnwalker series" (5 shown, "Show all 7"); with `busy`, 20 stories from the last
    /// 40 days instead (not quiet, bug-220). Shared with the news-rich routes.
    func qaQuietNews(_ gameID: String, none: Bool, series: Bool, busy: Bool = false) {
        let day = 86_400.0
        var list: [NewsItem] = []
        if !none {
            for i in 0..<(busy ? 20 : 12) {
                let n = i + 1
                let title: String = i % 2 == 0 ? "Sample story \(n): the studio shares a look at what came next" : "Sample story \(n): a patch round-up"
                let age: Double = (busy ? 1.0 + Double(i) * 2.0 : 75.0 + Double(i) * 9.0) * day
                let tag: String = i % 3 == 0 ? "official" : "reported"
                guard let url = URL(string: "https://example.com/news/\(n)") else { continue }
                list.append(NewsItem(title: title, date: Date.now.addingTimeInterval(-age), url: url, verification: tag))
            }
        }
        var block: NewsSeries?
        if series {
            var rows: [NewsSeries.Item] = []
            for i in 0..<7 {
                let n = i + 1
                let game: String = i % 2 == 0 ? "Dawnwalker: Night Road" : "Dawnwalker Tactics"
                let age: Double = (2.0 + Double(i) * 6.0) * day
                guard let url = URL(string: "https://example.com/series/\(n)") else { continue }
                rows.append(NewsSeries.Item(gameId: nil, gameName: game, title: "Sample series story \(n): a first look at what the studio showed",
                                            date: Date.now.addingTimeInterval(-age), url: url, verification: i % 3 == 0 ? "official" : "reported"))
            }
            block = NewsSeries(name: "Dawnwalker", items: rows)
        }
        NewsStore.shared.qaSet(gameID, items: list, newestAt: list.first?.date, series: block)
    }
}
