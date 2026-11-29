import { isUrl } from './contract.ts'

/** The links an info shard carries for a game (docs/api.md `info/<n>.json`). */
export interface InfoLinks {
  official?: string
  patchNotes?: string
  /** Companion Trophies row: a trophy-list page a person opened and confirmed (registry only, never derived). */
  trophies?: string
  /** Companion Maps row: a map page a person opened and confirmed (registry only, never derived). */
  maps?: string
}

/**
 * The registry's pinned links win over IGDB's; `trophies` and `maps` come only from the registry, and only as https URLs
 * (Priya, 13 Nov: no derived per-game pattern is reliable). A malformed value is dropped so it can't stop the app decoding the shard.
 */
export function mergeInfoLinks(pinned: InfoLinks | undefined, fromIgdb: { official?: string; patchNotes?: string }): InfoLinks | undefined {
  const https = (u?: string) => (u && isUrl(u) && u.startsWith('https://') ? u : undefined)
  const merged: InfoLinks = {
    official: pinned?.official ?? fromIgdb.official,
    patchNotes: pinned?.patchNotes ?? fromIgdb.patchNotes,
    trophies: https(pinned?.trophies),
    maps: https(pinned?.maps),
  }
  for (const k of Object.keys(merged) as (keyof InfoLinks)[]) if (merged[k] === undefined) delete merged[k]
  return Object.keys(merged).length ? merged : undefined
}
