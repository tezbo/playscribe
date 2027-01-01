import registryJson from './sources/registry.json' with { type: 'json' }
import type { Platform, Trust } from './types.ts'

// The per-game official source registry, edited by hand (see docs/ps5-patch-data.md).
export interface SourceDef {
  id: string
  /** pressIndex: a press site's paged list of update articles; matching articles are opened for their facts. */
  kind: 'rss' | 'html' | 'steamNews' | 'pressIndex' | 'bluesky' | 'statuspage' | 'mojangNotes' | 'riotNews' | 'bandaiNews' | 'codPatchNotes' | 'poeForum' | 'ubisoftNews' | 'pubgNews' | 'nmsLog' | 'kineticNews' | 'zendeskHelp'
  url: string
  platforms: Platform[]
  trust: Trust
  fetch: 'auto' | 'manual'
  /** always: every item is about PS5 (shared feeds still match the game by name). explicit: the post must name PS5. */
  ps5Signal: 'always' | 'explicit'
  /** A feed shared by several games or products: a post counts only if its text names one of these (case and accents ignored).
   * For ubisoftNews, Ubisoft's own tag names for the game on a shared news page ("ASSASSIN'S CREED VALHALLA"), matched whole. */
  mentions?: string[]
  /** Only posts that read like a patch post become releases; the rest are dropped (an official account's other posts). */
  patchOnly?: boolean
  /** With patchOnly: a regex the post's title must also match (Remedy's feed has "update notes" posts and feature posts alike). */
  titleMatch?: string
  /** The post's notes are shared across platforms and never name PS5: its PS5 row is always pending a person's check, whatever the text says
   * ("now available", a stated time), and is never made official by the pipeline. */
  alwaysPending?: boolean
  /** rss: the feed has titles and dates only (a teaser line is not notes): posts carry no body, and relative links resolve against the feed URL. */
  titleOnly?: boolean
  /** riotNews: posts dated before this day are not read (the game's console launch; the site's listing goes back years). */
  notBefore?: string
  /** codPatchNotes: a regex on a patch-notes page's path that picks this game's pages from the shared index ("black-ops-7-season"). */
  slugMatch?: string
  /** An official, PS5-only source whose articles are published when the patch is out (a studio's patch-notes help center): an article counts as live without saying so. */
  publishedIsLive?: boolean
}

/** A game with no readable official source, written down on purpose (docs/ps5-patch-data.md, "Sources of record"). */
export interface SourceGap {
  /** Why there is none: the terms, the block, or the absence. */
  reason: string
  /** The next step to close it, and who owns it. */
  next: string
  since: string
}

export interface Ps5Confirmed { at: string; page: string; hotfix?: boolean; changes?: Record<string, string[]> }

export interface RegistryGame {
  name: string
  /** Other names the press uses ("GTA 5", "Dawnwalker"); matched like the name. */
  aliases?: string[]
  /** Names that contain this one but are other games ("Minecraft Dungeons" for Minecraft). */
  exclude?: string[]
  igdbId: number | null
  ps5TitleIds: string[]
  /** The Steam version is a separate PC port with its own patches, so a Steam patch says nothing about PS5. */
  steamIsPcPort?: boolean
  /** Console builds known for a release, by its stored version key ("1.2": "01.007.000"). Filled as `reported` only where the PS5 row has no version yet; an official number from a post replaces it. */
  ps5Builds?: Record<string, string>
  /** PS5 updates a person read on the publisher's own notes page, where the page names PS5 (bug-342). By version key: when the page is dated, and
   * its address, which is only linked, never read by machine. No words are copied from the page. `hotfix` names an update the feed lacks, and
   * `changes` is every change on the page in our own words, by group, for an update no other source has notes for. */
  ps5Confirmed?: Record<string, Ps5Confirmed>
  /** Official site and patch-notes page for games with no Steam page or readable official feed; overrides IGDB's. `trophies` and
   * `maps`: a trophy-list and a map page a person opened and confirmed for the game (https only), for Companion's link rows. */
  links?: { official?: string; patchNotes?: string; trophies?: string; maps?: string }
  sources: SourceDef[]
  /** Set only when `sources` is empty: the reason and next step. A registry game with neither fails the registry test. */
  sourceGap?: SourceGap
  /** A game whose PS5 versions the feed knows (a status page, a Steam post, the press) but whose notes no allowed source carries: the
   * index marks it `notesReadable: false` while its newest live PS5 update has no notes, so the app says it can't read this game's
   * notes instead of "No patch notes found yet … we keep looking" (bug-169). Same shape as `sourceGap`; the key goes by itself once notes appear. */
  notesGap?: SourceGap
  /** A public address of the studio's own notes or news page (https), never read by machine. The index carries it as `notesLink` while
   * the game's newest live PS5 update has no notes, so the app can link out ("Official news page") instead of showing nothing. A
   * general page: it may not list that update, so it never counts as coverage and never earns "Patch notes linked." (that needs a
   * release's own `links.ps5Page`). */
  notesLink?: string
}

export interface Registry {
  version: number
  shared: SourceDef[]
  games: Record<string, RegistryGame>
}

export const registry = registryJson as unknown as Registry

export const steamAppIdOf = (s: SourceDef) => {
  const m = s.url.match(/\/app\/(\d+)/)
  return m ? Number(m[1]) : null
}
