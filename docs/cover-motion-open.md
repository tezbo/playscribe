# Open-pose outer cover (scene 2): DRAFT, gated on the outer-display probe

Terry, 8 Dec 2026 20:18 UTC, comment on the cover mock-up (https://claude.ai/artifact/E3BFLUojqyY5dzJEcoMve2):
"This is what I want shipped - the option to have either a static or animated outer display when using the duo in any open pose."
Sibling of `docs/cover-motion.md` (Closed pose). Do not build until the probe verdict below says PASS.

## What it is
While the Duo is open (flat, Book, Tabletop, any open pose), the outer display faces the room. The app asks the system to show the
same cover there: key art of the game open on the inner display, name plate, version chip, brand lockup. View only: no controls, no
tap targets (it can be touched; nothing responds). Static or animated, chosen in Settings.

## Settings (extends the Closed-pose row)
"Outer display while open": **Off**, **Still**, **Animated** (default Still: the system can withdraw it at any time and a still costs
the least battery on a second panel). "Animated" plays the same Key-art motion or Trailer loop as the Closed cover, per the
Cover motion setting. The row is hidden when the accessory is unavailable (iPhones, Simulator without it, system says no).

## Rules (proposed IDs, to fold into docs/ux-acceptance.md after PASS)
- **OC-1** Enhancement only. No task, information or control exists only on the outer display (Apple: accessory content "enhances your app", the system decides when and where it shows). G-12 is rewritten from "no outer-cover content while open" to this, with the verified iOS version.
- **OC-2** Availability is the system's. Observe it (`onAvailabilityChange`-style callback, name per the SDK shape below); when unavailable show nothing and keep the Settings row as is.
- **OC-3** Reduce Motion forces Still. Autoplay off stops only the Trailer loop (same as CM-1). Low Power Mode forces Still.
- **OC-4** Follows the inner display: opening a game changes the cover to that game; Library shows the Continue game; no game yet shows the Playscribe lockup on ink.
- **OC-5** No source names or credits; first frame is the cover; caption obeys the AX rules at the outer display's compact size.
- **OC-6** It is never tappable by design and never inside the Tabletop upper-half rule: it is not on the inner display (G-4 unaffected).
- **OC-7** Privacy: the room can see it. A game name and art only; never notes, wishlist state or alerts.

## Probe verdict (8 Dec 2026, run 48157584698, SHA 48bce99, Duo simulator iOS 27.1 on the xcode-27 runner)
Question: does a scene accessory draw on the outer display while the app is open?
- **`CameraCaptureAccessory`: YES in the simulator.** With the device open (hinge 180, 130, 90, 120) display 1 (outer) shows the accessory's content full bleed while display 3 (inner) shows the app. Log: `camera available=true`, content appeared, the moment the device opened. No camera session was running.
- **`ExternalNonInteractiveAccessory`: NO.** `external available=false` throughout; it never drew. It targets a connected external screen, not the Duo's outer display.
- Simulator only. Apple's docs say presentation needs "an active capture session" on a device and DTS says a session started only to host accessory content is unsupported (forum thread 847993). So the simulator may be more permissive than hardware, and a shipping cover built on the camera accessory would be outside Apple's stated use. Needs a real-Duo check before anything is promised.
- Evidence: `/mnt/project-files/cover/probe/` (sheet, outer and inner stills, accessory log). Probe code: `ios/Playscribe/QA/OuterProbe.swift` behind `-qaOuterProbe YES` (internal builds), `ios/tools/qa/outer-probe/shoot.sh`, `.github/workflows/duo-outer-probe.yml`. Throwaway; remove or keep behind the internal toggle per Terry.

### If a real Duo agrees with the simulator (PASS)
Still not a plain yes: the only mechanism is the camera accessory, which Apple scopes to camera apps (App Review and an unsupported hosting session are the risks). Decide that with Terry first, then OC-1 to OC-7 as a card after Nadia and Iris weigh in; est by playscribe-estimate; real-Duo check on a TestFlight build before it is called done (the simulator may differ from hardware).

### If the real Duo disagrees (FAIL)
Say so plainly to Terry with the stills. Put the probe behind an internal test toggle in the next beta so it is checked on a real Duo. Closed-pose cover (docs/cover-motion.md) is unaffected. Apple's DTS on 22 Sep: camera is "the only supported and intended use case for dual display at present".

## Camera route before App Store submission (coordinator, 8 Dec)

Beta 3 (TestFlight only) registers both the external non-interactive and the camera accessory, so a real Duo shows which one the system draws. Apple DTS says camera accessories are for camera use only, so the camera route must be resolved before any App Store submission (card `s-08-outer-cover-drop-camera-route`): removed, unless a real Duo shows it is the only one that works and Nadia and Terry accept that. Beta 3 must-check: no camera permission prompt and no camera-in-use indicator while reading.
