// Data-quality rules for the exported feed, run in tests and before the feed is published:
//  - a PC version is never shown as a PS5 version;
//  - no source names or credits in user-facing fields (Terry's rule: verification tags are the only provenance).
import { timeProblems } from './igdbBasics.ts'
import { isCourtesyLine, isPlayerNote, isSizeLine } from './ingest/notes.ts'
import { isNotAnIssue, isSignOff, saysFixed, splitNotes } from './issues.ts'
import type { NoteSection } from './types.ts'
import { gameNamesOf, launchOfOtherGame, type GameNames } from './launches.ts'
import { readdirSync, readFileSync } from 'node:fs'
import { join } from 'node:path'
import { fileURLToPath } from 'node:url'
import { isPopular } from './popular.ts'
import { plusTitleKey } from './plusAuto.ts'
import { feedContractProblems } from './contract.ts'
import { registry as defaultRegistry, steamAppIdOf, type Registry } from './registry.ts'

/** Names of the sources we read, as users would see them. "Steam" is left out: Steam Deck and Steam links are product names. */
export const SOURCE_NAMES = /\b(push\s*square|playstation\s*life\s*style|playstationlifestyle|playstation\.?\s*blog|pushsquare|ign|gamespot|eurogamer|vgc|videogameschronicle)\b/i

const textOf = (r: any): { where: string; text: string }[] => [
  { where: `${r.id} displayName`, text: r.displayName ?? '' },
  ...(r.notes ?? []).flatMap((s: any) => [{ where: `${r.id} note title`, text: s.title ?? '' }, ...(s.items ?? []).map((i: any) => ({ where: `${r.id} note`, text: i.text ?? '' }))]),
]

export const releaseProblems = (r: any): string[] => {
  const out: string[] = []
  const ps5 = r.platforms?.find((p: any) => p.platform === 'ps5')
  const pc = r.platforms?.find((p: any) => p.platform === 'pc')
  if (ps5?.version && pc?.version && ps5.version.value === pc.version.value) out.push(`${r.id}: PS5 version equals the PC version (${pc.version.value})`)
  for (const t of textOf(r)) if (SOURCE_NAMES.test(t.text)) out.push(`${t.where}: names a source ("${t.text.match(SOURCE_NAMES)![0]}")`)
  return out
}

/** A game page is never blank: every game in the index has a release, or an official link (registry `links`, or a Steam page whose news is the patch-notes link). */
export const coverageProblems = (index: { games: { id: string; igdbId?: number | null; releaseCount?: number; plusLineup?: boolean }[] }, reg: Registry = defaultRegistry): string[] => {
  // bug-170: a popular-list game the feed onboarded from its Steam page (not hand-registered) is published with no release yet; its Steam news is the link.
    return index.games.flatMap((g) => {
    if ((g.releaseCount ?? 0) > 0) return []
    const r = reg.games[g.id]
    if (r?.links?.official || r?.links?.patchNotes) return []
    if (r && !r.steamIsPcPort && r.sources.some(steamAppIdOf)) return []
    if (!r && isPopular(g.igdbId)) return []
    // bug-212: a PS Plus lineup game the feed registered has its Steam page as the link until its first release.
    if (!r && g.plusLineup) return []
    return [`${g.id}: no release and no official site or patch-notes link`]
  })
}

/**
 * bug-psplus-games-missing-covers: every PS Plus lineup game has cover art, from the feed (coverId) or the app's bundled PS5 index (by
 * title). Fails with the names, so a game never ships as a name plate without somebody choosing that on purpose.
 */
export const plusCoverProblems = (root: string, indexPath = fileURLToPath(new URL('../../ios/Playscribe/Resources/Data/ps5-index.json', import.meta.url))): string[] => {
  let plus: { months?: { month: string; games: { name: string; coverId?: string }[] }[] }
  try { plus = JSON.parse(readFileSync(join(root, 'v1', 'plus.json'), 'utf8')) } catch { return [] }
  let indexed = new Set<string>()
  try { indexed = new Set((JSON.parse(readFileSync(indexPath, 'utf8')).games as { n: string; c?: string }[]).filter((g) => g.c).map((g) => plusTitleKey(g.n))) } catch { /* no index: only coverId counts */ }
  const missing = (plus.months ?? []).flatMap((m) => m.games.filter((g) => !g.coverId && !indexed.has(plusTitleKey(g.name))).map((g) => `${m.month} ${g.name}`))
  return missing.length ? [`PS Plus games with no cover art: ${missing.join('; ')}`] : []
}

/**
 * bug-212: every PS Plus lineup game is a game in the feed index, with art and a release date, so its page is never a cover on a flat
 * strip with "Release date TBA" and "isn't tracking". Matched by title (plusTitleKey). Fails with the names.
 */
export const plusGameProblems = (root: string, skip: Set<string> = new Set()): string[] => plusGameFindings(root, skip).missing

/** The lineup games with a game in the feed that still lack art or a release date: a warning only, since IGDB sometimes has neither. */
export const plusGameGaps = (root: string, skip: Set<string> = new Set()): string[] => plusGameFindings(root, skip).gaps

const plusGameFindings = (root: string, skip: Set<string>): { missing: string[]; gaps: string[] } => {
  let plus: { months?: { month: string; games: { name: string }[] }[] }
  let index: { games: { name?: string; cover?: unknown; artwork?: unknown; ps5Release?: string | null; latestReleaseId?: string | null }[] }
  try {
    plus = JSON.parse(readFileSync(join(root, 'v1', 'plus.json'), 'utf8'))
    index = JSON.parse(readFileSync(join(root, 'v1', 'index.json'), 'utf8'))
  } catch { return { missing: [], gaps: [] } }
  const byTitle = new Map(index.games.filter((g) => g.name).map((g) => [plusTitleKey(g.name!), g]))
  const missing: string[] = []
  const gaps: string[] = []
  for (const m of plus.months ?? []) for (const g of m.games) {
    if (skip.has(plusTitleKey(g.name))) continue
    const e = byTitle.get(plusTitleKey(g.name))
    if (!e) { missing.push(`${m.month} ${g.name}`); continue }
    const lacks = [!e.cover && !e.artwork ? 'art' : '', !e.ps5Release && !e.latestReleaseId ? 'release date' : ''].filter(Boolean)
    if (lacks.length) gaps.push(`${m.month} ${g.name} (no ${lacks.join(' or ')})`)
  }
  return { missing: missing.length ? [`PS Plus games with no game in the feed: ${missing.join('; ')}`] : [], gaps }
}

/**
 * bug-psplus-games-missing-covers (registry half): every registry game in the exported index has cover art, so no game we cover
 * ships as a plate. Fails with the names. Run only when IGDB is configured: covers come from IGDB and are kept once found
 * (store.ts COALESCE), so a run without keys (tests, local) can't tell a missing cover from one it never looked up.
 */
export const registryCoverProblems = (index: { games: { id: string; name?: string; cover?: unknown }[] }, reg: Registry = defaultRegistry): string[] => {
  const missing = index.games.filter((g) => reg.games[g.id] && !g.cover).map((g) => `${g.name ?? g.id} (${g.id})`)
  return missing.length ? [`Registry games with no cover art: ${missing.join('; ')}`] : []
}

/** bug-297: a published content launch that names another game of the series ("... DLC for Little Nightmares III" on Little Nightmares II). */
export const launchProblems = (files: { game?: { id: string; name: string }; contentLaunches?: { name: string }[] }[], known: GameNames): string[] =>
  files.flatMap((f) => (f.contentLaunches ?? []).filter((l) => f.game && launchOfOtherGame(f.game.name, l.name, known)).map((l) => `${f.game!.id}: content launch "${l.name}" names another game`))

/** bug-308: a "likely on PS5" row on a game dated only to a month, quarter or year, when no source has a live PS5 update for it. */
export const looseDateProblems = (files: { game?: { id: string; ps5Release?: string | null; ps5ReleasePrecision?: string }; releases?: { id: string; platforms?: { platform: string; status?: string; verification?: string }[] }[] }[]): string[] =>
  files.flatMap((f) => {
    if (!f.game?.ps5Release || (f.game.ps5ReleasePrecision ?? 'day') === 'day') return []
    const ps5 = (f.releases ?? []).flatMap((r) => (r.platforms ?? []).filter((p) => p.platform === 'ps5').map((p) => ({ id: r.id, ...p })))
    if (ps5.some((p) => p.verification !== 'assumed' && p.status === 'live')) return []
    return ps5.filter((p) => p.verification === 'assumed').map((p) => `${p.id}: assumed on PS5, but the game is dated only to a ${f.game!.ps5ReleasePrecision}`)
  })

/**
 * bug-302: a published known issue that says it is fixed ("Fixed the issue where …") or is the post's goodbye ("See you soon!").
 * bug-303: one that is a heading or a link's name ("FAQ", "Discord"), or reads as open when the last update to list it marks it "Fixed!".
 */
export const issueProblems = (files: { game?: { id: string }; issues?: { text: string; status?: string }[]; releases?: { announcedAt?: string; notes?: NoteSection[] }[] }[]): string[] =>
  files.flatMap((f) => {
    const say = (text: string, what: string) => `${f.game?.id}: known issue "${text.slice(0, 80)}" ${what}`
    const lists = [...(f.releases ?? [])].sort((a, b) => ((a.announcedAt ?? '') < (b.announcedAt ?? '') ? 1 : -1)).map((r) => splitNotes(r.notes ?? [])).filter((r) => r.issues.length)
    return (f.issues ?? []).flatMap((i) => {
      if (saysFixed(i.text)) return [say(i.text, 'says it is fixed')]
      if (isSignOff(i.text)) return [say(i.text, 'is a sign-off')]
      if (isNotAnIssue(i.text)) return [say(i.text, 'is a heading or a link, not an issue')]
      return i.status === 'open' && lists.find((r) => r.issues.includes(i.text))?.fixedHere.has(i.text) ? [say(i.text, 'is marked fixed on the next line but reads as open')] : []
    })
  })

/** bug-317: a game whose newest PS5 update has read "announced" for more than 14 days, so either its day has passed or its date was missed. Listed for a person to read, never a failure. */
export const stuckAnnounced = (files: { game?: { id: string }; releases?: { id: string; announcedAt: string; platforms: { platform: string; status: string }[] }[] }[], at = Date.now()): string[] =>
  files.flatMap((f) => {
    const newest = (f.releases ?? []).filter((r) => r.platforms.some((p) => p.platform === 'ps5' && (p.status === 'live' || p.status === 'announced'))).sort((a, b) => (a.announcedAt < b.announcedAt ? 1 : -1))[0]
    const days = newest ? Math.floor((at - Date.parse(newest.announcedAt)) / 86400e3) : 0
    return newest && days > 14 && !newest.platforms.some((p) => p.platform === 'ps5' && p.status === 'live') ? [`${f.game?.id}: its newest PS5 update (${newest.id}) has been "announced" for ${days} days`] : []
  })

/** stuckAnnounced over a feed folder. */
export const stuckAnnouncedIn = (root: string): string[] => {
  const dir = join(root, 'v1', 'games')
  return stuckAnnounced(readdirSync(dir).filter((f) => f.endsWith('.json')).map((f) => JSON.parse(readFileSync(join(dir, f), 'utf8'))))
}

/** bug-313: a note, an instruction or a download size counted as a change, or a digest that disagrees with the lines it counts. */
export const noteProblems = (files: { releases?: { id: string; digest?: Partial<Record<string, unknown>>; notes?: NoteSection[] }[] }[]): string[] =>
  files.flatMap((f) =>
    (f.releases ?? []).flatMap((r) => {
      const items = (r.notes ?? []).flatMap((s) => s.items ?? [])
      const counted = items.filter((i) => i.note !== true)
      const out = counted.filter((i) => isPlayerNote(i.text) || isSizeLine(i.text)).map((i) => `${r.id}: "${i.text.slice(0, 80)}" is a note or a size, counted as a change`)
      out.push(...counted.filter((i) => !/[\p{L}\p{N}]/u.test(i.text)).map((i) => `${r.id}: "${i.text.slice(0, 20)}" has no letter or digit, counted as a change`))
      out.push(...items.filter((i) => isCourtesyLine(i.text)).map((i) => `${r.id}: "${i.text.slice(0, 80)}" is a greeting, a goodbye or a thank-you, listed as a change`))
      out.push(...items.filter((i) => i.note && i.category !== 'other').map((i) => `${r.id}: note "${i.text.slice(0, 80)}" has category ${i.category}`))
      for (const k of ['new', 'fixed', 'balance', 'other'] as const) {
        const n = counted.filter((i) => !i.pcOnly && (i.category ?? 'other') === k).length
        if (r.digest && r.digest[k] !== n) out.push(`${r.id}: digest says ${r.digest[k]} ${k}, its lines say ${n}`)
      }
      return out
    }),
  )

/** Reads v1/games/*.json under a feed root. */
export const feedProblems = (root: string, opts: { plusGames?: boolean } = {}): string[] => {
  const dir = join(root, 'v1', 'games')
  const index = JSON.parse(readFileSync(join(root, 'v1', 'index.json'), 'utf8')) as { games: { name?: string }[] }
  const known = gameNamesOf(index.games.flatMap((g) => g.name ?? []))
  const games = readdirSync(dir)
    .filter((f) => f.endsWith('.json'))
    .flatMap((f) => {
      const file = JSON.parse(readFileSync(join(dir, f), 'utf8'))
      return [...(file.releases ?? []).flatMap(releaseProblems), ...launchProblems([file], known), ...issueProblems([file]), ...noteProblems([file]), ...looseDateProblems([file])]
    })
  return [...games, ...timeProblems(join(root, 'v1')), ...feedContractProblems(root), ...plusCoverProblems(root), ...(opts.plusGames === false ? [] : plusGameProblems(root)), ...coverageProblems(index as Parameters<typeof coverageProblems>[0])]
}
