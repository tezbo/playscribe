import assert from 'node:assert/strict'
import { test } from 'node:test'
import { classify, consoleVersionOf, nameRelease, ps5SizeOf, ps5LiveStated, ps5NamedAsCovered, ps5StatusOf, sizeBytesOf, studioKindOf } from '../src/ingest/classify.ts'
import type { NoteSection } from '../src/types.ts'
import { cleanText, extractNotes, isPromoLine, isPromoTitle, isSocialLine, platformsFor, ps5PageOf, tagNotes, withoutSocialCalls } from '../src/ingest/notes.ts'

test('only a post that says the update is out on PS5 counts as official PS5 evidence', () => {
  assert.ok(ps5LiveStated('Patch 1.04 is now live on PC, PS5 and Xbox Series X|S.'))
  assert.ok(ps5LiveStated('The PS5 version of Hotfix 2 is available now.'))
  // Update notes that list the PS5 build (Remedy, Alan Wake 2): a PS5 build exists. A future or later build does not count.
  assert.ok(ps5LiveStated('These are the latest update notes 21st October 2026 PlayStation 5 (1.200.011) Xbox Series (1.2.0.11) PC (1.2.11) Fixes'))
  assert.ok(!ps5LiveStated('PlayStation 5 (1.200.012) is coming soon after certification'))
  assert.ok(ps5LiveStated('Update 3 is rolling out on PlayStation 5 and PC'))
  assert.ok(!ps5LiveStated('Update 3 is live on PC. The PS5 version follows next week.'))
  assert.ok(!ps5LiveStated('Patch 5 is live now and fixes PS5 controller button prompts.'))
  assert.ok(!ps5LiveStated('We are working on the PS5 patch. Stay tuned!'))
  assert.ok(ps5LiveStated('Title Update 1.1.1 - Release Notes. PATCH SIZES: PS5®: 12.40 GB Xbox Series X|S: 32 GB'))
  assert.ok(!ps5LiveStated('Patch 1.4.6 is live on Steam now. PS5 players should expect it in a day or two. PS5: 3 GB'))
  assert.ok(!ps5LiveStated('Update 1.1 is out now on PC! Notes for PlayStation 5 follow on our site.'))
})

test('studio labels win and name the release', () => {
  assert.deepEqual(nameRelease('The Blood of Dawnwalker - Update 1.1 Patch Notes', '2026-10-22T09:00:00Z'), { displayName: 'Update 1.1', versionKey: '1.1', studioKind: 'major' })
  assert.equal(nameRelease('Hotfix #28 Now Live!', '2024-10-16T00:00:00Z').displayName, 'Hotfix 28')
  assert.equal(nameRelease('Patch 1.04 is out', '2026-01-01T00:00:00Z').versionKey, '1.04')
  assert.equal(studioKindOf('Day One Patch notes'), 'dayOne')
  assert.equal(studioKindOf('Black Myth: Wukong 1.0.8.14860 Patch Notes'), 'patch')
  assert.equal(studioKindOf('Dev diary: combat'), null)
})

test('kinds are inferred when the studio gives no label', () => {
  const fixes = extractNotes('[list][*]Fixed a crash on load[*]Improved stability[/list]')
  const adds = extractNotes('[list][*]Added photo mode[*]Fixed a crash[/list]')
  assert.deepEqual(classify({ title: 'Notes', notes: fixes, announcedAt: '2026-10-05T00:00:00Z', previousAnnouncedAt: '2026-10-01T00:00:00Z' }), { kind: 'hotfix', kindBasis: 'inferred' })
  assert.deepEqual(classify({ title: 'Notes', notes: fixes, announcedAt: '2026-11-05T00:00:00Z', previousAnnouncedAt: '2026-10-01T00:00:00Z' }), { kind: 'patch', kindBasis: 'inferred' })
  assert.deepEqual(classify({ title: 'Notes', notes: adds, announcedAt: '2026-11-05T00:00:00Z' }), { kind: 'major', kindBasis: 'inferred' })
  assert.deepEqual(classify({ title: 'Notes', notes: adds, announcedAt: '2026-09-03T10:00:00Z', platformReleaseDate: '2026-09-03' }), { kind: 'dayOne', kindBasis: 'inferred' })
})

test('console facts are read from text', () => {
  assert.equal(consoleVersionOf('PS5 version 01.004.000 is live'), '01.004.000')
  assert.equal(consoleVersionOf('Update 1.1'), null)
  assert.equal(sizeBytesOf('a 13GB download on PS5'), 13e9)
  assert.equal(sizeBytesOf('weighs 850 MB'), 850e6)
  assert.equal(ps5StatusOf('Update 1.1 is out now on PC, PlayStation 5, and Xbox Series X|S!'), 'live')
  assert.equal(ps5StatusOf('The PS5 patch is in certification and will follow shortly.'), 'announced')
  assert.equal(ps5StatusOf('There are no plans for a PS5 version.'), 'notPlanned')
})

test('notes keep sections, sub-headed items and platform tags', () => {
  const notes = extractNotes(`[h2]New features[/h2][list]
[*] [h3]Animal petting[/h3]
[*] [h3]Draught of Mind Rebirth[/h3]
[i]Forget all your abilities.[/i]
[/list]
[h2]PS5[/h2][list][*]Fixed HDR on PS5 Pro[*]Fixed trophies[/list]
[h2]General[/h2][list][*][PC] Fixed DLSS flicker[/list]`)
  assert.deepEqual(notes.map((s) => s.title), ['New features', 'PS5', 'General'])
  assert.deepEqual(notes[0]!.items.map((i) => i.text), ['Animal petting', 'Draught of Mind Rebirth: Forget all your abilities.'])
  assert.deepEqual(notes[1]!.items[0], { text: 'Fixed HDR on PS5 Pro', platforms: ['ps5'], ps5ProOnly: true, pcOnly: false, category: 'fixed' })
  assert.deepEqual(notes[2]!.items[0]!.platforms, ['pc'])
})

test('PC-only lines are tagged PC so PS5 pages leave them out', () => {
  assert.deepEqual(platformsFor('Update to the FrameGen technology, including dedicated settings.'), ['pc'])
  assert.deepEqual(platformsFor('Game may crash on switching FrameGen from OFF to ON (on AMD Radeon RX 9070 XT only).'), ['pc'])
  assert.deepEqual(platformsFor('Implemented support for the Steam Controller.'), ['pc'])
  assert.deepEqual(platformsFor('Fixed a crash when switching from controller to keyboard and mouse.'), ['pc'])
  assert.deepEqual(platformsFor('Added DualSense® support on Steam'), ['pc'])
  // A line that also names a console is not PC-only; words that only look like PC terms are not tags.
  assert.deepEqual(platformsFor('Fixed a crash on PS5 and AMD GPUs'), ['ps5', 'pc'])
  assert.equal(platformsFor('Improved performance on consoles and AMD GPUs'), undefined)
  assert.equal(platformsFor('Fixed rocket launcher ammo not refilling'), undefined)
  assert.equal(platformsFor('Fixed the tavern windows rendering black'), undefined)
  assert.equal(platformsFor('Fixed mod.io browsing in the Mod Manager'), undefined)
  assert.deepEqual(platformsFor('Fixed a crash on Xbox when resuming'), ['xboxSeries'])
})

test('a heading about one platform tags its items, and stored notes are re-tagged on read', () => {
  const notes = extractNotes('[h2]Steam Deck[/h2][list][*]Improved loading times[/list][h2]Fixes[/h2][list][*]Fixed a crash on PC when alt-tabbing[*]Fixed a door[/list]')
  assert.deepEqual(notes[0]!.items[0]!.platforms, ['pc'])
  assert.deepEqual(notes[1]!.items.map((i) => i.platforms), [['pc'], undefined])
  const stored: NoteSection[] = [{ title: 'Highlights', items: [{ text: 'Updated FrameGen', ps5ProOnly: false, pcOnly: false, category: 'other' }] }]
  assert.deepEqual(tagNotes(stored)[0]!.items[0]!.platforms, ['pc'])
})

test('dates and times in titles are not versions; newsletters are not patches', async () => {
  const { looksLikePatch } = await import('../src/ingest/adapters.ts')
  assert.equal(nameRelease('Apex Legends: Latest Update 5/14/2026', '2026-05-14T00:00:00Z').versionKey, 'major-2026-05-14')
  assert.equal(nameRelease('Apex Legends: Latest Update 5PM PT', '2026-05-14T00:00:00Z').versionKey, 'major-2026-05-14')
  assert.equal(nameRelease('Update 7.2.1', '2026-10-22T00:00:00Z').versionKey, '7.2.1')
  assert.equal(looksLikePatch('An Update from the Anti Cheat Team - 10/08/2026'), false)
  assert.equal(looksLikePatch('Patch Delay Update'), false)
})

test('the PS5 version is the console form, next to PS5 in a multi-platform post', () => {
  assert.equal(consoleVersionOf('PS5: Ver.1.005.000 / Steam: Ver.1.005.001'), '01.005.000')
  assert.equal(consoleVersionOf('Steam Ver.1.005.001 is live; PS5 follows.'), null)
  assert.equal(consoleVersionOf('Steam: Ver.1.005.001 / PS5: Ver.1.005.000'), '01.005.000')
  assert.equal(consoleVersionOf('Version 01.004.000 (PS5) and 1.4.0 (PC)'), '01.004.000')
  assert.equal(consoleVersionOf('The update brings the game to 01.012.000.', { ps5Only: true }), '01.012.000')
  assert.equal(consoleVersionOf('Version 1.0.21.23831 on PC', { ps5Only: true }), null)
})

test('ps5PageOf finds the studio page about the PS5 update, never Steam or a store', () => {
  assert.equal(ps5PageOf('PS5 patch notes: https://example.com/news/1-2\nhttps://youtu.be/x'), 'https://example.com/news/1-2')
  assert.equal(ps5PageOf('<a href="https://example.com/ps5-update">notes</a>'), 'https://example.com/ps5-update')
  assert.equal(ps5PageOf('[url=https://store.playstation.com/x]Buy on PS5[/url] [url=https://example.com/blog]Dev blog[/url]'), null)
})

test('bug-268: a picture is never the PS5 update page; the next real page is taken', () => {
  for (const u of ['https://i.example.com/PS5.png', 'https://example.com/v0/b/x/o/devlogs%2F40%2FConsoles.png?alt=media', 'http://example.com/2015/SeamothUpdate_Console-618x348.jpg', 'https://img1.example.com/ip/CI_PS5_cover%20Final.png/:/rs=w:719,h:539', 'https://example.com/ps5-trailer.mp4']) {
    assert.equal(ps5PageOf(`PS5 patch notes: ${u}`), null, u)
    assert.equal(ps5PageOf(`<a href="${u}">PS5</a> <a href="https://example.com/ps5-notes">notes</a>`), 'https://example.com/ps5-notes', u)
  }
  assert.equal(ps5PageOf('PS5 patch notes: https://example.com/news/new.png-support-on-ps5'), 'https://example.com/news/new.png-support-on-ps5')
})

test('roadmap 4: a PC build number is never a PS5 version; PC-only lines carry pcOnly, a line grouping flag and not a status', () => {
  assert.equal(consoleVersionOf('Build 1.004.000 is out on PC with new DLSS options.'), null)
  assert.equal(consoleVersionOf('PC build 1.004.000. PS5 is version 01.005.002.'), '01.005.002')
  assert.equal(consoleVersionOf('PC 01.004.000 and Xbox 01.004.001', {}), null)
  const notes = extractNotes('[h2]Fixes[/h2][list][*]Steam Deck: fixed stutter[*]Fixed a door on PS5[*]Added mouse and keyboard remapping[/list]')
  assert.deepEqual(notes[0]!.items.map((i) => i.pcOnly), [true, false, true])
})

test('notes lines carry a category from their section title', () => {
  const notes = extractNotes('[h2]New Features[/h2][list][*]Photo mode[/list][h2]Bug Fixes[/h2][list][*]Fixed a door[/list][h2]Balance Changes[/h2][list][*]Sword damage -5%[/list][h2]Misc[/h2][list][*]Credits updated[/list]')
  assert.deepEqual(notes.map((s) => s.items[0]!.category), ['new', 'fixed', 'balance', 'other'])
  assert.equal(tagNotes([{ title: 'Fixes', items: [{ text: 'x', ps5ProOnly: false, pcOnly: false, category: 'other' }] }])[0]!.items[0]!.category, 'fixed')
})

// Roadmap item 4: accuracy check against real Steam patch notes (Witcher 3 5.01, MH Wilds 1.042, Expedition 33, KCD2, Cyberpunk).
test('item categories: a generic "Changes" heading defers to the item\'s own first words; named headings still decide', () => {
  const generic = extractNotes('[list][*]Fixed a crash on load[*]Added a photo mode filter[*]Reduced boss health[*]Quest markers are clearer[/list]')
  assert.deepEqual(generic[0]!.items.map((i) => i.category), ['fixed', 'new', 'balance', 'other'])
  const fixes = extractNotes('[h3]Fixes[/h3][list][*]Added missing subtitles[/list]')
  assert.equal(fixes[0]!.items[0]!.category, 'fixed')
  assert.deepEqual(tagNotes(generic).flatMap((s) => s.items.map((i) => i.category)), ['fixed', 'new', 'balance', 'other'])
})

test('pcOnly: PC-specific headings and graphics-driver lines are PC; console-neutral lines are not; stray BBCode is not an item', () => {
  const witcher = extractNotes('[h3]PC-specific[/h3][list][*]Fixed an issue where the GTAO Quality setting would reset.[/*][*]Fixed Steam Deck crash.[/list][h3]Gameplay[/h3][list][*]Fixed Geralt freezing in a cutscene.[/list]')
  assert.ok(witcher.every((s) => s.items.every((i) => i.text !== '[/*]' && !i.text.includes('[/*]'))))
  assert.ok(witcher[0]!.items.every((i) => i.pcOnly))
  assert.ok(witcher[1]!.items.every((i) => !i.pcOnly))
  const wilds = extractNotes('[h3]Video Driver Version[/h3][list][*]NVIDIA GeForce: 581.57 or newer[*]AMD Radeon: 25.9.1 or newer[/list]')
  assert.ok(wilds[0]!.items.every((i) => i.pcOnly))
  const mixed = extractNotes('[list][*]Improved performance on PC and PS5[*]Fixed a crash on PS5[/list]')
  assert.ok(mixed[0]!.items.every((i) => !i.pcOnly))
})

test('promo and social lines are not patch notes, real changes that mention them are (r052-promo-filter)', () => {
  const dropped = [
    'Time to continue your adventure? The saga is on sale now',
    'Follow Kingdom Come: Deliverance II on social media',
    'Join our Discord community!',
    'Wishlist the next game today',
    '50% off until Monday',
    'Check out our other game',
    'Thank you for your patience and support!',
    'Merry Christmas from the team',
    'https://example.com/report-a-bug',
  ]
  for (const line of dropped) assert.equal(isPromoLine(line), true, line)
  const kept = [
    'Thanks for reporting, the stuck door is now fixed',
    'We are aware of a crash in the lower mine and are working on a fix',
    'Fixed a crash when opening the Discord overlay',
    'Fixed the wishlist button not responding',
    'Removed the discount banner from the main menu',
    'Improved horse pathing',
  ]
  for (const line of kept) assert.equal(isPromoLine(line), false, line)
  const notes = extractNotes('[h2]Other changes[/h2][list][*]Time to continue your adventure? The saga is on sale now[*]Follow Kingdom Come: Deliverance II on social media[*]Fixed a crash on load[/list][h2]Thanks[/h2][list][*]Thank you for playing![/list]')
  assert.deepEqual(notes.map((n) => [n.title, n.items.map((i) => i.text)]), [['Other changes', ['Fixed a crash on load']]])
  assert.deepEqual(tagNotes([{ title: 'Other changes', items: [{ text: 'The saga is on sale now', ps5ProOnly: false, pcOnly: false, category: 'other' }, { text: 'Fixed a door', ps5ProOnly: false, pcOnly: false, category: 'fixed' }] }]).map((n) => n.items.length), [1])
})

test('in-game store and economy lines are kept even when they say sale or discount (Quinn, #332)', () => {
  for (const line of ['Merchants now have items on sale', 'Shop discounts now stack', 'Prices are 50% off in the arena', 'Items on sale in the Store display the correct discounted Iridescent Shard price.']) assert.equal(isPromoLine(line), false, line)
  for (const line of ['The Monster Hunter series is now on sale!', 'Games from the Monster Hunter series now on sale!', 'On Sale Now!']) assert.equal(isPromoLine(line), true, line)
})

// r052-steam-playstation-tag (Quinn): on a Steam-only release a line that says only "PlayStation" or "PSN" is PC content.
test('a bare PlayStation or PSN line on a Steam-only release tags pc, not ps5', () => {
  const psn = 'Fixed an issue where in particular Steam Deck players who performed the initial boot while offline encountered a persistent PSN account link error message, preventing them from starting the game.'
  assert.deepEqual(platformsFor(psn, undefined, true), ['pc'])
  assert.deepEqual(platformsFor('Added support for displaying PlayStation friends and PlayStation user avatars.', undefined, true), ['pc'])
  // Named PS5 still tags ps5 on Steam, and other sources keep the old rule.
  assert.deepEqual(platformsFor('Fixed a crash on PS5 and PSN login', undefined, true), ['ps5'])
  assert.deepEqual(platformsFor(psn), ['ps5', 'pc'])
  assert.deepEqual(platformsFor('Fixed PlayStation trophies not unlocking'), ['ps5'])
  // PS5 fixes written in Steam posts keep ps5: "PC and PlayStation" pairs and other consoles named on the line.
  assert.deepEqual(platformsFor('Fixed a crash on PC and PlayStation', undefined, true), ['ps5', 'pc'])
  assert.deepEqual(platformsFor('Xbox and PlayStation: fixed a stutter in the market', undefined, true), ['ps5', 'xboxSeries'])
  assert.deepEqual(platformsFor('Fixed a crash on consoles and PlayStation', undefined, true), ['ps5'])
})

test('on read, a Steam-only release keeps ps5 tags once it has a PS5 row, and weakens them while it has none', async () => {
  const { openDb } = await import('../src/db.ts')
  const store = await import('../src/store.ts')
  const db = openDb(':memory:')
  store.upsertGame(db, { id: 'g', name: 'G' })
  const note = (text: string) => [{ title: 'Changes', items: [{ text, ps5ProOnly: false, pcOnly: false, category: 'fixed' as const }] }]
  const add = (key: string, text: string) =>
    store.upsertRelease(db, { gameId: 'g', versionKey: key, displayName: key, kind: 'patch', kindBasis: 'inferred', announcedAt: '2026-01-01T00:00:00Z', notes: note(text), sourceId: 'g-steam' }).id
  const psn = add('1', 'Fixed a persistent PSN account link error message.')
  const both = add('2', 'Fixed a crash on PC and PlayStation')
  const tags = (id: string) => store.getRelease(db, id)!.notes[0]!.items[0]!.platforms
  assert.deepEqual(tags(psn), ['pc'])
  assert.deepEqual(tags(both), ['ps5', 'pc'])
  store.upsertPlatform(db, psn, 'ps5', { status: 'live', verification: 'official', liveAt: store.field('2026-01-01T00:00:00Z', 'official', 'g-steam') })
  assert.deepEqual(tags(psn), ['ps5'])
})

test('stored notes with stray "[/*]" items (older parser) are cleaned when read', () => {
  const item = (text: string) => ({ text, ps5ProOnly: false, pcOnly: false, category: 'other' as const })
  const out = tagNotes([{ title: 'Changes', items: [item('Fixed a crash.'), item('[/*]'), item('Improved stability.[/*]'), item('')] }])
  assert.deepEqual(out[0]!.items.map((i) => i.text), ['Fixed a crash.', 'Improved stability.'])
  assert.deepEqual(tagNotes([{ title: 'Changes', items: [item('[/*]')] }]), [])
})

// bug-091-raw-steam-markup-in-notes: real stored shapes from the feed (Naheulbeuk's Dungeon Master 1.4, Crossout, Nitro Gen Omega,
// The Riftbreaker, Puzzle Quest 3, PAYDAY 3, Age of Mythology: Retold).
test('stored notes: a Steam embed tag on its own is dropped, and words it wraps are kept', () => {
  const item = (text: string) => ({ text, ps5ProOnly: false, pcOnly: false, category: 'other' as const })
  const out = tagNotes([
    {
      title: 'Changes',
      items: [
        item('[expand type=details]'),
        item('[dynamiclink href="https://store.steampowered.com/app/3199380/Shadowhand_Solitaire/"]'),
        item('[carousel autoadvance="true"]'),
        item('[video webm="https://shared.fastly.steamstatic.com/a.webm" mp4="https://shared.fastly.steamstatic.com/a.mp4" autoplay="true"][/video]'),
        item('{STEAM_CLAN_IMAGE}/41890248/c1357d5a4f9c827ec37f54ecf55b65bac77baaff.png'),
        item('[]'),
        item('[dynamiclink href="https://store.steampowered.com/app/2680280/PAPERHEAD/"]We’re continuing to work on the save bug.'),
        item('Conqueror[expand type=details]No unclaimed Settlement is safe.'),
        item('[carousel autoadvance="true"]Skill point costs may change.[/carousel]'),
        item('Fixed a crash.'),
      ],
    },
  ])
  assert.deepEqual(out[0]!.items.map((i) => i.text), ['We’re continuing to work on the save bug.', 'Conqueror No unclaimed Settlement is safe.', 'Skill point costs may change.', 'Fixed a crash.'])
  assert.deepEqual(tagNotes([{ title: 'Changes', items: [item('[expand type=details]'), item('[dynamiclink href="https://x"]')] }]), [])
})

test('stored notes: a studio’s own bracketed label is not markup and stays as written', () => {
  const item = (text: string) => ({ text, ps5ProOnly: false, pcOnly: false, category: 'other' as const })
  const kept = ['[Axl Low]', '[ General ]', '[New]', '[Video] Added an FSR option.', '[] Fixed the issue with the chess piece reward.']
  assert.deepEqual(tagNotes([{ title: 'Changes', items: kept.map(item) }])[0]!.items.map((i) => i.text), kept)
  // An escaped bracket is the studio's own bracket: it loses the backslash (bug-092), and the embed rule still leaves it alone.
  const escaped = ['■ Photography Upgrade: Added \\[Video Mode]', 'Fixed the Boss \\[Strike the Gladiator] damage.']
  assert.deepEqual(tagNotes([{ title: 'Changes', items: escaped.map(item) }])[0]!.items.map((i) => i.text), ['■ Photography Upgrade: Added [Video Mode]', 'Fixed the Boss [Strike the Gladiator] damage.'])
})

// bug-092-escaped-brackets-and-markup-residue: one cleanup on read. Real shapes from feed 4410cc8.
test('stored notes: escapes, Markdown, entities, mojibake and invisible characters are cleaned on read', () => {
  const cases: [string, string][] = [
    ['\\[Ver. 2.03] Patch Notes (September 24, 2026)', '[Ver. 2.03] Patch Notes (September 24, 2026)'],
    ['\\[“No Man Left Behind” DLC] Fixed a tree collision.', '[“No Man Left Behind” DLC] Fixed a tree collision.'],
    ['**Cooked Meat**: Using a placeholder icon.', 'Cooked Meat: Using a placeholder icon.'],
    ['Report any bug to our [support platform](https://support.example.com/hc/requests/new).', 'Report any bug to our support platform.'],
    ['Fix C:\\Users\\Public\\[mod.io](http://mod.io/)\\3791 mods not installing', 'Fix C:\\Users\\Public\\mod.io\\3791 mods not installing'],
    ['Boss &amp;amp; Elite Enemy Resource', 'Boss & Elite Enemy Resource'],
    ['Her Strike &lsquo;suggestions&rsquo; last longer', 'Her Strike ‘suggestions’ last longer'],
    ['[Enhanced &middot; Fortune Challenge] fixed', '[Enhanced · Fortune Challenge] fixed'],
    ['Guardian of The Heartâ€™s third phase', 'Guardian of The Heart’s third phase'],
    ['The â€œRacing DNAâ€\u009d event', 'The “Racing DNA” event'],
    ['\u200bA security vulnerability has been fixed.', 'A security vulnerability has been fixed.'],
    ['Thanks for subscribing.[/i ] Fixed a door.', 'Thanks for subscribing. Fixed a door.'],
    ['Saves are in %localappdata%\\\\Overdrive\\\\Saved', 'Saves are in %localappdata%\\Overdrive\\Saved'],
    ['\u200d💀 Invert Y option added', '💀 Invert Y option added'],
    ['\u200d', ''],
    ['Updated menus, \\[read the full blog post here](https://recroom.com/blog)', 'Updated menus, read the full blog post here'],
    ['\\[Patch notes](https://example.com/notes) are up', 'Patch notes are up'],
  ]
  for (const [raw, want] of cases) assert.equal(cleanText(raw), want, raw)
})

test('stored notes: real text that looks like markup is kept', () => {
  const kept = [
    'Added From Creation Object, Instance List<string>, Set Element',
    '4K@120FPS* / 4K@60FPS [* Requires >= 120Hz TV/Monitor & 2.1 HDMI]',
    'Saves now go to C:\\Users\\Public\\Game\\Saves',
    'Screenshots are in C:\\Users\\(UserName)\\Pictures',
    'The bun shrugs ¯\\_(ツ)_/¯ when idle',
    'Invert Y option added, providing immersive exploration 🚶\u200d♂️',
    'Damage x2 *only* in Hard mode',
    'NARAKA：BLADEPOINT Update – December 3rd, 2026',
    'Fixed the &-key binding and a 5% drop rate',
  ]
  for (const t of kept) assert.equal(cleanText(t), t)
})

test('an escaped bracket in a post is the studio\'s text: its words are kept, not stripped as a tag (bug-092)', () => {
  const body = '[list][*]Fixed ‘Cordin Legendary Fish’ not appearing in the \\[Fishing Festival] event.[*]\\[Tactical Map] Fixed focus on the filters.[*][b]Bold[/b] stays plain.[/list]'
  assert.deepEqual(extractNotes(body).flatMap((s) => s.items.map((i) => i.text)), ['Fixed ‘Cordin Legendary Fish’ not appearing in the [Fishing Festival] event.', '[Tactical Map] Fixed focus on the filters.', 'Bold stays plain.'])
})

// Regression fixture (bug-092): the raw Steam body of The Seven Deadly Sins: Origin's 1 Dec server patch, as the API serves it.
// Since #673 the parser stored "in the \\ event"; a parser change must never delete a studio's bracketed words again.
test('regression: "\\[The Ultimate Fishing Tournament]" in a real Steam body keeps every word', () => {
  const body = '[p align="start"]- Fixed an issue where ‘Cordin Legendary Fish’ may intermittently not appear for certain players in the \\[The Ultimate Fishing Tournament] event[/p][p align="start"]\u00a0[/p][p align="start"]- Fixed an issue where players who own the ‘Rozena Wave’ pet are unable to progress with the \\[Catch a Real Big Fish!] quest in the \\[The Ultimate Fishing Tournament] event[/p]'
  const items = extractNotes(body).flatMap((s) => s.items.map((i) => i.text))
  assert.deepEqual(items, [
    '- Fixed an issue where ‘Cordin Legendary Fish’ may intermittently not appear for certain players in the [The Ultimate Fishing Tournament] event',
    '- Fixed an issue where players who own the ‘Rozena Wave’ pet are unable to progress with the [Catch a Real Big Fish!] quest in the [The Ultimate Fishing Tournament] event',
  ].map((t) => t.replace(/^- /, '')))
  for (const t of items) assert.doesNotMatch(t, /\\(?=\s|$)/)
})

// bug-092: words an older parser deleted left a backslash behind. A gap outside a sentence loses the backslash; a line with a gap
// inside a sentence has lost its meaning and is dropped (Nadia, 3 Dec). Real shapes from feed 13062bc.
test('stored notes: a leftover word gap is tidied, or the line is dropped when the gap is inside a sentence', () => {
  const item = (text: string) => ({ text, ps5ProOnly: false, pcOnly: false, category: 'other' as const })
  const raw = [
    '\\ FG42 bipod will clip through the player character hand when deploying',
    '\\ \\ Player can spawn inside an inaccessible building using an outpost',
    'Revealed Soil from Zelen’s sidequest reward will auto-clear from the map\\',
    'Go to C:\\Users\\Public\\Nippon Ichi Software, Inc\\Disgaea 6 Complete\\, open the ID folder',
    'Fixed an issue where the fish may not appear in the \\ event',
    'Engraving Boss will be available in \\, \\, \\, \\, and \\ difficulties.',
    'Boundary Incursion (Oddity) - Increases \\.',
    '\\',
    'Saves are on drive C:\\ by default',
    '“Battle Pass” pack[/h2',
    'Go to %LocalAppData%\\..\\LocalLow\\nexon\\DAVE THE DIVER and delete the folder',
    'Delete C:\\Users\\ -your user name here-\\AppData\\Local\\Cavity_Busters to reset',
    'Saves are in C:\\Users\\[username]\\AppData\\LocalLow\\Game',
    'Photomode images now save here: C:\\Users\\Saved Games\\id Software\\ DOOMEternal\\base\\screenshots',
    '\\PC: \\ Fixed issue where Interrogate ability could be used while the settings menu is open.',
    '[How to Play] \\ Fixed issue where the selected role would not stay highlighted.',
    'Event Entry: \\ - [Top Pick] - \\',
    '\\[Kharkov\\]\\[H2\\] Piles of snow has no collision with the player',
  ]
  assert.deepEqual(tagNotes([{ title: 'Changes', items: raw.map(item) }])[0]!.items.map((i) => i.text), [
    'FG42 bipod will clip through the player character hand when deploying',
    'Player can spawn inside an inaccessible building using an outpost',
    'Revealed Soil from Zelen’s sidequest reward will auto-clear from the map',
    'Go to C:\\Users\\Public\\Nippon Ichi Software, Inc\\Disgaea 6 Complete, open the ID folder',
    'Saves are on drive C:\\ by default',
    '“Battle Pass” pack',
    'Go to %LocalAppData%\\..\\LocalLow\\nexon\\DAVE THE DIVER and delete the folder',
    'Delete C:\\Users\\ -your user name here-\\AppData\\Local\\Cavity_Busters to reset',
    'Saves are in C:\\Users\\[username]\\AppData\\LocalLow\\Game',
    'Photomode images now save here: C:\\Users\\Saved Games\\id Software\\ DOOMEternal\\base\\screenshots',
    'PC: Fixed issue where Interrogate ability could be used while the settings menu is open.',
    '[How to Play] Fixed issue where the selected role would not stay highlighted.',
    '[Kharkov][H2] Piles of snow has no collision with the player',
  ])
  // A release whose every line had a gap ends with no notes, which the app shows as "No patch notes found for this update yet".
  assert.deepEqual(tagNotes([{ title: 'Changes', items: [item('Available in the \\ mode.'), item('\\')] }]), [])
})

test('stored notes: a group title that was only an image reads "Changes", and escaped titles are cleaned', () => {
  const item = (text: string) => ({ text, ps5ProOnly: false, pcOnly: false, category: 'other' as const })
  const out = tagNotes([
    { title: '[img src="{STEAM_CLAN_IMAGE}/46141241/62440d0d7be1e95be935792f259fc736f4405bcd.jpg"]', items: [item('Fixed a door.')] },
    { title: '\\[Bug Fixes]', items: [item('Fixed a crash.')] },
    { title: '🛠️ **Bug Fixes & Improvements**', items: [item('Fixed a hang.')] },
  ])
  assert.deepEqual(out.map((s) => s.title), ['Changes', '[Bug Fixes]', '🛠️ Bug Fixes & Improvements'])
  assert.equal(out[1]!.items[0]!.category, 'fixed')
})

// r054-news-promo-merch-filter: headline judgement, titles only.
test('isPromoTitle hides sale and merch headlines and keeps announcements and change headlines', () => {
  for (const t of ['Get 20% Off CONTROL Resonant', 'Merch you might have Missed', 'Alexander, Warrior Jar Artisan Keycap has arrived!',
                   'STARSCOURGE RADAHN JOINS THE ELDEN RING FIGUARTS MINI SERIES', '30% Off Coming Soon', 'Black Friday deals are live',
                   'Pre-order a Lamb Plushie and Soundtrack Vinyl', 'Soundtrack Now on Sale', 'Steam Autumn Sale is Live!',
                   // Nadia (11 Nov): nothing to know or do about the game. Milestone thank-yous and every sale are hidden.
                   'THANK YOU FOR 4M UNITS SOLD!', 'Thank You for 6 Years of Love!', 'Franchise Sale', 'Assassin\u2019s Creed Anniversary Sale',
                   // Quinn's leftovers (01359d7): a thank-you anywhere; a soundtrack even with a keep word.
                   '2 Million Wishlists \u2013 Thank You!', 'Soundtrack - Out Now!', 'Soundtrack Release', 'ELDEN RING: SHADOW OF THE ERDTREE \u2013 Official Vinyl Soundtrack'])
    assert.equal(isPromoTitle(t), true, t)
  // Kept: announcements, change words, and the keep-list (update, patch, hotfix, out now, launch, release, servers, roadmap,
  // free weekend). A free weekend shows even beside a sale (Nadia, Quinn).
  for (const t of ['One Million Copies Sold!', 'CONTROL Resonant Receives Two Golden Joystick Award Nominations! Vote Now!', 'Developer roadmap for 2027',
                   'Photo mode arrives next week', 'Update 1.2 fixes the 30% off store price bug', 'ELDEN RING - Community Quests',
                   "New update for Dragon's Dogma 2 and on sale now!", "'They Came From Salem' DLC - Out Now!", 'Hunt Gets SA Servers, Starts Free Weekend',
                   'Launching on Feb 27, 2026! Pre-order now!', 'Dead by Daylight hits a record peak player count; free weekend',
                   'Titanfall 2 Free Weekend', 'Free weekend + sales up to 60% off!', 'Anniversary update brings free content',
                   // A bare "sales" is business news, not a sale (Quinn); play-for-free weeks are free weekends.
                   'Final Fantasy 7 Rebirth and other JRPGs help Square Enix to sales boost amid multi-platform pivot',
                   'Borderlands 4 Free Play Weekend and anniversary sales happening now!', 'This week Play for free & Sales'])
    assert.equal(isPromoTitle(t), false, t)
})

test('a re-read that only drops items holding a web address replaces the stored notes, though it has fewer items (V-3)', async () => {
  const { openDb } = await import('../src/db.ts')
  const store = await import('../src/store.ts')
  const db = openDb(':memory:')
  store.upsertGame(db, { id: 'gw', name: 'GW' })
  const item = (text: string) => ({ text, ps5ProOnly: false, pcOnly: false, category: 'other' as const })
  const add = (notes: NoteSection[]) =>
    store.upsertRelease(db, { gameId: 'gw', versionKey: 'post-2026-08-06', displayName: 'Last Rites', kind: 'major', kindBasis: 'inferred', announcedAt: '2026-08-06T16:42:00Z', notes, sourceId: 'gw-ubisoft-news' })
  const fixes = { title: 'Missions', items: [item('Added graphical options for playing in 4K/60FPS on current gen.')] }
  // Feed 6b8dad8: Wildlands' sign-off read its social links as text.
  const outro = { title: 'See you again in Wildlands, Ghosts!', items: [item('Join our Discord to find teammates and get engaged!: (https://x.com/GhostRecon)\\: (https://discord.com/invite/ghostrecon)')] }
  add([fixes, outro])
  assert.equal(add([fixes]).revised, true)
  assert.deepEqual(store.getRelease(db, 'gw@post-2026-08-06')!.notes.map((n) => n.title), ['Missions'])
  // A shorter re-read that loses a real item (a page that failed half way) does not replace the notes.
  add([{ title: 'Missions', items: [item('Added graphical options for playing in 4K/60FPS on current gen.'), item('Added the ability to choose the number of AI teammates in your squad.')] }, outro])
  assert.equal(add([fixes]).revised, false)
  // The real shape: the sign-off and its links glued onto the last item, which the re-read gives back on its own.
  const last = 'Twitch Drops and platform exclusive items will all be available for free to all players at a later date.'
  store.upsertRelease(db, { gameId: 'gw', versionKey: 'post-2026-08-07', displayName: 'Glued', kind: 'patch', kindBasis: 'inferred', announcedAt: '2026-08-07T00:00:00Z', notes: [{ title: 'Items', items: [item(last + ': See you again in Wildlands, Ghosts!: (https://x.com/GhostRecon)')] }], sourceId: 'gw-ubisoft-news' })
  assert.equal(store.upsertRelease(db, { gameId: 'gw', versionKey: 'post-2026-08-07', displayName: 'Glued', kind: 'patch', kindBasis: 'inferred', announcedAt: '2026-08-07T00:00:00Z', notes: [{ title: 'Items', items: [item(last)] }], sourceId: 'gw-ubisoft-news' }).revised, true)
})

// V-3: feed 38079626 had 8,158 note lines with a web address, a handle or a call to the studio's channels. Real lines.
test('no web address, handle credit or social call is shown in the notes; the change a line describes keeps its words (V-3)', () => {
  const gone = [
    'My Twitter: https://twitter.com/SuperSixStudios',
    '➡️ Changelog: https://kswh.link/warfare3',
    'Links: Official Website: https://lordsofthefallen.com/',
    'Summer by @falco_luna',
    '@nagurama_',
    'Join the discussion on (https://twitter.com/Rainbow6Game/), (https://www.instagram.com/rainbow6game/) and (https://www.tiktok.com/@rainbow6game).',
    'Encountering a bug? Report your experience with (https://www.ubisoft.com/en-us/game/rainbow-six/siege/bug-reporter).',
  ]
  for (const line of gone) assert.equal(cleanText(line), '', line)
  const social = [
    'Please fly as much as you can and share your opinion in discord: https://discord.com/invite/XSR5pKF',
    'Follow us on Reddit and @Battlefield to stay informed on the latest news, and @BattlefieldComm for the rollout of updates',
    'Keep an eye on our socials to get the codes, then show us how you make them your own!',
    'Remember to follow us on our official social channels for the latest updates and join our community discussions:',
  ]
  for (const line of social) assert.equal(isSocialLine(cleanText(line)), true, line)
  assert.equal(cleanText('-NVIDIA users: To alleviate some of these issues, please update to the newest driver, here: https://www.nvidia.com/en-us/drivers/details/272'), '-NVIDIA users: To alleviate some of these issues, please update to the newest driver')
  assert.equal(cleanText('New: The max Player count is now registered for the highscore-server ( https://unrailed.com/x )'), 'New: The max Player count is now registered for the highscore-server')
  // Kept as they are: a change that names a channel, a package name, a resolution.
  for (const line of ['Fixed a crash when linking your Discord account.', 'API: Released @minecraft/server version 2.11.0', 'Improved 4K@120FPS mode']) {
    assert.equal(cleanText(line), line)
    assert.equal(isSocialLine(line), false, line)
  }
  // A call is dropped a sentence at a time, so the news beside it stays (Dreamlight Valley, 16 Nov; Astroneer 0.9.0).
  assert.equal(withoutSocialCalls("Important Note: We're aware of an issue in this update that might impact Nintendo Switch players. Our team is already working on a fix, please stay tuned to our social channels for updates."), "Important Note: We're aware of an issue in this update that might impact Nintendo Switch players. Our team is already working on a fix.")
  assert.equal(withoutSocialCalls('Harvestables now appear on Radiated and Arid! Please visit the forums, or other social channels, and let us know what you think!'), 'Harvestables now appear on Radiated and Arid!')
  for (const line of [
    'If you are thinking of streaming One Military Camp in your Twitch channel, now you’ll find Twitch integration options in the Settings menu.',
    'Re-added Helicopter levels to the Heist map rotation (we see you discord!)',
    '● Players will now receive a notification encouraging them to join the regiment’s Discord upon enlisting with a regiment.',
  ]) assert.equal(withoutSocialCalls(line), line)
  assert.equal(cleanText('Replaced broken Twitch streaming authentication with a dedicated authentication service on www.riftbreaker.com'), 'Replaced broken Twitch streaming authentication with a dedicated authentication service.')
  assert.equal(cleanText('🔗 http://discord.gg/nba2k'), '')
  for (const line of ['X/Twitter: @KILLKNIGHTGame', '@Praeyforthegods on Twitter', '@donna_macaroni, @wandrew17286, @oooooo_li and more.']) assert.equal(cleanText(line), '', line)
  // Siege's sign-off as stored before the link went (Quinn, feed 78ea36f): the question goes with its call.
  assert.equal(withoutSocialCalls('Encountering a bug? Report your experience with Bug Reporter.'), '')
  assert.equal(withoutSocialCalls('Encountering a bug? Report your experience at R6Fix.'), '')
  assert.equal(withoutSocialCalls('Fixed a crash when opening the Bug Reporter from the pause menu.'), 'Fixed a crash when opening the Bug Reporter from the pause menu.')
  const notes = tagNotes([{ title: 'Changes', items: ['Fixed the lobby timer.', 'My Twitter: https://twitter.com/SuperSixStudios', 'Keep an eye on our socials to get the codes!'].map((text) => ({ text, ps5ProOnly: false, pcOnly: false, category: 'other' as const })) }])
  assert.deepEqual(notes.flatMap((n) => n.items.map((i) => i.text)), ['Fixed the lobby timer.'])
})

// Quinn on #788: only the pointer goes, a sentence at a time; a line goes whole only when no change is left. Real lines.
test('a line keeps every sentence that is not a pointer, and a change that names a channel is kept (V-3, Quinn on #788)', () => {
  const shown = (text: string) => tagNotes([{ title: 'C', items: [{ text, ps5ProOnly: false, pcOnly: false, category: 'other' as const }] }])[0]?.items[0]?.text ?? ''
  assert.equal(shown("We have re-designed and remade each class that is in the game from the ground up. All 19 of our classes have some refined and new unique talents that serve the new face of the game well, along with the synergies between talents. HS2.0 is going to see a shift from chance on hit passives, DOT builds and APS monsters to a more refined skill system, where active talents are the main focus and passive talents support that. For a more in depth look at some of the classes, take a look at our Devlog posts at https://panicartstudios.com/herosiege/?page=devlog!"), "We have re-designed and remade each class that is in the game from the ground up. All 19 of our classes have some refined and new unique talents that serve the new face of the game well, along with the synergies between talents. HS2.0 is going to see a shift from chance on hit passives, DOT builds and APS monsters to a more refined skill system, where active talents are the main focus and passive talents support that.")
  assert.equal(shown("There's a new *Referral* tab in the Profile page of the watch. You should *only use this page when we announce a referral event is going on!* Then you can refer players to Rec Room using your @username and earn rewards. Look out for the first event in the in game announcements or on our social channels: recroom.com/community"), "There's a new *Referral* tab in the Profile page of the watch. You should *only use this page when we announce a referral event is going on!* Then you can refer players to Rec Room using your @username and earn rewards. Look out for the first event in the in game announcements or on our social channels")
  assert.equal(shown("Missing Term for \"use connectors to link parts\" added, translated to german and simplified chinese (thanks @deee on discord), rest of languages orderered at loc agency(e.t.a. this week)"), "Missing Term for \"use connectors to link parts\" added, translated to german and simplified chinese, rest of languages orderered at loc agency(e.t.a. this week)")
  assert.equal(shown('New vehicle: Bruckell LeGran: https://www.youtube.com/watch?v=z8Ir9icop_M'), 'New vehicle: Bruckell LeGran')
  assert.equal(shown("A big thank you to everyone who reported these issues directly to us! Reports through our Discord support inbox or @ScrappyMail allow us to act on these issues much more effectively without spreading the method publicly. You’re helping keep the game fair and fun for everyone."), 'A big thank you to everyone who reported these issues directly to us! You’re helping keep the game fair and fun for everyone.')
  assert.equal(shown("We hope you enjoy these new customization options! Don’t hesitate to share your new Photo Mode shots online using #ACPhotoMode for a chance to be featured on our social media channels (@AssassinsCreed)."), 'We hope you enjoy these new customization options!')
  for (const line of [
    'For users who have Discord linked, you can also now invite Discord friends to play, or have Discord friends join you straight if you have open party enabled.',
    'We added a link to our Discord channel that is now available from the main menu screen to help players share their feedback.',
  ]) assert.equal(shown(line), line)
  // Trailmakers: a Markdown-escaped bracket before the address.
  assert.equal(shown('Added various quaternion operations such as normalize, addition, subtraction, multiply with scalar \\(https://discord.com/channels/296562030624899072/1441204155137130648/1441204155137130648)'), 'Added various quaternion operations such as normalize, addition, subtraction, multiply with scalar')
  assert.equal(shown('Enabled dynamic weather in multiplayer server configuration, see updates in https://www.assettocorsa.net/forum/server-configuration.54830/'), 'Enabled dynamic weather in multiplayer server configuration.')
})

test('ps5NamedAsCovered: only a note line that says PS5 is covered, with no later date anywhere', () => {
  assert.ok(ps5NamedAsCovered('Fixed a crash on PS5 when opening the map.'))
  assert.ok(ps5NamedAsCovered('PlayStation®5: The TV output no longer switches from 120 Hz to 60 Hz in the home menu.'))
  assert.ok(ps5NamedAsCovered('Fixed audio drops by increasing audio streaming memory on PC, PlayStation 5, and Xbox Series X|S.'))
  assert.ok(!ps5NamedAsCovered('Starting today It Takes Two supports cross-play between PC, Xbox Series X|S, PlayStation 5 and Nintendo Switch 2.'))
  assert.ok(!ps5NamedAsCovered('Cross-play between PC, PS5 and Xbox'))
  assert.ok(!ps5NamedAsCovered('Fixed a crash on PC.\nFixed a freeze on PS5 when joining co-op.\nThe PS5 version is coming soon after certification.'))
  assert.ok(!ps5NamedAsCovered('Fixed a crash on PC and Xbox.\nFixed a PS5 crash that ships later today.'))
  assert.ok(!ps5NamedAsCovered('Fixed a crash on PC and Xbox Series X.\nFixed a freeze on PS5.\nStatus: PC and Xbox only for now, console versions to follow shortly.'))
  assert.ok(!ps5NamedAsCovered('We are aware of an issue on PS5 and are working on a fix.'))
  assert.ok(!ps5NamedAsCovered('Fixed a crash on PC when using a PS5 DualSense controller.'))
  assert.ok(!ps5NamedAsCovered('Blue Prince 1.7.3 is live on Steam. Xbox, PlayStation and Nintendo Switch 2 players soon.'))
})

test('ps5SizeOf for a PC post: a size not written next to PS5 is the PC download, never PS5', () => {
  assert.equal(ps5SizeOf('Download size: 6GB. Fixed a crash on PS5.', true), null)
  assert.equal(ps5SizeOf('Download size: 6GB. Fixed a crash on PS5.'), 6e9)
  assert.equal(ps5SizeOf('PS5: 2.5 GB. PC: 6GB.', true), 2.5e9)
  assert.equal(ps5SizeOf('PlayStation®5: 2.28 GB', true), 2.28e9)
  assert.equal(ps5SizeOf('Fixed on PS5 (update is 6GB)', true), null)
})

test('ps5SizeOf: a storage figure next to PS5 is not a download size', () => {
  assert.equal(ps5SizeOf('Added: Workshop enabled for PS5 (25GB of storage allocated for mods).', true), null)
  assert.equal(ps5SizeOf('PS5 – 5 GB', true), 5e9)
})

test('data-hades-balatro: "Patch N - Hotfix M" is its own hotfix, not Patch N again', () => {
  assert.deepEqual(nameRelease('Post-Launch Patch 2 - Hotfix 5', '2026-07-28T00:00:00Z'), { displayName: 'Patch 2 Hotfix 5', versionKey: '2-hotfix-5', studioKind: 'hotfix' })
  assert.equal(nameRelease('Update 1.3: Hotfix #2', '2026-07-28T00:00:00Z').versionKey, '1.3-hotfix-2')
  assert.equal(nameRelease('Post-Launch Patch 2', '2026-04-14T00:00:00Z').versionKey, '2')
  assert.equal(nameRelease('Hotfix 1.1.2', '2026-04-14T00:00:00Z').versionKey, '1.1.2')
})

import { itemCategoryOf as liveCheckCategoryOf } from '../src/ingest/notes.ts'
test('live check 16 Dec: a bullet mark or a short label before the verb keeps the line kind', () => {
  assert.equal(liveCheckCategoryOf('· Dream Dives: Fixed Wells of Charon no longer appearing', 'other'), 'fixed')
  assert.equal(liveCheckCategoryOf('Pebble Beach: Fix for incorrect color on some tournament structures', 'other'), 'fixed')
  assert.equal(liveCheckCategoryOf('PS5: Added a new photo mode filter', 'other'), 'new')
  assert.equal(liveCheckCategoryOf('Map editor: the map now loads faster', 'other'), 'other')
  // Quinn's cases: the verb is the label, so the plain line decides.
  assert.equal(liveCheckCategoryOf('Fixed: crash on startup', 'other'), 'fixed')
  assert.equal(liveCheckCategoryOf('New: photo mode filters', 'other'), 'new')
  assert.equal(liveCheckCategoryOf('Added: a harbour map', 'other'), 'new')
  assert.equal(liveCheckCategoryOf('Increased Damage: 10 => 14', 'other'), 'balance')
  assert.equal(liveCheckCategoryOf('Fix: Added a missing door', 'other'), 'fixed')
})
