// Companion Tips (s-07-companion-tips-every-game). A tip is one plain line an agent wrote from ONE official note line, for a registry game.
// Tips live in src/sources/tips/<gameId>.json and are checked against the feed by scripts/tips-check.ts. The check is the guard Nadia set
// on 27 Nov: no tip without a release id, and the id must point at a real official release that holds the line the tip cites.
// Ezra's writer rules (7 Dec 2026, spike read): one tip cites one line; use the line's own verb, never a stronger one; no tip for a fix whose
// only point is "works as written"; PC-only lines never make a tip (the feed's pcOnly flag decides, not the writer).

import { readFileSync } from 'node:fs'

export interface Tip {
  /** The release id the tip comes from, e.g. 'cyberpunk-2077@2.5'. Required. */
  release: string
  /** The official note line it cites: the start of that item's text, at least 20 characters (or all of it when shorter), matching exactly one line. */
  line: string
  /** The live PS5 row's state when stored; the check fails when the feed's row has moved on, and `tips-check --write` refreshes it. */
  ps5Row: Ps5Row
  /** Only when the cited line holds a condition (if, when, after, only...) the tip text does not repeat: say in a few words how the tip handles it. */
  condition?: string
  /** The tip as the player reads it: plain, present tense, no 'we', no promise. */
  text: string
}
/** The state of the release's live PS5 row when the tip was stored (Nadia, 7 Dec): a tip SHOWS only on 'official' or 'reported'; on 'assumed' or 'pending' it is built and held back. */
export type Ps5Row = 'official' | 'reported' | 'assumed' | 'pending'
export const tipShows = (tip: { ps5Row?: string }) => tip.ps5Row === 'official' || tip.ps5Row === 'reported'
export const ps5RowOf = (release: { platforms?: { platform: string; status?: string; verification?: string }[] }): Ps5Row | null => {
  const row = (release.platforms ?? []).find((p) => p.platform === 'ps5' && p.status === 'live')
  if (!row) return null
  return row.verification === 'official' || row.verification === 'reported' || row.verification === 'pending' ? row.verification : 'assumed'
}

export interface TipFile { game: string; tips: Tip[] }

interface FeedItem { text: string; pcOnly?: boolean }
interface FeedRelease { id: string; kindBasis?: string; platforms?: { platform: string; status?: string; verification?: string }[]; notes?: { title: string; items: FeedItem[] }[] }

const MIN_LINE = 20

// Ezra, 7 Dec: every named thing in a tip (a DLC, quest, character, item) must appear in the cited release's own text, and a tip may not drop
// a condition from its line. Both are approximations a person still reads: a name is a capitalised word after the first, and a condition is one of these words.
const CONDITION = /\b(if|unless|only|when|while|after|before|once|until|requires?|must)\b/gi
const NAME_OK = new Set(['PS5', 'PS4', 'PC', 'DLC', 'I', 'A', 'The'])
const names = (text: string) => (text.replace(/[“”"‘’()]/g, ' ').split(/\s+/).slice(1).filter((w) => /^[A-Z][\p{L}\p{N}'’-]*/u.test(w) && !NAME_OK.has(w.replace(/[^\p{L}\p{N}]+$/u, ''))).map((w) => w.replace(/[^\p{L}\p{N}'’-]+$/u, '')).filter(Boolean))

const PROMISE = /\b(we|our|soon|will|coming|later|stay tuned)\b/i
const MAX_TEXT = 160

/** Problems with one game's tips, each naming the tip. Empty means the file passes. */
export const checkTips = (file: TipFile, releases: FeedRelease[]): string[] => {
  const problems: string[] = []
  const byId = new Map(releases.map((r) => [r.id, r]))
  const seen = new Set<string>()
  file.tips.forEach((tip, n) => {
    const at = `${file.game} tip ${n + 1}`
    if (!tip.release || typeof tip.release !== 'string') return void problems.push(`${at}: no release id`)
    const release = byId.get(tip.release)
    if (!release) return void problems.push(`${at}: release ${tip.release} is not in the feed`)
    if (release.kindBasis !== 'studio') problems.push(`${at}: ${tip.release} is not an official (studio) release`)
    // A tip is for a PS5 player: its release needs a live PS5 row. A PC-only release gets no tip. Whether that row must be official or may be
    // reported is Nadia's product call (7 Dec); until she decides any live PS5 row counts, and the check prints which kind.
    const row = ps5RowOf(release)
    if (!row) problems.push(`${at}: ${tip.release} has no live PS5 row`)
    else if (tip.ps5Row !== row) problems.push(`${at}: ps5Row is ${tip.ps5Row ?? 'missing'} but the release's PS5 row is ${row}; run tips-check with --write`)
    const items = (release.notes ?? []).flatMap((g) => g.items)
    const key = (tip.line ?? '').trim()
    const hits = key ? items.filter((i) => i.text.trim().startsWith(key) && (key.length >= MIN_LINE || i.text.trim() === key)) : []
    if (hits.length !== 1) problems.push(`${at}: the cited line matches ${hits.length} lines of ${tip.release}; it must match exactly one`)
    else if (hits[0]!.pcOnly) problems.push(`${at}: the cited line is PC-only`)
    const text = (tip.text ?? '').trim()
    if (hits.length === 1) {
      const releaseText = [...(release.notes ?? []).flatMap((g) => [g.title, ...g.items.map((i) => i.text)])].join('\n').toLowerCase()
      for (const name of names(text)) if (!releaseText.includes(name.toLowerCase())) problems.push(`${at}: "${name}" is not in the text of ${tip.release}`)
      const lineConditions = new Set((hits[0]!.text.match(CONDITION) ?? []).map((w) => w.toLowerCase()))
      const kept = (text.match(CONDITION) ?? []).some((w) => lineConditions.has(w.toLowerCase()))
      if (lineConditions.size && !kept && !(tip.condition ?? '').trim()) problems.push(`${at}: the line has a condition (${[...lineConditions].join(', ')}) the tip drops; keep it in the text, or say in the condition field why it does not apply`)
    }
    if (!text) problems.push(`${at}: empty text`)
    if (text.length > MAX_TEXT) problems.push(`${at}: text is ${text.length} characters, over ${MAX_TEXT}`)
    const word = text.match(PROMISE)
    if (word) problems.push(`${at}: "${word[0]}" is a promise or a 'we'`)
    const cited = `${tip.release}\n${hits[0]?.text.trim() ?? key}`
    if (seen.has(cited)) problems.push(`${at}: line cited twice; one tip cites one line`)
    seen.add(cited)
  })
  return problems
}

/** What `games/<id>.json` carries for the app (s-07-tips-app-wire): the release id and the tip text, nothing about the cited line. */
export interface ExportedTip { release: string; text: string }

/**
 * The tips to publish for one game, in file order. A tip is published only when its release is in the game's history now and that
 * release's live PS5 row is official or reported now (Nadia, 7 Dec). The stored `ps5Row` must say the same: a stored row that has moved
 * on means tips-check has not been rerun, so the tip waits rather than ship on a row nobody re-read. The app checks the row again.
 */
export const tipsToPublish = (file: TipFile | null, releases: { id: string; platforms?: { platform: string; status?: string; verification?: string }[] }[]): ExportedTip[] => {
  if (!file) return []
  const byId = new Map(releases.map((r) => [r.id, r]))
  return file.tips.flatMap((t) => {
    const release = byId.get(t.release)
    const row = release ? ps5RowOf(release) : null
    const text = (t.text ?? '').trim()
    return release && row && row === t.ps5Row && tipShows({ ps5Row: row }) && text ? [{ release: t.release, text }] : []
  })
}

const TIPS_DIR = new URL('./sources/tips/', import.meta.url)
/** The game's tips file, or null when it has none (a game with nothing usable gets no file). */
export const loadTipFile = (gameId: string, dir: URL = TIPS_DIR): TipFile | null => {
  try { return JSON.parse(readFileSync(new URL(`${gameId}.json`, dir), 'utf8')) as TipFile } catch { return null }
}
