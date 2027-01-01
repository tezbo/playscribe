import type { Digest } from './digest.ts'

// Wire types. These mirror docs/ps5-patch-data.md exactly; the iOS app decodes the same shapes.
export type Platform = 'ps5' | 'xboxSeries' | 'switch2' | 'pc'
export type ReleaseKind = 'dayOne' | 'hotfix' | 'patch' | 'major' | 'silent'
export type KindBasis = 'studio' | 'inferred'
export type Trust = 'official' | 'secondary'
/** assumed: a Steam patch with no word on PS5, taken as out on PS5 too (Terry, 2026-10-27). */
export type Verification = 'official' | 'reported' | 'pending' | 'assumed'
export type PlatformStatus = 'live' | 'announced' | 'notPlanned' | 'unknown'
export type NotifyLevel = 'all' | 'major' | 'off'

export interface Field<T> {
  value: T
  verification: Verification
  sourceId: string
  checkedAt: string
}

export type NoteCategory = 'new' | 'fixed' | 'balance' | 'other'

export interface NoteItem {
  text: string
  platforms?: Platform[]
  ps5ProOnly: boolean
  /** Roadmap 4: the line is only about PC (Steam Deck, mouse and keyboard, PC graphics). A grouping flag on the line, never a release status. */
  pcOnly: boolean
  /** Roadmap: what kind of change the line is, from its section title ("New Features", "Bug Fixes", "Balance"…). Absent in older data: treat as other. */
  category: NoteCategory
  /** The studio marked the line as a spoiler (a [spoiler] span, or it follows a spoiler warning). The app hides it until the player shows spoilers (R-5). */
  spoiler?: boolean
  /** bug-313: a note, a developer comment or an instruction ("IMPORTANT NOTE: …", "If you encounter any issues, …"). Shown, never counted as a change. Its category is always other. */
  note?: boolean
}

export interface NoteSection {
  title: string
  items: NoteItem[]
}

export interface PlatformRelease {
  platform: Platform
  status: PlatformStatus
  version: Field<string> | null
  sizeBytes: Field<number> | null
  liveAt: Field<string> | null
  bundles: string[]
  verification: Verification
  /** PS5 only: the one alert this release earns, once it is live.  Absent for a release only the press reports. `from`: where its 72 h guard counts from (the moment a console-later update went live, else its live date). */
  alert?: { style: 'standard'; from?: string }
}

export interface ReleaseLinks {
  steamNotes?: string
  ps5Page?: string
}

export interface Release {
  id: string
  gameId: string
  displayName: string
  kind: ReleaseKind
  kindBasis: KindBasis
  /** True: a PS4 patch for a game that plays on PS5 through backward compatibility (its PS5 row says live on PS5, but the build is the PS4 one). Absent otherwise; old apps ignore it. */
  ps4?: true
  announcedAt: string
  notes: NoteSection[]
  sourceIds: string[]
  /** Where the notes came from: the Steam post, and the studio's own PS5 page for this update when one exists. */
  links: ReleaseLinks
  platforms: PlatformRelease[]
  /** Catch-up summary derived from the notes (src/digest.ts). */
  digest: Digest
  /** A line quoted from the update's own official notes, or the post title's subtitle: the app's second line. Absent when nothing fits, never a filler. */
  headline?: string
  /** Up to 3 lines quoted from the official notes (src/digest.ts headlinesOf). */
  keyChanges?: string[]
  /** summary-plus-link (src/summaries.ts). Named notesSummary because the app's own Release.summary is an editorial String?: present only on a release with no notes of its own that has a short summary in our words. The app shows it as "Summary" with a link row; absent everywhere else, and old apps ignore it. */
  notesKind?: 'summary'
  notesSummary?: { text: string; writtenAt: string }
  /** With notesKind summary: the publisher's page with the full notes (https; its host is in the app's brand map). */
  fullNotesUrl?: string
  /** Creator or modder group titles folded into the last group; the log of what moved. */
  foldedGroups?: string[]
  /** Titles of same-titled groups that sat back to back and were merged into one. */
  mergedGroups?: string[]
  revision: number
  updatedAt: string
}

export interface Game {
  id: string
  igdbId: number | null
  name: string
  cover: { imageId: string; url: string } | null
  /** Official landscape key art (IGDB t_1080p) for the app to centre-crop to a square tile. Null: use the cover. */
  artwork: { imageId: string; url: string } | null
  /** The studio's own square cover (IGDB t_720p), shown as the tile as it is. Rare; beats artwork when present. */
  squareCover: { imageId: string; url: string } | null
  ps5Release: string | null
  /** How exact ps5Release is when it is not a day: "Q4 2027" is 2027-12-31 with quarter. Absent means a day. */
  ps5ReleasePrecision?: 'month' | 'quarter' | 'year' | 'tbd'
  /** Present while the game is in IGDB "Early Access" on PS5 with the 1.0 still ahead: the first playable day (same as ps5Release). */
  eaSince?: string
  /** The 1.0 day, present with eaSince only while it is in the future. */
  fullRelease?: string
  /** How exact fullRelease is when it is not a day (a year placeholder is the last day of the year). Absent means a day. */
  fullReleasePrecision?: 'month' | 'quarter' | 'year'
  ps5TitleIds: string[]
}

/** A post as a source adapter hands it over, before it becomes (part of) a release. */
export interface Post {
  sourceId: string
  postId: string
  url: string
  title: string
  publishedAt: string
  /** Plain text, or light HTML/BBCode; notes are extracted from it. */
  body: string
  /** The site's own topic tags for the post (game names, systems), when it lists them. */
  tags?: string[]
  /** An official post that is not a patch: kept as a news headline only (roadmap 17). */
  news?: boolean
  /** Fetches the full post when the listing only had a teaser. Called only for posts that match a game. */
  expand?: () => Promise<Pick<Post, 'body'> & Partial<Pick<Post, 'publishedAt' | 'title'>>>
}
