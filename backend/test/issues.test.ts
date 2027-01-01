import assert from 'node:assert/strict'
import { test } from 'node:test'
import { extractNotes } from '../src/ingest/notes.ts'
import { isNotAnIssue, isSignOff, issueId, issuesOf, sameIssue, saysFixed } from '../src/issues.ts'
import { issueProblems } from '../src/quality.ts'

const rel = (id: string, at: string, body: string) => ({ id, announcedAt: at, notes: extractNotes(body) })

test('roadmap 16: known-issue sections and lines become issues with a stable id', () => {
  const r1 = rel('g@1.0', '2026-10-01T00:00:00Z', '[h2]Fixes[/h2][list][*]Fixed a door[/list][h2]Known issues[/h2][list][*]Saves may fail to load after fast travel[*]Known issue: HDR looks washed out on PS5 Pro[/list]')
  const out = issuesOf('g', [r1])
  assert.deepEqual(out.map((i) => i.text), ['Saves may fail to load after fast travel', 'HDR looks washed out on PS5 Pro'])
  assert.equal(out[0]!.id, issueId('g', 'saves may fail to load after fast travel!'))
  assert.ok(out.every((i) => i.status === 'open' && i.firstReleaseId === 'g@1.0'))
})

test('roadmap 16: a later patch that fixes the same thing marks it addressed, with the event release; relisting keeps it open', () => {
  const r1 = rel('g@1.0', '2026-10-01T00:00:00Z', '[h2]Known issues[/h2][list][*]Saves may fail to load after fast travel[*]HDR looks washed out on PS5 Pro[/list]')
  const r2 = rel('g@1.1', '2026-10-10T00:00:00Z', '[h2]Fixes[/h2][list][*]Fixed saves failing to load after fast travel[/list][h2]Known issues[/h2][list][*]HDR looks washed out on PS5 Pro[/list]')
  const out = issuesOf('g', [r2, r1])
  const [saves, hdr] = out
  assert.deepEqual([saves!.status, saves!.addressedBy, saves!.addressedAt], ['addressed', 'g@1.1', '2026-10-10T00:00:00Z'])
  assert.equal(hdr!.status, 'open')
  assert.equal(out.length, 2)
})

test('roadmap 16: PC-only lines are not issues, and unrelated lines do not address one', () => {
  const r1 = rel('g@1.0', '2026-10-01T00:00:00Z', '[h2]Known issues[/h2][list][*]Steam Deck: stutter in the market[*]Quest marker missing in chapter two[/list]')
  const r2 = rel('g@1.1', '2026-10-10T00:00:00Z', '[h2]Fixes[/h2][list][*]Fixed a crash in the cave[/list]')
  const out = issuesOf('g', [r1, r2])
  assert.deepEqual(out.map((i) => i.text), ['Quest marker missing in chapter two'])
  assert.equal(out[0]!.status, 'open')
  assert.equal(sameIssue('Fixed a crash in the cave', 'Quest marker missing in chapter two'), false)
})

test('bug-302: a known-issue line that says it is fixed, or a goodbye, is not an issue; a real one beside it stays', () => {
  const r = rel('g@1.0', '2026-10-01T00:00:00Z', '[h2]Known issues[/h2][list][*]Fixed the issue where controller users could temporarily lose character control after taking damage.[*]Quest marker missing in chapter two[*]See you soon![/list]')
  assert.deepEqual(issuesOf('g', [r]).map((i) => i.text), ['Quest marker missing in chapter two'])
})

test('bug-302: only past tense says fixed; a promise or a to-do stays open', () => {
  for (const t of ['Resolved the inconsistent behavior of the rat swarm during the final encounter.', 'Fixed: Private Matches - Boon SFX', '[Fixed in Hotfix 1.1.8] Some attack buttons may disappear', '[⚙️ Fixed in a following hotfix] Armies could drown', 'Fix: Fixed in 0.28', 'Fixed!']) assert.ok(saysFixed(t), t)
  for (const t of ['[Fixed Tomorrow] Client can be sent to an empty screen', 'Fixed in the next update: saves fail to load', 'Fix Spazer 4 vegetation', 'Fix: Our team is looking into this for a solution.', 'Fixes are already underway, and we plan to address them', 'Fixed camera angle clips through walls', 'Game crashes that were not fixed in 1.2']) assert.equal(saysFixed(t), false, t)
})

test('bug-302: goodbyes are dropped, and a line that names a fault never is', () => {
  for (const t of ['See you in the Pit! ːsteamhappyː', 'Cheers,', 'Good hunting!', 'Thats all for now, speak soon!', 'Once again, thank you for your patience and feedback!', '📬 Stay connected!', 'Have a great weekend!', 'That\'s it!']) assert.ok(isSignOff(t), t)
  for (const t of ["The 'Thank you for purchasing the DLC' pop-up appears when launching the game", 'Thank you screen freezes after the credits', 'Enjoy the ride trophy does not unlock', 'Stay in cover prompt is hidden', 'Happy Hour event is stuck', 'Cheers emote has no sound', 'Saves may fail to load']) assert.equal(isSignOff(t), false, t)
})

test('bug-302: the feed check fails on either kind of line, and passes a real issue', () => {
  const file = (text: string) => [{ game: { id: 'g' }, issues: [{ text }] }]
  assert.equal(issueProblems(file('Fixed the issue where controller users could lose control')).length, 1)
  assert.equal(issueProblems(file('See you soon!')).length, 1)
  assert.deepEqual(issueProblems(file('Saves may fail to load')), [])
})

test('bug-302: a heading that says its known issues are done lists no open ones; one that promises a fix still does', () => {
  const titled = (title: string) => issuesOf('g', [rel('g@1.0', '2026-10-01T00:00:00Z', `[h2]${title}[/h2][list][*]Fleshmobs are no longer able to clip through objects when charging[/list]`)]).length
  for (const t of ['Resolved known issues', 'Fixes and Adjustments to Known Issues']) assert.equal(titled(t), 0, t)
  for (const t of ['Known issues', 'Known issues (unresolved yet, work in progress!)', 'Known issues fixed in next update', 'Bug Fixes and Known Issues', 'Known issues that will be fixed in an upcoming hotfix']) assert.equal(titled(t), 1, t)
})

test('bug-302: "has been fixed" further into the line counts too, and any doubt, promise or single platform keeps the issue open', () => {
  for (const t of ['The stuck spot at the Cotton Fields on The Mill has been fixed', 'An issue has been fixed where vents would remain ‘in use’ throughout a match', '‘Rough Cut’ has been fixed to where the perk will activate every time Leatherface attacks a Victim', 'EDIT: This issue has been resolved prior to deploying this patch - 11/26/2024', 'The PVP replicator reset is now fixed', 'The market crash has been fixed in this update.', 'An issue has been resolved in Rush Week where a Johnny player’s camera was stuck inside the character model']) assert.ok(saysFixed(t), t)
  for (const t of [
    'Crashes in the market will be fixed in the next update', 'The crash has been fixed on PC, console soon', 'The crash has been fixed on PC', 'An issue has been fixed where saves fail on PC, console fix coming soon',
    'These are issues from a previous version and have not yet been fixed.', "Issues that haven't been resolved through our recent patches", "We'll circle back once the issue has been resolved.", 'Saves are locked until the bug has been fixed',
    'This may have been fixed by this update, but we\'re keeping our eyes on it', 'This should have been fixed in this update', 'Most of the crashes have been fixed', 'Almost all known bugs have been fixed', 'The crash has been partially fixed',
    'Saves fail to load. This has been fixed internally and is awaiting certification', 'The crash has been fixed in our development build', 'This has been fixed for the January patch', 'Inventory bug has been fixed for new saves; old saves are affected',
    'One of the causes of the crash has been fixed', 'The bug that has been fixed in 1.2 is back', 'A crash has been fixed where saves fail, PS4 fix in progress', 'Frame rate is now fixed at 30 fps',
    'The crash has been fixed on PS4', 'The crash has been fixed on PS5', 'The crash has been fixed in our test build', 'One of the two crashes has been fixed', 'Two of the three crashes have been fixed', 'The crash has been fixed, pending release',
    'An issue has been fixed where saves fail, the console version follows', 'An issue has been fixed where saves fail. Console players need to wait', 'An issue has been fixed where saves fail - console build to follow', 'The crash has been fixed and rolls out on Friday', 'Fixed internally, awaiting certification', '[Fixed on PC] Saves fail to load', 'The bug has been temporarily fixed', 'The crash has been fixed but the stutter remains', 'This was fixed for footsteps, but still remains for sliding.',
  ]) assert.equal(saysFixed(t), false, t)
})

const known = (...lines: string[]) => `[h2]Known issues[/h2][list]${lines.map((l) => `[*]${l}`).join('')}[/list]`

test('bug-303: an issue with a bare fixed marker under it, or at its end, is addressed by that release', () => {
  const body = known('Some of the new items found in Sanctuaries can’t be tagged.', 'Fixed!', 'Textures can bug out when playing on low settings.', 'Players can crash if the team is inside a Sanctuary. Fixed!', 'Saves load twice after the intro.', 'As a workaround, please restart the game.', 'Resolved.')
  const out = issuesOf('g', [rel('g@1.0', '2026-10-01T00:00:00Z', body)])
  assert.deepEqual(out.map((i) => [i.text.slice(0, 20), i.status, i.addressedBy]), [
    ['Some of the new item', 'addressed', 'g@1.0'], ['Textures can bug out', 'open', undefined], ['Players can crash if', 'addressed', 'g@1.0'],
    ['Saves load twice aft', 'addressed', 'g@1.0'], ['As a workaround, ple', 'addressed', 'g@1.0'],
  ])
})

test('bug-303: an issue listed in several updates and then marked fixed is addressed by the one that marks it, and a later listing alone keeps it open', () => {
  const line = 'Sometimes hogtied players are moved to a later respawn point.'
  const r = (id: string, day: string, ...l: string[]) => rel(id, `2026-10-${day}T00:00:00Z`, known(...l))
  const out = issuesOf('g', [r('g@1', '01', line), r('g@2', '02', line), r('g@3', '03', line, 'Fixed!')])
  assert.deepEqual([out.length, out[0]!.status, out[0]!.addressedBy, out[0]!.firstReleaseId], [1, 'addressed', 'g@3', 'g@1'])
  assert.equal(issuesOf('g', [r('g@1', '01', line), r('g@2', '02', line)])[0]!.status, 'open')
})

test('bug-303: a heading that names the same thing is not a fix for it', () => {
  const r1 = rel('g@1', '2026-10-01T00:00:00Z', known('The “Off the Radar” Quest can not be completed on Riven Tides.'))
  const named = rel('g@2', '2026-10-09T00:00:00Z', '[h2]Maps[/h2][list][*]Riven Tides[*]Added a new bridge[/list]')
  const fixed = rel('g@3', '2026-10-12T00:00:00Z', '[h2]Fixes[/h2][list][*]Fixed the Off the Radar quest so it can be completed on Riven Tides[/list]')
  assert.equal(issuesOf('g', [r1, named])[0]!.status, 'open')
  assert.equal(issuesOf('g', [r1, named, fixed])[0]!.addressedBy, 'g@3')
})

test('bug-303: headings, links, table cells and signatures are not issues; short real ones stay', () => {
  for (const t of ['FAQ', 'Platforms', 'Discord', '📸 Instagram', 'XSX, PS5, PC', 'S5P1', 'Report an Issue', 'Need Help?', 'The Darktide Team', 'Your Seafarer Team 🚣', '//Ossen & Raz', '-----', '', 'Blood Tear Bastion', 'Memory: 8 GB RAM', 'We are aware of the following issues and are actively working on fixes:', '[Crimson Desert Known Issues]']) assert.ok(isNotAnIssue(t), t)
  for (const t of ['Missing VO', 'Crash in level 6', 'Ghost players', 'Enemies Stop Spawning', 'Doubled VO', 'Oil pools are invisible', 'Lower performance in Helheim', 'Combat performance drops', 'Crash on First Load', 'Mori Previews are disabled.', 'Some random crashes can still be encountered during matches.:', 'Backend issues during high load are improved but still persist, issues include:', 'Some players have encountered difficulties in advancing to subsequent chapters, please do the following:']) assert.equal(isNotAnIssue(t), false, t)
})

test('bug-303: a heading that starts a list of changes ends the known issues, and "Fixed" among such headings marks nothing', () => {
  const mk = issuesOf('g', [rel('g@1', '2026-10-01T00:00:00Z', known('Certain languages subtitles are not present with the intros.', 'Character Specific Adjustments', 'Geras - Reduced the travel distance of Dash Forward', 'Jade - Blazing Nitro Kick no longer resets when it is missed'))])
  assert.deepEqual(mk.map((i) => [i.text, i.status]), [['Certain languages subtitles are not present with the intros.', 'open']])
  const sevenDays = issuesOf('g', [rel('g@1', '2026-10-01T00:00:00Z', known('Loot bags fall through the floor in the trader area', 'Added', 'More toolbelt pages', 'Fixed', 'Item background flickers when moving into storage'))])
  assert.deepEqual(sevenDays.map((i) => [i.text, i.status]), [['Loot bags fall through the floor in the trader area', 'open']])
})

test('bug-303: a fix in a test build, or for a later patch, and "none have been fixed" keep the issue open', () => {
  for (const t of ['None of the crashes have been fixed', 'Nothing here has been fixed', 'Few of the crashes have been fixed', 'Fixed in our dev build: crash in the market', 'Fixed for the January patch: saves fail']) assert.equal(saysFixed(t), false, t)
})

test('bug-303: the feed check fails on a heading, and on an issue marked fixed that reads as open', () => {
  const r = rel('g@1', '2026-10-01T00:00:00Z', known('Saves may fail to load after fast travel', 'Fixed!'))
  const file = (text: string, status: string) => [{ game: { id: 'g' }, issues: [{ text, status }], releases: [r] }]
  assert.equal(issueProblems(file('Saves may fail to load after fast travel', 'open')).length, 1)
  assert.deepEqual(issueProblems(file('Saves may fail to load after fast travel', 'addressed')), [])
  assert.equal(issueProblems(file('Discord', 'open')).length, 1)
  assert.deepEqual(issueProblems([{ game: { id: 'g' }, issues: issuesOf('g', [r]), releases: [r] }]), [])
})

const listed = (...l: string[]) => issuesOf('g', [rel('g@1', '2026-10-01T00:00:00Z', known(...l))]).map((i) => [i.text, i.status])

test('bug-322: a lone "Fixed" heading marks nothing above it, and the lines under it are not open issues', () => {
  const open = 'Loot bags fall through the floor in the trader area'
  for (const head of ['Fixed:', 'Fixed', 'Resolved:']) {
    const out = listed(open, head, 'Item background flickers when moving into storage', 'Vehicles lose their contents on pickup')
    assert.deepEqual(out.find(([t]) => t === open), [open, 'open'], head)
    assert.equal(out.length, 1, head)
  }
  // Nothing says which a lone bare word between two lines is, so the line above stays open.
  assert.deepEqual(listed(open, 'Fixed', 'Vehicles lose their contents on pickup').find(([t]) => t === open), [open, 'open'])
  // A marker with its own punctuation, or one the list repeats, still marks the line above.
  assert.deepEqual(listed(open, 'Fixed!', 'Vehicles lose their contents on pickup'), [[open, 'addressed'], ['Vehicles lose their contents on pickup', 'open']])
  assert.deepEqual(listed(open, 'Fixed', 'Vehicles lose their contents on pickup', 'Fixed').map(([, s]) => s), ['addressed', 'addressed'])
  assert.deepEqual(listed('XSX, PS5, PC', open, 'S5P1', 'Resolved', 'S5P2'), [[open, 'addressed']])
})

test('bug-322: short faults in capitals stay in the list', () => {
  for (const t of ['Screen Tearing', 'Game Hangs', 'Camera Jitter', 'Save Data Deleted', 'Long Loading Times']) assert.equal(isNotAnIssue(t), false, t)
  for (const t of ['your Megagons', '🤖 Play UFO ROBOT GRENDIZER - The Feast of the Wolves now!', 'Twitter - Facebook - Instagram - TikTok - Discord', 'As always, please let us know if you encounter any issues or bugs.']) assert.ok(isNotAnIssue(t), t)
  // Quinn's hold on #1228: a fault that names sites, a free weekend or ends like an advert is still a fault.
  for (const t of ['The game crashes on launch with the overlays of Steam, Discord and YouTube', 'Sharing a clip fails on YouTube, Twitch and Twitter', 'Joining during the Steam Free Weekend fails for some PS5 players', 'Play again is greyed out now!']) assert.equal(isNotAnIssue(t), false, t)
  for (const t of ['Texture Popping', 'Audio Cutting Out', 'Subtitles Out Of Sync', 'Inverted Controls', 'Soft Locks', 'Quest Progression Reset']) assert.equal(isNotAnIssue(t), false, t)
  for (const t of ['Play button does not respond now and then', 'Discord link opens twice', 'Your mount disappears after fast travel']) assert.equal(isNotAnIssue(t), false, t)
})

test('bug-322: a heading about improvements ends the list only when what follows reads like changes', () => {
  assert.deepEqual(listed('Quest marker missing in chapter two', 'Performance improvements', 'The game can crash when loading the harbour', 'Saves may fail to load').map(([t]) => t), ['Quest marker missing in chapter two', 'The game can crash when loading the harbour', 'Saves may fail to load'])
  assert.deepEqual(listed('Quest marker missing in chapter two', 'Performance improvements', 'Reduced memory use in the harbour', 'Optimized shadows').map(([t]) => t), ['Quest marker missing in chapter two'])
})
