// bug-332 step 1: links that lost their address, dates and version numbers were counted as changes (1.1% and 1.0% of the census).
import { test } from 'node:test'
import assert from 'node:assert/strict'
import { digestOf } from '../src/digest.ts'
import { isLinkLine, isStampLine, tagNotes } from '../src/ingest/notes.ts'
import type { NoteSection } from '../src/types.ts'

const sec = (title: string, ...lines: string[]): NoteSection => ({ title, items: lines.map((text) => ({ text, ps5ProOnly: false, pcOnly: false, category: 'other' as const })) })

test('bug-332: a line that only points somewhere is a link', () => {
  for (const t of ['YouTube', '🌐 Twitter (X)', 'Twitter - Facebook - Instagram - TikTok - Discord', 'G2G Instagram', 'Steam Community Discord Twitter TikTok', 'DiscordTikTokBlueSkyTwitterInstagramFacebook', 'Wolcen\'s Official Facebook Page',
    'See the new items here!', '▼Patch Notes HERE.', 'To learn more, read the full patch notes here.', 'Read the full patch notes on the Lodestone.', 'For a complete list of known issues in Rocket League, go here.', 'Check out the Bucklers Boot Camp for full details.',
    'Want to read through the patch notes, with our full list of changes and updates? Click here!', 'Need support? Visit support.palia.com', 'For detailed patch notes see the release notes.', 'Read the blogpost here: Respec Order 3.0', 'And remember to stay up to date with all the latest Citizen Sleeper news here:',
    'Full patch notes are below!', 'Follow HAWKED on Discord, TikTok, Reddit, Twitch, Twitter, Facebook.']) assert.ok(isLinkLine(t), t)
})

test('bug-332: a change, an instruction or a feature that names a site is not a link', () => {
  for (const t of ['Added Steam Deck Support', 'Discord Rich Presence', 'Twitch Drops', 'Steam', 'X', 'Improved Controller Support', 'Goodnight gamers x', 'Fixed the Discord button in the menu.', 'Discord Menu Option',
    'Go to your Steam installation folder and delete the steam.cfg file', 'You can check market prices of all goods by viewing the details of a trading post.', 'You can find Smash & Grab heists under their own tab/category in CrimeNet or at the bottom of the big heist list',
    'JOIN GAME shows mod.io level names instead of numbers', 'You can see the level at which the Temtem will evolve on its details page.', 'If your save has been lost or overwritten, read this thread.', 'See which of your Discord friends play VALORANT and jump into parties faster.',
    'Research Bonuses For New Nations has now released into testing. Learn all about it in the news here.', 'Discover new additions and tweaks to the Below Zero story', 'Watch Hood for 30 minutes on Twitch to get a Tooke and Robin skin.', 'The map now opens on the page you left.',
    'For more information about Wonder Rush, check out our dedicated article, and be sure to play before April 28.', 'Read more in our Overwatch 2 x Street Fighter 6 blog and KO the competition from May 20–June 2.',
    'Read our full article on BNET for even more details about this all-new update, coming free to all players April 12.', 'Patch notes for the last update have been corrected to show FALKOR as the correct cheat input (FALCOR was a typo).', 'Browse your Shillings, Gems and Favour activity, filter earnings and spending, and expand individual transactions for more details.']) assert.equal(isLinkLine(t), false, t)
})

test('bug-332: a line that is only a date, a time or a version number', () => {
  for (const t of ['📅 Tuesday 19th May', '1.4.1', 'Build Number: 10.0.137397', 'Xbox Series X|S: Ver. 1.1.19.12', 'Changelog - Update 1.0.8', 'Event Time: 4/21 - 5/18', 'Date: 4/21~6/29', 'Release Date: October 2th, 2026', 'PC: 1.280689', 'December 11 - Patch 1.14 PC', '6-28-24', 'Event Time: 2026-04-30 to 2026-05-24', 'April 2 to 16', '3:00 PM to 5:00 PM UTC', '2.0.0M - Patch',
    'Patch Notes Version 1.07.00', 'The current game version is 1.9.6.', 'The First Descendant Hotfix 1.0.6', 'Ver.2.0.1 releases December 4th, 2024.', 'Limited-Time Screening Period: April 2nd, 2026, 19 : 00 : 00 to April 16th, 2026, 03 : 00 : 00 (UTC)']) assert.ok(isStampLine(t), t)
  for (const t of ['5.56x45: 500 -> 300', '$11.99', 'x0.67', '4.68', '15', '-1162.593, 531.924, 5170.99', 'PlayStation 5', 'Damage 10/7', 'Cooldown: 1.5 to 2.0', 'Duration: 10 to 12 seconds', 'Time: 3.5s → 2.0s', 'Updated the engine to version 5.4.2', 'May',
    'Build time from 20 to 30', '5.3s', '12.5m', 'Drum Loading Time: 8.2 s', 'Reload Time: 2.9', 'From {3.0,6.0} to {4.0,9.0}', '{0.6,1.2} to {1.25,2.5}', '10 x 43.6', 'UV-Block Duration: 2.1s ⇒ 2.5s', '200-400 to 300-500.', '1.0-2.0 to 0.01.', '0 to 6-7.', '1.5x',
    'Reduced transfer time: from 2.2s to 1.5s', 'from 2.01+2.01 to 2.51+2.51', 'AMD Fidelity FX Super Resolution version 3.1']) assert.equal(isStampLine(t), false, t)
})

test('bug-332: links leave, dates stay as notes, and neither is counted', () => {
  const out = tagNotes([sec('Changes', 'Update 1.0.8', 'Fixed a crash in the arena.', 'Read the full patch notes here.'), sec('Follow us', 'Twitter', 'Discord')])
  assert.deepEqual(out.map((s) => [s.title, s.items.map((i) => [i.text, i.note === true])]), [['Changes', [['Update 1.0.8', true], ['Fixed a crash in the arena.', false]]]])
  const d = digestOf(out)
  assert.equal(d.new + d.fixed + d.balance + d.other, 1)
})

test('bug-332: a group whose title is the news keeps its link line, as a note', () => {
  const out = tagNotes([sec('New PvP map “Orbital station”', 'Read more here.'), sec('Join our Discord', 'Read more here.')])
  assert.deepEqual(out.map((s) => [s.title, s.items.map((i) => i.note)]), [['New PvP map “Orbital station”', [true]]])
})
