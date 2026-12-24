// bug-216 (Jun, beta 8: Silksong's "Trailer" carried an Xbox mark, Dimensionals' "Launch Trailer" a Steam mark): the order of a game's videos.
// Launch trailers first, then other trailers, then the rest; a video whose own name says it is for another platform goes last.
// Marks inside a picture are not in IGDB's data, so only a name that says the platform can be told apart; the others stay in IGDB's order.
const OTHER_PLATFORM = /\b(xbox|steam|nintendo|switch|epic games|game ?pass|pc version|windows|mac(?:os)?|stadia)\b/i
export const videoRank = (name: string) => (OTHER_PLATFORM.test(name) ? 3 : /launch/i.test(name) ? 0 : /trailer/i.test(name) ? 1 : 2)
