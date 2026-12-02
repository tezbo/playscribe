import summaryFile from './sources/summaries.json' with { type: 'json' }
import { registry } from './registry.ts'

// Summary-plus-link updates. The data side only: a release with no notes of its own can carry a short summary and a link to the full notes.

export interface SummaryEntry { text: string; writtenAt: string; basis: string[]; fullNotesUrl: string }
export interface ReleaseSummary { text: string; writtenAt: string }

/** Link-host labels the app knows (JournalView.swift LinkHost.brands); a test keeps this list equal to the Swift one. */
export const BRAND_LABELS = [
  'steampowered', 'steamcommunity', 'playstation', 'ea', 'xbox', 'nintendo', 'gog', 'epicgames', 'ubisoft', 'remedygames', 'deepsilver', 'gamesci',
  'dawnwalkergame', 'bandainamcoent', 'bandainamco', 'capcom', 'square-enix', 'square-enix-games', 'sega', 'bethesda', 'cdprojektred', 'rockstargames',
  'activision', '2k', 'warhorsestudios', 'konami', 'pushsquare', 'playstationlifestyle', 'playstationtrophies', 'exophase', 'psnprofiles', 'truetrophies',
  'mapgenie', 'fextralife',
]

/** The label before the public suffix, as the app takes it ("co.uk" and "com.au" take two parts). */
export const hostLabel = (url: string): string | null => {
  let host: string
  try { host = new URL(url).hostname.toLowerCase() } catch { return null }
  const parts = host.split('.').filter(Boolean)
  if (parts.length >= 3 && ['co', 'com', 'org', 'net', 'gov'].includes(parts[parts.length - 2]!)) parts.splice(-2)
  else if (parts.length >= 2) parts.pop()
  return parts.at(-1) ?? null
}

const sentences = (t: string) => t.split(/(?<=[.!?])\s+/).filter((s) => s.trim())

/** What is wrong with a summary entry, in words; empty when it is fine. */
export const lintSummary = (id: string, e: Partial<SummaryEntry>, sourceIds: Set<string> = new Set(registry.games ? Object.values(registry.games).flatMap((g) => g.sources.map((s) => s.id)) : [])): string[] => {
  const out: string[] = []
  const text = (e.text ?? '').trim()
  if (!text) out.push(`${id}: no summary text`)
  if (text.length > 280) out.push(`${id}: ${text.length} characters, 280 at most`)
  const n = sentences(text).length
  if (text && (n < 2 || n > 3)) out.push(`${id}: ${n} sentence(s), 2 or 3 wanted`)
  if (/^\s*(patch\s+)?notes\b/i.test(text)) out.push(`${id}: opens with "Notes" or "Patch notes"`)
  if (/\ball (the )?(changes|fixes|updates)\b/i.test(text)) out.push(`${id}: implies it is complete ("all changes")`)
  if (/^[-*•]|\n[-*•]/.test(text)) out.push(`${id}: bullets make it look like notes`)
  if (!e.writtenAt || Number.isNaN(Date.parse(e.writtenAt))) out.push(`${id}: writtenAt is not a date`)
  const url = e.fullNotesUrl ?? ''
  if (!/^https:\/\//.test(url)) out.push(`${id}: fullNotesUrl is not https`)
  else if (!BRAND_LABELS.includes(hostLabel(url) ?? '')) out.push(`${id}: fullNotesUrl host ${hostLabel(url)} is not in the brand map`)
  if (!e.basis?.length) out.push(`${id}: no basis`)
  for (const b of e.basis ?? []) if (!sourceIds.has(b)) out.push(`${id}: basis ${b} is not a registry source`)
  return out
}

const entries = (): Map<string, SummaryEntry> => new Map(Object.entries(summaryFile as Record<string, unknown>).filter(([k]) => !k.startsWith('$')) as [string, SummaryEntry][])

/** The summary fields for a release with no notes of its own; nothing when it has notes or no summary is on file. basis stays out of the feed. */
export const summaryFor = (releaseId: string, hasNotes: boolean, source: Map<string, SummaryEntry> = entries()): { notesKind: 'summary'; notesSummary: ReleaseSummary; fullNotesUrl: string } | null => {
  if (hasNotes) return null
  const e = source.get(releaseId)
  return e ? { notesKind: 'summary', notesSummary: { text: e.text, writtenAt: e.writtenAt }, fullNotesUrl: e.fullNotesUrl } : null
}
export const allSummaries = () => entries()
