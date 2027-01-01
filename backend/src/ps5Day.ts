// bug-308: a game IGDB dates only to a month, a quarter or a year is stored with the period's last day ("2026" is 2026-12-31). That day coming
// says nothing about the game being out, so nothing may compare it with a post's day as if it were a launch day.
type DatedRow = { ps5_release?: string | null; ps5_release_precision?: string | null }

/** The game's PS5 launch day, or null when none is known to the day. */
export const exactPs5Day = (g: DatedRow): string | null =>
  g.ps5_release && (g.ps5_release_precision ?? 'day') === 'day' ? g.ps5_release : null

/** A date known only to a period: the game is not taken as out on PS5 until a source says so. */
export const hasLoosePs5Date = (g: DatedRow): boolean => !!g.ps5_release && exactPs5Day(g) === null
