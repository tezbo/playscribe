# Changelog

Playscribe follows semantic versioning. Each `## x.y.z` section becomes that build's "What to Test" in TestFlight,
so write it for testers. Release steps are in docs/release.md.

## 0.8.1 candidate

Playscribe 0.8.1 is a closed beta. It shows what changed in your PS5 games and whether each update is out on PS5. Checks marked Duo need an iPhone Duo; skip those on any other iPhone. Reply with the numbers that failed, or "all good".

What’s new
- The break page, for games you set to Taking a break, now leads with any new content since your break. It still uses your answer to "What stopped you?".
- "Delete my data" in Settings removes your data from this device and from Playscribe’s alert service.
- The introduction no longer hits a dead end when your games have no PS5 update yet.
- Search, Library and game page now agree when Playscribe can’t get a game’s PS5 updates.
- Upcoming is in date order, soonest first.
- Largest text: fewer cut words, and fixes for two freezes.

Checks
1. Add The Blood of Dawnwalker as Owned, then open it. Tap the game controller button and choose "Taking a break", then scroll the menu down and choose "Got stuck or found it too hard". Open the menu again, scroll down to "When did you stop?" and choose "A year or more". Go back to the Library and tap the game. If its game page opens, tap "Since your break". A page headed "Since your break" counts the updates and leads with "Balance since your break".
2. Duo: with that page still open, fold to Tabletop. The upper half shows a slow reel of the game’s pictures.
3. Do check 1 again with Elden Ring, but choose "Waiting for new content". The page leads with "New content since your break" and names the Tarnished Pack DLC.
4. Tap +, choose "Type it" and type "god of war". God of War and God of War Ragnarök (scroll if one is hidden) say "Can’t get PS5 updates".
5. In the Library, tap Upcoming. Games under "Coming to PS5" run from the soonest date to the latest.
6. Duo, opened flat: open a game, then swipe back slowly from the left edge. Both pages move together and no words change line.
7. Open Stardew Valley, Patch 1.6.15. Under Fixed, open "Quality of life changes". The group with the same name under New stays shut.
8. Set the largest text size. Repeat 4 and 5, then open The Blood of Dawnwalker and tap "Since your break". Apart from the largest-text faults listed below, words wrap whole, and the app keeps responding.
9. Do 9 and 10 last. This erases your library and can’t be undone, so skip both if you want to keep it. In Settings, tap "Delete my data", then "Delete". A message says your data is deleted.
10. Close and reopen the app. Tap "Take the tour", pick 7 Days to Die and tap "Add 1 game". The first tip stays until you tap "Got it". If this device has never been asked about alerts, an alerts card comes next: tap "Not now". On a closed Duo, "Open your Duo like a book" follows.

Known in this beta, to be fixed in 0.8.2
- Largest text: a message such as "Removed" can show a pale block over a dark cover.
- Largest text: a long word in a change on the break page can break in two.
- Largest text, half-open like a book: "+7 more updates" under the update cards is cut short.
- Light appearance: the small tags in the Library list can be faint.
- Light appearance, with the Duo closed and sideways or half-folded on a table: "Remove from library" in the game page’s status menu can be faint.
- On the break page, some videos under Gallery have a bolder name and a smaller picture than the others.

Also known, from 0.8.0
- The keyboard can close when you fold while searching in Add. Your words stay.
- Large text: the outer cover card needs scrolling to reach its buttons.
- The tour’s Tabletop tip may not show.
- Largest text, Tabletop: in Add, results sit below the play questions.
- A stray item, seen once on Companion, hasn’t been seen since. Cause unknown.

Feedback you send through TestFlight adds an entry to Playscribe’s public issue tracker. The entry shows whether it was a screenshot or a crash, the build number and an ID. Your comment, screenshots and device details aren’t posted there. Please still leave out personal details.

## 0.8.0 candidate

Playscribe 0.8 is a closed beta. It shows what changed in your PS5 games and whether an update reached your console. Checks marked Duo need an iPhone Duo; skip those on another phone. Each line says what to do, then what you should see. Reply with the numbers that failed, or "all good".

What's new
- A new introduction: pick your games (on Duo in Tabletop, the stage above shows three empty slots that fill with your first three picks), open a real update, and get an alerts offer in context. On Duo it also prompts you for Book and Tabletop, and explains the outer cover before it turns on. You can skip it or replay it.
- News leads with one big story, with a picture on every row.
- A game with little news says honestly that nothing is new, and shows stories from the rest of its series.
- Companion shows "Setting and premise" for every game, and World entries for 12 games, such as Elden Ring, Baldur's Gate 3 and The Witcher 3.
- In Tabletop, the comeback stage shows a reel of the game's world.
- The break page asks why you left and counts the updates you missed.
- A PC-only update gets one clear PS5 story, not a borrowed headline.
- An update's second line now counts what changed, such as "3 new things, 2 balance changes and 9 fixes", instead of repeating the first fix in the list.
- For God of War and four other Sony games, Playscribe says plainly that it can't get their PS5 updates.

Checks
1. Duo: Settings, Reset to first run. The tour opens on "Which PS5 games do you play?". Pick some and tap the button, which counts your picks ("Add 1 game", "Add 3 games"). In Tabletop the first three picks fill the slots on the stage above. The first game opens on its newest update.
2. In the tour, the alerts step names the game and says when it will alert you. "Not now" does not ask again during the tour.
3. Duo: follow the tour's Book and Tabletop prompts. Each tip appears once, matches the pose you are in, and Skip tour works on every step.
4. Duo: turn on the outer cover. Before it turns on you see "Before you turn on the outer cover", with "Turn on the outer cover" and "Not now".
5. Open News. One lead story with a picture, and a picture on each row below it.
6. Open a game with little news. It says nothing is new since a date, with "From the <Series> series" and "Older stories" below it.
7. Open a game you have never seen news for. It says no stories were found yet.
8. Open a game page and find "Setting and premise". Open one of the 12 games with a World entry.
9. Duo, Tabletop: open a game you left a while ago. The comeback stage shows the world reel.
10. Open a game you have not played in a while. The break page asks why you left and shows how many updates you missed.
11. Open five games you play. Each lands on its newest update, or says plainly that no notes were found yet. None opens blank. An update's second line counts what changed, not just its first fix.
12. Largest text size: repeat 1 to 11. Words wrap whole and nothing is cut off.

Known in this beta
- Largest text: Library tile captions such as "Seen on PC only" wrap one word per line, and a date can lose its word ("10 Dec" for "Updated 10 Dec").
- Rarely, the keyboard closes when you fold while searching in Add. Your words stay; tap the search box to carry on.
- Large text: the "Turn on the outer cover" card needs scrolling to reach its buttons.
- Tabletop: the tour's Tabletop tip may not show.
- Largest text, Tabletop: in Add, results sit below the play questions. Scroll to reach them.
- A rare glitch where a scrolled Companion page showed a stray element was not reproduced and is not fixed.

Feedback you send through TestFlight, including its comment, may appear in our public issue tracker, so leave out personal details.

## 0.7.0 candidate

Playscribe 0.7 is about finding what changed the moment your PS5 updates. Beta 8 fixes what was found on a real Duo in beta 7: Library search is at the top and the hero dots are the same everywhere. News is not fixed yet; see Known. On the 21 December feed, 224 of the 276 most popular PS5 games that are out show their newest PS5 update with notes, or have no newer patch; 13 more link to the official notes. Each line says what to do, then what you should see. Reply with the numbers that failed, or "all good".

Your Duo checks for 0.7.0 beta 8
1. Library search: Closed portrait and Open portrait. "Search your library" is at the top, under Playing and Upcoming, not at the bottom of the page.
2. Hero cards in Open landscape: the page marks are round dots, as in every other pose. No bar.
3. Closed portrait, on the cover: the dots and "+N more updates" sit tidily on one row.
4. On the PlayStation Plus card, open Amnesia: The Bunker. It opens as a game page with its art.
5. Open a game with an update that reads "Likely on PS5" for more than a week, such as Minecraft. Under it: "Not confirmed by the publisher."
6. Updates: when one game has several updates in a row with no other game between them, they fold into one row.
7. The Library badge number matches the updates marked as new.

Known in this beta
- Tabletop at larger text sizes still shows Library search after the games.
- News is still thin. God of War Ragnarök and Ghost of Yōtei each show one story, and Ghost of Yōtei’s is a deals story. Better news is the first work of 0.8.

Feedback you send through TestFlight, including its comment, may appear in our public issue tracker, so leave out personal details.

## 0.6.0

Playscribe 0.6 is about one question: what changed in my game? Of the 280 most popular PS5 games that are out, 171 now show their newest PS5 update with its notes. The rest show the latest PS5 update we have, or say plainly that no PS5 notes were found yet, instead of a blank page or a PC patch. Notes no longer show stray formatting codes, and words that were missing from some notes are back. Beta 8 also fixes issues found in beta 7. Each line says what to do, then what you should see. Reply with the numbers that failed, or "all good".

Your Duo checks for beta 8
1. Open five games you play. Each lands on its newest update. It either lists what changed, or says plainly that no notes were found yet, with a Checked time. No game opens blank or shows a PC patch as a PS5 one.
2. Add a game you haven’t added before. Its page says "Looking for PS5 updates…", then shows them, or says none were found.
3. In What’s new, every update row shows its year, such as 16 Sep 2026. When a version number is only reported, a short line under it says it isn’t confirmed by the publisher.
4. Open an update that’s still loading on a slow connection. You see a spinner on its own, with no words beside it.
5. Open an update from an old notification or share link for an update that’s gone. In every pose you see "Can’t load updates" with Retry, never a blank page and never a different update.
6. Settings, Replay tour, and follow every step in each pose, at your usual text size and at the largest. The tour has two steps, its card is readable, and the clock stays readable.
7. Settings: the "Turn on alerts" row looks tappable, in the accent colour.
8. Long-press a PS5 version number on an update page and copy it, in every pose.
9. Book: the game’s art shows once, on the Contents page. More has Swap sides.
10. Relaunch the app after a day away and open Minecraft. It opens normally, never blank.

Optional, if you have a minute
11. On the largest text size, open News and Upcoming with no connection. The error text wraps whole words.

Feedback you send through TestFlight, including its comment, may appear in our public issue tracker, so leave out personal details.

## 0.5.9

Videos now stay inside Playscribe. In 0.5.8, Play in Tabletop opened your Duo's own fullscreen player, so the reflection could never show. Each line says what to do, then what you should see.
Reply with the numbers that failed, or "all good".

1. In Tabletop, open Dawnwalker's Update 1.1, open its "Update 1.1 overview" video and press Play in the bottom half. The video plays in the top half, inside Playscribe, with the reflection under it. Your Duo's own fullscreen player never opens.
2. Same in Tabletop with a game trailer (a game page, then Play trailer) and with a Dawnwalker Gallery video. Both play in the top half with the reflection, and the controls stay in the bottom half.
3. Before you press Play, the top half shows the game's art, not YouTube's screen. Once it plays, YouTube's play bar and buttons never show on the video in Tabletop; only its title and logo do.
4. While a video plays in Tabletop, open the phone flat, then fold back to Tabletop. The video carries on from the same place (expect a short reload as it switches).
5. Switch the phone to light mode and open a video in Tabletop. The video screen stays dark and every label is readable.
6. Closed, open Dawnwalker's Gallery and tap a video. It plays in Playscribe, not in the YouTube app.

Feedback you send through TestFlight, including its comment, may appear in our public issue tracker, so leave out personal details.

## 0.5.8

A one-fix build for the video reflection, which was missing on the Duo in 0.5.7.

1. In Tabletop, play an update video or a trailer. A soft reflection of the playing video shows under it, at the top of the lower half, and moves with the video. Pause it and the reflection holds; close the video and it goes.

Feedback you send through TestFlight, including its comment, may appear in our public issue tracker, so leave out personal details.

## 0.5.7

This covers everything you reported as fixed or added in 0.5.6 and 0.5.7. Each line says what to do, then what you should see.
Reply with the numbers that failed, or "all good".

Fold check (about 2 minutes)
1. Open Cyberpunk 2077 and scroll halfway down Update 2.5. Unfold, half-fold into Tabletop, then close. You should stay on Update 2.5 at about the same place. After closing, the cover screen shows Playscribe on the same update, not the home screen.
2. In Tabletop, play a trailer. The top half only shows things, and every button is in the bottom half. The reflection moves with the video, and only in Tabletop.
3. Look at the side buttons in each pose (closed upright, closed sideways, open, Tabletop, book). You should see the same set every time, with none cut off and no scrolling.
4. Unfolded, tap an older patch under All updates, then swipe back. You should land on the game page with All updates showing.
5. Closed, scroll the Library down a bit, open a game, then go Back. The Library should be where you left it.

From 0.5.6
6. Tap Cyberpunk 2077 in the Library. It opens on Update 2.5, the newest, not Patch 2.31. Open Patch 2.31, go back to the Library, and tap Cyberpunk again. It opens on Update 2.5 again.
7. Cyberpunk, All updates: no "Check out what's coming…" or "REDstreams" rows. Those posts are under News instead.
8. Two Point Museum, 2 Nov update: the name reads "Update", not "Update 12.1.247768".
9. Closed sideways, on a game page: the rail has Back, Notifications, Status and More.
10. The Blood of Dawnwalker, Launch entry: it reads "Available on PC, PlayStation 5 and Xbox Series X|S", and says nothing about hotfixes not being tracked.

New in 0.5.7
11. Any update page: the patch name is the biggest thing on the page. The status line starts "Out on PS5". No dot separators anywhere (orange dots mean unread).
12. Any game page, closed or unfolded: the section bar (What’s new, News, Gallery and the rest) stays pinned at the top as you scroll, and tapping a section jumps to it. In Book the same sections are a contents list on the left page.
13. All updates rows lead with the patch name, then the headline, then the date.
14. Tabletop on an update: the patch name shows on the top half.
15. Back keeps the Library where it was and covers don’t flash. The search field no longer starts with a capital letter.
16. Long-running games such as Cyberpunk and KCD II now show their full update history, older years included, with no PC-only rows.

Known, coming in 0.5.8 (no need to report)
- A game you haven't added says "No updates yet" even when it has had patches.
- In Open portrait, the date under the first Library row is cut off hard by the tab bar.
- A feed refresh during a fast scroll can cause a brief stutter.
- After a pose change, the page can land a little above or below your reading place.

Feedback you send through TestFlight, including its comment, may appear in our public issue tracker, so leave out personal details.

## 0.5.6

A fix release for problems found in 0.5.5.

- Opening a game now shows its newest PS5 update, not one you looked at on an earlier visit.
- Tapping an update in All updates and then going back returns you to the page you were on, with All updates still there.
- The buttons beside a game are the same in every position of the phone: Back, Notifications, Status and More. They no longer change, scroll or sit half hidden in Tabletop. Check for updates, Links, Share and (in Book) Swap sides are under More.
- The video reflection now shows only in Tabletop, and it mirrors the video as it plays.
- The Dawnwalker launch entry no longer says its launch hotfixes weren't tracked.
- News posts no longer show up as updates in All updates, and update titles no longer show bare build numbers. This was fixed on our server, so it applies as soon as the list refreshes.

Feedback you send through TestFlight, including its comment, may appear in our public issue tracker, so leave out personal details.

## 0.5.5

- New in Settings: "Help keep my games up to date". Off until you turn it on. When on, the app sends our server the games you follow and a random code, so those games are checked every hour instead of about every 14 hours. The card in the Library explains exactly what is sent, what never is, and that the record is deleted when you turn it off.
- Dates on News and the Library's "Last update" line now show the day the post went up, wherever you are.

Feedback you send through TestFlight, including its comment, may appear in our public issue tracker, so leave out personal details.

## 0.5.4

- News has its own tab, with gaming headlines from five sites. Sale and merchandise headlines are left out.
- PS Plus titles now open their game page, and the PS Plus card wraps at big text sizes.
- On a game page, All updates now sits above About, and "You might also like" leads with View game.
- The update deck at the top of the Library shows up to five updates.
- Sharing an update makes a cleaner card, and its link opens the game.
- Book mode: pages keep clear of the hinge.
- At the largest text sizes, more screens wrap on whole words: category and trailer rows, the Story, and the Tabletop stage. The A to Z letters grow with the text.
- Fixes: stray formatting marks no longer show in some patch notes, and announcements of an upcoming patch no longer show as PS5 updates.

Known issues in this build:

- Search: if you type quickly in the Library search, the list of games can go blank. Clear the search to bring it back.
- Tabletop: for a game with no videos, "Find trailers online" can't be tapped.
- Adding a game can show all of its past updates as unread.
- Tapping a notification while the app is already open has not been checked in this build.
- Some dates on News and in Library "Last update" can show a day earlier or later than the post date, depending on your time zone.

Feedback you send through TestFlight, including its comment, may appear in our public issue tracker, so leave out personal details.

## 0.5.3

- A game we don't track yet now says so, instead of "No updates yet".
- Settings has a new Team alerts switch (development and TestFlight builds only). Turn it on to help us test alerts.
- Turning alerts off now removes your device from our alert list.
- Upcoming fits more on screen: short sections share a row, the cover shows the next game, and at big text sizes everything stacks in one column.
- The "Also new" panel is gone, and the deck runs full width in Open portrait.
- At big text sizes, titles, summaries and captions now wrap on whole words, and the spoiler row, Journal and Updates rows do too.
- We also fixed the unread dot, the share button and spoiler contrast. At the largest sizes the share button lines up with the right edge of the text.
- In Closed portrait the Updates rows stop short of the clock and the rail instead of running under them.
- On a game page the section chips show every section when they fit, and no longer crowd the links. The page counter stays clear of the content, and VoiceOver covers video and the Tabletop reader.
- Link rows say where they go, for example "Read full notes on Steam".
- Pre-launch patches no longer show as PS5 updates.
- Tapping a PS5 update notification no longer crashes the app, and it opens that update's page.

Known issues in this build:

- Search: what you type can occasionally be lost, or the list can go blank while you type. Fixed in the next version.
- Notifications: tapping a notification when the app is already open has not been checked yet. Tapping one when the app is closed has.
- Book mode: on the left page the tiles show after News instead of first.
- VoiceOver on the Library tiles has not been checked on a real device yet.

Check on the Duo:

- Settings, then Team alerts: turn it on. Take a screenshot, tap Share Beta Feedback and send it with the comment "alert test". A team alert should arrive within a minute. If nothing arrives, tell us; that is a useful result too.
- Turn Team alerts off and send another screenshot the same way: no team alert should arrive.
- Settings, then Accessibility, then Display & Text Size, then Larger Text: turn on Larger Accessibility Sizes and drag the slider to the end: titles and the spoiler row should wrap on whole words with nothing cut off.

Feedback you send through TestFlight, including its comment, may appear in our public issue tracker, so leave out personal details.

## 0.5.2

- Playscribe can now tell you about a new PS5 update even when the app is closed. Allow notifications when asked. Quiet hours in Settings also apply to these alerts.
- Home Screen widget redesigned: small, medium and large now lead with game art, with the version and how long ago the update landed.
- Reflection mode is on by default for Tabletop video, and Settings has a switch for it.
- The PlayStation Plus card stays on the left page in the open book, and Settings has a switch to hide it.
- Adding a game no longer floods your unread count: updates older than 72 hours count as read.
- Settings has bigger toggle rows, a footer under Notify me about, and a 44 pt Close button in Tabletop.
- The "New on PS5" pill wraps onto two lines at the largest text sizes, and sits a little higher in Tabletop.
- Press and hold a game in your Library, Upcoming or Search to change its status or remove it. A wishlist game has a yellow circle.

Check on the Duo:

- Allow notifications, then wait for the next PS5 update to one of your games: an alert should arrive with the app closed.
- Add a game that has a long history: your unread count should not jump.
- Press and hold a game tile: the menu offers Owned, Wishlist, Watching and Remove.
- Turn the text size up to the largest setting: the pill should wrap to two lines and nothing should sit under it.

## 0.5.1

- Tabletop: the text on the stage sits on one calm panel and stops at four lines, with a Full text row in the lower half when there is more to read.
- Tabletop and Closed share the same rail, with a clear selected and pressed state on every button.
- Closed landscape has a slimmer art band, so more of the update shows.
- Open portrait: a page now fades out cleanly at the bottom edge instead of cutting a line in half.
- Spoiler warnings are clearer, and their hidden counts leave out PC-only lines on a PS5 page.
- The add sheet and a few counts and dates are tidied up.
- Settings has Autoplay videos, off by default.

Check on the Duo:

- Tabletop: open a long update. The text should stay in the lower part of the stage, and Full text should open the rest.
- Closed, turned to landscape: the art band should be slim and nothing should be cut off.
- Open portrait: scroll a long update; the last line at the bottom should fade, not cut.

## 0.5.0

- Your Library opens on Latest updates: swipe through the newest updates for your games, newest first, unread first. Playing and Upcoming sit at the top of the Library.
- A catch-up card tells you what changed since you last looked: new, fixed and rebalanced, with the headline changes.
- Every update is sorted into what's new, what's fixed and balance changes, and shows its reading time. Search now looks across every game and every patch note.
- Known issues: follow an issue and Playscribe tells you when an update fixes it.
- News: official posts from each game's studio, on the game page and as a strip on your Library.
- Upcoming: a watchlist of games that aren't out yet, with release-day alerts. Tap a game to watch it.
- You might also like: similar PS5 games on each game page, one tap to add or watch.
- Share any update as a picture card.
- In the open book, a new update turns in from the spine (a gentle fade if Reduce Motion is on).
- Home Screen widget: the latest updates in small, medium and large.
- Add your games by typing, speaking, a photo or the camera. Playscribe asks before using the microphone or camera, and always offers Type it.
- A first-run welcome walks you through adding your games; Skip for now takes you to your Library.
- Alerts say what changed, not just that something did. Quiet hours (Settings) deliver the app's own alerts silently overnight, and a tap on a verification tag explains it.
- Settings has its own cog. Search has a Back button. A game with no pictures says so and points elsewhere, bookmarking offers "Open My book", and a game page can check for updates.
- Tabletop: Playing, Upcoming and Settings sit on the lower rail, and the A to Z search strip is in the lower half.

Check on the Duo:

- Open the Library in each way you hold the Duo (closed, open, book, tabletop) and swipe the Latest updates; nothing should be cut off or sit across the fold.
- Open a game, change its notifications to Major only, go back and return: it should still say Major only.
- Open Enshrouded: it should open on its newest patch.
- Turn Quiet hours on in Settings and set it to cover the current time: an alert from the app should arrive without a sound.
- Open Search, tap Back or swipe in from the left edge: you should land where you started.
- Open an upcoming game in Upcoming and tap it to watch it: it moves to your watchlist, and a release-day alert is set for it.
- Share an update: a picture card with the game and update appears in the share sheet.
- Add a game by speaking, then by photo, then by camera: each asks permission first and each offers Type it.
- Follow a known issue on a game page: it appears under Following. (The alert itself only arrives when an update fixes it.)

## 0.2.0

Shipped as TestFlight build 5.

- Every game shows its full update history, and Blue Prince is no longer empty.
- Updates that reached consoles a little after Steam now count as released on PS5, so none of them show as PC only.
- Tap any update in the list to open it. On a closed phone it opens full screen and Back returns to your place.
- A cold launch opens on your Library.
- Links open in your browser. Each game links to its official website and "All patch notes", and each update has "Open in Steam".
- A game without artwork gets the Playscribe header instead of a blank space. Image dots only show when there is more than one image.

## 0.1.0

First TestFlight build (builds 2 to 4, 1 to 2 Nov 2026).

- Library of PS5 games with cover tiles, release dates and update state.
- Patch journals for each game, unfolding into the game book on iPhone Duo.
- Every Steam update is treated as out on PS5 too, with links to the Steam notes and any studio PS5 page.
- Update alerts as soon as a patch lands.
