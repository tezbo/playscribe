# Changelog

Playscribe follows semantic versioning. Each `## x.y.z` section becomes that build's "What to Test" in TestFlight,
so write it for testers. Release steps are in docs/release.md.

## 0.7.0 candidate

Playscribe 0.7 is about finding what changed the moment your PS5 updates. Beta 5 adds a reason to come back: tell Playscribe you are taking a break from a game, and its next update makes the case for returning. It also fixes what Jun found in beta 4: search, "Out on PS5" on updates only seen on Steam, the alert pill, the clock and the largest text size. On the 17 December feed, 223 of the 276 most popular PS5 games that are out show their newest PS5 update with notes, or have no newer patch. Each line says what to do, then what you should see. Reply with the numbers that failed, or "all good".

Your Duo checks for 0.7.0 beta 5
1. Coming back: open a game you own that has three PS5 updates you have not opened, the oldest three weeks old or more. Its page asks "Still playing?". Tap "Taking a break". A "Since your break" row appears; tap it. The page sums up what changed, shows the gallery and ends with "Jump back in".
2. Play status: on any owned game, tap its Status button and choose Playing now, Taking a break (with a reason if you like) or Finished. A break set here starts today, so its comeback page arrives with the game's next PS5 update.
3. Break alert: for a game on a break because of a bug, the next alert, also when the app is shut, names the fixes, for example "Hades II Patch 3 lists 2 fixes."
4. Add: search for Dome Keeper and Stardew Valley. Both are found.
5. Open Blue Prince or Hades II. An update only seen on Steam reads "Likely on PS5", and Details says how we know. Confirmed updates still read "Out on PS5".
6. With the app open, a new update shows a pill for 8 seconds, above any card at the bottom, never over its buttons. Tap it: the page names the game and Back says where it goes.
7. Closed, on a game page with dark art: the clock and Wi-Fi are light and readable. Scroll the Library cover away: no white flash.
8. Haptics: swipe the hero cards, one light tick per card. Tap a game in the Library, one soft tap.
9. Largest text size: open an update. Its name, whole headline, date and PS5 status are on the first screen. In Add with the keyboard up, a whole game name shows above the Add bar.
10. Read an update Closed, then stand the Duo half open: you keep your place.
11. A game out today says "Out today" everywhere and sits with the newest in the Library.
12. Outside screen: while you read with the Duo open it stays blank, because iPhone only lends it during camera use. In Add game choose Scan with camera and look at the outside screen while it scans; it may show the game cover. Then Settings, Outer display check, says what your Duo offered. Tell us what you saw.

Optional, if you have a minute
13. Add a game by hand that search cannot find. It says "Added by you" and offers the known game first.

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
