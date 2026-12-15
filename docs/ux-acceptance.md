# Playscribe (formerly Gamebook) UX flows and acceptance criteria (v2.7, 2026-11-03: J-6 Owned glyph, Notify me about, Add N games bar; v2.2, 2026-10-26: V-4 "Unconfirmed" treatment for press-reported releases, approved by Terry; v2.1, 2026-10-25: D-10..D-13 side swap, multitasking, PS5-style tiles, saved preferences; v2.0 section 11 "One layout, every pose" after Terry's native test supersedes section 9, B-5, B-6, R-9, R-10, TT-1 and TT-3; v1.4: section 10 gamer-review fixes GR-1..GR-7, N-11 quiet Reported alert; v1.3 Tabletop and video redesign TT/VB; v1.2 section 9 Open pose and transitions added; v1.1 added G-12, G-13)

Owner: UX/CX QA thread. Decided 2026-10-24 under Terry's delegation. This is the contract the SwiftUI app builds against and QA tests against. Put it in the repo as `docs/ux-acceptance.md`. IDs are stable: cite them in commits and test names.

It supersedes `fixes-round1.md`, which is folded in here. The PS5 data rules come from `gamebook/platform-data/ps5-patch-data-spec.md`; where this file says "On PS5", "Reported", "Pending" or "PC only so far", it uses that spec's definitions.

Apple sources (read 2026-10-24): Designing for iPhone Duo, Preparing your app for iPhone Duo, ArrangementView, ReservedRegion, HIG Launching, Onboarding, Notifications, Managing notifications, Privacy, Sheets and Accessibility. The full citations are in the QA report: https://claude.ai/artifact/2Np2LsLqvGewDfR5UFsYEY

---

## 0. Poses and global layout

| Pose | Display / size class | Bars | Main layout |
|---|---|---|---|
| **Closed** (portrait) | outer, compact | system vertical rail, trailing | one column (NavigationStack) |
| **Closed landscape** | outer, compact | vertical rail | one column |
| **Open portrait** | inner, regular | system horizontal bars (top nav, bottom tabs) | one column, wider grid |
| **Open landscape** | inner, regular | vertical rail | NavigationSplitView: library sidebar + detail |
| **Book** (landscape, folded) | inner, divided vertically | vertical rail | left page / right page via ArrangementView split |
| **Tabletop** (portrait, folded) | inner, divided horizontally | **custom: every control on a trailing rail in the lower half** (Terry's rule, overriding the system's horizontal bars) | upper = stage (view only), lower = controls + content, via ArrangementView overlay |

- **G-1** Navigation: a `TabView` with three tabs: Library, Updates and Search (search role). Library pushes the game book onto a `NavigationStack`. In open landscape it is a `NavigationSplitView` (sidebar = library, detail = game book). Navigation containers sit outside every ArrangementView.
- **G-2** Leaving a game book is **Back** (chevron, accessibility label "Library") in every pose. **Close (X)** is used only for modal content: the Add game sheet, the video player and Settings.
- **G-3** Toolbar items have both a title and an SF Symbol. Back sits at the top of the vertical axis, then the pinned action, then the groups. Overflow uses the system menu.
- **G-4** Tabletop: **no tappable element has its frame above the top of the fold region.** This includes alerts the app draws, banners, pills, sheet headers and video posters. The stage view is `.allowsHitTesting(false)`. System alerts and the permission prompt are exempt because the system places them.
  - Design note (2026-11-07): the hero caption (chips, headline, byline) is capped at AX3 by design, as the Tabletop rail is at 44 pt. At AX4 and AX5 it stays at the AX3 size, the headline wraps on whole words (at most four lines, ending in "…" at a word boundary), and chips wrap or stack before any is dropped. The Closed landscape wide card shows "New update" only; its version and date are in the VoiceOver label.
- **G-5** No tappable element intersects an active `.division` reserved region in any pose (`proxy.reservedRegions(kind: .division)`).
- **G-6** All content clears the outer camera's `.occlusion` region. Sheets use system presentation so this is automatic.
- **G-7** Hit targets are at least 44 × 44 pt. No text is smaller than 11 pt at default size. Contrast meets WCAG AA in dark mode, which is the default appearance.
- **G-8** Dynamic Type: all text uses text styles. Up to AX5, game names never truncate: they wrap, and rows stack the cover above the text at accessibility sizes. Nothing is clipped horizontally.
- **G-9** Reduce Motion: no parallax, zoom or animated key art. Transitions become cross-fades. Key-art video and animation do not autoplay when Reduce Motion is on or Video Autoplay is off. Panels and pills that slide in cross-fade; programmatic scrolls and expanding sections are instant (`Motion`, `slideTransition`; `tools/ci/motion_guard.py` fails a slide, spring or loop with no fallback). Haptics stay on: Reduce Motion is about movement, and the system Haptics switch silences them. Sound follows the silent switch (the pop and the muted cover loop are ambient); only a video the person starts plays with it on.
- **G-10** VoiceOver: every control has a label. Covers are announced as "<Game> cover". Unread dots are announced as "Unread". Verification tags are read out ("Unconfirmed on PS5, from press reports", V-4).
- **G-11** The app is dark by default and supports light mode. The accent colour is used only for interactive elements and unread state.
- **G-12** No outer-cover content while open. No API lets an app draw on the outer display while the device is open (confirmed by the Xcode build, 2026-10-24). Nothing in the app may depend on a cover, badge or hint there. The brand's cover badge is a design reference only. Re-check if Apple adds an API.
- **G-13** Accent fills (buttons, badges, unread counts) draw text in accent.on #2A1600, never white. Tertiary text is #A39BAE (at least 4.5:1 on every ink surface).
- **G-14** Type rules. Section labels are sentence case ("About", "All updates", "Watch along", "You might also like"). Small status eyebrows stay uppercase ("New update", "Day-one patch", "Continue" in their capital form on the cover). A game title shown on screen goes through `gluingTrailingNumeral`, so a trailing numeral never sits alone on a line ("Kingdom Come: Deliverance II" keeps "Deliverance II" together). A version number ("01.004.000", "v1.1") never breaks at its dots: it goes through `keepingVersionsTogether` and drops to the next line whole. `tools/ci/typography_guard.py` checks titles (escape `title-ok`), dots and apostrophes; `dot-ok` is only for code that strips a dot or a test asserting a dot is absent.
- **G-15** Status bar in light mode (bug-064, Iris). The clock and glyphs are light wherever art or the player is under the bar, and dark only over the cream page. The bar turns dark once the art's bottom edge passes the bar's bottom, and turns light again only when the edge is 8 pt below it, so a resting scroll never flickers. Art under the bar carries a top scrim so the clock holds 4.5:1 and the glyphs 3:1 over bright art. It is set from a clear window above the app's that takes no touches and is hidden from VoiceOver (`StatusBarTone`); the app's own window and colours are never touched, so closing the player or a sheet leaves the page as it was. Only art at least 60% of the window's width counts, never a tile. Dark mode is unchanged: the window is made only the first time the page is light, and hidden whenever it is dark, so a dark run never has one and the app's window sets the bar as before. The scheme is read from the app window's trait, so a runtime switch (Settings > Appearance, or the phone's setting under System, G-11) shows or hides the window and re-decides the bar without a relaunch. `StatusBarToneTests` covers the switch and the hysteresis; Mac stills measure the contrast at scroll 0 and past the hero.

## 1. Pose changes (continuity)

- **P-1** Opening, closing, folding or rotating keeps: the selected tab, the open game, the chapter, which releases are expanded, the scroll anchor (the same release header stays at the top of the viewport, within one row), search text and focus, the note draft, and an open sheet (shown in the new pose's placement).
- **P-2** A playing video keeps playing across every pose change, within 0.5 s of its position, without restarting. The same player instance moves.
- **P-3** No layout jump over 1 s. Controls move only as far as needed. Rail items keep their order in every pose.
- **P-4** Closing the device while a sheet is open keeps the sheet on the outer display, with its Close at the top of the vertical bar.
- **P-5** Unread state is never changed by a pose change.

## 2. Launch and first run

Decision: the native launch screen is a plain background colour matching the Library (no logo or text, per HIG Launching). The branded Playscribe splash plays **only on the first launch after install**. It is posture-aware ("Game | book" across the hinge in Book), lasts 0.8 s plus a 0.3 s fade, and under Reduce Motion it is a 0.3 s fade with no movement. Later launches go straight to the restored state.

- **L-1** Cold launch to an interactive first screen takes 1.0 s or less, excluding the first-run splash.
- **L-2** Later launches restore the last tab, game, chapter and scroll anchor (HIG Launching: restore previous state).
- **L-3** A launch from a notification never shows the splash, even on first run, and goes straight to the release (N-6).
- **L-4** No permission prompt, account prompt or tutorial at launch.

### First run = the empty Library

- **F-1** With an empty library, the Library tab shows the onboarding empty state:
  - the title "Add your PS5 games"
  - the line "Follow a game to get its PS5 patch notes in one place."
  - a search field focused only when tapped
  - "Popular on PS5", a list of 12 titles with cover, name and an Add button
  - the link "Add a game that isn’t listed".
- **F-2** Filter chips and Sort are hidden until the library has 2 or more games. The library search field is hidden until it has 6 or more.
- **F-3** The empty-state glyph is a book, not a magnifying glass.
- **F-4** The Updates tab with an empty library says "Updates for your games show here" and has a button "Add a game" that switches to Library.
- **F-5** Adding the first game shows it in the library immediately, then shows the notification invitation card (N-1). The first offer rides a bottom inset above the bar (see N-1), so it is in view at once without scrolling.
- **F-6** This state is reachable in debug builds via a "Reset to first run" item in Settings.

## 3. Library

- **B-1** *(Superseded by D-12: tiles are the default and rows are the List option.)* Closed: rows have a 44 pt cover, the name (up to 2 lines), a status pill, the latest **On PS5** release name with its date, and an unread count. Open flat: 112 pt tiles. Book: 100 pt tiles. Tabletop: 84 pt tiles. One fixed cover size per pose (Terry). When divided, prefer an even number of columns if the fixed size allows it.
- **B-2** *(Superseded by GR-1.)* A game with no On PS5 release shows its latest known PS5 version and date with "Watching for PS5 notes", never a bare "No PS5 notes yet".
- **B-3** Default sort is "Recently updated on PS5". The other sort is "Name". Filters are All, Owned, Wishlist and Watching, each with a count.
- **B-4** "Continue" tile: the game with the most recent unread On PS5 release, as the first item, with key art. Tapping it opens that game on its newest unread release. It is hidden when nothing is unread.
- **B-5** Tabletop: the upper half shows the Continue game's key art and title, view-only. Search, filters, sort and the grid are in the lower half. The Continue tile is the first grid item.
- **B-6** Book: the left page holds key art, title and Continue; the right page holds search, filters and the grid.
- **B-7** The ⋯ menu on a game has: Status (Owned / Wishlist / Watching), Notifications (All updates / Major only / Off) and Remove.
- **B-8** Remove takes effect immediately and shows the toast "Removed <Game>" with **Undo**, visible for 6 s. Undo restores status, notification level, bookmarks and notes.
- **B-10** Quick actions: a long press on a game (Library tile or row, Upcoming, Search result) opens the status menu (Owned, Wishlist, Watching with a tick on the current one, Remove in red); outside the library it offers the ways to add. VoiceOver gets the same choices as custom actions ("Set to…", "Remove…"). Search result rows also have a trailing swipe Remove (no full swipe). A status change gives a light haptic. The tip "Press and hold a game to change or remove it" shows twice, then never: one line of secondary text right under the Library tiles, before the other cards (and before the chips where they follow the tiles, B-12), in every pose (bug-120: not a floating toast, which covered the PS Plus card in Book). It is not tappable, and it goes at once on the first press and hold, or on a fold more than 6 s after it shows (bug-094; a launch into Book or Tabletop settles from Open in that time). Tabletop: nothing above the fold is interactive.
- **B-11** The Wishlist status circle on a tile is a solid #F5C84B disc with an ink glyph; Owned and Watching keep the translucent circle with a white glyph.
- **B-9** A filter with no matches shows "No <filter> games" and a "Show all" button.
- **B-12** Pose parity (Library): every pose shows the same blocks in one order. One exception (Nadia, 24 Nov 2026): at AX1 and up in Closed (portrait and landscape), and in Tabletop at every text size, the filter chips follow the tiles, so a game is on the first screen (Tabletop: 015fb347, #610, cited by Nadia as 28c6063; Closed: #635; Tabletop at standard size: bug-135, Iris 12 Dec 2026, because the pinned alerts offer left only the top of each tile showing). In Tabletop the Sort and Genre row follows the chips too, so its lower half reads: Checked line, Previous and Next, the Playing/Upcoming switch, the tiles, the chips, Sort and Genre. Nothing else moves and no chip is dropped. At AX sizes the chips sit two to a row where both whole labels fit, otherwise one to a row; never a sideways scroller (r060). Test: `LibraryOrderParityTests` (same blocks at every size, only the chips may move, and only there). Heights only, by width (Iris, 7 Dec, mirroring #803): below AX sizes, where the container has room for a 520 pt switch and a search field beside it (flat landscape, Open and Pro Max), the search shares the switch's row and Sort and Genre share the chips' row; the order and every chip are unchanged. AX sizes keep the stacked rows.

## 4. Add a game

- **A-1** "+" (pinned toolbar item) opens a system sheet. Its Close is a `cancellationAction`: top of the vertical bar on the outer display, sheet header elsewhere, lower half in tabletop. *(v1.4: rows and tiles select, and an "Add n" confirmation action adds them all, see GR-7.)*
- **A-2** The sheet contains:
  - a status segmented control (Owned, Wishlist, Watching; default Owned)
  - a search field
  - "Popular on PS5", which excludes games already in the library.
- **A-3** Search starts at 2 characters, debounced 250 ms, and matches the IGDB PS5 catalogue. There is one row per IGDB id: no duplicates, and the record with art wins. Games already added show "In library" (disabled) and are listed after the others.
- **A-4** No results: "No PS5 game matches '<query>'" plus "Add '<query>' yourself", which opens custom entry with the name prefilled.
- **A-5** Add closes the sheet, scrolls the library to the new game, highlights it for 1 s, and shows the toast "Added <Game>" with an Undo button.
- **A-6** Custom game: a name (required) and platform (default PS5). It shows a placeholder cover with the title and "No PS5 notes yet".
- **A-7** Search failure (offline or server error): "Can’t search right now" plus Retry. Popular titles come from the bundled catalogue and still show.
- **A-8** While the sheet is open, everything behind it is inert, and the rail "+" is hidden or disabled.
- **A-9** The newly added game's default notification level is **All updates** for Owned and **Major only** for Wishlist and Watching.

## 5. Read an update (game book)

- **R-1** Opening a game shows the Updates chapter. The newest **On PS5** release is expanded and scrolled to the top. Older releases are collapsed. This holds on every opening, from a tile, the hero, a search hit or a link, and after a relaunch: a game never reopens on the section it was left on in an earlier visit (bug-072, `GameOpensOnNewestTests`). Back within a visit still returns to the section the reader was on (bug-070). The page never keeps its old scroll: a game opened afresh drops its reading places and lands at the top (bug-106, `GameOpensOnNewestTests`); only the Library keeps its place (#696). In one column (Closed, Open portrait) What's new leads with the newest update's notes shown in place under the section bar, as the update page reads (title, PS5 line, headline, What's new, grouped notes), except that a PS5 number from the PS5 build list and its note ("Reported as 01.006.000", "Version number not confirmed by the publisher.") show only on the update page itself and the Tabletop stage, never in place on the game page; an official number stays (bug-127, Iris 9 Dec, `PS5StatusLines.inPlace`), with "Checked" under it and "All updates" below with the older rows; no row stands for the newest update, and it pushes nothing. With no notes the same spot shows that update's honest-miss line. Book's right page and Tabletop's stage already show the newest update, so they are unchanged. Same order at AX5, whole-word wraps (bug-106b, UI test `testRowsOpenTheirRelease`).
- **R-2** Release header: display name ("Update 1.1"), kind label (Day-one patch / Hotfix / Patch / Major update / Silent update), the PS5 live date, and the PS5 version string exactly as the console shows it ("01.004.000"), or nothing if unknown.
- **R-3** Facts *(v1.4: shown as one line under the key changes, see GR-3; this list is the expanded view)*:
  - **Status:** "Live on PS5", "Announced for PS5" or "Reported on PS5"
  - **PS5 version**
  - **Download:** size, with "Reported" if from the press
  - **Includes:** bundled PC releases, as links to them within the PC only group
  - **Video**
  - the line "Gamebook can’t see what’s installed on your console."
- **R-4** Notes are grouped by section. Items flagged `ps5ProOnly` carry a "PS5 Pro" tag. PC-only items inside a console release are hidden behind "Show PC-only changes (n)".
- **R-5** Spoiler items are blurred with the text "Spoiler. Tap to show." (VoiceOver: label "Spoiler", hint "Tap to show"). A per-game toggle (eye symbol) reveals all of them. The studio's own `[spoiler]` span and every line after its spoiler warning are marked in the feed (`NoteItem.spoiler`). A group whose lines are all spoilers shows "Hidden for spoilers" in place of its name, and no spoiler line is quoted in an alert, a share card, the headline or What's new. Sub-headings in a post (bold-only lines) are group titles, never bullets, and a lead-in line ("…this update includes:") is not a note.
- **R-6** A release becomes **read** when its expanded body has been at least 50% on screen for 1 s, or via "Mark all read". The app icon badge and the Library tab badge update at once.
- **R-6a** Opening an update on purpose reads it at once, on every path (notification tap cold or warm, Updates row, Library tile or hero, deep link, Contents row): the update the Page lands on is marked read as the game opens, and the badges update. Every release row (Updates, Contents) has "Mark as unread" in its long-press menu ("Mark as read" while unread); Updates rows also take a deliberate leading swipe (no full swipe); the release body keeps its button.
- **R-7** Sections (0.5.6 redesign, Card C; amends the chapter list): five, in a fixed order, What's new, News, Companion, Gallery, My book. World and Companion are one section, Companion, with a World / Tips filter inside it only when the game has both kinds (in Tabletop, where the section is on the view-only stage, the filter sits in the lower half under the bar and drives the stage). Companion opens with "At a glance" (companion-igdb-base-b, Iris 7 Dec): the game's base facts from the feed, the first block, above the World / Tips filter, in every pose (Tabletop: the stage cannot scroll, so a fact the fold cut was lost; the block is the first thing in the lower panel's scroll instead, after the bar and filter, every row reachable at AX5; nothing tappable). Rows in a fixed order, Time to beat ("About 22 hours", "Under an hour"), Modes, Franchise, Themes; a missing field drops its row, none at all drops the block. Standard text: label leading in secondary, value trailing, a hairline between rows; from AX1 the label stacks above the value and values wrap on whole words. One VoiceOver element per row ("Time to beat, about 22 hours"). A game with only these facts shows Companion. The Sources footer reads "Game database" for this block, never the database's name (V-3). Model: `CompanionModel.facts` (CompanionFactsTests); QA: `-qaCompanionFacts all|modes`. Empty sections hide: Companion with no entries, Gallery with no items, News once it has loaded with no headlines (it shows while loading or after a failure, and never vanishes while on screen). What's new and My book always show. A saved or routed World opens Companion on its World filter. Model: `GameSections` (GameSectionsTests). Layout (s-06-gamepage-nav-layout; bug-125, Iris 9 Dec): Closed and Open portrait are one column (`GamePageColumn`); Open held upright (the inner display wider than tall, no fold) reads as Book, the game on the left page and the open update on the right, split 40 pt around the window's centre (`DuoContext.gamePageContext`, `openHinge`), with Book's hinge keep-out, nothing tappable in the band and no push. One column: art and title scroll away, the section bar is pinned under them and never scrolls away, and the list fades out 26 pt beneath it. Up to AX2 the bar is text tabs, 48 pt tall, the current tab bold with a 3 pt accent underline and the selected trait; they never become the picker (10 pt padding, else 6 pt, else 4 pt with the spare room shared evenly and a 44 pt tap width each, else they scroll sideways with 20 pt edge fades and the current tab scrolled into view). From AX3, one 76 pt picker showing the current section on one line (never below the AX3 size) with a chevron, listing all five with the current one ticked ("What's new, section picker, 1 of 5"). What's new is the list of updates: search first, Mark n read, the updates (each opens as a pushed page, J-1), then the game's basics; the open display caps it at a 600 pt reading width. Book: the left page is the game (art, title, the sections as a table of contents pinned once it reaches the top, the updates), the right page the open update. Tabletop: the stage is view only; the bar is the first thing in the lower half, pinned above its list. Pinned, the bar (the table of contents in Book) fades the list out 26 pt beneath it in every pose, whatever the scroll view's top inset. Tabletop's stage draws no controls: Companion cards there have no bookmark glyph, and the rail's Bookmarks menu (lower half) lists the entries the stage shows, ticked when bookmarked (UI test: TabletopStageTests). Each section keeps its own scroll position within the session; switching keeps the bar where it is. UI test: SectionBarTests. Sideways rails (You might also like, Library chips, Add game's Popular on PS5, Tabletop's letter strip) fade only an edge with more content beyond it: the trailing edge at rest, the leading edge once scrolled, neither when everything fits (Terry 26 Nov; model `RailEdges`, RailEdgesTests). Update rows (s-06-list-rows-patch-first, s3.png): the patch name first, bold, with "New" in accent text at the end of its line while unread; the headline second; then the date and the PS5 line ("Out on PS5", "Announced for PS5", "Reported on PS5", "Not planned for PS5", from the PS5 row's state only, never a version number); a hairline between rows (none after the last, where the Divider before About marks the end); whole-word ellipsis, no dot separators; at accessibility sizes the date and the PS5 line stack when they do not share a line. A release with no patch name leads with its headline alone, never a blank row. Model: `UpdateRowText` (UpdateRowTextTests).
  - *(0.5.5 and earlier, replaced by the bar above:)* Chapters (Updates, World, Companion, Gallery, My book; empty chapters are hidden). Every chapter is always in view (#331): one row with icons when it fits, else one row of titles, else the chips wrap onto a second row (accessibility sizes, narrow columns). Nothing hides behind a scroll. All chapters are reachable in every pose.
- **R-8** Game actions live in the toolbar only (no duplicate pills): Notifications (bell), Spoilers (eye), Status (tag), Mark all read (checkmark, shown only when unread exists), Bookmark the release (per release, inline).
- **R-9** Book: the left page holds key art and the contents of releases (tap to jump); the right page holds the reading pane.
- **R-10** Tabletop: the upper stage shows the release's key art and display name. The lower half holds chapters, release jump chips and reading. No release header straddles the fold. On the Gallery section the stage is the game's art at 16:9 with its name on it, shown once (no art band above it) and made smaller when the stage is short so it always ends above the fold, never a list; every video is a row in the lower half (72 x 40 pt thumbnail with a play badge, the title in headline, 44 pt), with pictures under "Photos" (tap to use as the backdrop) (Iris, reflection-0.6 spec 6; Terry's Duo, 21 Nov: the stage listed the videos again, untappable).
- **R-11** Video: tapping the video row opens the player modal. Close is at the top of the rail, or in the lower half in tabletop. In tabletop, video is in the upper half and Play/Pause, scrubber, mute and Close are in the lower half from the start (ArrangementView overlay: controls primary, video secondary). Closing returns to the same scroll anchor. Autoplay only when Settings > Video > Autoplay videos is on (default off) and Reduce Motion is off (G-9); otherwise the person taps play. Reflection mode (Settings > Video, default on; Terry's Duo test, 14 Nov, 0.5.5): in Tabletop only, the playing video is mirrored under the fold, behind the lower-half controls (the hinge band stays unpainted), for update videos and game trailers alike. The render server draws it: a replica of the playing web view (`snapshotView(afterScreenUpdates: false)`), refreshed 15 to 30 times a second (a `CAReplicatorLayer` drew on the simulator but not on the Duo, where WebKit's video is a hosted layer; Terry, 19 Nov: "missing entirely"). Since 0.6.0 (Iris, reflection-0.6 spec, after Terry's Duo, 21 Nov: "not a very elegant solution") it is the video's bottom strip at true scale, flipped, starting directly under the video at the top of the lower half and exactly the video's width; it fades with a quadratic ease to the page surface (ink0) over a band of at most 120 pt and 15% of the lower half, under a 3 pt Gaussian blur, at 55% at its edge while the controls are faded (Iris, 21 Nov: 35% was practically invisible on dark footage) and 20% while they show (TT-4). Text over it has no plates: the grey is white at 85%, which keeps 4.5:1 over a mirrored white frame at 20%. View only, hidden from VoiceOver. It is the live picture or nothing: no poster, thumbnail or held frame stands in for it, and it stops when the mirror is off. No mirror before playback starts, in Closed, Book or Open, under Reduce Motion (a live mirror moves, G-9) or under Reduce Transparency. ReflectionTests and tools/qa/mirror-pixels.sh measure it in pixels: on a bright frame the band's brightest pixels reach 25% of the video's with the controls faded. Playback is always inline, in our layout: the player never hands off to the iOS fullscreen player (Terry's Duo, 20 Nov: Play in Tabletop opened it, so the transport and mirror were gone). Element fullscreen is off, the embed sets `playsinline=1` and `fs=0`, and a script in every frame, YouTube's included, refuses fullscreen requests and returns the video to inline if fullscreen begins anyway; Picture in Picture is kept (D-11). The player is dark in light and dark mode, status bar included: its cover pins the dark scheme, so the clock and Wi-Fi draw light over it, and the window's own scheme returns when it closes (Quinn and Iris, 21 Nov: about 1.1:1 in light mode before).
- **R-12** Video that can’t play in our player: the player says why ("This video plays only on YouTube" when its owner blocks other apps, IFrame errors 101 and 150; otherwise "This video can’t play here") and offers "Open in YouTube" and Close (Terry, 20 Nov: "If video unavailable then it must instead say open in YouTube"). This is the only hand-off; it opens through the system, not the app’s link handler. Every other video plays in our player: any YouTube link the app opens (news, notes, Links) plays there, and there is no video search link.
- **R-13** Full screen (Terry on build 16, 21 Nov: "There's no full screen option when playing videos"). In Closed (both orientations) and Open, the update player and the trailer player have a Full screen button in the navigation bar, beside Close. It is our own mode, never the iOS fullscreen player (R-11): the same web view moves into a black, full-window frame, so playback carries on; the video is 16:9 as large as the window allows, centred; the navigation bar and home indicator hide; YouTube's own controls stay. One Exit full screen button (44 pt, white on a 60% black circle) never sits on YouTube's own top controls (Iris): the video is fitted to leave at least 52 pt above it (and the same below, so it stays centred), and Exit sits in that black margin, top trailing, always visible and never faded (Iris on dbf1bc12: Closed landscape had no visible way out). A fade path remains only for a window too small to leave the margin: there Exit is top leading, fades after 4 s, and the first tap only brings it back without reaching YouTube's player. The VoiceOver escape gesture also leaves. Turning or folding keeps playback and time and re-fits the 16:9 frame. The entry button exists only where full screen does: none, not a disabled one, in Book and Tabletop. Book and Tabletop have no full screen: in Book a full-bleed video would cross the hinge with YouTube's controls on it, and Tabletop's standing half is already the video's stage. Turning into Book or Tabletop ends full screen. No mirror in full screen; the reflection stays Tabletop only. `FullBleedVideoTests` covers where it is offered and the frame.

### PS5 verification states (from the data spec)

| State | Where it shows | Unread / badge | Push | UI |
|---|---|---|---|---|
| **On PS5** (live + official) | main release list, Updates tab | yes | yes, once | no tag; version shown |
| **Announced for PS5** (official) | main list, under "Coming to PS5" | no | no | "Announced" tag, expected date if official |
| **Reported on PS5** (press only) | main list, "Unconfirmed" group (V-4) | no | quiet alert, once (N-11) | "Unconfirmed" chip (V-4); version only if the press gave one |
| **Silent** (reported, no notes) | main list | no | quiet alert, once (N-11) | "Reported" + "Silent update" + "No official notes" |
| **Pending** | **nowhere** | no | no | none |
| **PC only so far** | collapsed group "PC only so far (n updates)" at the end of the journal | never | never | "PC" tag; never in the Updates tab (footnote count only) |
| **Not coming to PS5** (official notPlanned) | inside the PC only group | never | never | "Not planned for PS5" |

- **V-1** Moving from Reported to On PS5 updates the item in place, removes the tag, makes it unread and pushes once, if notifications allow. Moving from On PS5 to anything else never happens in the UI; corrections edit facts silently.
- **V-2** A PC version number never appears as a PS5 version anywhere.
- **V-3** No source names, URLs or credits appear in the UI. Tags are the only provenance signal. One exception (Terry, 2026-11-05): a link row names the destination it opens by brand, from the link host ("Read full notes on Steam", "PS5 update page on PlayStation", "All patch notes on Ubisoft"), never an address; a host not in the brand map reads "on the developer’s site". The game page's patch-notes row says "PC patch notes on Steam" when none of the game's PS5 updates links a Steam post, so Steam is only the PC port's news (bug-126, Iris and Ezra, 9 Dec); with one, it stays "All patch notes on Steam". The row shows only on the game page, never on the cover or an update page. The external-link glyph stays; the label wraps and never truncates, at AX sizes too; VoiceOver reads the whole label plus "opens in browser". Companion page only (Terry, 13 Nov; scoped by Nadia, 29 Nov): a Sources footer at the end of the Companion section names the source of each block shown on that page ("Official game material", "Press coverage", or the brand of a Trophies or Maps link), and nothing else. Companion's Trophies and Maps rows show only for a host in the brand map; an unnamed host is skipped there, never "on the developer’s site". Every other page keeps V-3 unchanged.
- **V-3a In-app browser** (s-07-in-app-browser; Terry, 14 Nov; Iris, 29 Nov). A link or news row that opens a web page (http or https, with a host) keeps it in the app in the system web view, with its own Done and Open in Safari buttons and the system tint. Closed shows it full screen. Open shows it as a form sheet. Book and Tabletop hand the page to the default browser: in Book a full-screen page would put its top bar across the hinge, and in Tabletop its controls would sit above the fold. A page already open stays in the app when the device folds or unfolds, because the system web view never tells the app where the reader went and a handoff would lose their place: Closed to Open and Closed or Open to Book keep it as it is. The one exception is Tabletop: a page open when the device settles there closes and opens in the default browser, because its controls would sit above the fold (G-4). A Tabletop angle the hinge only passes on the way to Open does not count. YouTube links still play in our player (R-11), and mail, phone and App Store links keep their own apps. The row's label, the external-link glyph and the VoiceOver "opens in browser" hint are unchanged (V-3).
- **V-4 Unconfirmed is always labelled and visibly separate** (Terry, 2026-10-26: "make sure it’s tagged/visually separate, i.e. 'Unconfirmed' or similar"). Every Reported or Silent release is shown to users as **Unconfirmed**. The internal state keeps its name. The treatment never borrows the confirmed look (ember, unread dot, "Update" badge).
  - **Chip:** "Unconfirmed", in tertiary text (#A39BAE) inside a 1 pt *dashed* outline, with no fill and no ember. Confirmed releases never have a dashed outline. VoiceOver reads "Unconfirmed on PS5, from press reports" (G-10 updated).
  - **Alert (N-11):** the title starts "Unconfirmed:", for example "Unconfirmed: Kingdom Come: Deliverance II Patch 1.6 on PS5". The body is "From press reports. We’ll tell you when it’s official."
    - It uses its own `threadIdentifier` ("unconfirmed"), so the system groups these apart from confirmed updates.
    - It has a separate notification category, so the long-press preview shows the chip.
    - On confirmation, the silent replacement takes the confirmed text, with no "Unconfirmed".
  - **Library tile and row:** no ember "Update" badge and no unread count. A small dashed "Unconfirmed" chip sits on the tile's lower-left corner, and the caption reads "Patch 1.6 (Unconfirmed)". If a game has both, the confirmed badge wins and the chip is dropped, so there's only one mark per tile.
  - **Game book, Contents:** the release timeline shows an "Unconfirmed" subheader above the confirmed releases whenever any exist. Its rows use the dashed outline and chip, never the unread dot.
  - **Game book, Page:** an unconfirmed release opens with a full-width band under the header that reads "Unconfirmed. From press reports, not in official PS5 notes yet.", with a dashed top and bottom rule. The facts line reads "Unconfirmed on PS5, 7 GB (reported), 25 Jun".
  - **Updates tab, search results, the Tabletop reader and the Open Margin** use the same chip.
  - **When a release is confirmed,** the chip, the band and the group membership disappear in place, and the release becomes unread with the normal ember treatment (V-1).
  - Acceptance:
    - Every Reported or Silent release shows "Unconfirmed" on every surface listed above, and no confirmed release shows a dashed outline.
    - A snapshot test of the tile, row, Page band and alert text.
    - VoiceOver reads "Unconfirmed".
    - Confirming removes the treatment without a second alert.

## 6. Notifications: invitation back

- **N-1** Permission is asked in context, never at launch. Once a game is in the Library, a card after the games (in every pose, the same order: games first, then the alerts, catch-up and PS Plus cards) reads "Be first to know when a patch drops" with **Turn on alerts** (opens the system prompt) and **Not now**. Swiping the card is the same as Not now. Not now rests the card for 7 days; it returns at most 3 times in all. If the system prompt is declined, the card rests the same way. If iOS notifications are denied, the card instead reads "Alerts are off" with **Open Settings**. It never shows after a yes. The first offer, on the first Library appearance after games are added (never during the tour, never beside N-9), is the same card as a bottom inset above the tab bar or toolbar, compact (title on one line, both buttons in a row, no body line; at AX3 to AX5 the title wraps and the buttons stack), in view in every pose and at any scroll position: full width in Closed and Open, under the Library page only and 24 pt clear of the hinge in Book, at the bottom of the lower half in Tabletop (Tabletop at AX sizes: in the page after the first row of tiles, before the chips, not pinned; bug-135, Iris); its label is "Alerts offer". Not now or a swipe rests it, and its returns use the card's place after the games, as below. The card sits above the catch-up and PS Plus cards; at accessibility sizes it drops its body line, and it animates out (a plain fade under Reduce Motion). Settings > Notifications always offers **Turn on alerts** or **Open iOS Settings** as the way back, with the caption "Alerts are off for Playscribe in iOS Settings." when denied. Both refresh when the app becomes active again.
- **N-2** Tapping the bell before a decision skips the card and opens the system prompt directly. If permission is denied, the bell menu shows "Notifications are off for Playscribe" plus "Open Settings". The per-game choice is still stored.
- **N-3** A push is sent only when a release reaches On PS5 for a followed game whose level allows it. "Major only" covers `major` and `dayOne`. Every PS5 update alert, hotfix, patch, major and dayOne, goes out with interruption level `.active` and a sound (s-notes-alerts-never-quiet: a player with notifications on wants to know at once). Only the player's own quiet hours make it `.passive` and silent. Never Time Sensitive. There is one push per release, ever.
- **N-4** Content (Terry's pick, 8 Dec 2026, checked by Ezra: title "New PS5 update", or "Notes added" when notes arrive; body "{Game} has a new PS5 update.", or "No patch notes found yet for {Game} {update name}." (reordered 9 Dec so a Closed banner cut to two lines still says there are no notes) without notes, or "{Game} {update name} now has patch notes." when notes arrive; the game is named once, nothing is quoted from the notes, no "See what changed."):
  - title = "New PS5 update" or "Notes added" (not the game's name, so the two alerts for one update never look alike)
  - body = the plain line above, curly apostrophes, the game's name whole; past 110 characters the update's name is dropped, never the game's. Sentence case, no app name, no emoji, never a quote from the notes.
  - `threadIdentifier` = game id
  - `hiddenPreviewsBodyPlaceholder` = "A game you follow has an update".
- **N-5** If 3 or more games update within 10 minutes, they are summarised by the system thread grouping. No custom digest.
- **N-6** Tapping a notification (cold, warm, closed or open) opens the update page, no extra chrome, in whatever pose the device is in: in Closed and Open portrait the update is pushed as its own page; side by side and in Tabletop the Page shows it. Back goes to the game's What's new, then the Library, whatever tab was showing when the alert came in. Exception (s-09): when the game is marked on a break or finished and the alert's update is one the player hasn't seen a comeback page for, the tap opens the comeback page for that game instead ("Since your break", what changed, Jump back in), pushed over the update the alert names, so Back goes to that update, then the game's What's new, then the Library. It opens once per newest update; after that the alert opens the update as above. *(Amended for 0.5.6, Card D; was: opens the game book, Updates chapter, release expanded at the top, Back to Library.)*
- **N-7** In the foreground, no banner is shown (`willPresent` returns `.badge` and `.list`). The release is inserted into the current list with a 0.3 s highlight. If the user is elsewhere, a pill "New PS5 update: <Game> <Display name>" (the alert's own title; "Notes added: …" for notes-arrived) appears above the tab bar or rail. On the exact update the alert names there is no pill (bug-136, Iris 12 Dec 2026): the app checks the feed again, so the page's Checked line reads "Checked just now"; for a notes-arrived alert the notes also fill in where they are, and one line in secondary text, "Patch notes added just now", sits under the update's title (no chip, no fill) until the page is left, and does not come back on return. VoiceOver announces "Patch notes added". While Add or Settings is up, the pill shows on that sheet (Tabletop: in its lower-half panel), in the pill's usual leading place, above the Add bar and the keyboard and never over them; over Add, the pill waits while someone is choosing (keyboard up, or the Tabletop Add panel at AX sizes), then shows for 8 s (bug-146, Iris 15 Dec; it was 4 s); a tap closes the sheet and opens the update, and Add's picks come back on the next open. In tabletop it appears in the lower half. The pill shows for 8 s, and its clock stops while a finger is on it (bug-146, Iris 15 Dec 2026: 4 s was missed with the phone on a desk); VoiceOver announces its words as it appears and it stays until dismissed under VoiceOver. It is never the only trace: the game's tile and deck card already carry the "New update" mark. An update read in the app (through the pill or not) takes its alerts out of Notification Centre. A pushed update page (Closed, Open portrait; where an alert lands) names its game in one secondary heading line above the update's title, and its Back reads "‹ <Game>" ("‹ Updates" from the Updates tab), one line ending on a whole word, spoken "Back to <Game>". The pill stays until tapped or until that game is opened, and swiping dismisses it. The pill and toasts never cover content at any text size: every scrolling page (Library, Updates, game Page, Contents, release detail, search) ends 12 pt above them, measured from where they actually sit, including the multi-line pill at accessibility sizes.
- **N-8** App icon badge = the number of unread On PS5 releases for games whose notifications are not Off. It updates on read, on remove and on a level change.
- **N-9** "Help keep my games up to date" (0.5.5). Off until the player chooses. Once a game is in the Library, a one-time card asks "Help keep your games up to date?" with the short line and a **What is sent** link, then **Turn on** and **Not now**. The link opens, before the choice, a sheet with the plain-words list of what is sent (the games you follow, a random code, a weekly check-in), what is never sent, and how long it is kept (until off; removed 90 days after the last check-in; deleted at once on off or reinstall). The card is compact in every pose (Iris, 12 Nov 2026, #455: the inline lists broke BOOK BALANCE): both buttons in view without scrolling at standard text; Tabletop puts it directly under the Playing/Upcoming switch in the lower half with the first tile row still in view; Book puts it at the top of the left page above search, at least 24 pt from the hinge band; accessibility sizes drop the icon so text and buttons use the full card width. Tabletop at AX5 (Iris, #455; AX3 keeps the full card under the switch): the card is compact with no inner scroll (headline on whole words up to four lines, What is sent, then both buttons full width; the short line is in the sheet) and comes first in the lower half, with the Playing/Upcoming switch and chips after it by normal page scroll. One record per device: the first POST is single flight, and a fresh install that finds an earlier install's key in the Keychain deletes that record first (`PushRegistrarTests`). Not now or a swipe sends nothing, ever, and the card never returns; Settings has the switch, the same caption, "What is sent" and, when on, "Last sent: today". One ask per screen (Iris, 11 Nov 2026): the card shows only once the alerts card (N-1) has been answered (Turn on or Not now), on a later Library appearance, never in the same session; when both are due and alerts were answered earlier, this card shows alone, and the two cards never stack. Nothing is sent before the first follow. The request holds the follow ids only, never a level, name, token or locale (`PushRegistrarTests.keepCurrentBodyHoldsTheFollowIdsAndNothingElse`); the relay refuses anything more. With alerts also on, one record carries both. Copy is `KeepCurrentCopy` (Ezra), written from the design note's "What leaves the phone" list; the privacy page says the same.
- **N-9** Deep link (notification, `playscribe://` or shared link) to a release that no longer exists: open the game's update page in every pose showing E-3 (Loading update after 0.5 s, then "Can’t load updates" with Retry, one way back), never the newest update in its place (bug-089, Iris). Deep link to a game no longer in the library: open its game book read-only with an "Add to library" button.
- **N-10** Settings contains notification levels per game, plus a global "Pause all" toggle (required by HIG Managing notifications).
- **N-11 Quiet "Reported on PS5" alert** (decided 2026-10-25; the server sends no press-only alert since 0.5.0, so this is the quiet replace-in-place only. It stays quiet because it updates an alert already delivered, never because of the update's kind; N-3's full alert applies to every On PS5 update). When a release first becomes Reported (or Silent) for a followed game whose level allows it (same level rules as N-3), the app posts one local notification.
  - Text: "<Game>: Update <display name> reported on PS5". The body is the PS5 headline (GR-2) or "No official notes yet".
  - `interruptionLevel = .passive`, with no sound. Apple: the system "adds the notification to the notification list without lighting up the screen or playing a sound". No badge change (Reported never counts as unread).
  - The request identifier is the release id. Apple: "If you use the same identifier when scheduling a new notification, the system removes the previously scheduled notification with that identifier and replaces it with the new one".
  - On confirm (Reported to On PS5), the app re-adds a request with the same identifier, the On PS5 text and `.passive`. The entry updates in place without alerting, and the release becomes unread with the badge updated (V-1, N-8). This counts as N-3's "one push per release": no second alert. If no Reported alert was ever delivered for that release, N-3 applies as normal.
  - Never for Pending, PC only or Announced. At most one Reported alert per release.
  - Tapping it opens the release as N-6, showing its Reported tag.
  - Acceptance: after confirm, Notification Center holds exactly one entry for the release (`getDeliveredNotifications`). Its text is the On PS5 text. No sound and no screen wake happen on either post.
- **N-12 Notes on the way** (s-notes-alert-app-copy, Ezra and Iris). Two alerts per PS5 update for a followed game: "update out" when the row goes live (N-3) and "patch notes added" when notes first appear (api.md, s-notes-arrived). The app says so where the player looks.
  - Update page, a live official PS5 update with no notes, in the 72 hours after it went live: "No patch notes found yet. Playscribe looks for them every time it checks for updates." Present tense, a fact about what the app does, no promise and no alert mention. After 72 hours it is the plain "No patch notes found for this update yet." The Checked line stays below either. One element for VoiceOver, read as written. Same in every pose; in Tabletop it is the lower half's first line (the stage is view only).
  - Settings > Notifications footer: "For games you follow, you get one alert when a PS5 update is out and another when its patch notes are added. Change a single game from the bell on its page." When iOS notifications are denied the footer is only the denied line.
  - QA: `no-notes-update/<game>` shows the first; `no-notes-update/<game>/old` shows the plain line (live four days ago).

## 7. Updates tab

- **U-1** Updates is a reverse-chronological feed of On PS5, Announced and Reported releases for library games. Each row has cover, game, display name, tag and date. Unread rows are bold with a dot.
- **U-2** The footnote "<n> PC-only updates aren’t listed because they’re not confirmed on PS5" appears when n > 0.
- **U-3** Tapping a row opens the game book on that release (same as N-6).

## 8. Errors and offline

- **E-1** Offline: all cached content works. The Library shows a quiet line under the title, "Offline. Updated <relative time>.". Pull to refresh is disabled with that message. There is no alert.
- **E-2** Refresh failure: the same line, "Couldn’t refresh" with a Retry button. It is never a modal alert, and never a notification.
- **E-3** A game's notes fail to load (no cache): inline "Can’t load updates" plus Retry, in the reading pane.
- **E-4** Image failure: a placeholder cover with the game title in the display font. Layout never shifts.
- **E-5** Errors that block a user action (for example, adding a game fails) use a system alert with one action.
- **E-6** Stale data: if a release was checked more than 24 h ago, its facts show "Checked <date>" in the secondary text style. One Checked format everywhere (bug-104, Ezra): under 24 h relative ("Checked just now", "Checked 27 min ago", "Checked 3 hours ago"), otherwise the date with its year and no clock time ("Checked 5 Dec 2026"); VoiceOver reads "Checked 27 minutes ago" and "Checked 5 December 2026" (`AppModel.checkedLabel`, `HonestMissCheckedTests`; copy-lint C5 and C6).

## 9. Open pose ("the Spread") and pose transitions — SUPERSEDED by section 11 (v2.0). Kept for history: O-1..O-6 and T-6..T-9 no longer apply. TT-0, TT-2, TT-4, VB-1..VB-3, T-2..T-5 and T-10 still apply.

Decided 2026-10-25 under Terry's brief: Book pose = the current Open left side plus the Book right side, and the fully Open pose designed fresh. Visual: https://claude.ai/artifact/QEhYMVpHujvaGtMGU9ehZ1 (copy: qa/design/the-spread.html).

Apple basis (fetched 2026-10-25, unchanged from baseline): show an extra level of hierarchy on the inner display; a header may span the full width while scrolling content stays inset; split views adapt their column widths to the fold; favour small adjustments over rearrangement when folding; keep navigation outside arrangement views; `backgroundExtensionEffect()` extends detail content under the sidebar. Everything else in this section is a design decision.

**Five pieces, in every pose:** Art (the game's key art), Library, Page (the open release), Margin (PS5 facts: status, PS5 version, download size and tag, video), Controls (system toolbar and tab bar).

| Pose | Art | Library | Page | Margin | Controls |
|---|---|---|---|---|---|
| Closed | 16:9 header | behind Back (stack) | full column | card under the release | trailing rail |
| Book | left page, top (hero frame) | left page, below the art | right page | card under the release, right page | trailing rail |
| Open landscape | edge to edge, top ~44% of height | leading column, ~28% | centre column, raised over the art's lower edge by ~15% of the art's height | trailing column, ~25%, no card fill | trailing rail |
| Open portrait | full width, top ~40% | cover shelf (one row) under the art | lower leading ~60% | lower trailing ~35%, no card fill | system top and bottom bars |
| Tabletop | upper half: the Reader (one section, large type, over blurred art) or the playing video; display only | flat half: covers row on the Library screen; via the Library tab elsewhere | upper half, paged (see TT-2) | section 6 of the outline | flat half: outline, Previous/Next, chapter switcher, trailing rail |

- **O-1** Open never shows an empty detail. With no game chosen it opens the Continue game, else the most recently updated game.
- **O-2** Art in Open landscape is `StageArt().backgroundExtensionEffect()` in the detail column, so it runs under the Library. It shows the game title (Literata title, at most 2 lines) bottom-leading, inside the Library's width, never under the Page.
- **O-3** The Page is a card (ink 800, vellum hairline) raised over the art. Reading measure stays at 55 to 75 characters. Wider space goes to the Margin, never to a longer line.
- **O-4** The Margin is the same view as the closed and Book facts card (`matchedGeometryEffect(id: "facts.<releaseID>")`). It is shown as a column only when the detail is at least 560 pt wide and no `.division` reserved region exists; otherwise it is the inline card.
- **O-5** The Library in Open landscape is the sidebar of the root `NavigationSplitView`, with the selected game highlighted and unread dots visible. In Open portrait it is a single-row cover shelf (58 × 82 pt covers, selected one ringed in ember, 44 pt+ targets).
- **O-6** Everything tappable in Open meets G-7. Nothing sits under the system rail or bars.

**Tabletop and video redesign (2026-10-25, after Terry's review).** Visual: https://claude.ai/artifact/6kthKpcPy4EvLB5iZ9jEoV (copy: qa/design/tabletop-video.html). Apple basis (fetched 2026-10-25): a partially open overlay arrangement puts the primary view at the trailing or bottom side of the fold and the secondary at the leading or top side; "Locate controls near the content they affect"; "Use the system video player…", and a custom player must reference the system player's behaviour and interface.
- **TT-0** Layout keys on the active `.division` reserved region, not on a pose name: a division wider than tall means tabletop; taller than wide means book. No view's frame may intersect an active division. Add a UI test that fails if any visible view crosses it. (Terry's screenshot showed the Spread's page card across the fold, so the division was being ignored.) TT-0 applies to settled layouts. While a pose transition runs (at most 0.45 s), a moving piece may cross the fold, but it must not take hits until it settles, and once settled nothing may cross.
- **TT-1** Tabletop uses `ArrangementView(.overlay)`. The secondary (top) is the stage, with `.allowsHitTesting(false)`. The primary (bottom) holds every control.
- **TT-2** Tabletop reading: the standing half shows one section of the release at a time (Literata title 32 pt, body 19 pt, max 34 characters per line) over the game's art, blurred to 35% brightness, with page dots and "n of N". The flat half shows the chapter switcher, the release outline (one 44 pt row per section, the current one highlighted), large Previous and Next buttons (52 pt) and the trailing rail. Sections are: Overview, each key change, Fixes, then PS5 facts and video. Nothing scrolls on the standing half.
- **TT-3** Tabletop Library: the standing half shows the Continue art and title (display only). The flat half shows one horizontal row of covers, then the filters.
- **TT-4** Tabletop video: the standing half shows the video at its own aspect ratio, standing on the fold, with captions on the video; the video and the controls below share the same left and right edges, from the screen's leading edge to the rail (Iris, reflection-0.6 spec 3, after Terry's Duo, 21 Nov). The flat half shows the title, scrubber with times, then captions, back 10 s, play/pause (64 pt), forward 10 s and volume, in the system player's order. Below that is a "watch along" list of the video's timestamps (tap to seek; the release's key changes when there are no timestamps). Close is at the top of the rail. This is the only custom transport in the app. Update videos, game trailers and Gallery videos share it (Iris, 20 Nov: before then a trailer opened in the lower-half panel on YouTube's start screen, a view seen nowhere else). Pre-play and playing are one screen: until Play is pressed the standing half shows our own art at 16:9 (the update video's poster, else the game's key art, never a black box) and no player at all; once Play is pressed YouTube's player shows unobscured, with its own branding (YouTube API terms), and our transport drives it. The flat half sits on the app background. A trailer's length line shows the game's name until the player reports the length, so nothing moves. While the video plays, the controls (caption, scrubber, times, transport, watch along) fade after 4 s with no touch (300 ms; instant under Reduce Motion), leaving the video, its reflection, the rail with Close and a 2 pt accent progress line; a tap anywhere in the lower half beside the rail brings them back (200 ms) and does nothing else, and any touch on a control restarts the 4 s. Paused, buffering or ended, or with VoiceOver or Switch Control on, they never fade (Terry's Duo, 21 Nov: they looked dismissible and weren't).
- **VB-1** Video in every pose except Tabletop uses the system player (`AVPlayerViewController` / `VideoPlayer`) with its own controls on the video. Remove the custom transport row.
- **VB-2** Book video: the left page shows the video top-aligned at full page width, with the title, game and duration under it. The right page shows "Watch along" (as TT-4) and a link to the full notes. Close is at the top of the rail. Controls never sit on the other page from the video.
- **VB-3** Closed and Open: the system player is full display, with Close at the top of the rail (T-10 unchanged).

**Transitions.** Pose changes are layout changes, not navigations: nothing pushes, pops or reloads.
- **T-1** Same pieces, same identity: Art, Page and Margin keep their view identity across poses (matched geometry), so they move and resize instead of fading out and in.
- **T-2** One motion: `.spring(duration: 0.45, bounce: 0.12)`, staggered Art 0 ms, Page 40 ms, Library 80 ms, Margin 120 ms. It is interruptible: a pose change during an animation retargets from the current frame.
- **T-3** Text never scales during a transition. It reflows at its final size and the container animates around it.
- **T-4** Reduce Motion: a 0.2 s cross-fade, no movement.
- **T-5** The reading anchor (P-1) is restored in the same frame the layout settles. The release header that was at the top stays at the top.
- **T-6** Closed to Open: the art header grows into the full-width band, the Page lands in the centre column at the same scroll anchor, the Library slides in from leading, and the Margin slides out from under the Page. If the closed display showed the Library list, the list becomes the sidebar at the same scroll position and the Page shows the O-1 game.
- **T-7** Open to Closed: what had focus last wins. If the Page or Margin had focus, the closed display shows that game book; if the Library had focus, it shows the Library.
- **T-8** Open to Book: the gutter opens on the fold. The art contracts into the left page above the Library, and the Margin tucks under the release as a card. The split line sits on the fold (system split view behaviour).
- **T-9** Open landscape to Open portrait or Tabletop (rotation): the art takes the top band or upper half; the Library becomes the shelf (portrait) or steps back to the Library tab (tabletop); controls move to the system position for that pose.
- **T-10** A playing video keeps playing through every transition (P-2). The player the user opened stays the player in every pose: full display in Closed and Open, the upper-half stage in Tabletop. It never shrinks into the Margin. The Margin shows only the video's thumbnail and duration, and tapping it opens the player.

## 10. Gamer-review fixes (v1.4)

Source: the gamer review of 2026-10-25, ranked. Apple basis, fetched 2026-10-25:
- Designing for iPhone Duo: "Labels that include text stay in a horizontal bar, so prefer a symbol wherever one works", and "Provide both a title and a symbol for each toolbar item".
- Toolbars: "Make sure the meaning of each control is clear. Don’t make people guess".
- Searching: "Clearly display the current scope of a search", and "Provide suggestions".
- SwiftUI: `accessibilityShowsLargeContentViewer()`, `searchScopes(_:scopes:)` and `searchSuggestions(_:)`.

**Keep unchanged:** tabletop Watch along, spoiler-hidden quest notes, the tabletop step reader (TT-2), the N-7 pill, and Undo (B-8, A-5).

- **GR-1 Never an empty game.** A game with no notes still shows a per-game timeline in the Updates chapter.
  - Each known PS5 release is a row: the PS5 version (never a PC version, V-2), the PS5 date, the reported size, and its tag.
  - Under the rows is the line "Watching for PS5 notes. Checked <relative time>.".
  - If no PS5 release is known at all, show the PS5 launch date ("Out on PS5 since 4 Feb 2025", or "Out 19 Nov" for a future game) plus the watching line.
  - Library rows (B-2) show the latest known PS5 version and date with "No notes", not "No PS5 notes yet".
  - Acceptance: no game in the demo set renders an empty Updates chapter.
  - A game outside the feed's tracked set (not listed in `index.json`) says "Playscribe isn’t tracking this game’s updates yet." (bug-104 follow-up, Ezra and Iris: no "we"; the deck card, the game page and VoiceOver use the same words) with no Checked line. A tracked game with no notes says "No PS5 updates found yet." and shows the Checked line (bug-104: it is about what Playscribe has found, not a claim that the game has had no patch; the game page and the Library hero use the same words). Until an index has been seen, the app treats every game as tracked.
  - Tabletop, a game with no notes (tracked or not): the lower half shows the same line under the release line, and does not draw search, the A to Z strip or Previous/Next, which would have nothing to act on.
- **GR-2 PS5 pages show PS5 content only.** On a console page, these use only items that apply to PS5:
  - the headline, the summary, the key changes, push text (N-4), and Help / known issues.
  - PC-only items, such as PC hardware, upscalers and frame generation, mouse and keyboard, Steam or Steam Deck features, and GPU vendor crashes, appear only behind R-4's "Show PC-only changes (n)".
  - Items whose platform is unknown can be listed, but they are never the headline or the push line.
  - If the source headline is PC-only, the headline becomes the top PS5 key change.
  - Acceptance: a test fails if FrameGen, DLSS, FSR, XeSS, AMD, NVIDIA, Intel Arc, Steam, Steam Deck, mouse, keyboard or ultrawide appears on a PS5 page outside the PC-only group. Native fixtures must pass the same test. The data rules belong to the backend thread.
- **GR-3 Reading order: story first.**
  - A release opens with the headline (display font), then the summary (at most 3 lines), then the key changes, then the full notes.
  - Facts collapse to one line under the key changes: "Live on PS5, 13 GB, 22 Oct". Tapping it expands the full R-3 list in place.
  - Tags are chips (PS5 Pro, Reported, Spoiler).
  - Remove the inline provenance legends and explainer paragraphs. Tags stay the only provenance signal (V-3).
  - The "can’t see your console" line moves to the expanded facts.
  - Open keeps its Margin (O-4), with the same one-line summary at its top.
- **GR-4 Search inside notes ("did they fix X?").**
  - The Search tab and an in-book search field use `.searchable`, with `searchScopes` "This game" and "All my games". The in-book field defaults to "This game", and the placeholder names the scope: "Search Dawnwalker’s notes".
  - Matching starts at 2 characters, is case- and accent-insensitive, and covers PS5 items' text and section names.
  - Results are grouped by release, newest first. Each shows the matching line with the term in bold, the release name, the date and the tag.
  - Tapping a result opens the release with that item highlighted for 1 s at the reading anchor.
  - PC-only matches are listed last under "PC only".
  - No match: "No mention of '<q>' in <Game>'s PS5 notes", plus "Search all my games".
  - `searchSuggestions` offers recent searches. Search text survives pose changes (P-1).
- **GR-5 Release status in Add is honest.** The row's date line follows IGDB's date precision:
  - "Released 2025" for a past date.
  - "Out 19 Nov" for a future date this year, or "Out 19 Nov 2027" for a later year.
  - "Coming 2027" when only the year is known, and "Release date TBA" when nothing is known.
  - A future date never says "Released". A future game added from Add defaults to Wishlist and shows its "Out …" line in the Library.
- **GR-6 Every rail item says what it does.** The Duo rail stays symbol-only (system rule), so:
  - (a) Every item is a `Label` with a title, and every item has `accessibilityShowsLargeContentViewer()`, so a long press shows its name.
  - (b) Use self-explanatory symbols:
    - Notifications: `bell`, or `bell.slash` when off.
    - Spoilers: `eye.slash` when hidden, `eye` when shown.
    - Status: a symbol for the current status, `gamecontroller` (Owned), `star` (Wishlist) or `binoculars` (Watching), instead of `tag`.
    - Mark all read: `envelope.open`, instead of a bare checkmark.
    - Updates tab: `newspaper`, instead of `clock`.
  - (c) Each one-tap item confirms by name: "Spoilers shown", or "3 updates marked read" with an Undo button. Menus (bell, status) show their title as the menu header.
  - (d) In open portrait's horizontal bars, items show title and symbol where the system allows text.
  - Acceptance: the five symbols, a title on every item, and the confirmations.
- **GR-7 Add several at once.**
  - In the Add sheet, tapping a Popular tile or a search row toggles selection (a checkmark badge, plus a selected trait for VoiceOver). Selection persists while the query changes.
  - A `confirmationAction` "Add n" appears when n ≥ 1, after Close at the top of the rail (A-1).
  - Adding closes the sheet and shows "Added 3 games" with an Undo button. Undo removes all of them. The library highlights all the new games.
  - Single add is the same flow with n = 1. Games already in the library stay disabled (A-3).

## 11. One layout, every pose (v2.0)

**Visual:** https://claude.ai/artifact/79xqmm4cgSB4hxVzWcKNVz (copy: qa/design/playscribe-one-layout.html).

**Why.** Terry tested the native build on 2026-10-25 and rejected it:
1. Tabletop (screenshot) showed a 1:3 sidebar, + at the top right of the sidebar, a stray pill, and the scrolling update list in the middle, away from reach.
2. Closing lost the open game, and reopening jumped to the top game.
3. The left side in Book did no work (art over a game list), and it showed two "Library" titles.
4. The rail icons seemed to do nothing.

He's right. We gave every pose its own layout (the Spread, a sidebar, a stage), which Apple tells us not to do.

**Apple basis (fetched 2026-10-25):**
- "Don’t reinvent your app when it resizes; allow the existing layout to expand."
- "Avoid extreme layout changes as people fold the device."
- "Keep functionality and the state of elements the same between displays."
- A split arrangement puts the primary view "in the leading position" in landscape and "in the top position" in portrait, and when the device is closed in landscape it "only shows the primary view".
- "Avoid placing an arrangement view inside a navigation split view."
- In a split view, "the system shows bars horizontally for the sidebar". That's why native drew "Library" and "+" in a bar at the top of the sidebar.

**The model.** A game has two parts:
- the **Page**, which is the release you're reading;
- the **Contents**, which is the game's chapters, search, releases and actions.

The game book is a single `ArrangementView(.split)`. A split puts its primary leading (side by side) or on top (stacked). So in side-by-side layouts the Contents are primary (leading, like Mail's list), unless the user swaps sides (D-10). In stacked layouts the Page is primary (on top, the standing half in Tabletop). The views keep stable identity whichever slot they fill. *(v2.1, after Terry's question: the reading side defaults to the right. Apple's own split apps (Mail, Notes) put the list leading and the reading pane trailing, and the system puts the reading pane's bars on the vertical rail beside it. The Contents' rows sit under the left thumb in a two-handed grip.)*

| Pose | Page | Contents | Rail / bars |
|---|---|---|---|
| Closed (outer, landscape) | full display; it includes its own release list inline, so it behaves as today's closed game book | hidden (system: primary only) | vertical rail |
| Open landscape (flat) | trailing half, beside the rail (default; D-10 swaps) | leading half | vertical rail |
| Book (vertical fold) | right page (default; D-10 swaps) | left page | vertical rail |
| Open portrait (flat) | top half | bottom half | horizontal bars |
| Tabletop (horizontal fold) | standing half, display only, paged (TT-2) | flat half: everything you touch | trailing rail on the flat half |

Open becomes Book, and Open portrait becomes Tabletop, with nothing moving except the fold. The halves stay 1:1 on the inner display, so folding doesn't resize anything.

- **D-1 One navigation, outside the layout.**
  - The structure is `TabView` (Library, Updates, Search), then a `NavigationStack`: Library, then the game book.
  - No `NavigationSplitView` and no Library sidebar in any pose. This removes the sidebar header, its "+" and the duplicate "Library" title.
  - The Library is reached with Back (top of the rail), which is the same in every pose (G-2).
  - *(0.5.6 redesign, Card D, s4.png:)* Back from the game goes to where it was opened from: a game opened from the Updates, News or Search tab returns to that tab; from the Library, to the Library. Its label names that screen ("Updates, back"; glyph only on the rail, every pose). Leaving the Library by its tab drops the way back. Sections are siblings: switching one never adds history. An update is a pushed page (Closed, Open portrait); Back returns to its list at the same scroll. An Updates-tab row pushes the update page over the Updates list (Back: the list, one step, same scroll); side by side it opens the game with that update on the Page; unfolding to side by side or Tabletop with one pushed moves it to the game's Page. Tests: NavBackTests, BackPathTests.
- **D-2 State never changes with pose.**
  - These live in one scene model (`@SceneStorage` plus the navigation path) shared by both displays: the open game, the selected release, the chapter, the Page scroll anchor, search text and a playing video.
  - Closing on Kingdom Come shows Kingdom Come on the outer display, at the same release and anchor. Opening again shows Kingdom Come.
  - If you were on the Library, you stay on the Library. Nothing ever auto-selects the first or the Continue game (O-1 is removed).
  - Acceptance: a UI test runs Closed → Book → Closed → Open → Tabletop → Closed with Kingdom Come open, and asserts the same game, release and anchor at every step. It runs again from the Library.
- **D-3 The Page.**
  - It holds the art band (`backgroundExtensionEffect()` under the rail), then headline, summary, key changes, the facts line and the notes (GR-3). The reading measure is 55 to 75 characters.
  - On the inner display it shows only the selected release.
  - In Closed it shows the stacked game book (newest expanded, R-1), because the Contents are hidden.
  - Video plays in the Page's place (VB-2 left page; TT-4 standing half). Watch along takes the Contents' place.
- **D-4 The Contents.** From top to bottom:
  - the game title and status;
  - the chapter chips;
  - search in notes (GR-4);
  - "Mark n read" when something is unread;
  - the release timeline (one 44 pt row per release with date, tag and unread dot; the selected row highlighted; GR-1 rows for releases with no notes);
  - in Tabletop only, the section outline and Previous/Next (TT-2).
  - Tapping a release changes the Page in place, with no navigation push. By default the Contents sit leading, under the left thumb, and the Page sits beside the rail that holds its actions (D-10 can swap them).
- **D-5 Library: one grid, every pose.** There is a single `LazyVGrid` with one large title, "Library", shown once. The Continue tile is the first and largest (B-4).
  - Closed: rows (B-1).
  - Open: 112 pt tiles.
  - Book: tiles in an even number of columns, so the fold falls between columns (Apple: "prefer an even number of columns").
  - Open portrait: a grid under the title.
  - Tabletop: the standing half shows the Continue art and title, display only. The grid and filters go on the flat half.
  - Add (+) is the pinned toolbar item on the rail, never in a sidebar header (A-1).
- **D-6 The rail only holds actions that visibly do something.** In a game, from the top:
  - Back.
  - Notifications (a bell menu headed "Notify me about <Game>").
  - Status (a menu headed "<Game> is in your library as…", showing the current status symbol, GR-6).

  That's all. Spoilers move inline to the Page's "Story spoilers hidden" line with a Show button, shown only when the release has spoilers. Mark all read moves to the Contents (D-4), next to the unread rows it changes. Each action shows its result where you're looking (the Page or the Contents), and the toast confirms by name (GR-6c).
- **D-7 Nothing app-drawn is empty or decorative.**
  - No pill, card or bar renders without content. The N-7 pill exists only while it has a game to name.
  - Nothing is designed around the system home indicator.
  - Acceptance: a test fails if any app-drawn element in the view hierarchy (outside system chrome) has no text or image.
- **D-8 Transitions.** The pieces are the Page, the Contents and the rail. They keep their identity (T-1) and move with the T-2 spring.
  - Closed → open: the Page widens into its half and the Contents slide in beside it, at the same anchor (T-5).
  - Open → closed: the Contents slide away and the Page fills the outer display.
  - Folding or unfolding: the halves stay put, and only the fold appears or disappears.
  - Rotating (Open landscape to portrait): the Contents move from beside the Page to under it, the system split behaviour.
  - Reduce Motion: cross-fade (T-4).
- **D-10 Swap sides.**
  - In side-by-side layouts (Open landscape, Book), a "Swap sides" control sits at the top corner of the Contents panel nearest the Page. It moves the Page and the Contents to opposite halves.
  - The choice applies to every game and persists (D-13) until it's swapped back.
  - It's hidden in stacked layouts (Open portrait, Tabletop), where the Page is always on top, and in Closed.
  - The glyph is Terry's choice, option A (2026-10-26): the book with the reading page filled and no arrows. Files: brand/ios/symbols/swap-sides.left.svg and swap-sides.right.svg, plus the button variants. The filled page follows the current reading side, so the icon shows where you read now. Use it as a template image with Preserve Vector Data until an SF Symbol template is made on the Mac. Accessibility: the label is "Swap sides" and the value is "Reading on left" or "Reading on right" (`accessibilityValue`), updated on every swap.
  - The swap animates with the T-2 spring, and both pieces keep their scroll positions.
  - Acceptance: swap, change game, close and reopen, relaunch: the side holds every time.
- **D-11 Sharing the screen with another app (Split View).** Apple, fetched 2026-10-25:
  - "When two apps share the inner display with Split View multitasking, each one places controls along its outer edge, so the left app has controls on the left."
  - "Use safe areas to make sure controls don’t cover your content, including controls on the opposite edge."
  - From the iPhone Duo tech talk: "All apps participate in multitasking", in side-by-side and stacked layouts, decided with "size classes and scene geometry".

  Rules:
  - Layout keys on the scene's size class and bounds, never on the device pose. A compact-width scene shows the one-piece layout (Library, then the game book with its releases inline, the same as Closed). A regular-width scene shows Page plus Contents. This isn't the closed pose: the rail sits on whichever edge the system chooses (the outer edge), and content uses the safe area on both sides.
  - Entering, leaving or resizing Split View never resets state (D-2). The same game, release, anchor and playing video carry over.
  - A fold inside our scene still applies TT-0. If the fold falls between the two apps, there's no division in our scene and nothing changes.
  - Video keeps the system player, with Picture in Picture available, so a user can keep watching while using the other app.
  - Toasts and the N-7 pill anchor to our scene, away from the rail edge (`toolbarVerticalEdge`).
  - Acceptance: screenshots with Playscribe on the left and on the right of another app, both open flat and in Book, plus a stacked layout with video if the simulator offers one. State holds across enter and exit.
- **D-12 Library: PS5-style tiles by default.** This mirrors the PS5 Game Library's square game tiles in a grid, with Sort and Filter beside them.
  - The default view is **Tiles**: uniform square tiles with 12 pt corners and the game name under each (up to 2 lines, G-8). Each tile carries an unread count badge and a small "Update" mark when a new On PS5 release is unread, which echoes the PS5's update badge.
  - Art, in order (backend PR #7, 2026-10-25; PS Store art is off limits):
    1. `squareCover` (`s`).
    2. Landscape key art (`a`), cropped to a square. Centre the crop on the image's salient region (Vision's attention-based saliency request), not the plain centre, so faces and figures aren't cut.
    3. The portrait cover fitted inside the square over a blurred fill of itself.
  - Never crop a cover's logo. The name under the tile carries the title, so the art doesn't have to.
  - Fixed tile size per pose, and the column count fills the width: Closed 88 pt (3 columns), Open 100 pt, Book 100 pt with an even column count, Open portrait 108 pt, Tabletop 84 pt on the flat half.
  - Continue: in Closed and Open portrait, the brand v2 "NEW CHAPTER" hero card leads the Library when something is unread (accepted 2026-10-26). In side-by-side layouts and on Tabletop's flat half, it's the first tile, double width (2×1) with key art. Tabletop's standing half shows the hero art, display only.
  - The second option is **List**: today's rows (old B-1).
  - A "View" menu sits on the Library's rail under "+" (symbol `square.grid.2x2` or `list.bullet`, matching the current view). It holds View (Tiles / List), Sort (Recently updated on PS5 / Name) and Filter (All / Owned / Wishlist / Watching). The filter chips stay as a shortcut.
  - Acceptance: a first launch shows Tiles in every pose. Switching to List persists (D-13).
- **D-12a Library sorts (s-07-library-sorts, spec design/library-sorts/spec.md).** The Library's order is chosen from one pull-down button directly above the tiles (the tiles' own header, in the B-12 order test as `libraryListControls`; in Tabletop it follows the tiles and chips instead, B-12), never only an icon: "Sorted by: Recently updated" with the value in words. Four sorts, default Recently updated on PS5: Date added (newest first), Release date (newest first, unknown last), Name (A to Z). Every tie falls back to Name. The tile's date line follows the sort: "Added 3 Nov 2026" or "Released 14 Jan 2027"; the other two keep the update date. The rail's View menu keeps only Tiles or List. Upcoming has no menu: a plain label "Sorted by: Release date, soonest first". The genre half of the spec is s-08-library-genre-filter.
- **D-13 Every display choice persists.** Each one is stored with `@AppStorage` (or the SwiftData settings model), survives relaunch, pose changes and updates, and is the same on both displays:
  - Library view, sort and filter (D-12);
  - reading side (D-10);
  - spoilers shown, per game (R-5);
  - notes-search scope (GR-4);
  - captions on or off for video;
  - ~~the chapter last opened, per game~~ (removed, bug-072: opening a game always lands on its newest update, R-1; the section is kept only so Back within a visit returns to it, bug-070);
  - expanded or collapsed facts (GR-3);
  - notification levels (N-10).

  Nothing resets on a new game, a pose change or a cold launch. Only "Reset to first run" (F-6) clears them.
  - Acceptance: change each choice, force-quit, relaunch: all of them hold. Then do the same across Closed and Open.
- **D-9 Evidence needed for native sign-off** (all from the native build, not the prototype):
  - screenshots of the Library and the game book in all five poses;
  - the D-2 test passing, plus a screen recording of Terry's exact path (Closed, Kingdom Come, Book, Closed, Open);
  - the fold-cross test (TT-0) and the D-7 test passing;
  - the Tabletop poses and Open portrait set by hand;
  - VoiceOver and AX5 on the game book.
  - D-10 swap, D-11 Split View screens, D-12 Tiles in all poses, and the D-13 relaunch test.

## 12. QA method

QA re-runs these as a checklist on each build. It uses simulator or Device Hub screenshots for: Library, Add game, game book, video and a notification arrival, each in Closed, Open portrait, Open landscape, Book and Tabletop. It adds an Accessibility Inspector audit and AX5 Dynamic Type screenshots of Library and game book. G-4 and G-5 are measured from frames, not judged by eye. Builds should expose a debug overlay that outlines tappable frames and reserved regions.

## 13. Every tap lands (v2.4)

Added after Terry found that tapping a Blue Prince patch row scrolled the list to the top instead of opening the patch.

- **J-1 Every list row opens its target.** Tapping any row (release, game, search hit, Updates feed item, notification-history item) selects it and shows its target in one tap, in every pose. In side-by-side layouts the Page shows that release and the row stays selected and in view. In stacked or closed layouts the target is pushed. A tap never scrolls the list, jumps to the top, reselects a different row, or does nothing. A second tap on the selected row is harmless. The Back button returns to the same row at the same scroll offset. The newest update is the exception in one column (Closed, Open): it is shown in place at the top of What's new (R-1, bug-106b), so it has no row, and the rows under "All updates" are the older updates.
- **J-2 Every card and control does what its label says.** Tiles, hero cards, filter pills, rail items, the View menu, links (opening the default browser), Mark read, Bookmark, Show spoilers, Next and Previous each land where a player would expect, with visible feedback within 100 ms.
  - **J-2a Links.** Every URL in the app is tappable and opens in the default browser, including `http://` ones: on the game page, in release notes text (each URL in a note line is a link) and in the Contents. The XCUITest taps one of each kind and asserts the URL opened; ATS must not block it.
  - **J-2b One pair.** Official website and All patch notes appear exactly once on the game page, in every pose (count the elements; assert 1 each).
  - **J-2c Version.** Settings shows the version and build, and both equal the CHANGELOG entry and the git tag for the release. QA reads the three and compares them. A mismatch fails the RC.
  - **J-2d Scroll performance.** Scrolling the Dawnwalker Update 1.1 page (about 360 note items) top to bottom and back stays smooth: no visible hitching in the recording, with an XCTOSSignpost/`XCTApplicationLaunchMetric`-style scroll metric (`measure(metrics: [XCTOSSignpostMetric.scrollDecelerationMetric])`) in the test and no hangs over 250 ms. Run it in Closed and Open at least.
- **J-3 Long lists.** J-1 also holds for rows far down the list (the 10th row and beyond, for example Blue Prince 1.4) and right after a refresh that adds rows above.
- **J-4 Evidence.** The front-end sign-off is done by tapping, not from stills. For every screen a release touches: an XCUITest that taps each row and control and asserts the target (selected release id, pushed view or opened URL), run in all 5 poses, plus one recording per journey. A still alone does not pass J-1 or J-2.

- **J-5 Library never overlaps (v2.6).** Added after Terry's device screenshots showed stacked tiles.
  - **J-5a No overlap.** With both the 8-game and 28-game fixtures, in each of the 5 poses, in Grid and every other View: no two tile frames intersect, no tile intersects the hero or the filter pills, and each row advances by at least the tile's height plus the gutter. The XCUITest asserts all pairwise frames; it must also assert that every tile's height is within 2 pt of the others.
  - **J-5b Look at it.** Frame tests are necessary, not sufficient. QA opens a Library capture for every pose and fixture and confirms that nothing visibly overlaps, clips or hides behind the rail. A capture where tiles stack is a fail whatever the tests say.
  - **J-5c Words.** The Continue hero says "NEW UPDATE" (the brand's NEW CHAPTER is retired). No user-visible string uses "chapter" for an update or release; the Contents sections called chapters (Updates, World, Gallery and so on) are the book's own tabs and keep their names. The test greps the visible strings in all poses and fails on "chapter" outside those tabs.
  - **J-5d Hero height at accessibility sizes (Iris, 26 Nov 2026).** The hero deck is at most half the container's height (J-5 bound) at standard sizes and in Tabletop and Book. One exception: at AX sizes in Closed portrait the deck takes the height of the tallest caption in it (chips, a headline of up to 4 whole-word lines, byline), every card the same height so swiping never makes it jump, and no more than the visible container including the dots row. The headline takes as many lines as fit (at least 2, at most 4) with the page dots fully visible at rest, clear of the bottom edge fade: the lit dot keeps the full action colour, at least 3:1 on the page (Iris, 27 Nov, #664). A headline that still needs more ends on a whole-word ellipsis. Never a dropped chip.
- **J-6 Release 0.2.0 additions (Theo, 3 Nov).**
  - **J-6a Owned.** Ownership shows as an inline glyph next to the title, never a separate chip or row, in every pose; it has a VoiceOver label ("Owned").
  - **J-6b Notify me about.** Settings has "Notify me about" with a default; each game's bell has "Use default" first; the overrides list shows only when overrides exist; old stored values keep working after update. Test: change the default, check that a game on "Use default" follows it and an overridden game doesn't.
  - **J-6c Add game bar.** After selecting games, a pinned "Add N games" bar is at least 44 pt tall, clear of the hinge and the rail, in the lower half in Tabletop, and there's no top "Add 1" button. Adding N games adds exactly N, with no duplicates.
  - **J-6d Device re-check.** On a device build: a patch row tap opens that update, one font set is used across poses and games, a cold launch goes to the Library, and releases over 72 h old arrive read.

## 14. Release 0.5.0 contract (J-8 and up; reviewed by Quinn, 4 Nov)

Each line is testable. **"All poses"** means the five poses (Closed, Open landscape/Flat, Open portrait, Book, Tabletop) plus Split View (D-11) for every new screen. In Tabletop nothing tappable sits above the fold, and every tap target is at least 44 pt. Test names are in `docs/release-0.5.0-gate.md`.

- **J-8 Latest updates deck.** Order: newest unread first, at most 5 cards, one dot each (Terry, 0.5.4), at most 2 per game. Closed shows one card with the next peeking; Open shows two. The page edge fits its container (5 leaves fit). Nothing unread: the caught-up card (J-10). A card whose art fails to load shows the fallback, never blank. Tapping a card opens that update; the leaf is a 44 pt target labelled "Update n of N"; the leaves of every card on screen are lit, drawn as one amber capsule from the first to the last of them (two cards across: one wider bar, never two separate notches; one card: the single mark), which slides with the deck in a short ease, none under Reduce Motion (Iris, 22 Nov, after Terry saw two lit notches as noise); the hero says "NEW UPDATE". Tabletop: the deck is display only, and the same update opens from a lower-half control.
- **J-9 Links.** A game with an official, patch notes or Steam link shows a "Links" control; with none, the control is hidden, not disabled. A lone link is labelled by its own name ("Official website"). Each row opens the default browser and is at least 52 pt tall. Tabletop: the control is on the rail and the list opens in the lower-half panel (J-20) with a 44 pt close button. Other poses show the inline pair once (J-2b).
- **J-10 Digest.** An update opens with a digest: New, Fixed and Balance headings with counts, then "top changes" = the first three lines in the order New, then Fixed, then Balance. A fixed test set classifies lines as New, Fixed, Balance or other; the fixture's counts equal its listed items. "PC only" appears only on note lines. When nothing is unread, the caught-up card shows. Names wrap at AX5.
- **J-11 Upcoming and watchlist.** Playing and Upcoming views, switched by the page's segmented control in every pose (in Tabletop it sits in the lower half; the rail holds Add, View and Settings only, Iris, 0.5.7 gate). At accessibility sizes (AX1 and up) the control is two single-select chips in the filter-chip style instead, side by side when both labels fit whole, else stacked full width; the selected one shows by fill, weight and the selected trait, never colour alone; Closed landscape gives them their own row above search (the segmented control kept near-standard text at AX5; bug-playing-upcoming-switch-ax5-small, `LibraryTabPickerTests`). The view choice persists (D-13). Tapping an Upcoming tile watches the game and opens its page, and shows a toast with Undo for at least 5 s (an accidental tap must be reversible). A moved game shows "Delayed from <date>" or "Now dated" for 14 days. "Out this week" lists dates within 7 days, counted from the device's local day boundary. Empty, loading and failure states show copy.
- **J-12 Known issues, Following.** Follow toggles with the toast "Following this issue" or "Stopped following"; VoiceOver reads "Following" or "Not following". The Following list reads "Not fixed yet" or "Fixed in <version>". An alert fires once per patch that mentions the issue, never for a patch older than 72 h. The state survives a relaunch.
- **J-13 News.** News is its own tab, third after Library and Updates (never on the Library page), and the game book keeps a News chapter. Items are dated, newest first, capped, de-duplicated by link. Across the library, no game shows more than 3 stories and a repeated headline is listed once, so one franchise cannot fill the page. Tapping one opens the post in the default browser (view only in Tabletop, still read by VoiceOver). The label is the game, not the outlet; no source name or URL is shown. The tag is `Official` (the studio's own post) or `Reported` (a press headline). Empty shows "No news yet", failure shows Retry; never blank. Book: rows are cards on either page, never across the hinge. Tabletop: the stage only titles the page and the list sits on the flat half.
- **J-14 Share card.** The control is 44 pt. The card has a fixed aspect ratio, shows the game art (only art already shown in the app), the update name, the PS5 version only and up to three changes. No PC number, no URL, no source credit. A render failure shows Retry.
- **J-15 Widgets.** Home Screen (small, medium, large) and Lock Screen (rectangular, inline) show the newest unread update by game, update name and date only. They carry no note text, so they cannot show story spoilers. The large widget says "N new updates". A tap opens that update. The timeline refreshes at least hourly. Evidence: a simulator snapshot of every size and state (unread, caught up, no games), plus a device check.
- **J-16 Welcome.** Four rows (Type it, Say it, Photo, Camera) and "Skip for now". Skip lands on the empty Library, never blank. The welcome is shown once and never again after Skip or after a game is added. A row opens Add game on that method.
- **J-17 Permission explainers.** Say it and the camera each show an explainer before the system prompt. "Not now", a denied state and an unsupported device always offer "Type it". The explainer is inside the Add game panel, so in Tabletop it is in the lower half. System prompts are verified on a device.
- **J-18 Date-move alerts.** A watched game whose date moves, or whose exact day arrives, produces one quiet local alert, once per change, with the 72 hour guard. A Settings toggle sits under the notification level. The copy says "as of" and promises no time. Unit tests cover once-only and the guard; delivery is a device check.
- **J-19 For you card.** Up to three lines, from data the feed already carries: "Fixes an issue you follow: <issue>" (a followed issue addressed by this update, at most two) and, when the PS5 build is announced but not live, "Announced for PS5. Not out yet." The confidence floor is that rule: nothing else is ever guessed, and with no match the card is absent. "PS5 build live" is never stated unless the data says so. Copy names no source or URL; the card is display only in Tabletop's upper half. Section-usage lines (most opened sections) are deferred to 0.6.0; when added they must stay on the device, be switchable off in Settings and appear in the privacy labels.
- **J-20 Lower-half panels in Tabletop.** Add game (type, Say it, photo, scan), Settings, trailer and Links open as a panel under the division, never a presented sheet. Every control, including close, is in the lower half; the dimmed stage takes no touches. Test with `add`, `settings` and `links/<game>`: every hittable control has minY at or below the midline. Skips outside Tabletop. Settings' title and Close are a plain header row at the panel's top, not a navigation bar, so no row scrolls under them (a tap on a row under the bar closed Settings, Mac at c1c1191e). While a panel is open the page beneath takes no touches and is hidden from VoiceOver; the rail stays live, and a rail tap closes the panel first and then does what the button says (the gear, tapped with Settings open, just closes it; Iris, #556). Settings changes apply as they are made, so closing loses nothing.
  - **J-20b Scan fits the panel.** The camera preview is height-limited (4:3 at most), not 4:3 of the panel width: preview, hint, button and close all fit inside the panel without scrolling, at every size class including AX5, with controls at least 44 pt. Test: QA route `add/scan` (simulated feed), `testScanFitsThePanel`.
  - **J-20c Keyboard.** With the keyboard up (Type it), the field stays visible above the keyboard in the lower half.
- **J-21 Hero art is always bounded.** Every hero, header, card and standing-half image is clipped to its frame and fills it without growing, for any aspect ratio, source or fallback. Checked in the five poses on Enshrouded, Dawnwalker, Blue Prince and a game with no art.
- **J-25 Say it is tap to start.** One tap on the microphone starts listening and the button becomes Stop. Listening stops by itself 1.8 s after the last new word (8 s if nothing has been heard yet, 60 s at most), or at once on a second tap. There's no press-and-hold. While listening with nothing heard yet, the line reads "Listening…", and listening also shows as a ring around the button (static under Reduce Motion), never colour alone. With VoiceOver or Switch Control on there's no pause stop (tap, or 60 s). VoiceOver hears "Listening" on start, then "Stopped listening" with the heard titles or "Didn’t catch that". A listen with no words shows "Didn’t catch that. Tap the microphone to try again." A stop tap while the permission prompt is up retires that start. Stills: `-qaRoute add/say/<idle|listening|heard|stopped|nothing|denied>`. Tests: `SayItSilenceTests`, `SayItStartTokenTests`.
- **J-22 States and access.** Each of J-8 to J-20 has empty, loading and error states with copy, a VoiceOver label for every control, AX5 without clipping, and Split View.
- **J-23 Free and private.** Costs nothing (no paid API, quota or build minutes beyond the free tier). Camera and microphone data stay on the device; nothing is uploaded.
- **J-24 Evidence.** Every J-line has one automated test (named in `release-0.5.0-gate.md`) plus a recording or stills in the fold-audit pose. "Verified on a device" lines also get a Terry or Jun device check noted in the ledger.
