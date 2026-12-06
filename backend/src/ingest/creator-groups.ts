import creator from '../sources/creator-groups.json' with { type: 'json' }
import type { NoteSection } from '../types.ts'

export const CREATOR_GROUP = creator.title
const PATTERNS = creator.patterns.map((p) => new RegExp(`^(?:${p})$`, 'i'))

const normal = (t: string) => t.replace(/^[^\p{L}\p{N}]+|[^\p{L}\p{N}]+$/gu, '').replace(/\s+/g, ' ')
const PER_GAME = new Map(Object.entries((creator as { perGame?: Record<string, string[]> }).perGame ?? {}).map(([g, ps]) => [g, ps.map((p) => new RegExp(`^(?:${p})$`, 'i'))]))
// A title that is a code identifier, not words: CamelCase run together (WidgetComponentGizmo), a namespaced id (minecraft:swing_sounds), or a file type (.mcstructure Files).
const CAMEL = /^[A-Z]?[a-z0-9]+(?:[A-Z][a-z0-9]+){2,}$/
const NAMESPACED_OR_FILE = /^(?:[a-z][a-z0-9_]*:[a-z0-9_.:]+|\.[a-z0-9]+(?: files?)?)$/
export const isCreatorGroup = (title: string, gameId?: string) => {
  const t = normal(title)
  const raw = title.trim().replace(/^[^\p{L}\p{N}.]+|[^\p{L}\p{N}]+$/gu, '')
  return t.length > 0 && (PATTERNS.some((p) => p.test(t)) || CAMEL.test(raw) || NAMESPACED_OR_FILE.test(raw.toLowerCase()) || (gameId !== undefined && (PER_GAME.get(gameId) ?? []).some((p) => p.test(t))))
}

/**
 * Player-facing groups first; every creator or modder group is folded into one group at the end.
 * Each item keeps its old group name as a lead-in, and the old names are returned so the feed can log them.
 */
export const foldCreatorGroups = (sections: NoteSection[], gameId?: string): { notes: NoteSection[]; folded: string[] } => {
  const keep: NoteSection[] = []
  const items: NoteSection['items'] = []
  const folded: string[] = []
  for (const s of sections) {
    if (s.title === CREATOR_GROUP) { items.push(...s.items); continue }
    if (!isCreatorGroup(s.title, gameId)) { keep.push(s); continue }
    const label = normal(s.title)
    folded.push(label)
    items.push(...s.items.map((i) => ({ ...i, text: `${label}: ${i.text}` })))
  }
  return { notes: items.length ? [...keep, { title: CREATOR_GROUP, items }] : keep, folded }
}
