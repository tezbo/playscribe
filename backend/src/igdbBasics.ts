// Companion IGDB basics (card companion-igdb-base-a): game modes, themes, franchise and time to beat, read from IGDB's own fields
// for the info shard. Own words are never written here; every value is IGDB's, as stored, and an absent value stays absent.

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

/** IGDB game_time_to_beats row (seconds): hours to the nearest tenth; a value under half an hour is not a time to beat. */
export const timeToBeatOf = (row: any): TimeToBeat | undefined => {
  const t: TimeToBeat = { hastily: hours(row?.hastily), normally: hours(row?.normally), completely: hours(row?.completely) }
  const clean = Object.fromEntries(Object.entries(t).filter(([, v]) => v != null)) as TimeToBeat
  return Object.keys(clean).length ? clean : undefined
}

export const basicsOf = (g: any, ttb?: any): IgdbBasics => ({
  modes: names(g?.game_modes),
  themes: names(g?.themes),
  franchises: names([...(Array.isArray(g?.franchises) ? g.franchises : []), ...(Array.isArray(g?.collections) ? g.collections : [])]),
  timeToBeat: timeToBeatOf(ttb),
})
