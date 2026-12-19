// bug-211: which news stories a game's page leads with. A deal or shopping story ("Ghost of Yōtei drops to $49 at Amazon",
// "where to pre-order") is not news about the game: it sinks below real stories and is dropped once three real ones exist.
// Titles only; the order inside each group stays newest first. No source name is read or shown.
export const DEAL_TITLE = /\b(?:deals?|discount(?:s|ed)?|price (?:drop|cut|slash|hike)s?|slashed|cheap(?:er|est)?|bargains?|save (?:up to )?[$£€]?\d+|\d+\s?% off|(?:on|for) sale|sale prices?|[a-z]+ sale|where to (?:buy|pre-?order)|pre-?orders?|best (?:buy|prices?)|amazon|walmart|gamestop|target deal|black friday|cyber monday|prime day|bundle|coupon|gift guide)\b/i

/** A real update, DLC, date, trailer or announcement outranks a plain mention even when it says "pre-order". */
const KEEPER = /\b(?:update|patch|hotfix|dlc|expansion|season|release date|delayed|delay|trailer|gameplay|revealed?|announce[sd]?|launch(?:es|ed)?|out now|review|roadmap|free weekend)\b/i

export const isDealStory = (title: string) => DEAL_TITLE.test(title) && !KEEPER.test(title)

export const rankNews = <T extends { title: string }>(items: T[], keepDeals = 3): T[] => {
  const real = items.filter((i) => !isDealStory(i.title))
  const deals = items.filter((i) => isDealStory(i.title))
  return real.length >= keepDeals ? real : [...real, ...deals]
}
