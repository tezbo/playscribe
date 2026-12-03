import { test } from 'node:test'
import assert from 'node:assert/strict'
import { bodyAnnouncesPatch, seasonLiveTitle, steamPostIsPatch } from '../src/ingest/adapters.ts'

// core-stale-43: real Steam posts (3 Dec 2026) whose patch is in the body, not the title.
test('a post that opens by saying a new update is out is a patch (MADiSON)', () => {
  const body = 'A new update for MADiSON is out now. It brings a brand-new game mode, a more guided way to play, seven new languages, accessibility options, and a round of fixes and improvements.'
  assert.equal(steamPostIsPatch('MADiSON: POSSESSION Mode is here, new DLC coming and a movie in the works!', body), true)
})

test('a post with a changelog of fixes is a patch (Drova)', () => {
  const body = 'Today is the day. Drova is finally available on Mobile... With the patch we have also taken care of some smaller things you can read up in the changelog below.Changelog[list][*]Fixed a rare softlock with Farlan when the expedition starts.'
  assert.equal(steamPostIsPatch('Welcome Polish, Spanish, and Traditional Chinese players!', body), true)
})

test('a post that says this update is now available is a patch (Balatro, Friends of Jimbo 4)', () => {
  const body = 'Customise your decks with stunning new cosmetic card skins featuring fan-favourite characters! This update is now available on PC, Consoles & Mobile.'
  assert.equal(steamPostIsPatch('Welcoming Friends of Jimbo 4!', body, ['workshop']), true)
})

test('a season that is now live is a patch (Overwatch)', () => {
  assert.equal(seasonLiveTitle('Overwatch Reign of Talon - Season 5: A Grim Doctrine Now Live!'), true)
  assert.equal(steamPostIsPatch('Overwatch Reign of Talon - Season 5: A Grim Doctrine Now Live!', 'Something truly wicked is being unleashed.', ['vo_marketing_message']), true)
})

test('marketing, sales and teasers stay news', () => {
  assert.equal(steamPostIsPatch('Summer Sale & Gamescom Update', 'A new update is out now with fixes.'), false)
  assert.equal(steamPostIsPatch('Season 3 Sale - now live!', 'Save 50%.'), false)
  assert.equal(steamPostIsPatch('New Hades Merchandise!', 'Our merch store has new plushies. Check the changelog of our shop.'), false)
  assert.equal(steamPostIsPatch('25 Days Until DYSPLACED', 'The new DLC is coming soon.'), false)
  assert.equal(steamPostIsPatch('Season 6 is coming soon', 'Next month.'), false)
  assert.equal(steamPostIsPatch('PLUS 50% XP WEEKEND', 'As a thank you for our latest huge update, +50% XP all weekend! This update is live now.'), false)
  assert.equal(steamPostIsPatch('Hello Neighbor Cartoon Season 1 out now', 'Watch it now.'), false)
  assert.equal(steamPostIsPatch('Season 10 Fantasy League is live!', 'Pick your team.'), false)
  assert.equal(steamPostIsPatch('V2.5 EXP available now!', 'V2.5 Experimental is now available on Steam. Changelog: Fixed storms.'), false)
  assert.equal(steamPostIsPatch('The Valor Mortis open global playtest starts now!', 'A new update is out now for the playtest. Changelog: Fixed a crash.'), false)
})

test('a PC-only patch post that names only its patch notes is not read from the body (A Plague Tale: Requiem)', () => {
  const body = "We're so thrilled to announce the release of a new patch for A Plague Tale: Requiem, bringing a Performance Mode. Today's new patch adds options for PC players. Patch Notes - Added options on PC to save CPU usage."
  assert.equal(bodyAnnouncesPatch(body), false)
})

test('the opening must say it: an update mentioned late in a long post is not enough', () => {
  const body = 'x '.repeat(200) + 'A new update is out now.'
  assert.equal(bodyAnnouncesPatch(body), false)
})

// core-stale-14: a title that opens with a version number is that version's notes. Measured over 10,274 top-300 Steam posts:
// 22 posts flip to patch (Sker Ritual 0.5.4 to 1.3.1, Palworld v0.7.1 to v0.7.3, Dead by Daylight 10.0.1 to 10.2.0, Vampire Survivors,
// Raft, Tenebris Somnia), all real patch notes.
test('a title opening with a version number and a separator is a patch', () => {
  for (const t of ['1.3.1 | Bug Fixes & New Modifiers', 'v0.7.3: Balance adjustments and bug fixes', '10.2.0 | Mid-Chapter', '10.0.1', 'v1.0.2', 'Version 1.6: New engine & Local co-op'])
    assert.ok(steamPostIsPatch(t, '', []), t)
  for (const t of ['2.0 Trailer is here', '1.0 release date announced', 'Top 10 tips for new players', '50% off this weekend', '1.0 Sale | 40% off'])
    assert.ok(!steamPostIsPatch(t, '', []), t)
})

// core-s2-coverage-gaps: DayZ shipped Update 1.30 on every platform inside its expansion's launch post (15 Oct 2026, trimmed).
test('an expansion launch post that ships a numbered update with its patch notes is that update; a preview of one is not', () => {
  const launch = '[p]Dear Survivors,[/p][p]We are beyond thrilled to announce that [b]the DayZ Badlands expansion has arrived![/b][/p][p]DayZ Badlands is bringing exciting things to the base game with [b]Update 1.30[/b], including motorbikes, select firearms and assets with reworked skins, quality-of-life improvements, and more.[/p][p][b]Update 1.30 will mark a fresh start for everyone, with a full wipe across all platforms.[/b][/p][p]If you prefer the comfort of a list, you can find the [b]patch notes here ([url="https://bohemka.link/x"]Steam[/url], [url="https://bohemka.link/y"]PlayStation[/url])[/b].[/p]'
  assert.equal(steamPostIsPatch('DayZ Badlands Expansion is Out Now!', launch), true)
  const preview = '[p]Next month DayZ Badlands arrives, and it comes with Update 1.30, including motorbikes. Full patch notes will follow on release day.[/p]'
  assert.equal(bodyAnnouncesPatch(preview), false)
})
