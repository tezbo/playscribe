# Open-pose outer cover (scene 2)

Status: built in beta 3 (PR #916), on by default, TestFlight only until the camera route below is resolved. Scene 2 prototype (Terry, 15 Dec, branch `claude/project-thread-7ae96s`, not merged): Animated plays the official trailer loop with the Closed cover's plate over it; see "Scene 2 prototype" below.

Terry, 8 Dec 2026 20:18 UTC, comment on the cover mock-up (https://claude.ai/artifact/E3BFLUojqyY5dzJEcoMve2):
"This is what I want shipped - the option to have either a static or animated outer display when using the duo in any open pose."
Terry, 8 Dec 21:34 UTC: "Make it on by default with an option to turn it off in settings. No need to hide anything."
Sibling of `docs/cover-motion.md` (Closed pose).

## What it is
While the Duo is open (flat, Book, Tabletop, any open pose), the outer display faces the room. The app asks the system to show a
cover there: the art of the game being read (its cover art, else key art) with the Playscribe mark at the bottom left. With no game
open it shows the Library's featured game. View only: no controls, no tap targets (nothing responds to touch). It follows the inner
display, so opening another game changes the cover. Still or animated, chosen in Settings.

## Settings
Row **Outer display** with **Off**, **Still**, **Animated**, under the header "When iPhone Duo is open" (footer: "Shows the game
you're reading on the outer display, with the Playscribe mark. Animated moves slowly. It stays still with Reduce Motion or Low Power
Mode on. iPhone can hide it at any time."). **Default Animated**, so it is on without any setup. Animated is the same slow drift as
the app's art (G-9); there is no trailer loop on the open-pose cover. Off switches the accessory off. The row is shown once the system
has offered the outer display at least once (remembered on the device) and always in the Simulator, so a plain iPhone, or a Duo that was
never offered the display, never shows a row for a display it does not have.

## Rules (OC-1 to OC-7; fold into docs/ux-acceptance.md once a real Duo confirms)
- **OC-1** Enhancement only. No task, information or control exists only on the outer display (Apple: accessory content "enhances your app", the system decides when and where it shows). G-12 is rewritten from "no outer-cover content while open" to this, with the verified iOS version.
- **OC-2** Availability is the system's. Observe it (`onAvailabilityChange`-style callback, name per the SDK shape below); when unavailable show nothing. The Settings row appears only after the system has offered the display once.
- **OC-3** Reduce Motion forces Still. Low Power Mode forces Still. (No trailer loop here, so Autoplay does not apply.)
- **OC-4** Follows the inner display: opening a game changes the cover to that game; with no game open it shows the Library's featured game.
- **OC-5** No source names or credits; the cover is art plus the Playscribe mark, no text.
- **OC-6** It is never tappable by design and never inside the Tabletop upper-half rule: it is not on the inner display (G-4 unaffected).
- **OC-7** Privacy: the room can see it. A game name and art only; never notes, wishlist state or alerts.

## Probe verdict (8 Dec 2026, run 48157584698, SHA 48bce99, Duo simulator iOS 27.1 on the xcode-27 runner)
Question: does a scene accessory draw on the outer display while the app is open?
- **`CameraCaptureAccessory`: YES in the simulator.** With the device open (hinge 180, 130, 90, 120) display 1 (outer) shows the accessory's content full bleed while display 3 (inner) shows the app. Log: `camera available=true`, content appeared, the moment the device opened. No camera session was running.
- **`ExternalNonInteractiveAccessory`: NO.** `external available=false` throughout; it never drew. It targets a connected external screen, not the Duo's outer display.
- Simulator only. Apple's docs say presentation needs "an active capture session" on a device and DTS says a session started only to host accessory content is unsupported (forum thread 847993). So the simulator may be more permissive than hardware, and a shipping cover built on the camera accessory would be outside Apple's stated use. Needs a real-Duo check before anything is promised.
- Evidence: `/mnt/project-files/cover/probe/` (sheet, outer and inner stills, accessory log). The throwaway probe code and workflow are not in the repo.

### What the real Duo has to confirm (beta 3)
The simulator probe is not proof for hardware. On a real Duo with the device open and reading: the outer display shows the cover with the mark; Off hides it; the Settings row appears; and no camera permission prompt and no camera-in-use indicator appear. Probe code and workflow have been removed; the feature registers both accessories itself.

## Camera route before App Store submission (coordinator, 8 Dec)

Beta 3 (TestFlight only) registers both the external non-interactive and the camera accessory, so a real Duo shows which one the system draws. Apple DTS says camera accessories are for camera use only, so the camera route must be resolved before any App Store submission (card `s-08-outer-cover-drop-camera-route`): removed, unless a real Duo shows it is the only one that works and Nadia and Terry accept that. Beta 3 must-check: no camera permission prompt and no camera-in-use indicator while reading.

## Outer display check (bug-159, 16 Dec 2026)
Beta 4 on a real Duo showed nothing on the outer display while open, while the simulator draws it. The simulator offers `CameraCaptureAccessory` with no capture session running; Apple's documentation ties that accessory to an active capture session with capture UI on the inner display, so the leading cause is that a real Duo never offers it while reading (cause A). To name the cause on hardware, TestFlight and development builds have an "Outer display check" section in Settings: the verdict (A: never offered; B: offered, nothing drew; C: offered and drawn but not shown), the setting, whether the accessories were registered, each accessory kind's current availability, whether this iPhone ever offered it, the last change, how often the cover drew, and the screens the app has scenes on. Copy puts the lines on the clipboard. It is not in App Store builds.

## Cover during Scan with camera (TestFlight and development, Terry 17 Dec 2026)
Terry chose "Yes, TestFlight only": on TestFlight and development device builds, `CameraCaptureAccessory` is declared on Scan with camera's live VisionKit scanner, the one place where a genuine capture runs for its own purpose, and the app root keeps only `ExternalNonInteractiveAccessory` (`OuterCoverScope`). There is at most one camera declaration. App Store builds and the simulator keep the root registration above unchanged; the simulator's scan is a fixed feed, not a capture, so it never declares the scanner accessory. Nothing starts, fakes or prolongs a capture. The Outer display check shows which applies ("Camera kind asked for") and, when scoped, tells the tester to open the Duo and start Scan with camera. Whether a real Duo then shows the cover outside while scanning is unproven until a real Duo shows it; the App Store camera-route question above still applies.

## Scene 2 on the outer cover (Terry, 15 Dec 2026; TestFlight scan-time cover 18 Dec)
Terry: Scene 2 of the mock-up is the target: the trailer loop with the game title and PS5 details over it, not a slow zoom.
- **Animated** plays the game's official loop (`coverLoop`, the Closed cover's Trailer loop player) muted, when Autoplay videos is on and
  neither Reduce Motion nor Low Power Mode is; otherwise the still art (`OuterCoverMotion.resolve`, OuterCoverTests). The art is the first
  frame and stays if the stream fails (CM-2). Still never plays; Off is off.
- **Plate:** the Closed cover's `FrontCoverPlate` (patch name, game and day, "Out on PS5", the PS5 version) for the game's newest update
  live on PS5; a game with none shows its name and PS5 date line. This replaces OC-5's "no text"; OC-7 still holds (no notes, wishlist or alerts).
- **Loop range (outer cover only):** `Game.outerLoop` (`url`, `startSec`, `endSec`) in the bundled catalog, else `coverLoop` with the spec default
  (10 s to the end, cover-motion.md). `LoopRange` reads the file's real duration with AVFoundation before looping: a range past the end falls back to
  the default; an unknown duration loops the whole file, as Closed does (no range is guessed); a failed load leaves the still. The Closed cover ignores `outerLoop` and is unchanged.
- **Dawnwalker config:** bundled `catalog.json` (generated by `ios/tools/build_fixtures.py`) gives Dawnwalker `outerLoop`: the official Steam
  launch trailer (HLS), 46.3 to 55.3 s, the 9 s between two measured hard cuts. The wrap is a hard montage cut, not seamless. No feed change:
  the feed has no `coverLoop` and does not override bundled games. The Steam URL can change; then the cover falls back to the still.
- On a real Duo this shows during Scan with camera (TestFlight, #1014; Terry saw the Astro Bot cover outside on 18 Dec). Reading has no
  capture session, so it does not appear while reading. Never fake a session.

## Real-Duo results for the reading camera test (beta 6 and beta 8)

- 19 Dec 2026 (beta 6): on the product owner's own iPhone Duo, the cover showed on the outer display while reading with both TestFlight test switches on ("Keep the outer cover on while reading" and "Show the camera preview"). With the preview hidden, the Outer display check read Cause C: camera kind offered, cover drawn, external kind never offered.
- 21 Dec 2026: the same Duo shows the cover while reading with the preview hidden (the 2 pt preview).
- It works only because a capture session runs underneath (the camera accessory). It stays TestFlight-only, and the route needs rethinking before any App Store submission (s-08).
