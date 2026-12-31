// Companion IGDB basics (card companion-igdb-base-a): game modes, themes, franchise and time to beat, read from IGDB's own fields
// for the info shard. Own words are never written here; every value is IGDB's, as stored, and an absent value stays absent.

import { existsSync, readdirSync, readFileSync, writeFileSync } from 'node:fs'
import { join } from 'node:path'

export interface TimeToBeat {
  /** Hours to the nearest tenth (IGDB gives seconds). */
  hastily?: number
  normally?: number
  completely?: number
}

export interface IgdbBasics {
  modes?: string[]
  themes?: string[]
  /** Franchise and collection names, de-duplicated. */
  franchises?: string[]
  timeToBeat?: TimeToBeat
}

const names = (rows: unknown, max = 12): string[] | undefined => {
  if (!Array.isArray(rows)) return undefined
  const out = [...new Set(rows.map((r: any) => (typeof r?.name === 'string' ? r.name.trim() : '')).filter(Boolean))].slice(0, max)
  return out.length ? out : undefined
}

const hours = (seconds: unknown): number | undefined => {
  if (typeof seconds !== 'number' || !Number.isFinite(seconds) || seconds < 1800) return undefined
  return Math.round((seconds / 3600) * 10) / 10
}

/** Over this many hours a "time to beat" is either wrong (Content Warning: 216,228) or for a game with no real end (Warframe). */
export const MAX_HOURS = 500

/** bug-300: what is wrong with a game's times, or null. Rushed is no more than the normal run, the normal run no more than everything (only
 *  the times that are there are compared), and none is over MAX_HOURS. */
export const timesFault = (t: TimeToBeat): string | null => {
  const v = [t.hastily, t.normally, t.completely].filter((x): x is number => x != null)
  if (v.some((x, i) => i > 0 && v[i - 1]! > x)) return 'are out of order'
  return v.some((x) => x > MAX_HOURS) ? `are over ${MAX_HOURS} hours` : null
}

/** IGDB game_time_to_beats row (seconds): hours to the nearest tenth; a value under half an hour is not a time to beat. Times that contradict
 *  each other (Fortnite: 298 hours, "rushed" 3,839) or run over MAX_HOURS give none at all: we can't know which one is wrong (bug-300). */
export const timeToBeatOf = (row: any): TimeToBeat | undefined => {
  const t: TimeToBeat = { hastily: hours(row?.hastily), normally: hours(row?.normally), completely: hours(row?.completely) }
  const clean = Object.fromEntries(Object.entries(t).filter(([, v]) => v != null)) as TimeToBeat
  return Object.keys(clean).length && !timesFault(clean) ? clean : undefined
}

/** Takes such times out of the published info shards (v1/info, written weekly), so a game loses them on the next Feed run, not at the
 *  next weekly read. Only a shard that holds one is rewritten. Returns how many games lost their times. */
export const dropFaultyTimes = (root: string): number => {
  let n = 0
  for (const { path, games } of infoShards(root)) {
    const bad = Object.values(games).filter((g) => g.timeToBeat && timesFault(g.timeToBeat))
    if (!bad.length) continue
    for (const g of bad) delete g.timeToBeat
    writeFileSync(path, JSON.stringify({ games }) + '\n')
    n += bad.length
  }
  return n
}

/** The feed check: every published game whose times are out of order or over MAX_HOURS. `root` is the feed's v1 folder. */
export const timeProblems = (root: string): string[] =>
  infoShards(root).flatMap(({ games }) => Object.entries(games).flatMap(([id, g]) => {
    const fault = g.timeToBeat && timesFault(g.timeToBeat)
    return fault ? [`info ${id}: times to beat ${fault}`] : []
  }))

const infoShards = (root: string): { path: string; games: Record<string, IgdbBasics> }[] => {
  const dir = join(root, 'info')
  if (!existsSync(dir)) return []
  return readdirSync(dir).filter((f) => /^\d+\.json$/.test(f)).flatMap((f) => {
    const path = join(dir, f)
    try {
      const games = JSON.parse(readFileSync(path, 'utf8')).games
      return games && typeof games === 'object' ? [{ path, games }] : []
    } catch {
      return [] // A shard that does not parse is infoContractProblems' business.
    }
  })
}

export const basicsOf = (g: any, ttb?: any): IgdbBasics => ({
  modes: names(g?.game_modes),
  themes: names(g?.themes),
  franchises: names([...(Array.isArray(g?.franchises) ? g.franchises : []), ...(Array.isArray(g?.collections) ? g.collections : [])]),
  timeToBeat: timeToBeatOf(ttb),
})
