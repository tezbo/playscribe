import { test } from 'node:test'
import assert from 'node:assert/strict'
import { isPassingMention, isAboutLongerName } from '../src/ingest/pipeline.ts'
import { oneStoryEach } from '../src/newsRank.ts'

// bug-314. Every headline here was live in the feed on 1 Jan 2027.
const OTHERS = ['Grand Theft Auto VI', 'GTA 6', 'Path of Exile 2', "Baldur's Gate 3", 'Marvel Rivals', 'Palworld', 'Cyberpunk 2077', 'The Witcher 3: Wild Hunt']
const game = (id: string, name: string) => ({ id, name })

test('bug-314: a headline that names the game and is about another one is not its news', () => {
  const away: [string, string, string][] = [
    ['silksong', 'Hollow Knight: Silksong', "Hollow Knight: Silksong actor's new soulslike is 3D partly because Team Cherry is so good at 2D"],
    ['elden-ring', 'Elden Ring', 'Forget Elden Ring, This Difficult Fashion Game Will Crush You'],
    ['stardew-valley', 'Stardew Valley', "Grave Seasons is Stardew Valley with a killer twist, and it's out in March"],
    ['stardew-valley', 'Stardew Valley', 'Palworld farming sim lets you romance and marry islanders Stardew Valley-style, Pocketpair reveals'],
    ['diablo-4', 'Diablo 4', 'Diablo 4’s Best Replacement Is Officially Out in 2 Weeks'],
    ['god-of-war-19560', 'God of War', 'God of War lead calls GTA 6 a "masterpiece that didn’t have to be"'],
    ['god-of-war-19560', 'God of War', 'God of War Laufey Trailer Reveals New Story and Gameplay Footage'],
    ['apex-legends', 'Apex Legends', 'Studio founded by former Apex Legends leaders is closing without releasing a game'],
    ['peak-349524', 'Peak', 'When GTA 5 Took On Zuckerberg and Hit Peak Satire'],
    ['control-103329', 'Control', "GTA 6's Out of Control Mods Have Pirates Feeling Smug"],
    ['wolverine', "Marvel's Wolverine", "The Razer Wolverine V4 Pro is the best thing I've tested in 2026"],
    ['subnautica-9254', 'Subnautica', 'Subnautica 2 is "deeply uncomfortable" on purpose, even if the horror comes naturally'],
    ['expedition-33', 'Clair Obscur: Expedition 33', "Actually, GTA 6 did beat Clair Obscur: Expedition 33's Game Awards record, just not in 1 night"],
    ['bg3', "Baldur's Gate 3", "YouTuber and comedian Ashens has 1,000 hours in Baldur's Gate 3 and reveals the worst retro game he's ever played"],
    ['arc-raiders', 'ARC Raiders', 'Atomic Heart: The Cube is an extraction shooter RPG where Arc Raiders meets Stellar Blade'],
    ['arc-raiders', 'ARC Raiders', 'Destiny Meets ARC Raiders in Atomic Heart: The Cube, a PS5 Online RPG'],
    ['stardew-valley', 'Stardew Valley', "Stardew Valley Meets Night in the Woods in One of 2026's Scariest New Games"],
    ['stardew-valley', 'Stardew Valley', 'Dungeons & Dragons Meets Stardew Valley In Brand-New Fantasy RPG'],
    ['overwatch', 'Overwatch', "Capcom Is Officially Killing Its 'Jurassic World Meets Overwatch' Shooter"],
    ['stardew-valley', 'Stardew Valley', 'Indie dev\'s new "cozy life sim RPG for animal lovers" is perfect amid wait for Stardew Valley 1.7'],
    ['palworld', 'Palworld', 'Palworld lead says Crimson Desert is "like Red Dead Redemption 2 on steroids"'],
  ]
  for (const [id, name, title] of away) assert.equal(isPassingMention(game(id, name), title, OTHERS), true, title)
  assert.equal(isAboutLongerName(game('path-of-exile', 'Path of Exile'), "Path of Exile 2's 1.0 patch notes are 36,000 words long", [' path of exile ', ' path of exile 2 ']), true)
})

test('bug-314: a story with the game as its subject stays, other names or not', () => {
  const stay: [string, string, string][] = [
    ['silksong', 'Hollow Knight: Silksong', 'Team Cherry delivers for the holidays: A new Silksong expansion is coming next year'],
    ['silksong', 'Hollow Knight: Silksong', 'How to defeat Plasmidia in Hollow Knight Silksong'],
    ['fortnite', 'Fortnite', "Fortnite Reveals Final Fantasy 7 Remake Collab at The Game Awards"],
    ['fortnite', 'Fortnite', 'Final Fantasy 7 Is Coming Sooner Than We Anticipated … To Fortnite'],
    ['overwatch', 'Overwatch', "Stellar Blade's Eve and Friends Infiltrate Overwatch in All-New Crossover"],
    ['overwatch', 'Overwatch', 'Ex-Overwatch 2 Lead: Blizzard Execs Pushing Overwatch 2’s Reveal Were Wrong'],
    ['gta-vi', 'Grand Theft Auto VI', 'YouTuber Travels to Real Key Lento and Meets GTA 6 NPCs While Touring Iconic Locations'],
    ['dead-by-daylight', 'Dead by Daylight', 'Nier Automata fans slowly lower their pitchforks as Dead by Daylight fixes its terrible 2B model'],
    ['007-first-light', '007 First Light', "Doja Cat Isn't in GTA 6, But Has Joined 007 First Light for a New Mission"],
    ['witcher-3', 'The Witcher 3: Wild Hunt', "'A Tired Parent Mode': The Witcher 3 Dev Explains the Point of Remaster's Accessibility Options"],
    ['palworld', 'Palworld', '"Palworld fans want so much more content that they just want a new game at this point," lead says'],
    ['it-takes-two', 'It Takes Two', 'It Takes Two Sequel Officially Announced at The Game Awards'],
    ['bg3', "Baldur's Gate 3", "Baldur's Gate 3 Officially Returns This Month With a New D&D Adventure"],
    // Quinn's lines on #1222: a crossover told as "meets", and a wait that is over, are the game's own news.
    ['dead-by-daylight', 'Dead by Daylight', 'Dead by Daylight Meets Stranger Things in New Chapter'],
    ['tekken-8', 'Tekken 8', 'Tekken 8 Meets Final Fantasy in Clive DLC'],
    ['helldivers-2', 'Helldivers 2', 'Helldivers 2 Meets Halo in New Warbond'],
    ['helldivers-2', 'Helldivers 2', 'Fortnite Meets Helldivers 2 in New Crossover'],
    ['helldivers-2', 'Helldivers 2', 'Helldivers 2 Meets Dune'],
    ['palworld', 'Palworld', 'The Wait for Palworld 1.0 Is Over'],
    ['silksong', 'Hollow Knight: Silksong', "The Wait for Silksong's DLC Is Over"],
    ['peak-349524', 'Peak', 'Peak Hits Its Peak: New Biome Out Now'],
  ]
  for (const [id, name, title] of stay) assert.equal(isPassingMention(game(id, name), title, OTHERS), false, title)
})

const at = (title: string, date: string, verification = 'reported') => ({ title, date: `2026-12-${date}:00Z`, verification })

test('bug-314: one announcement told in different words by two outlets shows once', () => {
  const cases: [string, ReturnType<typeof at>[], string][] = [
    ['Hollow Knight: Silksong', [
      at('Team Cherry delivers for the holidays: A new Silksong expansion is coming next year', '23T18:29'),
      at('Hollow Knight: Silksong’s 2nd Free Expansion, Steelslayer, Arrives Next Year', '23T15:19'),
      at('Hollow Knight: Silksong Closes out the Year with a New Free DLC Reveal', '23T12:11'),
    ], 'Hollow Knight: Silksong’s 2nd Free Expansion, Steelslayer, Arrives Next Year'],
    ['Astro Bot', [
      at('Astro Bot Joins PS Plus Catalog Along With Mass Effect: Legendary Edition and More in December', '09T17:42'),
      at('PlayStation Plus Game Catalog Adds GOTY Winner Astro Bot In December', '09T16:37'),
    ], 'Astro Bot Joins PS Plus Catalog Along With Mass Effect: Legendary Edition and More in December'],
    ['Street Fighter 6', [
      at('God Bless The Ring, Tifa Is Bringing Ehrgeiz Back In Street Fighter 6', '11T18:09'),
      at("Final Fantasy 7's Tifa Waterkicks Street Fighter 6 on 26th January", '11T03:20'),
      at('The third Year 4 character, Tifa, arrives on January 26, 2027!', '11T03:00', 'official'),
      at('Street Fighter 6 Shares First Look at Tifa and January 2027 Release Date', '11T01:10'),
    ], 'The third Year 4 character, Tifa, arrives on January 26, 2027!'],
    ['ARC Raiders', [at('Arc Raiders Gets Surprise Dropped on Xbox Game Pass', '03T17:45'), at('Arc Raiders Shadow-Drops on Xbox Game Pass', '03T16:07')], 'Arc Raiders Gets Surprise Dropped on Xbox Game Pass'],
  ]
  for (const [name, items, kept] of cases) assert.deepEqual(oneStoryEach(items, name).map((i) => i.title), [kept])
})

test('bug-314: different stories on one day, guides, and two official posts all stay', () => {
  const same = (name: string, items: ReturnType<typeof at>[]) => assert.equal(oneStoryEach(items, name).length, items.length)
  same('Hollow Knight: Silksong', [
    at('How to unlock all Islands in the Silksong Sea of Sorrow DLC', '15T12:00'),
    at('How to unlock fishing in Hollow Knight Silksong', '15T11:00'),
    at('Silksong patched after Sea of Sorrow DLC to make the screaming quieter and the fishing easier', '15T10:00'),
  ])
  same("Marvel's Wolverine", [
    at('Marvel’s Wolverine Officially Gets Huge Update That Overhauls Combat', '04T18:01'),
    at('Marvel’s Wolverine’s New Permadeath Mode Is A Particularly Cruel Joke', '04T16:54'),
  ])
  same('Fortnite', [at('Classic Peter Griffin Finally Comes to Fortnite', '21T12:00'), at('Fortnite Officially Announces Lord of the Rings Crossover with Epic Trailer', '21T10:00')])
  same('Warframe', [at('The Old Peace expansion trailer: out now', '11T12:00', 'official'), at('Devstream recap: next expansion revealed', '11T10:00', 'official')])
})
