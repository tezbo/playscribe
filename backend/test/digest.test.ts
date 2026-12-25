import assert from 'node:assert/strict'
import { test } from 'node:test'
import { digestOf, handWrittenHeadlines, isVersionEcho, quotedLinesOf as headlinesOf } from '../src/digest.ts'
import { extractNotes, tagNotes } from '../src/ingest/notes.ts'

const digest = (body: string) => digestOf(tagNotes(extractNotes(body)))

test('digest (roadmap 6): counts by kind, PC-only lines left out, PS5-named lines counted', () => {
  const d = digest('[h3]New Features[/h3][list][*]Added photo mode[*]Added a new boss[/list][h3]Bug Fixes[/h3][list][*]Fixed a crash on PS5[*]Fixed HDR[*]Fixed Steam Deck suspend[/list][h3]Balance[/h3][list][*]Reduced boss health[/list]')
  assert.deepEqual([d.new, d.fixed, d.balance, d.other], [2, 2, 1, 0])
  assert.equal(d.ps5, 1)
})

test('digest: top new lines only when headings are clean', () => {
  const clean = digest('[h3]New Features[/h3][list][*]Added photo mode[*]Added a new boss[*]Added co-op[*]Added a map[/list]')
  assert.deepEqual(clean.topNew, ['Added photo mode', 'Added a new boss', 'Added co-op'])
  // Generic heading: the lines are guessed from their first word, so counts only.
  const generic = digest('[list][*]Added photo mode[*]Fixed a crash[/list]')
  assert.equal(generic.new, 1)
  assert.equal(generic.topNew, undefined)
  // Long lines are not shown.
  assert.equal(digest(`[h3]New[/h3][list][*]${'Added a very long description '.repeat(6)}[/list]`).topNew, undefined)
})

test('digest: empty notes are all zero', () => {
  assert.deepEqual(digestOf([]), { new: 0, fixed: 0, balance: 0, other: 0, ps5: 0 })
})

// data-notes-coverage-all-games: the Feed sent no headline, so the app showed "Fixes and tuning" for every update with notes.
test('headlinesOf: quotes the most significant official item, never a greeting; the title subtitle comes first; nothing fits means none', async () => {
  const { quotedLinesOf: headlinesOf, titleSubtitle } = await import('../src/digest.ts')
  const item = (text: string, category: 'new' | 'fixed' | 'balance' | 'other', pcOnly = false) => ({ text, category, pcOnly, ps5ProOnly: false })
  const out = headlinesOf([
    { title: 'Changes', items: [item('Hello everyone, thanks for playing this update!', 'other'), item('Fixed a crash when opening the map', 'fixed'), item('Added Idus Knight and Heavy Knight as new starting classes', 'new'), item('Added a PC-only DLSS toggle for the menu', 'new', true)] },
  ])
  assert.equal(out.headline, 'Added Idus Knight and Heavy Knight as new starting classes')
  // bug-097: key changes never repeat the line the headline quotes.
  assert.deepEqual(out.keyChanges, ['Fixed a crash when opening the map'])
  const shop = headlinesOf([{ title: 'Changes', items: [item('- Lady Loki - Envious Emerald Bundle', 'new'), item('\u2022 Added a new ranked mode for solo players', 'new')] }])
  assert.equal(shop.headline, 'Added a new ranked mode for solo players')
  assert.equal(titleSubtitle('Update 7.2: The Decimation'), 'The Decimation')
  assert.equal(titleSubtitle('Update 1.4'), null)
  assert.equal(headlinesOf([{ title: 'Changes', items: [item('Hi all', 'other')] }], 'Patch 2').headline, undefined)
  assert.equal(headlinesOf([{ title: 'Changes', items: [item('Fixed a crash when opening the map during the second chapter and the long chase that follows it in the old town', 'fixed')] }]).headline?.endsWith('…'), true)
})

test('headlinesOf drops a trailing tracker id from the headline and key changes', () => {
  const notes = [{ title: 'Fixes', items: [{ text: 'Fixed an issue that caused a black background in the menu (MCPE-240020)', category: 'fixed' as const }] }]
  const r = headlinesOf(notes as never, '')
  assert.equal(r.headline, 'Fixed an issue that caused a black background in the menu')
  assert.equal(r.keyChanges, undefined)
})

// bug-097: the same note line showed twice, as the headline and again as the first key change, or twice in a row in a group.
test('bug-097: the headline never repeats as a key change; a subtitle headline keeps every key change', () => {
  const it = (text: string, category: 'new' | 'fixed' | 'other' = 'fixed') => ({ text, category, pcOnly: false, ps5ProOnly: false })
  const notes = [{ title: 'Fixes', items: [it('Fixed a crash when loading a world'), it('Fixed the map not opening'), it('Fixed villagers getting stuck in doors'), it('Fixed a sound bug with rain'), it('Fixed creepers despawning early')] }]
  const plain = headlinesOf(notes, 'Update 1.21.50')
  assert.ok(plain.keyChanges && !plain.keyChanges.includes(plain.headline!), 'headline repeated in keyChanges')
  assert.equal(new Set(plain.keyChanges).size, plain.keyChanges!.length)
  assert.equal(plain.keyChanges!.length, 3)
  const named = headlinesOf(notes, 'Update 7.2: The Decimation')
  assert.equal(named.headline, 'The Decimation')
  assert.equal(named.keyChanges![0], 'Fixed a crash when loading a world')
})

test('bug-097: back-to-back identical lines in a group collapse to one; short repeats and repeats with a line between stay', async () => {
  const { withoutAdjacentRepeats } = await import('../src/ingest/notes.ts')
  const t = (...xs: string[]) => withoutAdjacentRepeats(xs.map((text) => ({ text }))).map((i) => i.text)
  assert.deepEqual(t('Fixed a crash on load', 'Fixed a crash on load ', 'Fixed rain'), ['Fixed a crash on load', 'Fixed rain'])
  assert.deepEqual(t('Fixed a crash on load', 'Fixed rain', 'Fixed a crash on load'), ['Fixed a crash on load', 'Fixed rain', 'Fixed a crash on load'])
  assert.deepEqual(t('Yes', 'Yes'), ['Yes', 'Yes'])
  assert.deepEqual(t('Can use Drizzle Water.', 'Can use  Drizzle Water'), ['Can use Drizzle Water.'])
  const { mergeSameTitledGroups } = await import('../src/ingest/notes.ts')
  const it = (text: string) => ({ text, ps5ProOnly: false, pcOnly: false, category: 'fixed' as const })
  const merged = mergeSameTitledGroups([{ title: 'Fixed', items: [it('Fix more double doors having gaps')] }, { title: 'Fixed', items: [it('Fix more double doors having gaps'), it('Fix rain')] }])
  assert.deepEqual(merged.notes[0]!.items.map((i) => i.text), ['Fix more double doors having gaps', 'Fix rain'])
  const stop = headlinesOf([{ title: 'Changes', items: [it('Improved gameplay feel of all attacks.'), it('Improved gameplay feel of all attacks'), it('Improved gameplay feel of all attacks;'), it('Fix rain falling indoors')] }], 'Update 9')
  assert.deepEqual([stop.headline, stop.keyChanges], ['Improved gameplay feel of all attacks', ['Fix rain falling indoors']])
  const tagged = tagNotes(extractNotes('[h3]Fixes[/h3][list][*]Fixed a crash when loading a world[*]Fixed a crash when loading a world[*]Fixed rain[/list]'))
  const lines = tagged.flatMap((s) => s.items.map((i) => i.text))
  assert.equal(lines.filter((l) => l === 'Fixed a crash when loading a world').length, 1)
})

test('creator and modder groups fold into one last group, with a log, and never lead a headline', async () => {
  const { foldCreatorGroups, isCreatorGroup, CREATOR_GROUP } = await import('../src/ingest/creator-groups.ts')
  const it = (text: string) => ({ text, ps5ProOnly: false, pcOnly: false, category: 'other' as const })
  const notes = [
    { title: 'API', items: [it('Added the isSneaking property to Player')] },
    { title: 'Blocks', items: [it('Added the straw bed and the cushion block')] },
    { title: '◆ MODDING ◆', items: [it('Mod folders now load from the shared path')] },
    { title: 'AI Goals', items: [it('minecraft:behavior.sneak now has a priority field')] },
  ]
  const { notes: out, folded } = foldCreatorGroups(notes)
  assert.deepEqual(out.map((s) => s.title), ['Blocks', CREATOR_GROUP])
  assert.deepEqual(folded, ['API', 'MODDING', 'AI Goals'])
  assert.equal(out[1]!.items[0]!.text, 'API: Added the isSneaking property to Player')
  assert.equal(out[1]!.items.length, 3)
  assert.equal(headlinesOf(out, '').headline, 'Added the straw bed and the cushion block')
  for (const t of ['General', 'Technical', 'Developer note', 'Stability and Performance', 'Mobs', 'Items']) assert.equal(isCreatorGroup(t), false, t)
  assert.equal(foldCreatorGroups([{ title: 'Blocks', items: [it('Added the straw bed block')] }]).folded.length, 0)
})

test('mods and packs stay visible groups: they are for players', async () => {
  const { isCreatorGroup } = await import('../src/ingest/creator-groups.ts')
  for (const t of ['Mods', 'Resource packs', 'Behaviour packs', 'Behavior Packs']) assert.equal(isCreatorGroup(t), false, t)
})

test('same-titled groups merge wherever they sit; the first keeps its title and place (bug-098: Minecraft 26.60 Gameplay twice)', async () => {
  const { mergeSameTitledGroups } = await import('../src/ingest/notes.ts')
  const it = (text: string) => ({ text, ps5ProOnly: false, pcOnly: false, category: 'other' as const })
  const { notes, merged } = mergeSameTitledGroups([
    { title: 'Changes', items: [it('One')] },
    { title: 'changes:', items: [it('Two')] },
    { title: 'Fixes', items: [it('Three')] },
    { title: 'Changes', items: [it('Four')] },
    { title: '', items: [it('Five')] },
    { title: '', items: [it('Six')] },
  ])
  assert.deepEqual(notes.map((s) => [s.title, s.items.map((i) => i.text)]), [['Changes', ['One', 'Two', 'Four']], ['Fixes', ['Three']], ['', ['Five']], ['', ['Six']]])
  assert.deepEqual(merged, ['Changes', 'Changes'])
})

test('developer-only group names fold into the creators group: code identifiers for every game, Minecraft\'s technical names for Minecraft only (bug-098)', async () => {
  const { isCreatorGroup } = await import('../src/ingest/creator-groups.ts')
  for (const t of ['WidgetComponentGizmo', 'WorldSoundOptions', 'minecraft:use_modifiers', '.mcstructure Files']) assert.equal(isCreatorGroup(t), true, t)
  for (const t of ['Commands', 'Logging', 'Editor', 'Debugger', 'Dedicated Server', 'SoundInstance']) { assert.equal(isCreatorGroup(t, 'minecraft'), true, t); assert.equal(isCreatorGroup(t, 'some-other-game'), false, t) }
  // Words players use, and brand names written in CamelCase with two humps, stay.
  for (const t of ['Realms Hub', 'Gameplay', 'Character Creator', 'DualSense', 'GeForce', 'DirectX', 'Stability and Performance']) assert.equal(isCreatorGroup(t, 'minecraft'), false, t)
})

// bug-102: FC 27 Update 1.3.0 led with "Added the wage column to the Contract Renewal tab" while its gameplay changes sat lower down.
test('bug-102: an interface line never leads while a gameplay line fits; post blurbs, labels, footnotes and sizes never lead or list', () => {
  const it = (text: string, category: 'new' | 'fixed' | 'balance' | 'other' = 'other') => ({ text, category, pcOnly: false, ps5ProOnly: false })
  const fc = headlinesOf([
    { title: 'Made the following changes', items: [it('Shorter players are not able to bump much taller opponents off the ball'), it('Adjusted left-stick dribbling responsiveness for taller players', 'balance')] },
    { title: 'Made the following changes', items: [it('Added the wage column to the Contract Renewal tab under Active Negotiations', 'new')] },
  ], 'Update 1.3.0')
  assert.equal(fc.headline, 'Adjusted left-stick dribbling responsiveness for taller players')
  assert.ok(!fc.keyChanges?.[0]?.includes('wage column'), 'the interface line comes after every gameplay line')
  // Only interface lines: one still leads, never none.
  assert.equal(headlinesOf([{ title: 'Changes', items: [it('Added the wage column to the Contract Renewal tab', 'new')] }], 'Update 1.3.1').headline, 'Added the wage column to the Contract Renewal tab')
  const blurb = headlinesOf([{ title: 'Changes', items: [
    it('EA SPORTS FC 27 version 1.2.1 is now live and includes the updates below'), it('General, Audio, and Visual'),
    it('Want to provide us direct feedback about EA SPORTS FC 27?'), it('²Addressed with the help of player feedback or notification'),
    it('Xbox Series X|S: 11.25 GB'), it('Here are your top 3!'), it('A huge thank you to everyone around the world who voted in the poll'), it('Did your favorite Pal make the top spots? You can check out the full list'),
    it('Added the beta onNeighborChanged event for custom block components', 'new'), it('That’s all for this one - thank you for playing!'), it('Addressed various stability issues that could have occurred', 'fixed'),
  ] }], 'Update 1.2.1')
  assert.deepEqual([blurb.headline, blurb.keyChanges], ['Addressed various stability issues that could have occurred', ['Added the beta onNeighborChanged event for custom block components']])
})

// Symbol-only headings ("________" in PUBG notes, an emoji in Brain Show) are dividers: no group of their own.
test('a heading of symbols only does not make a group, when read or when stored earlier', async () => {
  const { mergeSameTitledGroups } = await import('../src/ingest/notes.ts')
  const it = (text: string) => ({ text, ps5ProOnly: false, pcOnly: false, category: 'fixed' as const })
  const sections = extractNotes('<h3>Bug fixes</h3><ul><li>Fixed a crash.</li></ul><h3>________</h3><ul><li>Fixed a hang.</li></ul><h3>🎮</h3><ul><li>Fixed a stall.</li></ul>')
  assert.deepEqual(sections.map((x) => [x.title, x.items.length]), [['Bug fixes', 3]])
  const stored = mergeSameTitledGroups([{ title: 'Bug fixes', items: [it('Fixed a crash.')] }, { title: '________', items: [it('Fixed a hang.')] }, { title: '🎮', items: [it('Fixed a stall.')] }])
  assert.deepEqual(stored.notes.map((x) => [x.title, x.items.length]), [['Bug fixes', 3]])
  assert.deepEqual(mergeSameTitledGroups([{ title: '___', items: [it('Fixed a hang.')] }]).notes.map((x) => x.title), ['Changes'])
})

test('bug-116: a group of trophies or achievements never leads or lists (Valhalla 1.8.0 led with "Ivaldi\'s Heir: Fully upgrade a Divine Gear")', async () => {
  const { quotedLinesOf: headlinesOf } = await import('../src/digest.ts')
  const item = (text: string, category: string = 'new') => ({ text, category, pcOnly: false, ps5ProOnly: false })
  const notes = [
    { title: 'New Achievements', items: [item("Ivaldi's Heir: Fully upgrade a Divine Gear"), item('Circle of Renewal: Complete a New Game+ run')] },
    { title: 'New Game+', items: [item('You can now start a new Viking quest with your gear, skills and Rune Forge upgrades intact')] },
  ]
  const h = headlinesOf(notes as never, '')
  assert.equal(h.headline, 'You can now start a new Viking quest with your gear, skills and Rune Forge upgrades intact')
  assert.ok(![h.headline, ...(h.keyChanges ?? [])].some((t) => /Ivaldi|Circle of Renewal/.test(t ?? '')))
  // A fix to an achievement is still a fix: only a group whose title says trophies is skipped.
  const fix = headlinesOf([{ title: 'Fixed', items: [item('Fixed the Reflective Revenge trophy not unlocking on PS5', 'fixed')] }] as never, '')
  assert.match(fix.headline ?? '', /Reflective Revenge trophy/)
})

test('bug-116 follow-up: a group of achievement fixes, a car-class trophy and a store item are not a checklist and keep their place', async () => {
  const { quotedLinesOf: headlinesOf } = await import('../src/digest.ts')
  const item = (text: string) => ({ text, category: 'fixed', pcOnly: false, ps5ProOnly: false })
  for (const title of ['Achievement Fixes', '964 Trophy', 'MX-5 Trophy', 'Trophy Lodge UI']) {
    const h = headlinesOf([{ title, items: [item('Fixed the finish line check so a lap counts once on every track')] }] as never, '')
    assert.match(h.headline ?? '', /finish line/, title)
  }
  for (const title of ['Achievements', 'New Achievements', 'Trophies & Achievements', '🏆 Steam Achievements']) {
    const h = headlinesOf([{ title, items: [item('Ivaldi\u2019s Heir: Fully upgrade a Divine Gear to the top level')] }] as never, '')
    assert.equal(h.headline, undefined, title)
  }
})

test('bug-144: a launch banner never leads or lists; a long real fix leads by its first sentence only when nothing shorter fits', () => {
  const item = (text: string, category: 'fixed' | 'new' | 'other' = 'other') => ({ text, category, ps5ProOnly: false, pcOnly: false })
  const banner = headlinesOf([{ title: 'Changes', items: [item('Blue Prince is Out Now'), item('Aliens: Fireteam Elite is available on Steam, PS4, PS5, Xbox One and Xbox Series X|S.'), item('Our latest Hotfix 1.1.2 is now live!'), item('Fixed an issue that stopped the cursor showing in the main menu', 'fixed')] }])
  assert.equal(banner.headline, 'Fixed an issue that stopped the cursor showing in the main menu')
  assert.equal((banner.keyChanges ?? []).length, 0)
  // Real lines that end like a banner stay (Quinn, #990): a new feature, a fix with a clause, a line that opens with a change verb.
  assert.equal(headlinesOf([{ title: 'New', items: [item('Window mode is now available', 'new')] }]).headline, 'Window mode is now available')
  assert.equal(headlinesOf([{ title: 'Fixes', items: [item('Fix crash on startup when no audio devices are available', 'fixed')] }]).headline, 'Fix crash on startup when no audio devices are available')
  assert.equal(headlinesOf([{ title: 'Changes', items: [item('Added a new photo mode, which is now available from the pause menu')] }]).headline, 'Added a new photo mode, which is now available from the pause menu')
  // A real change that says "now available" is not a banner.
  assert.equal(headlinesOf([{ title: 'New', items: [item('Obsidian Mirror DLC now available with three new maps and a boss')] }]).headline, 'Obsidian Mirror DLC now available with three new maps and a boss')
  const long = 'Fixed a softlock that could occur while unlocking the first door of the day if a player clicked the USE KEY button too quickly after hovering over the SPECIAL KEY button immediately after clicking on a door. Due to the frame precise nature of this issue, this bug effectively only ever occurred in speedrunning contexts.'
  assert.equal(headlinesOf([{ title: 'Changelog', items: [item(long, 'fixed')] }]).headline, 'Fixed a softlock that could occur while unlocking the first door of the day if a player clicked the USE KEY button too quickly after hovering over the SPECIAL KEY button immediately after clicking on a door.'.slice(0, 100).replace(/\s+\S*$/, '…'))
  const both = headlinesOf([{ title: 'Changelog', items: [item(long, 'fixed'), item('Fixed a crash when opening the map on a new save', 'fixed')] }])
  assert.equal(both.headline, 'Fixed a crash when opening the map on a new save')
})

test('bug-176: a named new-feature section whose lines cannot lead stands in as the headline, ahead of tuning figures', () => {
  const item = (text: string, category = 'new') => ({ text, category, ps5ProOnly: false, pcOnly: false }) as never
  const para = 'We know this has been a request for ages, and we appreciate your patience. You can now start your Viking quest all over again after completing the main story of the game. ' + 'x'.repeat(80)
  const sections = [
    { title: 'Changes', items: [item('Hello everyone,', 'other')] },
    { title: 'New Game+', items: [item(para), item('IMPORTANT NOTE: New Game+ will only appear on the main menu after you save a completed game.')] },
    { title: 'Atgeir', items: [item('Now has up to x0.6 animation speed when speed stat is 53.5 or lower'), item('Now has x1 animation speed when speed stat is 76.4')] },
  ]
  assert.equal(headlinesOf(sections, 'Update 1.8.0').headline, 'New Game+')
  // A generic title names nothing: the tuning line is not the only thing left, so the first usable line leads as before.
  const generic = [{ title: 'New features', items: [item('We know this has been a request for ages, and we appreciate your patience, so here it is in a very long line indeed ok.'.repeat(3))] }, sections[2]!]
  assert.notEqual(headlinesOf(generic, 'Update 1.8.0').headline, 'New features')
  // A section with a good short line keeps it: the title never replaces a usable new line.
  const good = [{ title: 'New Game+', items: [item('Added New Game+ for every completed save.')] }]
  assert.equal(headlinesOf(good, 'Update 1.8.0').headline, 'Added New Game+ for every completed save')
  // Tuning demotion is only for figures: a plain new line with no figure still beats a fix.
  assert.equal(headlinesOf([{ title: 'Changes', items: [item('Added a Hard difficulty mode for all players.', 'new'), item('Fixed a crash on the map screen at launch.', 'fixed')] }], 'Update 1.8.0').headline, 'Added a Hard difficulty mode for all players')
})

// bug-215 (Jun, beta 4 and 8): a headline is only the post's own summary (the subtitle in its title); list lines are key changes, never a headline.
import { headlinesOf as publishedHeadlines, cutAtWord } from '../src/digest.ts'
import { stripListMark } from '../src/ingest/notes.ts'
const sec = (title: string, ...lines: string[]) => ({ title, items: lines.map((text) => ({ text, ps5ProOnly: false, pcOnly: false, category: 'fixed' as const })) })

test('bug-215: a post with no subtitle gets no quoted line as a headline (a count line instead), and its lines are the key changes from the first', () => {
  const r = publishedHeadlines([sec('Patch Notes', 'Fixed health scaling on Dreadclaw when fought with the weakest needle', 'Fixed rare chance of getting stuck in the arena right-side wall')], 'Patch 1.1.33502')
  assert.equal(r.headline, '2 fixes')
  assert.equal(r.keyChanges?.[0], 'Fixed health scaling on Dreadclaw when fought with the weakest needle')
  assert.equal(r.keyChanges?.length, 2)
})

test('bug-215: a title subtitle is still the headline, and the key changes do not repeat it', () => {
  const r = publishedHeadlines([sec('Changes', 'Fixed health scaling on Dreadclaw when fought with the weakest needle')], 'Update 7.2: The Decimation')
  assert.equal(r.headline, 'The Decimation')
  assert.equal(r.keyChanges?.[0], 'Fixed health scaling on Dreadclaw when fought with the weakest needle')
})

test('bug-215: leading list marks go, a figure or a sign that belongs to the line stays', () => {
  for (const [from, to] of [['· Fixed a crash on load', 'Fixed a crash on load'], ['• Added a bench', 'Added a bench'], ['- Reduced fall damage', 'Reduced fall damage'], ['*  Added a map', 'Added a map'], ['-10% damage taken', '-10% damage taken'], ['+10 health', '+10 health'], ['Fixed a crash', 'Fixed a crash']]) assert.equal(stripListMark(from!), to)
})

test('bug-215: a cut headline never ends inside a bracket', () => {
  const t = 'Added the Daedalus Hammer (Daedalus - Hammer of the Underworld) to the arsenal for every weapon aspect in the game'
  const c = cutAtWord(t, 40)
  assert.ok(!/[(\[][^)\]]*…$/.test(c), c)
  assert.ok(c.endsWith('…'))
  assert.equal(cutAtWord('Added a bench (beside the lake) at last', 80), 'Added a bench (beside the lake) at last')
})

test('bug-215: the count line follows Ezra\'s wording (kinds in order, "and" before the last, other alone is changes, never a zero)', async () => {
  const { countLine } = await import('../src/digest.ts')
  assert.equal(countLine({ new: 3, balance: 2, fixed: 9, other: 0 }), '3 new things, 2 balance changes and 9 fixes')
  assert.equal(countLine({ new: 3, balance: 0, fixed: 14, other: 0 }), '3 new things and 14 fixes')
  assert.equal(countLine({ new: 0, balance: 0, fixed: 14, other: 0 }), '14 fixes')
  assert.equal(countLine({ new: 1, balance: 1, fixed: 1, other: 1 }), '1 new thing, 1 balance change, 1 fix and 1 other change')
  assert.equal(countLine({ new: 0, balance: 0, fixed: 2, other: 5 }), '2 fixes and 5 other changes')
  assert.equal(countLine({ new: 0, balance: 0, fixed: 0, other: 6 }), '6 changes')
  assert.equal(countLine({ new: 0, balance: 0, fixed: 0, other: 1 }), '1 change')
  assert.equal(countLine({ new: 0, balance: 0, fixed: 0, other: 0 }), undefined)
})

test('bug-215: no subtitle gives the count line as the headline; a subtitle wins; PC-only lines are not counted', () => {
  const item = (text: string, category: 'new' | 'fixed' | 'balance' | 'other', pcOnly = false) => ({ text, ps5ProOnly: false, pcOnly, category })
  const notes = [{ title: 'Changes', items: [item('Fixed health scaling on the boss fight in the arena', 'fixed'), item('Fixed a crash when opening the map twice in a row', 'fixed'), item('Added a bench beside the lake before the caravan', 'new'), item('Fixed a Mac cursor problem in the menu', 'fixed', true)] }]
  assert.equal(publishedHeadlines(notes, 'Patch 1.2').headline, '1 new thing and 2 fixes')
  assert.equal(publishedHeadlines(notes, 'Update 7.2: The Decimation').headline, 'The Decimation')
})

// data-persona-games-sweep-08: Wukong's two bundled rows carried "Version 1.0.21.23831" as a headline, which the feed left alone, so the app
// showed the update's own name as its second line instead of the count line.
test('isVersionEcho: a bundled headline that only repeats the version is not hand-written', () => {
  assert.equal(isVersionEcho('Version 1.0.21.23831'), true)
  assert.equal(isVersionEcho('Update 7.2'), true)
  assert.equal(isVersionEcho('Update 7.2: The Decimation'), false)
  assert.equal(isVersionEcho('A Jester’s visit: a new quest and fixes'), false)
  const kept = handWrittenHeadlines()
  assert.equal(kept.has('wukong@1.0.21.23831'), false)
  assert.equal(kept.has('kcd2@1.5.6'), true)
})
