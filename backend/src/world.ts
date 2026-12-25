// World-lite (s-world-lite-01-feed). A World entry is one short setting or opening-premise line for a game's Companion. Entries live in
// src/sources/world/<gameId>.json with the source each one came from; the feed carries the entry WITHOUT its source (V-3: no source names,
// URLs or credits in the UI, and the feed has no use for them). Ezra writes the files; scripts/world-check.ts guards them.
// Premise needs no field here: `summary` in the info shard is already the game database's premise for every game that has one.

import { readdirSync, readFileSync } from 'node:fs'

export type WorldSection = 'Lore' | 'Locations' | 'Characters' | 'Factions'
export const SECTIONS: WorldSection[] = ['Lore', 'Locations', 'Characters', 'Factions']
/** `official` = the studio's own words (label "Official game material"); `database` = the game database's summary (label "Game database"). */
export type WorldVerification = 'official' | 'database'

export interface WorldSource { url: string; quote: string }
export interface WorldEntryFile {
  id: string
  section: WorldSection
  title: string
  body: string
  verification: WorldVerification
  spoiler: false
  /** What each fact came from; at least one. A database entry cites `igdb:summary`; an official entry cites the studio's Steam news post. Repo only. */
  sources: WorldSource[]
}
export interface WorldFile { game: string; entries: WorldEntryFile[] }
/** What the feed carries: the file's entry without `sources`. */
export type WorldEntry = Omit<WorldEntryFile, 'sources'>

export const MAX_BODY = 300
export const MAX_ENTRIES = 6

/** A phrase that tells plot rather than setting or premise: the check holds such an entry for a person to read. */
const PLOT = /\b(dies|dead|death of|killed|betray|betrays|betrayal|twist|secretly|turns out|ending|finale|final boss|spoiler)\b/i
const CREDIT = /\b(according to|source:|wiki|fandom|ign|gamespot|polygon|kotaku|eurogamer)\b/i

const squash = (t: string) => t.replace(/\s+/g, ' ').trim()
const slug = (s: string) => s.toLowerCase().replace(/[^a-z0-9]+/g, '-').replace(/^-|-$/g, '')

/** Problems with one game's World file, each naming the entry. Empty means the file passes. `knownHosts` are the https hosts of the game's own registry sources. */
export const checkWorld = (file: WorldFile, igdbSummary: string | undefined, knownHosts: string[] = []): string[] => {
  const problems: string[] = []
  if (!file.game) problems.push('file has no game id')
  if (!Array.isArray(file.entries) || file.entries.length === 0) return [...problems, `${file.game}: no entries`]
  if (file.entries.length > MAX_ENTRIES) problems.push(`${file.game}: ${file.entries.length} entries, at most ${MAX_ENTRIES}`)
  const ids = new Set<string>()
  file.entries.forEach((e, n) => {
    const at = `${file.game} entry ${n + 1}`
    if (!e.id || !e.id.startsWith(`w-${file.game}-`) || e.id !== `w-${file.game}-${slug(e.id.slice(`w-${file.game}-`.length))}`) problems.push(`${at}: id must be w-${file.game}-<slug>`)
    if (ids.has(e.id)) problems.push(`${at}: duplicate id ${e.id}`)
    ids.add(e.id)
    if (!SECTIONS.includes(e.section)) problems.push(`${at}: section must be one of ${SECTIONS.join(', ')}`)
    if (!e.title?.trim() || e.title.length > 60) problems.push(`${at}: title is empty or over 60 characters`)
    if (!e.body?.trim()) problems.push(`${at}: no body`)
    else {
      if (e.body.length > MAX_BODY) problems.push(`${at}: body is ${e.body.length} characters, at most ${MAX_BODY}`)
      if (/'/.test(e.body) || /'/.test(e.title ?? '')) problems.push(`${at}: use curly apostrophes`)
      if (/https?:\/\/|www\./i.test(e.body)) problems.push(`${at}: the body holds an address`)
      if (CREDIT.test(e.body)) problems.push(`${at}: the body names a source or credit (V-3)`)
      if (PLOT.test(e.body)) problems.push(`${at}: the body reads like plot ("${(e.body.match(PLOT) ?? [''])[0]}"): setting and opening premise only`)
    }
    if (e.verification !== 'official' && e.verification !== 'database') problems.push(`${at}: verification must be official or database`)
    if (e.spoiler !== false) problems.push(`${at}: spoiler must be false (a spoiler line is not World-lite)`)
    if (!Array.isArray(e.sources) || e.sources.length === 0) { problems.push(`${at}: no sources`); return }
    for (const s of e.sources) {
      if (!s?.quote || s.quote.trim().length < 12) problems.push(`${at}: every source.quote must hold the source's own words (12 characters or more)`)
      if (e.verification === 'database') {
        if (s?.url !== 'igdb:summary') problems.push(`${at}: a database entry cites source url "igdb:summary"`)
        else if (!igdbSummary) problems.push(`${at}: the game has no database summary to cite`)
        else if (s.quote && !squash(igdbSummary).includes(squash(s.quote))) problems.push(`${at}: source quote is not in the game database summary`)
      } else if (e.verification === 'official') {
        let host = ''
        try { const u = new URL(s?.url ?? ''); if (u.protocol === 'https:') host = u.hostname } catch { /* checked below */ }
        if (!host) problems.push(`${at}: an official entry needs an https source url`)
        else if (knownHosts.length && !knownHosts.includes(host)) problems.push(`${at}: ${host} is not one of this game's registry source hosts (${knownHosts.join(', ')})`)
      }
    }
  })
  return problems
}

/** The feed's view of one file: entries without their sources, in file order. */
export const exportWorld = (file: WorldFile): WorldEntry[] => file.entries.map(({ sources: _sources, ...entry }) => entry)

/** Every World file in src/sources/world/, by game id. */
export const loadWorldFiles = (dir = new URL('./sources/world/', import.meta.url).pathname): WorldFile[] => {
  let names: string[] = []
  try { names = readdirSync(dir).filter((f) => f.endsWith('.json')).sort() } catch { return [] }
  return names.map((f) => JSON.parse(readFileSync(dir + f, 'utf8')) as WorldFile)
}
