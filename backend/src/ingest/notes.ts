import { readFileSync } from 'node:fs'
import { SOURCE_NAMES } from '../quality.ts'
import type { NoteCategory, NoteItem, NoteSection, Platform } from '../types.ts'

// Turns a post body (Steam BBCode, feed HTML or plain text) into grouped notes.
const ENTITIES: Record<string, string> = { amp: '&', lt: '<', gt: '>', quot: '"', apos: "'", nbsp: ' ', '#39': "'" }
const decode = (s: string) =>
  s
    .replace(/&#(\d+);/g, (_, n) => String.fromCodePoint(Number(n)))
    .replace(/&#x([0-9a-f]+);/gi, (_, n) => String.fromCodePoint(Number.parseInt(n, 16)))
    .replace(/&([a-z0-9#]+);/gi, (m, n) => ENTITIES[n.toLowerCase()] ?? m)

/** Lines of their own around a span the post itself marked as a spoiler; extractNotes turns what lies between them into the items' spoiler flag. */
const SPOILER_MARK = '\uE002'
const SPOILER_END = '\uE003'
/** In front of words the post marked inline ([spoiler]…[/spoiler] inside a line): the whole line is flagged and stays one line, never split. */
const SPOILER_INLINE = '\uE004'

export const toLines = (body: string) =>
  decode(
    body
      .replace(/\r/g, '')
      // An escaped bracket ("the \[Fishing Festival] event") is the studio's own text, never a tag: hold it aside so the tag
      // stripping below can't take the words with it (bug-092; since #673 "[Fishing Festival]" read as a tag with an attribute).
      .replace(/\\\[/g, '\uE000')
      .replace(/\\\]/g, '\uE001')
      // Platform tags look like BBCode; keep them as "PC:" so they survive tag stripping.
      .replace(/\[(PC|PS5|PS4|Xbox|Xbox Series X\|?S)\]/gi, '$1:')
      // A list item that is itself a small heading ("[*] [h3]Animal petting[/h3]") is an item.
      .replace(/(\[\*\]|<li[^>]*>)\s*(?:\[h\d\]([\s\S]*?)\[\/h\d\]|<h\d[^>]*>([\s\S]*?)<\/h\d>)/gi, (_, li, a, b) => `${li}${a ?? b}`)
      .replace(/\[\/list\]|\[\/olist\]|<\/ul>|<\/ol>/gi, '\n§end\n')
      .replace(/\[h\d\]([\s\S]*?)\[\/h\d\]/gi, '\n## $1\n')
      // A line that is only bold ("[b]Multiplayer Balance – Nik Skandaro [/b]", with or without a colon) is the post's own sub-heading: Steam
      // and feed posts use bold lines where other posts use heading tags. A bold lead-in to a sentence on the same line stays text.
      .replace(/^[ \t]*(?:\[p\])?[ \t]*\[b\]([^\[\]\n]{2,70}?)\s*:?\s*\[\/b\][ \t]*:?[ \t]*(?:\[\/p\])?[ \t]*$/gim, '\n## $1\n')
      .replace(/<p[^>]*>\s*<(b|strong)>([^<]{2,70}?)\s*:?\s*<\/\1>\s*:?\s*<\/p>/gi, '\n## $2\n')
      // A studio's own [spoiler] span: the lines inside it are marked, so they stay behind the player's spoiler switch (R-5).
      .replace(/\[spoiler\]([\s\S]*?)\[\/spoiler\]/gi, (_, inner: string) => (inner.includes('\n') ? `\n${SPOILER_MARK}\n${inner}\n${SPOILER_END}\n` : `${SPOILER_INLINE}${inner}`))
      .replace(/<h\d[^>]*>([\s\S]*?)<\/h\d>/gi, '\n## $1\n')
      .replace(/\[\*\]|<li[^>]*>/gi, '\n- ')
      .replace(/<br\s*\/?>|<\/p>|<\/li>|<\/div>|\[\/?p\]|\[\/?list\]|\[\/?olist\]/gi, '\n')
      .replace(/\[img\][\s\S]*?\[\/img\]|\[previewyoutube[^\]]*\][\s\S]*?\[\/previewyoutube\]/gi, '')
      .replace(/\[\/\*\]/g, '')
      .replace(/\[\/?[a-z0-9]+(?:[= ][^\]]*)?\]/gi, '')
      .replace(/<[^>]+>/g, ''),
  )
    .replace(/\uE000/g, '[')
    .replace(/\uE001/g, ']')
    // A diamond marker ("🔸 Fixed …") starts a list item even mid-line: several such items run together on one line are split
    // apart, so each is its own note item (Stellar Blade 1.2.0, Knock on the Coffin Lid; Ezra's tips read, 7 Dec 2026).
    .replace(/[ \t]+(?=[🔸🔹🔶🔷]\uFE0F?[ \t]*\S)/gu, '\n')
    .split('\n')
    .map((l) => l.replace(/\s+/g, ' ').trim())
    .filter(Boolean)

const PS5 = /\b(PS5|PlayStation\s*®?\s*5)\b/i
const PRO = /\bPS5\s*Pro\b|PlayStation\s*®?\s*5\s*Pro/i
const PC = /^\s*(\[PC\]|PC:|\(PC\))|\bPC only\b|\(PC\)/i
const XBOX = /\bXbox Series\b|^\s*(\[Xbox\]|Xbox:)/i

// Shared with ios/tools/build_fixtures.py so the bundled fixtures follow the same rules.
const TERMS = JSON.parse(readFileSync(new URL('./platform-terms.json', import.meta.url), 'utf8')) as Record<'pcNames' | 'pc' | 'ps5' | 'xboxSeries' | 'consoles', string[]>
const any = (list: string[]) => new RegExp(list.map((p) => `(?:${p})`).join('|'), 'i')
const NAMES = { pc: any([...TERMS.pcNames, ...TERMS.pc]), ps5: any(TERMS.ps5), xboxSeries: any(TERMS.xboxSeries), consoles: any(TERMS.consoles) }

// "PlayStation" not followed by a generation, and "PSN": the weak PS5 terms.
const BARE_PLAYSTATION = /\bPlayStation\b(?!\s*®?\s*[45]\b)|\bPSN\b/gi

const PC_PLAYSTATION_PAIR = /\bPC\s*(?:and|&|\/|,|or|\+)\s*PlayStation|\bPlayStation\s*(?:and|&|\/|,|or|\+)\s*PC\b/i

/**
 * Which platforms an item is about, or undefined for every platform. A section heading ("PC",
 * "PS5 fixes") decides for its items; otherwise the item's own words do. PC-only words (FrameGen,
 * DLSS, AMD, Steam Deck, mouse and keyboard…) tag it PC unless it also names a console.
 */
export const platformsFor = (text: string, section?: Platform[], steamOnly = false): Platform[] | undefined => {
  if (section) return section
  const p: Platform[] = []
  // On a Steam-only release a line that says only "PlayStation" or "PSN" (SDK, trophies, friends, account link) is about
  // the PC build, not PS5 content: it tags PC (Quinn, r052-steam-playstation-tag).
  // Not when the line also names another console, or pairs PC with PlayStation ("PC and PlayStation"): Steam posts for games that
  // are on PS5 write their fixes that way, and those stay PS5 content.
  const weakOnly = steamOnly && NAMES.ps5.test(text) && !NAMES.ps5.test(text.replace(BARE_PLAYSTATION, '')) && !NAMES.xboxSeries.test(text) && !NAMES.consoles.test(text) && !/\bSwitch\b/i.test(text) && !PC_PLAYSTATION_PAIR.test(text)
  const ps5 = weakOnly ? false : NAMES.ps5.test(text)
  const xbox = NAMES.xboxSeries.test(text)
  if (ps5) p.push('ps5')
  if (weakOnly || PC.test(text) || (NAMES.pc.test(text) && !NAMES.consoles.test(text))) p.push('pc')
  if (xbox) p.push('xboxSeries')
  return p.length ? p : undefined
}

/** A line tagged for PC and no console. */
export const isPcOnly = (platforms: Platform[] | undefined) => !!platforms?.length && platforms.every((p) => p === 'pc')

/** The kind of change a section lists, from its title. Fixes win over new when a title says both ("Fixes and additions"). */
export const categoryOf = (title: string): NoteCategory =>
  /\b(fix(es|ed)?|bug\s*fix(es)?|bugs?|crash(es)?|stability|resolved)\b/i.test(title)
    ? 'fixed'
    : /\b(balanc\w*|tuning|tweaks?|nerfs?|buffs?|adjustments?|difficulty)\b/i.test(title)
      ? 'balance'
      : /\b(new|added|additions?|features?|content|introduc\w*|improvements?|enhancements?|highlights?)\b/i.test(title)
        ? 'new'
        : 'other'

// mf-04: words that make a "reduced"/"increased" line a setting or presentation change, not a change to how the game plays.
const PRESENTATION = /\b(interaction prompts?|volumes?|sound|audio|music|voice[- ]?over|subtitles?|captions?|fonts?|text size|menus?|hud|ui|cursor|icons?|tooltips?|camera|resolution|frame ?rate|fps|textures?|lighting|shadows?|brightness|colou?rs?|cutscenes?|loading screens?|animations?)\b/i
// A line that says a fault is gone: a fix verb, a "bug fixes" label, or "no longer / now correctly" beside a fault word.
const FIX_VERB = /^(?:(?:minor|small|various|several|multiple|some|many|other|general|more)\s+)?(?:(?:bug|stability|crash|localization|localisation|text)\s+)?(?:fix(?:ed|es|ing)?|resolved|resolves|corrected|corrects|addressed|addresses|prevented|prevents|patched)\b(?!\s+(?:price|rate|camera|position|cost|amount|damage|time|point))/i
const FIXED_WORD = /\bfixed\b(?!\s+(?:price|rate|camera|position|cost|amount|damage|time|point))|\bfix(?:es)?\s+(?:an?|the|for|issues?|some|where|many|several)\b/i
const FAULT_GONE = /\bno longer\b[^.]{0,70}\b(?:crash\w*|freez\w*|hang\w*|stuck|softlock\w*|overlap\w*|clip\w*|disappear\w*|flicker\w*|falls? through|appears? (?:black|wrong|broken)|leads? to a crash)\b|\b(?:crash\w*|freez\w*|stuck|softlock\w*)\b[^.]{0,70}\bno longer\b/i

/** The first words of a line, with a list mark ("2.", "・", "(Spoiler)"), and a short "Label:" or "Label -" in front, taken off. */
const stripLead = (text: string): string[] => {
  const bare = text.replace(/^[\s·•・*\-–—]+/, '').replace(/^(?:\d{1,3}[.)]|\([^)]{1,12}\)|\[[^\]]{1,12}\])\s*/, '')
  return [bare, bare.replace(/^[^:.!?]{1,40}:\s+(?=\S)/, ''), bare.replace(/^[^:.!?]{1,40}\s[-–—]\s+(?=\S)/, '')]
}

// bug-298: a line that opens with a plain fix word. Narrower than FIX_VERB, because it overrules the studio's own heading: no "Prevents …" (a
// perk can prevent things), no "Addressed", no mixed label ("Bug fixes and balance adjustments"), no "Fixed-rate", "Fixed 60 fps" "Fixed camera" or "Fixed Assets: …".
export const PLAIN_FIX = /^(?:(?:bug\s?)?fix(?:e[ds])?|resolved|corrected)\b(?!\s*(?:and\b|&|\/|,|-\w|\d))(?!\s+(?:price|rate|camera|position|cost|amount|damage|time|point|seed|range increase|assets?\s*:)(?!\w))/i

/**
 * bug-313 (Assassin's Creed Valhalla 1.8.0 "Lists 20 new changes", led by "IMPORTANT NOTE: …" and "For players that have already completed …,
 * you'll need to …"): a line that only tells the player something is a note, never a change, whatever heading it sits under. Three kinds:
 * a line labelled a note or a comment ("Note:", "Dev Note:", "Please note that …"), a call to do something with the game or the studio
 * ("Make sure …", "If you encounter any issues, …"), and what some players must do ("For players who …, you'll need to …").
 * A labelled line that goes on to say what was changed ("Important: Fixed a crash", "Note: No longer increases lunge range.") stays a change.
 */
const NOTE_LABEL = /^[^\p{L}\p{N}]*(?:(?:important|quick|developer['’]?s?|developers['’]?|dev|devs|designer['’]?s?|design|special|side|additional|general|another|final|editor['’]?s)\s+)?notes?\s*(?:[:：]|\s[-–—]\s)|^[^\p{L}\p{N}]*(?:please |kindly |also |do |players should )?(?:take )?note\s+that\b|^[^\p{L}\p{N}]*(?:please|kindly) (?:take )?note\b|^[^\p{L}\p{N}]*(?:important|attention|reminder|heads[- ]up|warning|caution|disclaimer|notice|dev(?:eloper)? comments?|n\.?b\.?)\s*[:：!]/iu
const INSTRUCTION = new RegExp(
  '^[^\\p{L}\\p{N}]*(?:' +
    [
      "for (?:those|players|anyone|everyone)(?: of you)? (?:who|that)\\b[^.]{0,160}\\b(?:you(?:['’]ll| will)? (?:first )?(?:need|have) to|you must|please)\\b",
      "if you(?:['’]re| are|['’]ve| have)? (?:still )?(?:encounter(?:ed|ing)?|experienc(?:e|ed|ing)|run(?:ning)? into|com(?:e|ing) across|notic(?:e|ed|ing)|find|found|hav(?:e|ing)|fac(?:e|ed|ing)|get(?:ting)?|see)\\s+(?:any|an|some|further|other|more|a)?\\s*(?:new |other |further |technical |more )?(?:issues?|problems?|bugs?|questions?|feedback|trouble|difficulties|crash(?:es)?)\\b(?=[^.]*\\b(?:please|let us|report|contact|reach|tell us|send|try|feel free|don['’]?t hesitate|do not hesitate|you can|check|verify|join|submit|post|restart|email)\\b)",
      '(?:please )?(?:make|be) sure (?:to|you|your|that you)\\b',
      "(?:please )?(?:don['’]?t forget|do not forget|remember) (?:to|that)\\b",
      'please (?!fix|add)(?:be (?:aware|advised|patient)|keep in mind|continue|keep|let us|report|contact|visit|check|see|refer|restart|update|back ?up|download|verify|try|look|get in touch|consider|send|use|do|don|feel|leave|read|remember|stay|bear|understand|know|join|enjoy|proceed)\\b',
    ].join('|') +
    ')',
  'iu',
)
/** What a labelled line says after its label, when that is a change in itself. */
const LABELLED_CHANGE = /^[^:：!]{0,30}[:：!)\]]+\s*(?:(?:we(?:['’]ve| have)?|this|it)\s+)?(?:re-?)?(?:fix(?:ed|es)?|add(?:ed|s)|remov(?:ed|es)|increas(?:ed|es)|decreas(?:ed|es)|reduc(?:ed|es)|chang(?:ed|es)|adjust(?:ed|s)|improv(?:ed|es)|resolv(?:ed|es)|disabl(?:ed|es)|enabl(?:ed|es)|implement(?:ed|s)|introduc(?:ed|es)|replac(?:ed|es)|updat(?:ed|es)|rework(?:ed|s))\b|^[^:：!]{0,30}[:：!]+\s*(?:now\b|(?:\S+ ){0,4}(?:no longer|can now)\b)[^.]{0,90}\.?\s*$|(?:[.!]|\s[-–—])\s*Fixed\.?\s*$|^[^:：!]{0,30}[:：!]+\s*(?!.{0,40}\bfrom now\b|players now found)(?:\S+ ){1,6}now \S[^.]{0,90}\.?\s*$|^[^:：!]{0,30}[:：!]+\s*you (?:can|may) now\b[^.]{0,120}\.?\s*$|[.!:]\s*•\s*\S/iu
export const isPlayerNote = (text: string) => (NOTE_LABEL.test(text) && !LABELLED_CHANGE.test(text)) || INSTRUCTION.test(text)

/** bug-313: how big the download is ("PlayStation®5: 5.26 GB", "Patch Size: 12 MB") is not a change. Only a bare label and a size: "Reduced build size by 6.2 GB" is a change. */
const SIZE_VALUE = "(?:approx(?:imately|\\.)?|about|around|[~≈])?\\s*\\d[\\d.,]*\\s?(?:GB|MB|GiB|MiB)"
const SIZE_PLACE = '(?:patch|update|download|file|hotfix|title update)?\\s*sizes?|downloads?|ubisoft connect|steam|epic(?: games)?(?: store)?|microsoft store|windows(?: pc)?|pc|xbox(?: one| series)?|playstation|ps ?[45]|(?:nintendo )?switch(?: 2)?|stadia|consoles?|all platforms|uplay|gog|mac(?:os)?'
const SIZE_LINE = new RegExp(`^[^\\p{L}\\p{N}]*(?:${SIZE_PLACE})\\b[^:：=.!?]{0,45}?\\s*[:：=–—-]+\\s*${SIZE_VALUE}(?![\\p{L}])(?:\\s*[-–—|/,]?\\s*(?:\\([^)]*\\)|with [^.]{0,40}|for [^.]{0,40}|on [^.]{0,40}|or (?:less|smaller)))?[\\s.]*$`, 'iu')
/** PC system requirements use the same shape ("PC: 16 GB RAM"); they never match, because nothing but a size may follow. */
export const isSizeLine = (text: string) => SIZE_LINE.test(text)

/** A size line goes when it says nothing a PS5 player can't already see: the app shows the PS5 size in Details, and the other platforms' sizes are
 *  no use on a PS5. A size the feed holds nowhere else ("Patch size: ~500MB") stays, as a note. */
export const withoutSizeLines = <T extends { items: NoteItem[] }>(sections: T[], ps5SizeKnown: boolean): T[] =>
  sections
    .map((s) => ({ ...s, items: s.items.filter((i) => !isSizeLine(i.text) || (!ps5SizeKnown && (mentionsPs5(i.text) || !NAMES.pc.test(i.text) && !/\b(?:xbox|switch|ps ?4|playstation\s*®?\s*4|stadia|windows|uplay|ubisoft connect|steam|epic|pc)\b/i.test(i.text)))) }))
    .filter((s) => s.items.length)

/**
 * bug-313: a line that states a combat or tool figure is a balance change even when its heading is a weapon's name: an old and a new number
 * beside a stat ("(With None) x1 → x1.16 base damage"), a multiplier tied to a stat ("Now has x1 animation speed when speed stat is 76.4"),
 * or what a skill now gives ("Now grants +0.2 Evasion per level", "No longer increases Stealth Damage").
 */
const STAT = '(?:damage|dmg|health|hp|armou?r|resistance|evasion|stamina|cooldown|attack speed|movement speed|animation speed|fire rate|rate of fire|recoil|magazine|mag size|crit(?:ical)?|multiplier|dps|knockback|stagger|stun duration|reload)'
const TUNED_FIGURE = [
  new RegExp(`\\d%?\\s*(?:→|=>|->|➜|➔)\\s*[x×]?[+-]?\\d(?:[^.]|\\.\\d){0,60}\\b${STAT}\\b`, 'i'),
  new RegExp(`\\b${STAT}\\b(?:[^.]|\\.\\d){0,60}?\\d%?\\s*(?:→|=>|->|➜|➔)\\s*[x×]?[+-]?\\d`, 'i'),
  new RegExp(`^now (?:has|deals?|grants?|gives?|does)\\b[^.]{0,20}?[x×+-]?\\d[\\d.]*%?[^.]{0,20}\\b${STAT}\\b`, 'i'),
  new RegExp(`^no longer (?:increases|decreases|reduces|grants|boosts) (?:[\\w-]+ ){0,2}${STAT}\\b`, 'i'),
]
const isTunedFigure = (t: string) => t.length <= 200 && TUNED_FIGURE.some((r) => r.test(t))

/**
 * bug-328 (Control Resonant 1.4.0 "Reduced artifacts in the opening credits", "Adjusted many areas … to stop players from getting out of bounds"):
 * the opening verb alone made a line balance. What the verb acts on decides first. Three narrow kinds, each only for a line that opens with a tuning verb:
 * less of a fault ("Reduced stuttering when …") and a change made to end one ("Adjusted collision … to prevent players getting stuck") are fixes; load
 * times, memory and processor use are neither a fix nor a game value. A line that names a stat before its "to prevent" keeps its type: the stat did change.
 */
const LESS_OF = '^(?:(?:slightly|further|greatly|significantly|drastically|somewhat|massively)\\s+)?(?:reduced|reduces|decreased|lowered|minimi[sz]ed)\\s+'
const SOME_OF = "(?:(?:the|some|any|a|of|many|various|several|certain|potential|possible|occasional|overall|frequent|temporary|random|minor|amount|number|frequency|severity|likelihood|chances?|risk|instances|occurrences?|rate|cases|and|visual|visible|graphical|text|texture|shadow|camera|audio|network|server|client|input|micro|object|lod|image|screen|ui|in-game|frame|cpu|noticeable|excessive|unwanted|general|performance)\\s+){0,6}"
const LESS_FAULT = [
  new RegExp(`${LESS_OF}${SOME_OF}(?:micro-?)?(?:stutter(?:s|ing)?|flicker(?:ing|s)?|hitch(?:es|ing)|jitter(?:ing)?|pop-?(?:in|ping)|clipping|z-fighting|ghosting|desyncs?|rubber-?banding|glitch(?:es|ing)?|crash(?:es|ing)|(?:micro-?)?freezes|soft-?locks?|lag(?! (?:time|compensation))(?:ging|s)?|memory leaks?|crash frequency|frame drops?|(?:driver|game) crashes|issues?)\\b(?!\\s+(?:damage|zone|site|grenade|chance|duration|effect|radius))`, 'i'),
  new RegExp(`${LESS_OF}${SOME_OF}(?:(?:visual|graphical|rendering|lighting|shadow|compression|volumetric|ghosting)\\s+art[ei]facts?\\b|art[ei]facts?\\b[^.]{0,30}\\b(?:credits|screens?|sky|shadows?|reflections?|lighting|textures?|rendering|cutscenes?))`, 'i'),
]
const TUNES = /^(?:(?:slightly|further|greatly|significantly)\s+)?(?:adjust(?:ed|s)|reworked|tuned|increas(?:ed|es)|decreas(?:ed|es)|reduc(?:ed|es)|lowered|raised|rebalanced|changed)\b/i
const TO_END_A_FAULT =
  /\b(?:to|so as to|in order to)\s+(?:help\s+)?(?:better\s+)?(?:prevent|stop|avoid|fix|address|resolve|eliminate|remove|reduce)\b[^.:]{0,110}?\b(?:(?:get(?:ting)?|be(?:ing|coming)?|become)\s+(?:\w+\s+)?stuck|stuck|out[- ]of[- ]bounds|clipping|soft-?lock\w*|crash(?:es|ing)|fall(?:ing)?\s+(?:through|out of)|progression\s+(?:block\w*|break\w*|issues?)|block(?:ing|ed)?\s+progress\w*|overlap(?:s|ping)?|cut off|(?:navigation|collision|visual|clipping|pathing|minor|various)\s+(?:issues?|bugs?)|(?:occasional\s+)?bugs?|stutter\w*|flicker\w*)\b/i
const LESS_LOAD = new RegExp(`${LESS_OF}(?:(?:the|overall|initial|in-game|some|a|amount|of|game|game['’]s|system|cpu|extraction|level|map|world|terrain|texture|system|video|peak|general)\\s+){0,5}(?:load(?:ing)?\\s+times?|(?:cpu|gpu)(?:\\s+and\\s+(?:memory|vram|ram|cpu|gpu))?\\s+cost|(?:memory|vram|ram|cpu|gpu|disk|bandwidth)(?:\\s+and\\s+(?:memory|vram|ram|cpu|gpu))?\\s+(?:usage|use|footprint|load|consumption|overhead|used|requirements)|save file sizes?|file sizes?|(?:build|install(?:ation)?|download)\\s+sizes?|draw calls)\\b`, 'i')
/** How words read, not how the game plays: the text itself is what was adjusted ("Adjusted some quest text to better explain …"). */
const TEXT_OBJECT = /^(?:(?:slightly|further)\s+)?(?:adjusted|increased|decreased|reduced|reworked|changed|lowered|raised)\s+(?:(?!and\b|or\b|for\b|to\b|of\b|on\b|in\b|from\b|with\b)[\p{L}'’-]+\s+){0,4}(?:texts?|wording|typography|button prompts?|(?:size|length|width|spacing|position) of (?:the )?(?:[\p{L}-]+ ){0,2}texts?)\b/iu
const FOR_PERFORMANCE = /\b(?:to (?:further )?(?:improve|increase|boost|optimi[sz]e|help(?: with)?)|for (?:better|improved|a (?:small|slight))?)\s*(?:(?:the|overall|game|visual|rendering|server|better|general)\s+){0,2}(?:performance|frame ?rates?|fps|readability|legibility)\b(?! of)/i
const STAT_WORD = new RegExp(`\\b${STAT}\\b`, 'i')
const STAT_NEXT = new RegExp(`^\\s+(?:[\\w-]+\\s+)?${STAT}\\b`, 'i')
const VALUE_BEFORE = new RegExp(`\\b(?:${STAT}|range|values?|prices?|costs?)\\b`, 'i')
const notBalance = (text: string): NoteCategory | undefined => {
  // "Unfortunately I wasn't able to fix all the reported bugs" says the opposite.
  if (text.length > 300 || /\b(?:was|were|is|are)(?:n['’]?t| not) able to\b|\bunable to (?:fix|address|resolve)\b|\bcould(?:n['’]?t| not) (?:fix|address|resolve)\b/i.test(text)) return undefined
  const [bare = text, labelled = text] = stripLead(text)
  for (const t of [bare, labelled]) {
    // A game value in the line wins ("Reduced Ghosting cooldown"); in a line about text, only one in the part after a colon, where a second change starts.
    if (LESS_FAULT.some((r) => r.test(t) && !STAT_NEXT.test(t.slice(r.exec(t)![0].length)))) return 'fixed'
    if (LESS_LOAD.test(t)) return 'other'
    if (TEXT_OBJECT.test(t)) return /[:：](?:.*\b(?:disabled|enabled|heals|deals)\b)/i.test(t) || STAT_WORD.test(/[:：](.*)/.exec(t)?.[1] ?? '') ? undefined : 'other'
    const p = TUNES.test(t) ? FOR_PERFORMANCE.exec(t) : null
    if (p && !VALUE_BEFORE.test(t) && !/\b(?:attacks?|jump|strikes?|powerful|damage)\b/i.test(t)) return 'other'
    const m = TUNES.test(t) ? TO_END_A_FAULT.exec(t) : null
    if (m && !VALUE_BEFORE.test(t.slice(0, m.index)) && !/\b(?:difficulty|too (?:weak|strong|powerful|easy|hard))\b/i.test(t)) return 'fixed'
  }
  return undefined
}
export const itemCategoryOf = (text: string, section: NoteCategory): NoteCategory => {
  const kind = openingCategoryOf(text, section)
  return kind === 'balance' ? (notBalance(text) ?? kind) : kind
}

/** A section titled "Changes" or "Patch Notes" says nothing about its items, so an item whose own first words name the kind of change decides for itself. */
const openingCategoryOf = (text: string, section: NoteCategory): NoteCategory => {
  // mf-04: a volume, menu or camera change is never a change to how the game plays, whatever its verb or its heading.
  if ((section === 'balance' || section === 'other') && PRESENTATION.test(text) && /^[\s·•・*\-–—\d.)]*(?:adjusted|increased|decreased|reduced|reworked|tuned|lowered|raised|changed)\b/i.test(text) && !/\b(damage|health|cost|cooldown|drop rate|spawn|speed|range|recoil)\b/i.test(text)) return 'other'
  // bug-298: "New content" over a list of "Fixed …" lines (Vampire Survivors 1.15) made 66 fixes count as new things.
  if (section !== 'other') return PLAIN_FIX.test(stripLead(text)[0]!) ? 'fixed' : section === 'new' && isTunedFigure(stripLead(text)[0]!) ? 'balance' : section
  // The line's own first words decide first ("Fixed: crash", "Increased Damage: 10 => 14"). Only when they name no kind do a bullet mark
  // or a short "Label:" before the verb get stripped ("· Dream Dives: Fixed …", "PS5: Fixed …", "Pebble Beach: Fix for …").
  const kind = (t: string): NoteCategory => {
    if (FIX_VERB.test(t)) return 'fixed'
    if (/^(added|adds|new|introduced|implemented|improved|enhanced|now (supports?|includes?|has))\b/i.test(t)) return 'new'
    if (/^(adjusted|increased|decreased|reduced|reworked|tuned|nerfed|buffed|rebalanced|lowered|raised)\b/i.test(t)) return PRESENTATION.test(t) && !/\b(damage|health|cost|cooldown|drop rate|spawn|speed|range|recoil)\b/i.test(t) ? 'other' : 'balance'
    return 'other'
  }
  const [bare = text, labelled = text, dashed = text] = stripLead(text)
  if (kind(bare) !== 'fixed' && isTunedFigure(bare)) return 'balance'
  for (const t of [bare, labelled, dashed]) if (kind(t) !== 'other') return kind(t)
  // Only after the opening words name nothing: the line says plainly that something was fixed, or that a fault is gone.
  // Prose (an intro paragraph, a long sentence, a "we …" opener) is not a change line: only a short one counts.
  if (bare.length > 200 || /^(?:we|today|as|this|these|the most|season|while|our|here|i|hey|edit|a quick|a small|thanks|thank)\b/i.test(bare)) return 'other'
  return FIXED_WORD.test(bare) || FAULT_GONE.test(bare) ? 'fixed' : 'other'
}

const sectionPlatforms = (title: string): Platform[] | undefined => {
  const t = title.trim()
  if (/^(PS5|PlayStation\s*®?\s*5)( Pro)?( specific| fixes| changes)?:?$/i.test(t)) return ['ps5']
  if (/^PC( specific| fixes| changes)?:?$/i.test(t)) return ['pc']
  if (/^Xbox( Series X\|?S)?( specific| fixes| changes)?:?$/i.test(t)) return ['xboxSeries']
  // "Steam Deck", "Find your best Steam Deck settings": a heading about one platform covers its items.
  const named = platformsFor(t)
  return named?.length === 1 ? named : undefined
}

// Studio and Steam promo lines are not changes: sale calls, follow-us and community calls, wishlist or buy prompts, "check
// out our other game", giveaways, greetings and bare thank-yous. A line that states a change is always kept, even when it
// mentions a sale or a thanks ("Thanks for reporting, the door is now fixed"), and "we are aware of X" stays (a known
// issue). Whole lines only; the studio's words are never rewritten. Agreed with Ezra, r052-promo-filter.
const CHANGE_WORD = /\b(fix(?:ed|es)?|add(?:ed|s)?|improv(?:ed|es|ement)s?|remov(?:ed|es)|chang(?:ed|es)|updat(?:ed|es)|resolv(?:ed|es)|reduc(?:ed|es)|increas(?:ed|es)|adjust(?:ed|s)?|correct(?:ed|s)|enabl(?:ed|es)|disabl(?:ed|es)|tweak(?:ed|s)?|rework(?:ed|s)?|crash(?:es)?|bug|aware of|working on|known issue|introduc(?:ed|es|ing)|rebalanc(?:ed|es|ing)|nerf(?:ed|s)?|buff(?:ed|s)?)\b/i
const PROMO_LINE = new RegExp(
  [
    '\\bon sale\\b',
    '\\b\\d+\\s?% off\\b',
    '\\b(?:discount|special offer|limited[- ]time offer|steam sale|daily deal|publisher sale)\\b',
    '\\bfollow (?:us|the (?:dev|studio|team)s?)\\b',
    '\\bfollow .{0,80} on (?:social media|twitter|x|instagram|facebook|tiktok|youtube|twitch|bluesky|steam)\\b',
    '\\b(?:join|visit) (?:us|our|the) .{0,40}(?:discord|community|newsletter|socials?)\\b',
    '\\b(?:subscribe to|sign up for) (?:our |the )?(?:newsletter|channel|mailing list)\\b',
    '\\bwish ?list (?:it|now|today|on steam|the next)\\b|\\bto your wish ?list\\b',
    '\\b(?:buy now|pre-?order(?: \\w+){0,5} now)\\b',
    '\\bcheck out our (?:other|new|latest|upcoming)\\b',
    '\\bgiveaway\\b',
    "\\b(?:merry christmas|happy (?:holidays|new year|halloween)|season'?s greetings)\\b",
    '\\bcontinue your (?:adventure|journey)\\b',
    '^patch notes for\\b.{0,160}\\b(?:are|is) (?:now )?(?:available|live|out)\\b',
    '\\b(?:read|scroll) (?:through|down)\\b.{0,60}\\b(?:list|notes|changes) (?:of|below)\\b|\\bthe list of (?:most )?(?:important )?changes below\\b',
    '^(?:a big |a huge |many |so much )?thank(?:s| you)\\b[^.!?]{0,80}[.!]?$',
    // A call to watch a stream or live event ("Join us this Wednesday at 5 PM CEST for a closer look", "Tune in on Twitch, YouTube or Steam"), bug-099.
    '\\b(?:join us|tune in|watch (?:it |us )?(?:live)?)\\b[^.!?]{0,80}\\b(?:live|streams?|redstreams?|twitch|youtube|\\d{1,2}(?::\\d{2})?\\s?(?:am|pm)\\b|(?:CEST|CET|PST|PDT|UTC|GMT|EST|EDT)\\b)',
    '\\blive on (?:twitch|youtube)\\b',
    // Credits for a poster or illustration, and "art by" lines: not a change.
    '^(?:a (?:big |huge )?|many )?thank(?:s| you)?\\b.{0,300}\\b(?:contributions?|illustrations?|artwork|key art)\\b',
    '^(?:cover |key |original |promo(?:tional)? )?(?:art|artwork|illustration|image|screenshots?)(?: by\\b|:)',
  ].join('|'),
  'i',
)
// Gameplay and in-game store lines can say "on sale" or "discount" without a change word ("Items on sale in the Store display
// the correct price", "Prices are 50% off in the arena"). A line that names the in-game economy is kept, so the rule errs
// towards leaving a promo line in rather than hiding a real note (Quinn, #332).
const GAME_ECONOMY = /\b(?:vendors?|merchants?|shops?|stores?|traders?|stalls?|prices?|gold|coins?|shards?|cost|costs|currency|purchas(?:e|ed|es|able)|bundles?|coupons?|costumes?|outfits?|skins?|no longer|correct(?:ly)?|now (?:have|find|stack|show|display|appear|cost|sell))\b/i
// A news headline that is a sale or merch call is not news (Nadia, r054-news-promo-merch-filter; Quinn on #443: "Get 20% Off",
// "Merch you might have missed", keycaps and figures showed as Official news). Same promo patterns as the note lines, plus
// merchandise words. Only headlines are judged here, never a patch note (those never reach the news table), and hidden
// titles are logged for Quinn. Two guards keep the filter cautious (Quinn's dry run on 8,036 rows, 11 Nov):
// - KEEP_TITLE: a headline that says update, patch, hotfix, out now, launch, release, servers or roadmap is news whatever else
//   it says ("New update for Dragon's Dogma 2 and on sale now!", "Launching on Feb 27! Pre-order now!").
// - Nadia's test (11 Nov, Iris agreed): does the post give the player something to know or do about their game? Free weekends
//   do, so they are kept even beside a sale ("Free weekend + sales up to 60% off!"); milestone thank-yous, soundtracks and every
//   sale ("Franchise Sale", "Anniversary Sale") do not. See docs/decisions/r054-news-promo-merch-filter.md.
// Quinn's leftovers on #461 (dry run at 01359d7, 560 of 8,036 rows): a bare "sales" is business news ("Square Enix sales boost")
// and stays; a thank-you anywhere in the title hides it ("2 Million Wishlists – Thank You!"); a soundtrack is judged before the
// keep-list ("Soundtrack - Out Now!", "Soundtrack Release"); "play for free" is a free weekend by another name.
const KEEP_TITLE = /\b(?:updates?|updated|patch(?:es|ed)?|hotfix(?:es)?|out now|launch(?:es|ed|ing)?|releas(?:e|es|ed)|servers?|roadmap|free (?:play )?weekend|play (?:for )?free)\b/i
const SOUNDTRACK_TITLE = /\b(?:soundtracks?|ost|vinyl)\b/i
const THANKS_TITLE = /\bthank(?:s| you)\b/i
const MERCH_TITLE = /\b(?:merch(?:andise)?|figures?|figurines?|statues?|keycaps?|replicas?|figuarts|plush(?:ies|ie)?|t-?shirts?|hoodies?|apparel|collectibles?|art ?book|sale|(?:anniversary|franchise|holiday|weekend|steam|publisher|seasonal|autumn|summer|winter|spring|fall|midweek|big|launch) sales|(?:official )?store (?:is )?(?:now )?(?:open|live)|(?:now )?available (?:at|on|from) (?:the )?(?:store|shop)|\d+\s?% off|coming soon to the store|black friday|cyber monday|bundle (?:now )?available)\b/i
export const isPromoTitle = (title: string) => {
  if (CHANGE_WORD.test(title)) return false
  if (SOUNDTRACK_TITLE.test(title)) return true
  if (KEEP_TITLE.test(title)) return false
  return PROMO_LINE.test(title) || MERCH_TITLE.test(title) || THANKS_TITLE.test(title)
}

export const isPromoLine = (text: string) => /^\s*https?:\/\/\S+\s*$/i.test(text) || (PROMO_LINE.test(text) && !CHANGE_WORD.test(text) && !GAME_ECONOMY.test(text))

const HAS_WORD = /[\p{L}\p{N}]/u

/**
 * bug-326 (ARC Raiders 2.12.0 "3 changes", the third "See you Topside,"; Darktide 1.14.3 "That's all for today!"): a greeting, a goodbye or a
 * thank-you that says nothing else is never a change. Every clause of the line has to be one, and a line that names a change, a fault, a date
 * or something new, or tells the player to do something, is kept whole. A goodbye with no closing mark may be a name (the perk "Stay Limber").
 */
const SAYS_MORE =
  /\d|[:?"“”>]|^\s*\/|\b(?:new(?! year)|now easier|dropping|next season|corrections?|adjustments?|we(?:['’]ve| have) (?:made|done)|another (?!great)[^.!?]*\b(?:update|patch|hotfix) here|fix\w*|bugs? (?:where|with|that)|patched|hotfix(?:ed)?|address\w*|solv\w*|issues? (?:where|with|that)|crash\w*|stuck|missing|unable|workaround|restart|reboot|download|install|coming|launch\w*|releas\w*|announc\w*|reveal\w*|available|arriv\w*|beta|demo|dlc|free|no longer|(?<!(?:for|until|by|right|till) )now|moved|plays (?:once|twice)|doubled?|shown|buttons?|emotes?|bonus(?:es)?|stats?|servers? (?:are|is|will)|while we work|now (?:be|have|has|able)|will (?:be|now|get|receive)|working on|(?:january|february|april|june|july|august|september|october|november|december|monday|tuesday|wednesday|thursday))\b/i
const WHO = "(?:,? (?:all|everyone|everybody|folks|guys|friends|again|then|there|out there|you all|y['’]?all|together|always|as always))*"
const COURTESY_LEAD = '(?:(?:and|but|so|then|well|ok(?:ay)?|anyway|with that|for now|as always|as usual|once again|again|until then|till then|until next time|in the meantime|finally|lastly|last but not least),? )*'
const GOODBYES = [
  "(?:(?:we|i)(?:['’]ll| will| hope to| can['’]?t wait to) |hope to |be )?see(?:ing)? (?:you|ya|y['’]?all|u)(?![\\p{L}'’])[^.!?]{0,80}",
  `that(?:['’]?s| is) (?:all|it|a wrap)(?: (?:we|i)(?:['’]ve| have)? (?:got|have))?${WHO}(?: (?:for|from|on) [^.!?,;]{1,40})?${WHO}`,
  `(?:until|till) (?:next time|then|we meet again|(?:the )?next (?:one|update|patch|time))${WHO}`,
  'next time',
  `stay (?:tuned|safe|[\\p{L}-]{3,12})(?: and (?:stay )?(?:tuned|safe|healthy|strong|awesome|well))?(?: out there| for (?:more|further|future|the next|updates|news)(?: [\\p{L}]+){0,3})?${WHO}`,
  `take care(?! of (?!your))(?: of yoursel(?:f|ves))?(?: [\\p{L}]+){0,2}${WHO}`,
  'cheers(?: [\\p{L}]+){0,2}',
  'happy [\\p{L}-]+ing(?: [\\p{L}’\'-]+){0,5}',
  'happy (?:holidays|new year|anniversary|easter|halloween|birthday|weekend|friday|trails|gaming|valentine[’\']?s(?: day)?|lunar new year)(?: [\\p{L}]+){0,3}',
  "have (?:lots of fun|(?:some |much )?fun|an? (?:\\p{L}+ and )?(?:great|nice|good|wonderful|lovely|fun|safe|fantastic|cozy|amazing|awesome|blast))(?: [\\p{L}’'-]+){0,8}",
  `good (?:luck|hunting|night|bye|game)(?: [\\p{L}’'-]+){0,6}`,
  "best of luck(?: [\\p{L}’'-]+){0,6}",
  "enjoy(?:,? (?:and|(?:playing|the|this|your|our|it|yourselves|these) ?(?:game|update|patch|hotfix|changes|improvements|updates|weekend|day|ride|fun|hunt|show|holidays)?)(?: [\\p{L}’'-]+){0,5})?",
  "(?:(?:best|kind|warm|kindest|warmest)? ?regards|best wishes|sincerely|yours (?:truly|sincerely)|much love|with love|love|lots of love|all the best|farewell|goodbye|bye(?: bye)?|godspeed|safe travels)(?: [\\p{L}’'-]+){0,3}",
  "(?:(?:we|i) )?(?:really |sincerely |all )?hope (?:that )?(?:you|everyone|to)(?:['’]ll| will| all)? (?:continue to |have |be |keep |still )?(?:enjoy\\w*|fun|a (?:great|good|nice|wonderful) time|like it)[^.!?]{0,80}",
  "(?:we|i) (?:really |truly |greatly |deeply |all )?(?:appreciate|love|thank) (?:you|your|all|everyone|it|the (?:support|feedback|patience))\\b[^.!?]{0,80}",
]
const GOODBYE_CLAUSE = new RegExp(`^${COURTESY_LEAD}(?:${GOODBYES.join('|')})$`, 'iu')
/** "Thanks to your reports, we've …" and "Thanks to X, the game is now in German" tell something; "Thanks to everyone who …" and "Thank you for …" don't. */
const THANKS_CLAUSE = new RegExp(`^${COURTESY_LEAD}(?:(?:a )?(?:very |really )?(?:big|huge|massive|special|many|so much|heartfelt|sincere|warm|million) )?thank(?:s| ?you)?\\b(?!-)(?! (?:(?:so much |again )?to (?!everyone|everybody|all|you\\b|those (?:of you|who|that)\\b|our (?:players|community|fans))|you to (?!everyone|everybody|all|you\\b|those (?:of you|who|that)\\b|our (?:players|community|fans))))(?![^]*,\\s*(?:and |but |so )?(?:we|i|it|this|here|now|our|please|you|the|today)\\b)[^]{0,200}$`, 'iu')
const GREETING_CLAUSE = /^(?:hello|hi|hey|heya|hiya|howdy|ahoy|greetings|dear|good (?:morning|evening|afternoon|day)|welcome(?! (?:to|back to)))(?:,? (?:there|to|and|of|the|all|our|my|you|[\p{L}\p{N}#™®’'.&-]+)){0,6}$/iu
/** "Hey, sometimes Butcher doesn't suck…", "Hi everyone, it's Jens again", "Hi, a small patch": more than a greeting. */
const GREETING_SAYS = /n['’]t\b|\b(?:it|that|here|he|she|there|what)['’]s\b|\b(?:is|are|was|has|have|update|patch|sometimes|made|we)\b/i
/** What a goodbye may call the player after a comma: "See you out there, Captains", "That's all for now, folks". */
const ADDRESSEE = /^(?:(?:my|dear|fellow|you) )?(?:\p{Lu}[\p{L}’'-]*(?: \p{Lu}[\p{L}’'-]*)?|[\p{L}-]+s|everyone|everybody|all|folks|friend)$/u
const CLOSING_MARK = /[!,.…~)\p{Extended_Pictographic}]\s*$|<3\s*$/u
const trimEdges = (t: string) => t.replace(/^[^\p{L}\p{N}]+|[^\p{L}\p{N}]+$/gu, '')
const isCourtesyClause = (t: string) => GOODBYE_CLAUSE.test(t) || THANKS_CLAUSE.test(t) || (GREETING_CLAUSE.test(t) && !GREETING_SAYS.test(t))
const isCourtesySentence = (sentence: string): boolean => {
  const s = trimEdges(sentence)
  if (!s || isCourtesyClause(s)) return true
  // "Stay safe and good luck", "That's all for now, thanks for reading", "See you soon, Runner": each part on its own.
  const parts = s.split(/\s*(?:,|;|\s[-–—]\s|\s(?:and|&)\s)\s*/u).map(trimEdges).filter(Boolean)
  return parts.length > 1 && isCourtesyClause(parts[0]!) && parts.slice(1).every((p) => isCourtesyClause(p.replace(/^(?:and|&) /i, '')) || ADDRESSEE.test(p))
}
export const isCourtesyLine = (text: string): boolean => {
  const t = text.replace(/\s+/g, ' ').trim()
  if (t.length > 260 || SAYS_MORE.test(t.replace(/<3|[:;]['’]?[)D(P]/g, '')) || CHANGE_WORD.test(t)) return false
  if (!CLOSING_MARK.test(t) && !/\b(?:see (?:you|ya)|that['’]?s all|thank)/i.test(t)) return false
  return t.split(/(?<=[.!?…])\s+/u).every(isCourtesySentence) && HAS_WORD.test(t)
}

/**
 * bug-332 step 1. A link that lost its address ("YouTube", "Read the full patch notes here.") tells nothing, and Playscribe has its own link row, so
 * the line leaves. Every sentence of it has to send the reader somewhere; one that also tells a change, a fault or news stays a change.
 */
const SITES = /\b(?:twitter|facebook|instagram|tik ?tok|discord|you ?tube|twitch|(?:sub)?reddit|blue ?sky|vk|weibo|bilibili|patreon|linktree|newsletter|web ?site|official site|steam (?:community|forums?|page|group|hub|discussions))(?=\b|[A-Z])/gi
/** Words that may stand beside a site's name in a row of links, and the sites whose names are everyday words. */
const ROW_WORDS = /\b(?:x|steam|threads|wiki|blog|forums?|on|and|or|our|my|the|us|you|join|follow|visit|subscribe|to|go|official|formerly|page|account|channels?|server|profile|link|links)\b/gi
/** "Discord Rich Presence", "Twitch Drops" and "Steam Deck Support" are features of the game. */
const SITE_FEATURE = /\b(?:rich|presence|integration|support|drops?|log-?in|invites?|overlay|activity|button|icon|friends?|deck|workshop|cloud|achievements?|chat|streamers?|streaming|streams?|extension|rewards?|codes?|mode|skins?|emotes?|library|client|folder|new|game|issues?|name|names|menu|options?|items|members)\b/i
/** "YouTube", "🌐 Twitter (X)", "Twitter - Facebook - Discord", "G2G Instagram": names of sites, each with at most three capitalised words beside it. */
const isSiteRow = (t: string) => {
  const sites = t.match(SITES)?.length ?? 0
  if (!sites || SITE_FEATURE.test(t) || CHANGE_WORD.test(t) || /[.?]\s+\p{L}/u.test(t) || /\d\s*%/.test(t)) return false
  const rest = t.replace(SITES, ' ').replace(ROW_WORDS, ' ').match(/[\p{L}\p{N}][\p{L}\p{N}’'.-]*/gu) ?? []
  return rest.length <= 3 * sites && rest.every((w) => /^[\p{Lu}\p{N}]/u.test(w))
}
const POINTS = /^(?:(?:and|or|so|but|also|as always|as usual|you can(?: also)?|please|if (?:you|you['’]d|you would)[^,]{0,60},|want(?:ing)?(?: more| to)?[^?]{0,90}\?|need[^?]{0,60}\?|for (?:more|further|a (?:full|complete|detailed|comprehensive)|the (?:full|complete|detailed)|full|detailed|additional|all)\b[^,]{0,90},|to (?:learn|find out|read|see|know|view|get)\b[^,]{0,90},|in (?:the )?meantime,?|don['’]t forget to|make sure to|be sure to|remember to|for [^,.]{3,60}? (?=(?:see|check|read|visit)\b)|feel free to|we (?:invite|encourage) you to)\s*)*(?:see|read|check(?: it)?(?: out)?|view|find|click|visit|head (?:over )?to|go (?:to|here)|follow(?!-| notif)|join|learn|look|take a look|refer to|consult|browse|watch|stay up to date|get (?:more|the full|all)|come (?:join|chat|say)|let us know|tell us|share your|keep up|the (?:full|complete|detailed|entire) (?:patch notes|change ?log|list|notes)|(?:full|complete|detailed) (?:patch notes|change ?log|list|notes)|patch notes|more (?:info(?:rmation)?|details))\b/i
const PLACE = /\b(?:here|links?|web ?page|web ?site|site|blog(?: ?post)?|article|post|threads?|forums?|discord|twitter|facebook|instagram|tiktok|youtube|twitch|reddit|subreddit|steam (?:page|community|hub|forums?|store)|bluesky|news|patch notes|release notes|change ?logs?|social(?:s| media)|roadmap|faq|lodestone|wiki)\b|\b[\w-]+\.(?:com|net|org|gg|io)\b|\bfor (?:the )?(?:full|more|further|all|complete|additional) (?:details|info(?:rmation)?)\b|\b(?:notes|log|lists?|changes|fixes|details|more|everything|new|breakdown|info(?:rmation)?)\b[^.!?]{0,80}\bbelow\b|\bbelow\b[^.!?]{0,30}\b(?:notes|lists?|details|information)\b|\b(?:our|this|that|the|following) (?:(?:official|event|store|steam|support|dedicated|workshop|following|faq|kickstarter) )?page\b/iu
/** An instruction, a place in the game or a change told in the same breath. */
const LINK_TELLS = /\b(?:no longer|now (?!here|on\b|live|available)|issues? (?:where|with|that)|bugs? (?:where|that)|has (?:now )?(?:been )?(?:released|launched|arrived)|fixed|fix the|added|crash\w*|unable|cannot|can['’]t|stuck|workaround|menu|button|screen|npc|quest|mission|map\b|journal|inventory|in[- ]game|folder|director(?:y|ies)|delete|install\w*|client|branch|driver|library|file|settings|friends|faster|its|spawn|acquisition|unlock|will return|which includes|redeem|opt[- ]in|corner|tab|career|season page|trading|heists?|additions and tweaks|corrected|typo|filter|expand|shows|earn|minutes|hours|saves? (?:has|have|is|was|files?)|to get (?:a|the) (?!latest|full))\b|[%\\]|\.\//i
const isLinkSentence = (s: string) => (s.length <= 220 && POINTS.test(s) && PLACE.test(s) && !LINK_TELLS.test(s) && !PLAY_BY.test(s) && !SPOILER_WORD.test(s)) || /^(?:\W*(?:here|click here|link|links|read more|learn more|more info(?:rmation)?|see more)\W*)$/i.test(s) || (/^(?:want|need|looking for|interested|curious|enjoying)\b[^.!]{0,120}\?$/i.test(s) && !LINK_TELLS.test(s))
export const isLinkLine = (text: string): boolean => {
  const t = text.replace(/[\p{Extended_Pictographic}\uFE0F\u200D]/gu, ' ').replace(/\s+/g, ' ').trim().replace(/^[^\p{L}\p{N}]+/u, '')
  if (!t || t.length > 400) return false
  if (isStampLine(text)) return false
  if (isSiteRow(t)) return true
  // "Read the blog here: Respec Order 3.0" names the page; anything longer after the colon is more than a link.
  if ((t.match(/:\s+(.*)$/)?.[1] ?? '').split(' ').length > 6) return false
  const parts = t.split(/(?<=[.!?])\s+/u).filter((p) => HAS_WORD.test(p))
  return parts.some((p) => PLACE.test(p)) && parts.every((p) => isLinkSentence(p) || isCourtesyLine(p))
}

/** A group whose title is news keeps its "Read more here", or the title would go with it ("New PvP map “Orbital station”"). Not "New posts on Discord". */
const NEWS_TITLE = /\b(?:new|fix(?:es)?|updates?|rework(?:ed)?|balance|season|skins?|weapons?|maps?|modes?|recovery|changes in)\b/i
const LINK_TITLE = /\b(?:follow|join|socials?|discord|community|keep up|stay|channels?|links?|connect|catch|find us|watch|trailer|teaser|wishlist|buy|get|play|news|platforms|change ?log|patch ?notes?|notes|survey|support|contact|check|here|read|full|more)\b/i
const isNewsTitle = (title: string) => NEWS_TITLE.test(title) && !LINK_TITLE.test(title)

/** bug-332 step 1. A line that is only a date, a time or a version number ("1.4.1", "Release Date: October 2th, 2026", "Hotfix 2.10.4") stays as a note. */
const MONTH_NAME = '(?:jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|june?|july?|aug(?:ust)?|sept?(?:ember)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?)'
/** "Be sure to play before June 27", "from May 20–June 2": the date to play by is news, even beside a link. */
const PLAY_BY = new RegExp(`\\b(?:release on|launch(?:ing|es)|drops on|coming [^.]{0,30}|before|until|till|by|through|ends?(?: on)?|starts?(?: on)?|begins?(?: on)?)\\s+(?:the )?${MONTH_NAME}\\s+\\d|\\b${MONTH_NAME}\\s+\\d{1,2}(?:st|nd|rd|th)?\\s*(?:[-–—~]|to|until|through)\\s*(?:${MONTH_NAME}\\s+)?\\d`, 'i')
const DAY = '(?:mon|tues?|wed(?:nes)?|thu(?:rs)?|fri|sat(?:ur)?|sun)(?:day)?'
const STAMP_WORD = new RegExp(`\\b(?:${MONTH_NAME}|${DAY}|\\d+(?:st|nd|rd|th)?|v|ver|version|build|number|id|patch|notes?|update|hotfix|change ?log|release[ds]?|date|time|event|period|duration|start(?:s|ing)?|ends?|daily|live|current|latest|game|is|the|for|from|to|until|till|at|on|of|and|in|now|utc|gmt|pt|et|pst|pdt|est|edt|cet|cest|bst|jst|kst|aest|aedt|am|pm|a\\.m|p\\.m|pc|steam|epic|xbox|series|one|x|s|ps4|ps5|playstation|switch|nintendo|windows|mac|linux|console|consoles|app|store|all platforms|platforms?)\\b`, 'giu')
/** A tuning figure, not a date or a version: "5.3s", "10 x 43.6", "2.01+2.01", "{3.0,6.0}", "2.1s ⇒ 2.5s", "from 20 to 30". */
const FIGURE = /[⇒⇨➜➔➡{}×]|\d\s*x\s*\d|\d\s*\+\s*\d|(?<![\d.])\d+(?:\.\d+)?\s?(?:s|secs?|seconds?|ms|m|mm|cm|km|x)\b/i
const RANGE = /(?<![\d/:])(?!20\d\d)\d+(?:\.\d+)?(?:\s?[-–]\s?\d+(?:\.\d+)?)? to (?!20\d\d)\d+(?:\.\d+)?(?![\d/:]|\.\d)/i
const STAMPED = new RegExp(`\\b(?:${MONTH_NAME}|utc|gmt|am|pm|v|ver|version|patch|update|hotfix)\\b|\\d:\\d`, 'i')
/** Software a game ships with has its own version: "AMD FidelityFX Super Resolution version 3.1" is a change. */
const TECH = /\b(?:amd|nvidia|intel|dlss|fsr|xess|fidelity ?fx|resolution|unreal|unity|engine|sdk|directx|vulkan|proton)\b/i
export const isStampLine = (text: string): boolean => {
  const t = text.replace(/[\p{Extended_Pictographic}\uFE0F\u200D]/gu, ' ').trim()
  if (!/\d/.test(t) || t.length > 140) return false
  // "500 -> 300", "$11.99", "x0.67" and a table's "4.68" are figures, and a row of decimals is a place on the map.
  if (/[$€£¥%=<>→]|\bx\d|\d\.\d{3},/i.test(t)) return false
  if (!/\p{L}/u.test(t)) return /^\W*\d+(?:\.\d+){2,}\W*$/.test(t) || /\b(?:20\d\d[/.-]\d{1,2}[/.-]\d{1,2}|\d{1,2}[/.-]\d{1,2}[/.-](?:20)?\d\d)\b/.test(t)
  // "Limited-Time Screening Period: April 2nd to April 16th", "The First Descendant Hotfix 1.0.6": a label, then the date or the number.
  if (FIGURE.test(t) || TECH.test(t) || (RANGE.test(t) && !STAMPED.test(t))) return false
  const label = /^(?:[\p{L}-]+ ){0,3}(?:period|time|dates?|duration|schedule|window|deadline):\s*/iu.exec(t)
  if (label && label[0].length < t.length) return isStampLine(t.slice(label[0].length)) || (/^\d{1,2}[/.]\d{1,2}[^\p{L}]*$/u.test(t.slice(label[0].length)) && (!/^\d+\./.test(t.slice(label[0].length)) || !/\b(?:time|duration):/i.test(label[0]) || /event/i.test(label[0]))) || new RegExp(`^${MONTH_NAME}\\b[^\\p{L}]*$`, 'iu').test(t.slice(label[0].length))
  if (/^(?:(?:\p{Lu}[\p{L}’'&-]*|of|the|and|\d+):?\s+){1,6}(?:hotfix|update|patch|version|ver\.?)\s*v?\d+(?:\.\d+)+\W*$/u.test(t.replace(/\b(Hotfix|Update|Patch|Version|Ver)\b/g, (w) => w.toLowerCase())) && !CHANGE_WORD.test(t.replace(/\bupdate\b/gi, ''))) return true
  const bare = t.replace(/\b[a-z]?\d+(?:[._]\d+[a-z]?\w{0,6})+\b/gi, ' 0 ')
  const left = bare.replace(STAMP_WORD, ' ').replace(/[^\p{L}]+/gu, ' ').trim()
  if (left) return false
  // "Xbox Series X" or "PS5" alone names a console; a date needs a month, a slash date or a clock; a version needs two parts or a version word.
  return new RegExp(`\\b${MONTH_NAME}\\b`, 'i').test(t) || /\d{1,4}[/.-]\d{1,2}|\d\s?:\s?\d{2}|\b(?:v|ver|version|build|patch|update|hotfix)\b/i.test(t)
}

// A line led by a diamond marker is a list item, never a plain line that describes the item above it (the run-on Stellar Blade 1.2.0 items).
const DIAMOND_BULLET = /^[🔸🔹🔶🔷]/u

/** "Be advised, the following notes contain spoilers…": a short warning line. Every line after it is a spoiler (same rule as the app, PatchData.isSpoilerWarning). */
const SPOILER_WARNING = /^(?:be advised|spoiler warning|warning|note:|heads up|the follo)[^]{0,160}\bspoilers?\b/i

/** A plain line that only introduces the lists after it. Ends with a colon, or says the update "includes" what follows. */
export const LEAD_IN = /^(?:(?:in terms of|as for|regarding|for) (?:the )?other\b[^.!?]{0,80}|(?:this|the|today[’']s) (?:update|patch|hotfix|release) (?:also )?(?:includes?|contains?|brings?)(?: the following)?(?: changes| fixes| improvements)?|the following(?: changes| fixes| improvements| issues)?(?: (?:have|has) been (?:made|fixed|addressed))?|(?:other|additional|further) (?:changes|fixes|improvements)(?: include)?|and as follows[^.!?]{0,40}|changes include|fixes include)[^.!?]{0,60}:\s*$/i

/** Hedged warnings ("some of the descriptions below may contain spoilers", AC Shadows 1.0.2) flag nothing: only a definite warning does (Quinn, 7 Dec 2026). */
const HEDGED = /\b(?:some|may|might|could|certain|a few|possibly|potentially|occasionally)\b/i
export const isSpoilerWarning = (text: string) => SPOILER_WARNING.test(text) && !HEDGED.test(text)

/** A heading is a short label: more than 70 characters, or six words ending in a full stop, is a sentence of the post's text. */
export const isSentenceHeading = (t: string) => t.length > 70 || (/[.!?]$/.test(t) && t.split(/\s+/).length >= 6)

/**
 * bug-188 (R-5): two clear errors in what hides behind the spoiler switch, found when blurs looked random to a player.
 * B: a technical line never blurs, in a span or after a warning: a heading like "Performance & Stability", a platform-prefixed line
 *    ("PC: …"), or a line that names a technical fault (performance, crash, hardlock, UI, text, localisation…) and no name. Story words
 *    (ending, final, quest, chapter, boss, secret…) beat all of that.
 * A: a [spoiler] span of more than 5 lines is a studio's collapse box, not a spoiler. The box stops blurring as a whole, but a line in it
 *    that has a story word, a quoted title or a capitalised name, or doesn't open like a plain change, still blurs. When unsure, hide.
 */
const STORY_WORD = /\b(?:endings?|epilogue|final|end of the game|story|quests?|chapters?|cutscenes?|dies|death|killed|boss(?:es)?|reveal(?:s|ed)?|secrets?)\b/i
const TECH_HEADING = /^(?:performance|stability|bug ?fixes|fixes|general fixes|misc(?:ellaneous)? fixes)(?:\s*(?:&|and)\s*(?:performance|stability|bug ?fixes|fixes))?\.?:?$/i
const PLATFORM_PREFIX = /^(?:pc|xbox|ps5|ps4|playstation|steam|switch|mac)(?:\s+only)?\s*:/i
const FAULT_WORD = /\b(?:performance|stability|crash(?:es|ing)?|hard-?lock|freez(?:e|es|ing)|frame ?rate|fps|vram|memory|ui|tooltips?|typos?|text|voice acting|locali[sz]ation|subtitles?)\b/i
/** A box line shows only when it opens like a plain change; a bare name or heading ("Slaughtermill", "Experiment 83") or a scene line stays hidden. */
const PLAIN_CHANGE = /^(?:fixed|addressed|resolved|improved|optimi[sz]ed|reduced|increased|decreased|lowered|raised|adjusted|slightly|minor|made)\b/i
const NOT_A_NAME = new Set(['playstation', 'xbox', 'steam', 'switch', 'mac', 'windows', 'dualsense', 'i'])
/** A quoted title, or a capitalised word after the first word (all-caps acronyms and the platform names don't count). */
const namesSomething = (t: string) => {
  if (/["\u201C\u201D]/.test(t)) return true
  for (const w of (t.match(/[A-Za-z][A-Za-z'\u2019]*/g) ?? []).slice(1)) {
    if (NOT_A_NAME.has(w.toLowerCase()) || (w.length > 1 && w === w.toUpperCase())) continue
    if (/^[A-Z]/.test(w)) return true
  }
  return false
}
export const isTechnicalLine = (t: string) => !STORY_WORD.test(t) && (TECH_HEADING.test(t.trim()) || PLATFORM_PREFIX.test(t) || (FAULT_WORD.test(t) && !namesSomething(t)))
/**
 * bug-331 (R-5): the studio's own spoiler warnings that SPOILER_WARNING misses, in a line or a group's title. What each one covers:
 * - 'line': only itself ("(Spoiler) DeVries Ship Log…", "SPOILER: Priss no longer kidnaps…");
 * - 'group': the rest of its group ("SPOILERS", "MAIN & SIDE QUESTS (beware of spoilers)", "The following two fixes contain major spoilers…");
 * - 'post': everything after it ("Please be aware of the plot spoilers below!", usually the last line of the intro).
 * A hedged line ("may contain spoilers") still flags nothing ("some minor spoilers" is definite), and neither does a line about a car's
 * spoiler, a video or a page elsewhere.
 */
export type SpoilerReach = 'line' | 'group' | 'post'
const SPOILER_WORD = /\bspoilers?\b/i
const SPOILER_BOX_LABEL = /^\W*spoilers?\b[\s:)\]]*\(?(?:click|tap|hover|press)(?: here)? to (?:reveal|show|see|view|expand)\b/i
const BARE_SPOILER = /^\W*(?:(?:major|minor|mild|big|plot|story|late[- ]game|end[- ]?game|possible)\s+){0,2}spoilers?(?:\s+(?:warning|alert|fix(?:es)?|bug ?fix(?:es)?|changes))?\W*$/i
/** "Fixed Bugs (SPOILERS)", "Reward spoilers: Forgotten Desert and Hatchet": a short label over the lines after it. */
const SPOILER_LABEL = /^(?!(?:can|fixed an?|added|removed|changed)\b)[^.!?()[\]]{1,30}\s*\((?!no |non|without |avoid)(?:\w+\s+){0,2}spoilers?!*\)\W*$|^(?:under|\w+) spoilers?:\s*(?:\S+\s*){1,6}$/i
/** A line that carries its own mark, with the change in the same line. */
const SPOILER_INSIDE = /[([{](?![^)\]}]*\b(?:no|non|without|avoid\w*|avoiding|prevent\w*|with|name contains|for example|will not|warning|alert|contain)\b)[^)\]}]{0,90}\bspoilers?\b[^)\]}]{0,40}[)\]}]|^\W{0,3}(?:(?:end[- ]?game|story|plot)\s+)?spoilers?\s*[:!]\s*\S+\s+\S|\bspoilers?(?: (?:ahead|below|warning))?\s*:\s*\S+(?:\s+\S+){5}/i
const SPOILER_BEFORE_NAME = /\bSpoiler\s+(?!Warning|Alert|Log|Boss|Level|Custom)(?=[A-Z][a-z])/
const SPOILER_CAUTION = /\b(?:beware|be (?:wary|aware|warned|advised|careful)|watch out|caution|warning|alert)\b[^]{0,120}\bspoilers?\b|\bspoilers?\b(?:[\s!,.]{1,3}|[^.!?]{0,60}\s)(?:ahead|below|beware|alert|warning|follow|so be warned)\b|\bspoilers?\b[^.!?]{0,20}\bread at your own risk\b/i
const SPOILER_HOLDS = /\b(?:notes?|changelog|section|fixes|changes|descriptions?|list|patch|update|following|below|these|part)\b[^]{0,80}\b(?:contains?|includes?|has|have|provides?|are)\b[^]{0,40}\bspoilers?\b|\b(?:there (?:are|will be)|contained (?:in )?here(?:in)? (?:are|is))\b[^.]{0,40}\bspoilers?\b/i
const SPOILER_ELSEWHERE = /\b(?:without|no|avoid\w*|prevent\w*|free of|unnecessary)\s+(?:\w+\s+){0,2}spoilers?\b|\bspoiler[- ](?:free|filled|tag|less|log|boss|level)|,\s*spoilers?\s*(?:,|and\b)|\b(?:effects|details) are spoilers|\b(?:video|trailer|walkthrough|artbook|book|marked with|discord|photo mode|found here|changelog here|at the bottom|thank you|name contains|will show)\b|^(?:added|removed|fixed|improved|reworked)\b/i
const SPOILER_HEDGE = /\b(?:some of|may|might|could|can|certain|a few|possibly|potentially|potential|occasionally)\b[^]*\bspoilers?\b|\bspoilers? (?:may|might|could)\b/i
/** "…spoiler alert: you don’t want the eggs to hatch." is a tease about its own sentence; "Spoiler alert: if you haven’t finished…" is a warning. */
const SPOILER_TEASE = /\bspoiler (?:alert|warning)\s*[:,\-–—]\s*(?!if you|please|here are|these|this|the following|for |some of)\S+(?:\s+\S+){5}/i
const SPOILER_LIMIT = /\bspoilers? ahead for (?:the|some)\b|\b(?:this|the following|the) section\b|\bsection below\b|\b(?:this|next) part of the\b|\bfollowing (?:two|three|four|five|\d+)\b|\bspoilers for\b[^.!?]{0,60}\bahead\b/i
/** "END SPOILERS": what the warning covered stops here. */
const SPOILER_END_LINE = /^\W*end (?:of )?(?:the )?spoilers?\W*$/i
/** A group that tells players about a fault of the game itself ("PlayStation 5 Save Rollback Issue") is never hidden by a warning about the rest. */
const FAULT_GROUP = /\b(?:sav(?:e|es|ing)|rollback|crash(?:es|ing)?|performance|stability|connection|server)\b.*\b(?:issues?|bugs?|problems?)\b/i
/** A fault in keeping the player's own saves: nothing under a warning is more worth seeing, and it gives no story away. */
const SAVE_FAULT = /\brollback\b|\bcorrupt(?:ed|ing|ion)?\b[^.]{0,30}\b(?:sav(?:e|es|ing)|data)\b|\bsav(?:e|ing) (?:files?|data)\b|\bsaving the game\b/i
/** "(To prevent spoilers, details are listed in the dropdown menu below.)", Crimson Desert: the page hid what follows; the feed's copy has it in plain sight. */
const SPOILER_DROPDOWN = /\bto (?:prevent|avoid) spoilers?,[^.]*\b(?:dropdown|drop-down|spoiler tag|listed|hidden)\b[^.]*\bbelow\b/i
/** "(Spoilers: Yes, but it sure is pretty)", "(spoiler: optimization and major fixes are included)", "Small spoiler: You can also…": a joke or an aside, no story. */
const SPOILER_JOKE = /\(spoilers?:\s*(?:yes|no|it|we|they|optimi[sz]ation)\b|\bsmall spoiler:/i
export const spoilerReach = (line: string, title = false): SpoilerReach | null => {
  if (!SPOILER_WORD.test(line) || SPOILER_END_LINE.test(line) || (!title && SPOILER_JOKE.test(line))) return null
  if (SPOILER_BOX_LABEL.test(line)) return 'group'
  if (/^\W*spoilers? for\b[^.!?]{1,80}\bahead\b/i.test(line)) return 'group'
  if (BARE_SPOILER.test(line)) return /\b(?:warning|alert)\b/i.test(line) && !title ? 'post' : 'group'
  if (title) {
    if (SPOILER_ELSEWHERE.test(line) && !/\bspoiler-filled\b/i.test(line)) return null
    if (HEDGED.test(line) && !/\bsome spoilers (?:are )?(?:included|contained)\b/i.test(line) && !/\bsection\b/i.test(line)) return null
    return /\b(?:ahead|below)\b|\b(?:patch notes|changelog)\b/i.test(line) ? 'post' : 'group'
  }
  if (SPOILER_LABEL.test(line)) return 'group'
  if (SPOILER_TEASE.test(line)) return 'line'
  // A warning at the end of another line ("Fixed issues related to the mouse cursor.: Warning! The following bug fixes contain spoilers…").
  const tail = /(?:^|[.!?:]\s+|\s\()((?:spoiler warning|warning|beware|be advised|note|please|however|the following|this (?:section|part)|spoilers?)\b[^]*)$/i.exec(line)?.[1]
  const text = tail && SPOILER_WORD.test(tail) ? tail : line
  const sentence = text.length <= 200 ? text : (text.split(/(?<=[.!?])\s+/).find((x) => SPOILER_WORD.test(x)) ?? text)
  const warns = !SPOILER_ELSEWHERE.test(sentence) && !SPOILER_HEDGE.test(sentence) && sentence.length <= 200 && (isSpoilerWarning(line) || /^\W*spoiler (?:alert|warning)\W+(?:if you|please|these|this|the following)\b/i.test(line) || SPOILER_CAUTION.test(sentence) || SPOILER_HOLDS.test(sentence))
  // A warning in brackets with the change after it covers that line; so does a mark inside a longer line.
  if (/^\W*[([{][^)\]}]*\bspoilers?\b[^)\]}]*[)\]}]\s*[A-Za-z]/i.test(line)) return 'line'
  if (warns && !/^(?!\W*spoiler (?:alert|warning))[^]*\bspoilers?(?: (?:ahead|below|warning))?\s*:\s*\S+(?:\s+\S+){5}/i.test(line)) return SPOILER_LIMIT.test(sentence) ? 'group' : 'post'
  return SPOILER_INSIDE.test(line) || SPOILER_BEFORE_NAME.test(line) ? 'line' : null
}
/** The studio's warning itself, hedged or not: it says nothing about the game, so it is a note, never a change or a key change. */
export const isWarningLine = (text: string) => {
  if (!SPOILER_WORD.test(text) || !SPOILER_WORD.test(text.slice(0, 200)) || PLAIN_CHANGE.test(text)) return false
  if (/\bread on for\b[^.]{0,30}\bspoilers\b|\(\w+ spoiler alert\)/i.test(text)) return true
  if (/^\W*to (?:prevent|avoid) spoilers?,/i.test(text) && SPOILER_DROPDOWN.test(text)) return true
  if (SPOILER_ELSEWHERE.test(text)) return false
  // A change that shares its line with the warning is still a change ("The epilogue now handles Renata's career correctly. The section below contains spoilers.", Suzerain 2).
  if (text.split(/(?<=[.!])\s+/).some((t) => !SPOILER_WORD.test(t) && /\b(?:now (?!is\b)|no longer |(?:has|have) been |was |were )\w+/i.test(t) && t.split(/\s+/).length > 4 && !/\b(?:changelog|notes|post|you|we|your|our)\b/i.test(t))) return false
  const reach = spoilerReach(text)
  return reach === 'post' || reach === 'group' || (reach === null && (SPOILER_CAUTION.test(text) || SPOILER_HOLDS.test(text)))
}
/**
 * Flags what each warning covers, on read, so every stored post has it. It runs once headings stored as plain lines have their own groups, so
 * "its group" is the group a player sees. A technical line still never blurs, and the warning itself stays.
 */
export const flagWarned = <T extends { title: string; items: NoteItem[] }>(sections: T[]): T[] => {
  let rest = false
  let carried = false
  let listed: false | 'open' | 'names' | 'changes' = false
  return sections.map((sec, at) => {
    const byTitle = spoilerReach(sec.title, true)
    if (SPOILER_END_LINE.test(sec.title)) rest = false
    // The folded list can be the next group ("Mounts", 1.01.00), never one after it.
    if (listed !== 'open') listed = false
    if (byTitle === 'post') rest = true
    // A warning title with nothing of its own under it covers the next group.
    let group = byTitle !== null || carried
    carried = byTitle === 'group' && !sec.items.length
    let names = false
    const open = FAULT_GROUP.test(sec.title) && !STORY_WORD.test(sec.title)
    return {
      ...sec,
      items: sec.items.map((i, n) => {
        let reach = spoilerReach(i.text)
        if (SPOILER_END_LINE.test(i.text)) rest = group = names = false
        // A warning inside a longer line, partway down a later group, is about that group ("…see below – light spoilers ahead!").
        if (reach === 'post' && at > 0 && n < sec.items.length - 1 && i.text.length > 100) reach = 'group'
        if (reach === 'post') rest = true
        // A list the page folded away: what follows and names something, until a line that names nothing. A list of names ends at the first change.
        const folds = SPOILER_DROPDOWN.test(i.text)
        const marker = /^\[expand\b[^\]]*\]$/i.test(i.text)
        if (listed && !folds && !marker) {
          const change = PLAIN_CHANGE.test(i.text) || /^(?:added|moved|removed|changed|applied|increased)\b/i.test(i.text)
          if (listed === 'open') listed = change ? 'changes' : 'names'
          if (/^known issues\b|^\[[^\]]+\]/i.test(i.text) || (change ? listed === 'names' || !(namesSomething(i.text) || STORY_WORD.test(i.text)) : i.text.length > 60 && !namesSomething(i.text) && !STORY_WORD.test(i.text))) listed = false
        }
        const folded = !!listed && !folds && !marker
        if (folds) listed = 'open'
        // "(Spoiler)" alone sits over a short list of names (Crimson Desert's three bosses): the next plain change ends it.
        if (reach === 'group' && /^\W*[([{]\s*spoiler\s*[)\]}]\W*$/i.test(i.text)) names = true
        else if (reach === 'group') group = true
        else if (names && (PLAIN_CHANGE.test(i.text) || /\b(?:has|have) been (?:added|improved|changed|fixed|adjusted)\b/i.test(i.text))) names = false
        let text = i.text
        // A box's label run into its first line ("Spoiler: click to reveal quest fixes Fixed an issue…", Dawnwalker 1.1): the label goes.
        const label = SPOILER_BOX_LABEL.exec(text)
        if (label) text = text.slice(label[0].length).replace(/^[^A-Z]{0,40}(?=[A-Z])/, '') || text
        const own = reach === 'line' || (label && text !== i.text)
        if (i.spoiler || (!own && (reach || folds || !((rest && !open) || group || names || folded))) || isTechnicalLine(text) || (SAVE_FAULT.test(text) && !STORY_WORD.test(text) && !namesSomething(text))) return text === i.text ? i : { ...i, text }
        return { ...i, text, spoiler: true as const }
      }),
    }
  }).filter((sec) => sec.items.length || spoilerReach(sec.title, true) === null)
}

/** Rule B on its own, for notes stored before it: the feed reads every release through this, so no backfill is needed for B. */
export const unflagTechnical = (sections: NoteSection[]) => {
  for (const sec of sections) for (const i of sec.items) if (i.spoiler && isTechnicalLine(i.text)) delete i.spoiler
  return sections
}
const unflagClearErrors = (sections: NoteSection[], spanOf: Map<NoteItem, number>) => {
  const spanSize = new Map<number, number>()
  for (const id of spanOf.values()) spanSize.set(id, (spanSize.get(id) ?? 0) + 1)
  for (const sec of sections) for (const i of sec.items) {
    if (!i.spoiler) continue
    const span = spanOf.get(i)
    const box = span !== undefined && (spanSize.get(span) ?? 0) > 5
    if (isTechnicalLine(i.text) || (box && PLAIN_CHANGE.test(i.text) && !STORY_WORD.test(i.text) && !namesSomething(i.text))) delete i.spoiler
  }
}

export const extractNotes = (body: string, fallbackTitle = 'Changes', steamOnly = false): NoteSection[] => {
  const sections: NoteSection[] = []
  let current: NoteSection | null = null
  let currentPlatforms: Platform[] | undefined
  let currentPro = false
  const open = (title: string) => {
    current = { title, items: [] }
    currentPlatforms = sectionPlatforms(title)
    currentPro = PRO.test(title)
    sections.push(current)
  }
  let inList = false
  let lastItem: NoteItem | null = null
  // Prose before the first heading of a post that goes on to list its changes under headings is the post's intro, not a change (bug-099).
  let sawHeading = false
  const intro: NoteItem[] = []
  let inSpoilerSpan = false
  let afterWarning = false
  // bug-188: where each flag came from, so the end of the pass can tell a studio's collapse box from a real spoiler.
  let spanId = 0
  const spanOf = new Map<NoteItem, number>()
  for (const rawLine of toLines(body)) {
    if (rawLine === SPOILER_MARK || rawLine === SPOILER_END) {
      inSpoilerSpan = rawLine === SPOILER_MARK
      if (inSpoilerSpan) spanId++
      continue
    }
    let line = rawLine
    const inlineSpoiler = line.includes(SPOILER_INLINE)
    if (inlineSpoiler) line = line.replaceAll(SPOILER_INLINE, '').replace(/\s+/g, ' ').trim()
    if (!line) continue
    if (line === '§end') {
      inList = false
      lastItem = null
      continue
    }
    // A heading is a short label. A whole sentence in a heading tag ("[h2]The new patch 1.0.5 has been released to fix some issues.[/h2]") is the
    // post's text, so it is an item: otherwise a post that is only such headings reads as having no notes at all.
    const sentence = isSentenceHeading
    const heading = line.startsWith('## ') ? (sentence(line.slice(3).trim()) ? null : line.slice(3).trim()) : !line.startsWith('- ') && line.length <= 60 && line.endsWith(':') ? line.slice(0, -1).trim() : null
    // A heading of symbols only ("________", an emoji) is a divider line, not a group: its items stay in the group above.
    if (heading && !HAS_WORD.test(heading)) continue
    if (heading) {
      sawHeading = true
      // bug-331: a warning heading with nothing of its own under it ("SPOILERS AHEAD", then the next heading) warns about what follows.
      const above = current as NoteSection | null
      if (spoilerReach(heading, true) === 'post' || (above && !above.items.length && spoilerReach(above.title, true))) afterWarning = true
      lastItem = null
      open(heading.replace(/:$/, ''))
      continue
    }
    const bullet = line.startsWith('- ') || line === '-' || DIAMOND_BULLET.test(line)
    const text = line.replace(/^-( |$)/, '').replace(/^## /, '').trim()
    if (!text) continue
    // "In terms of other improvements and bug fixes, this update includes:" introduces the groups below it; it is no change itself.
    if (!bullet && LEAD_IN.test(text)) continue
    // A plain line right after an item inside a list describes that item.
    if (!bullet && inList && lastItem) {
      lastItem.text = `${lastItem.text.replace(/:$/, '')}: ${text}`
      if (inlineSpoiler) lastItem.spoiler = true
      continue
    }
    if (bullet) inList = true
    if (isPromoLine(text)) continue
    if (!current) open(fallbackTitle)
    const item: NoteItem = { text, ps5ProOnly: currentPro || PRO.test(text), pcOnly: false, category: itemCategoryOf(text, categoryOf(current!.title)) }
    const platforms = platformsFor(text, currentPlatforms, steamOnly)
    if (platforms) item.platforms = platforms
    item.pcOnly = isPcOnly(platforms)
    // R-5: a line inside the studio's [spoiler] span, or after its "the following notes contain spoilers" warning, hides behind the spoiler switch.
    if (isSpoilerWarning(text) || spoilerReach(text) === 'post') afterWarning = true
    else if (inSpoilerSpan || afterWarning || inlineSpoiler) {
      item.spoiler = true
      if (inSpoilerSpan) spanOf.set(item, spanId)
    }
    current!.items.push(item)
    if (!bullet && !sawHeading) intro.push(item)
    lastItem = bullet ? item : null
  }
  unflagClearErrors(sections, spanOf)
  const listed = sections.reduce((n, sec) => n + sec.items.filter((i) => !intro.includes(i)).length, 0)
  if (sawHeading && listed >= 5) for (const i of intro) if (!/^(?:fixed|added|improved|removed|changed|updated|resolved|reduced|increased|adjusted|corrected|enabled|disabled)\b/i.test(i.text) && !PS5.test(i.text)) for (const sec of sections) sec.items = sec.items.filter((x) => x !== i)
  return sections.filter((s) => s.items.length)
}

const STRAY_MARKUP = /\[\/(?:\*|[a-z0-9]+)\s*\]|\[\*\]|\[(?:p|b|i|u|h\d|list|olist|url|img|quote|code|spoiler|noparse|hr|table|tr|td|th)(?:[= ][^\]]*)?\]/gi
// Steam's embed tags with attributes ("[dynamiclink href=…]", "[expand type=details]", "[carousel autoadvance=…]", "[video webm=…]"),
// which the parser before #673 kept, and Steam's image token. Lower case only, as Steam writes them, so a studio's own bracketed
// label ("[Video Mode]", "\[Strike the Gladiator]") is never touched (bug-091-raw-steam-markup-in-notes).
const STEAM_EMBED = /\[\/?(?:expand|dynamiclink|carousel|video|previewyoutube)(?:[= ][^\]]*)?\]|\{STEAM_CLAN_IMAGE\}\S*/g
/**
 * Stray BBCode left in stored text by an older parser ("[/*]" items, "[expand type=details]"): strip it and keep the words it wraps,
 * and drop an item it leaves empty. A bare "[]" (an empty checkbox) with nothing after it is dropped too.
 */
const stripStray = (items: NoteItem[], keepGapLines = false): NoteItem[] =>
  items.map((i) => ({ ...i, text: cleanText(i.text) })).filter((i) => i.text.length > 0 && i.text !== '[]' && (keepGapLines || !hasWordGap(i.text)))

// Text that the web turned into mojibake (UTF-8 read as Windows-1252): "Heartâ€™s" is "Heart’s".
const MOJIBAKE: [RegExp, string][] = [
  [/â€™/g, '’'],
  [/â€˜/g, '‘'],
  [/â€œ/g, '“'],
  [/â€[\u009d\u201d]/g, '”'],
  [/â€“/g, '–'],
  [/â€”/g, '—'],
  [/â€¦/g, '…'],
]
const MORE_ENTITIES: Record<string, string> = { lsquo: '‘', rsquo: '’', ldquo: '“', rdquo: '”', middot: '·', hellip: '…', ndash: '–', mdash: '—', trade: '™', reg: '®', copy: '©' }
/** Entities, decoded until none is left, so a double-encoded "&amp;amp;" ends as "&". */
export const decodeAll = (s: string) => {
  for (let n = 0; n < 3 && /&(?:[a-z]{2,8}|#\d{1,6}|#x[0-9a-f]{1,6});/i.test(s); n++) {
    const next = decode(s).replace(/&([a-z]{2,8});/gi, (m, e) => MORE_ENTITIES[e.toLowerCase()] ?? m)
    if (next === s) break
    s = next
  }
  return s
}

/**
 * One cleanup, run on read, for what posts leave behind in stored text (bug-092-escaped-brackets-and-markup-residue):
 * - BBCode and Steam embed tags, keeping the words they wrap (bug-091);
 * - Markdown escapes ("\[Ver. 2.03]" is "[Ver. 2.03]"), bold markers ("**Fixed**") and links ("[support](https://…)" keeps "support");
 * - HTML entities, including double-encoded ones, and mojibake;
 * - zero-width spaces, word joiners and byte-order marks, and non-breaking spaces.
 * It keeps on purpose: a backslash before anything else (Windows paths, "C:\\Users\\(UserName)"), single asterisks ("4K@120FPS*"), a
 * footnote in brackets ("[* Requires >= 120Hz…]"), text in angle brackets ("List<string>"), and the zero-width joiner inside
 * emoji ("🚶‍♂️").
 */
export const cleanText = (text: string): string => {
  let t = text.replace(STRAY_MARKUP, '').replace(STEAM_EMBED, ' ')
  // Links first. A backslash right before a link at the start of the text or after a space is an escape ("\[read the full blog
  // post here](https://…)"); after other text it is a path's ("C:\Users\Public\[mod.io](http://mod.io/)") and stays.
  t = t.replace(/(^|\s)\\(?=\[[^\]\n]+\]\(https?:\/\/)/g, '$1')
  t = t.replace(/\[([^\]\n]+)\]\((?:https?:\/\/)[^)\s]+\)/g, '$1')
  // Only the escapes Steam's Markdown writes for brackets, emphasis and the backslash itself: "\(" or "\-" in a path stays,
  // and so does the shrug's arm ("¯\_(ツ)_/¯").
  t = t.replace(/(?<!¯)\\([\[\]*_#\\])/g, (m, c: string, i: number, all: string) => ((c === '[' || c === ']') && inPath(all, i) ? m : c))
  t = t.replace(/\*{2,}/g, '')
  t = decodeAll(t)
  for (const [from, to] of MOJIBAKE) t = t.replace(from, to)
  // Zero-width joiners stay only inside emoji ("🚶‍♂️"): one at either end of the text or beside plain text is dropped.
  t = t.replace(/[\u200b\u2060\ufeff]/g, '').replace(/[\u200c\u200d](?=[\x00-\x7f]|$)|(?<=[\x00-\x7f]|^)[\u200c\u200d]/g, '')
  // A tag cut off at the very end ("“Battle Pass” pack[/h2").
  t = t.replace(/\[\/?(?:h\d|b|i|u|p|url|list|olist|quote|spoiler)\s*$/i, '')
  return tidyGaps(stripAddresses(t.replace(/\s+/g, ' ').trim()))
}

// V-3: no web address and no social handle is ever shown. Feed 38079626 had 8,158 such lines in 1,285 games ("My Twitter:
// https://twitter.com/…", "➡️ Changelog: https://kswh.link/…", "Summer by @falco_luna", Siege's "(https://discord.gg/rainbow6)").
const ADDRESS = /\\?\(\s*(?:https?:\/\/|www\.)[^\s)]*\s*\)|<?(?:https?:\/\/|\bwww\.(?=[a-z0-9-]+\.[a-z]))[^\s<>"]*>?|\b(?:[a-z0-9-]+\.)+(?:com|net|org|gg|io|co|tv|link|ly|me|app|dev)\/[^\s)]*/gi
// A handle as a credit or a whole line ("by @falco_luna", "@nagurama_"); a package or path ("@minecraft/server") is not one.
// A handle as a credit or a whole line ("by @falco_luna", "(thanks @deee on discord)", "@nagurama_"); a package or path
// ("@minecraft/server") is not one.
const HANDLE_CREDIT = /\s*[(\-–—]?\s*\b(?:art |made |created |design(?:ed)? |submitted )?(?:by|from|credit:?|thanks(?: to)?|courtesy of)\s+@[A-Za-z0-9_]{2,}(?![\w/.])(?:\s+(?:on|via) [A-Za-z]+)?\s*\)?/gi
const LONE_HANDLE = /^(?:@[A-Za-z0-9_]{2,}(?![\w/])[\s,&]*)+(?:and (?:more|others|many more)[.!]?)?$/i
const HANDLE = /(?<![\w.@/])@[A-Za-z_][A-Za-z0-9_]{1,}(?![\w/@]|\.[a-z])/
const HAS_ADDRESS = /https?:\/\/|www\.|\.gg\/|\/invite\/|\.link\/|bit\.ly|\bt\.co\/|@|\.com\//i
/**
 * The line without its addresses, a sentence at a time (Quinn on #788): a sentence that only pointed somewhere ("For a more in
 * depth look, take a look at our Devlog posts at …!", "X/Twitter: @KILLKNIGHTGame") goes, and every other sentence stays.
 */
const stripAddresses = (t: string): string => {
  if (!HAS_ADDRESS.test(t)) return t
  const pieces = t.split(/((?<=[.!?])\s+(?=\S))/)
  const kept = pieces.map((p, i) => (i % 2 ? p : stripSentence(p)))
  // A short question that led into a dropped pointer goes with it ("Encountering a bug? Report your experience with …").
  if (kept.some((p, i) => i % 2 === 0 && !p))
    for (let i = 0; i < kept.length; i += 2) if (/\?$/.test(kept[i]!) && kept[i]!.split(/\s+/).length <= 6) kept[i] = ''
  let out = ''
  for (let i = 0; i < kept.length; i += 2) if (kept[i]) out += (out ? kept[i - 1] ?? ' ' : '') + kept[i]
  return out.trim()
}
const stripSentence = (t: string): string => {
  if (!HAS_ADDRESS.test(t)) return t
  const out = t
    .replace(ADDRESS, ' ')
    .replace(HANDLE_CREDIT, '')
    .replace(LONE_HANDLE, '')
    // What an address leaves behind: "( )", ": :", a dangling "here:" or a list of empty slots (", , and .").
    .replace(/\(\s*\)|\[\s*\]/g, '')
    .replace(/(?:\s*[,:;|&\-–—]\s*(?=[,:;|&\-–—.!?]|$))+/g, '')
    .replace(/\s+(?:and|or)\s*(?=[.!?]|$)/gi, '')
    .replace(/[\s,]*\bhere\s*:?\s*$/i, '')
    .replace(/\s+([.,!?;])/g, '$1')
    .replace(/\s{2,}/g, ' ')
    .trim()
  // A handle beside a channel's name is an address ("X/Twitter: @KILLKNIGHTGame", "@Praeyforthegods on Twitter").
  if (HANDLE.test(out) && SOCIAL_CHANNEL.test(out) && !CHANGE_WORD.test(out)) return ''
  if (out === t) return out
  // Only an icon or punctuation left ("🔗 http://discord.gg/nba2k").
  if (!/[\p{L}\p{N}]/u.test(out)) return ''
  // A label the address was all of ("My Twitter:", "Links: Official Website:", "➡️ Changelog:") goes; "New vehicle: Bruckell
  // LeGran" (a video link after it) stays.
  if (isBareLabel(out)) return ''
  // What a handle credit leaves of a credits line ("Summer by @falco_luna", ARK's fan-art credits) is a title, not a note.
  if (t.search(HANDLE_CREDIT) >= 0 && !CHANGE_WORD.test(out) && out.split(/\s+/).length <= 3) return ''
  // An address that was the sentence's object ("Join the discussion on …", "Report your experience with …") leaves it hollow.
  // A change that only named a site keeps its words ("…a dedicated authentication service on www.riftbreaker.com", The Riftbreaker).
  const hollow = /\s*\b(?:on|with|at|via|to|in|from|here)[\s,.:;!?]*$/i
  if (hollow.test(out) && HOLLOW_CALL.test(out)) {
    // A change with a pointer after it keeps the change ("Enabled dynamic weather in multiplayer server configuration, see
    // updates in …", Assetto Corsa Competizione); a sentence that was only the pointer goes.
    const head = out.match(/^(.*?\S)\s*[,;–—-]\s+[^,;–—-]*$/)?.[1]
    if (head && (OPENS_WITH_CHANGE.test(head) || CHANGE_VERB.test(head)) && !HOLLOW_CALL.test(head)) return `${head}.`
    if (!OPENS_WITH_CHANGE.test(out) && !CHANGE_VERB.test(out)) return ''
  }
  return hollow.test(out) ? `${out.replace(hollow, '')}.` : out
}
const HOLLOW_CALL = /\b(?:report|visit|check|see|read|look|join|share|contact|discussion|find|learn|info(?:rmation)?|details|download|sign up|vote|watch|tune in|follow|let us know|tell us|feedback|link|go to|head (?:to|over)|available)\b/i
const LINK_LABEL = /\b(?:twitter|x|discord|facebook|instagram|tiktok|youtube|twitch|reddit|bluesky|threads|website|site|links?|changelog|change ?list|roadmap|trello|wiki|forums?|blog|devlog|support|bug ?report(?:s|ing)?|more info|details|patch notes|full notes|read more|newsletter|community|store|page|here|survey|form)\b/i
const isBareLabel = (t: string) => LINK_LABEL.test(t) && !CHANGE_WORD.test(t) && !/[.!?]$/.test(t) && t.split(/\s+/).filter((w) => /[\p{L}\p{N}]/u.test(w)).length <= 5
/**
 * A call to come and talk on the studio's channels: "Remember to follow us on our official social channels…", "Keep an eye on our
 * socials to get the codes", "We look forward to seeing you in our Discord community!". Unlike a promo line it is dropped even
 * beside a change word ("Follow us on Reddit and @Battlefield … for the rollout of updates"), unless it opens with one.
 */
const SOCIAL_CHANNEL = /\b(?:bug reporter|bug report(?:ing)? (?:form|forums?|site|tool|hub|page)|discord|twitter|x \(formerly twitter\)|reddit|facebook|instagram|tiktok|youtube|twitch|bluesky|threads|whatsapp|socials|social (?:media|channels?|networks?)|newsletter|forums?|community (?:hub|server|channels?)|official channels)\b/i
const SOCIAL_CALL = /\b(?:report (?:your|it|them|any|bugs?|issues?)|follow(?:ing)?|join(?:ing)?|find us|see you|seeing you|chat(?:ting)? with|talk(?:s|ing)? to|hang out|keep an eye on|stay (?:tuned|up to date|informed|connected)|let us know|reach (?:out|us)|share (?:your|it|them)|tell us|feedback|sign up|subscribe|come say)\b/i
const OPENS_WITH_CHANGE = /^[^\p{L}\p{N}]*(?:re-?)?(?:fix(?:ed|es)?|add(?:ed|s)?|improv(?:ed|es)|remov(?:ed|es)|chang(?:ed|es)|updat(?:ed|es)|resolv(?:ed|es)|adjust(?:ed|s)?|new)\b/iu
// A change named anywhere in a sentence keeps it (Quinn on #788: "For users who have Discord linked, you can also now invite
// Discord friends to play", "We added a link to our Discord channel … from the main menu", "we've also unlocked Developer Mode").
const CHANGE_VERB = /\b(?:(?:re-?)?add(?:ed|s)|fix(?:ed|es)|unlock(?:ed|s)|enabl(?:ed|es)|disabl(?:ed|es)|introduc(?:ed|es)|replac(?:ed|es)|remov(?:ed|es)|rework(?:ed|s)|re-?design(?:ed|s)|improv(?:ed|es)|adjust(?:ed|s)|(?:can|will) (?:also )?now|now (?:be )?(?:able|available|supports?|lets?|allows?|shows?|has|have|includes?))\b/i
// "Report your experience at R6Fix." names the studio's own tool, not a channel word, but is the same call.
const REPORT_CALL = /^(?:please\s+)?report your experience (?:at|with|on|via)\b/i
const socialSentence = (t: string) =>
  REPORT_CALL.test(t) || (!OPENS_WITH_CHANGE.test(t) && !CHANGE_VERB.test(t) && SOCIAL_CHANNEL.test(t) && SOCIAL_CALL.test(t) && /\b(?:us|our|we|you|your)\b/i.test(t))
/**
 * A line without its calls to the studio's channels, judged a sentence at a time, so the news a line carries stays ("We're aware
 * of an issue … Our team is already working on a fix" keeps that, losing "please stay tuned to our social channels for updates").
 * Empty when the line was only such calls.
 */
export const withoutSocialCalls = (text: string): string => {
  if (!SOCIAL_CHANNEL.test(text) && !/\breport your experience\b/i.test(text)) return text
  // Sentences, and lines glued with ": " ("…not visible anymore: We have fixed a lot of issues reported … on our Discord").
  const pieces = text.split(/((?<=[.!?]):?\s+(?=\S)|:\s+(?=\p{Lu}))/u)
  let changed = false
  for (let i = 0; i < pieces.length; i += 2) {
    const p = pieces[i]!
    // A call glued to a sentence by a comma ("…working on a fix, please stay tuned to our social channels for updates.").
    const m = p.match(/^(.*?\S),\s+((?:please|and|so) .*)$/i)
    if (m && socialSentence(m[2]!) && !socialSentence(m[1]!)) {
      pieces[i] = `${m[1]}.`
      changed = true
    } else if (socialSentence(p)) {
      pieces[i] = ''
      changed = true
    }
  }
  if (!changed) return text
  // A short question that led into a dropped call goes with it ("Encountering a bug? Report your experience with Bug Reporter.").
  for (let i = 0; i < pieces.length; i += 2) if (/\?$/.test(pieces[i]!) && pieces[i]!.split(/\s+/).length <= 6) pieces[i] = ''
  let out = ''
  for (let i = 0; i < pieces.length; i += 2) if (pieces[i]) out += (out ? (pieces[i - 1] ?? ' ') : '') + pieces[i]
  return out.trim()
}
export const isSocialLine = (text: string) => withoutSocialCalls(text) === ''

/**
 * bug-153 (EA Sports FC 27 1.3.1): the end of a post that is no change. A signature ("The EA SPORTS FC Team"), a thank-you with no change in
 * it ("Thanks to those who've provided feedback…"), a survey invite ("Want to provide us direct feedback about EA SPORTS FC 27?") and the
 * fragment a stripped survey link leaves ("and let us know what you think, it only takes a few minutes."). A line that names a change
 * ("Thanks for your patience! We fixed the crash") stays.
 */
export const isSignOffLine = (text: string, atEnd = false): boolean => {
  const t = text.trim()
  // mf-regroup: "We will continue to make improvements so that you can enjoy X more comfortably. Thank you for your support and patience." is a promise and a thank-you, not a change.
  if (atEnd && t.length <= 220 && /^we(?:'|’|\s+wi)ll\s+(?:continue|keep)\b/i.test(t) && /\b(?:thank(?:s| you)?|appreciate|patience)\b/i.test(t)) return true
  if (OPENS_WITH_CHANGE.test(t) || CHANGE_VERB.test(t)) return false
  const words = t.split(/\s+/).length
  // A signature: names only (each word capitalised), so "Customize your Deviation team" is not one.
  if (words <= 7 && /^[-–—\s]*(?:(?:[Tt]he|[Yy]our|[Oo]ur)\s+)?(?:[\p{Lu}\p{N}&][\p{L}\p{N}&.'’-]*\s+){0,4}(?:[Tt]eam|TEAM|[Ss]tudios?|STUDIOS?|[Cc]rew|[Dd]evs?|[Dd]evelopers)\.?$/u.test(t)) return true
  if (/^(?:want|would you like|do you have|have you got|got|care)\b[^.!]*\b(?:feedback|survey)\b[^.!]*\?$/i.test(t)) return true
  if (/^and let us know\b/i.test(t)) return true
  // A thank-you is a sign-off only at the very end of the notes, beside the other sign-offs; mid-list it may carry news ("Thanks to these changes…").
  return atEnd && /^(?:thanks|thank you)\b/i.test(t) && !/\b(?:hotfix|patch|version|here (?:is|are)|solv|fix|new|release|changes|effort)/i.test(t)
}
/**
 * bug-263 (Dawnwalker 1.1): the post's first line "Update 1.1 is out now on PC, PlayStation 5, and Xbox Series X|S!" is an announcement, not a change.
 * Dropped only as the very first line of the notes, only when it is short, names an update/patch/version number as out or live, carries no change verb,
 * and other lines remain. Read time only: the stored notes keep the line, so PS5 evidence (which reads stored text) is untouched.
 */
const ANNOUNCEMENT = /\b(?:update|patch|hotfix|version|ver\.?|build)\b.*\d.*\b(?:is|are|has been|have been)\s+(?:now\s+|officially\s+)?(?:out|live|available|released|rolling out)\b|\b(?:is|are)\s+(?:now\s+)?(?:out|live|available)\b.*\b(?:update|patch|hotfix|version)\s*#?\d/i
const CHANGE_IN_ANNOUNCEMENT = /\b(?:fix(?:ed|es)?|add(?:ed|s)|improv(?:ed|es)|remov(?:ed|es)|adjust(?:ed|s)|rework(?:ed|s)|introduc(?:ed|es)|new feature)\b/i
/** Words that make a first line worth reading (bug-266): what it fixes, supports or brings. */
const NAMES_CONTENT = /\b(?:bring(?:s|ing)?|includ(?:es?|ing)(?! the updates below)|with|featur\w*|contain\w*|fix\w*|address\w*|resolv\w*|solv\w*|issues?|bugs?|crash\w*|support\w*|improvements?|sdk|driver|edition|content pack|dlc|release date|and the|as well|also|players?)\b/i
/** A test build, or one that reaches other platforms later: the player needs that line, whatever platforms it names (bug-266). */
const NOT_OUT_YET = /\b(?:beta|demo|branch|test(?:ing|ers?)?|shortly|soon)\b/i
/** A calendar date: when it is out, which can differ from the date on our row (bug-266, Quinn). */
const MONTH = '(?:jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|june?|july?|aug(?:ust)?|sept?(?:ember)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?)'
const DATED = new RegExp(`\\b${MONTH}\\.?\\s+\\d{1,2}(?:st|nd|rd|th)?\\b|\\b\\d{1,2}(?:st|nd|rd|th)?\\s+(?:of\\s+)?${MONTH}\\b`, 'i')
/** Out on other platforms only, as far as the line says: hiding it would hide that PS5 is not named (bug-266). */
const OTHER_PLATFORM_NAMED = /\b(?:steam|pc|windows|mac(?:os)?|linux|xbox|nintendo|switch)\b/i
const CONSOLES_NAMED = /\bplaystation\b|\bconsoles?\b|\ball\b[^.!?]*\bplatforms\b/i
export const isAnnouncementLine = (text: string): boolean => {
  const t = text.trim()
  if (t.length > 110 || !ANNOUNCEMENT.test(t) || /[.!?]\s+\S/.test(t.replace(/\d\.\d/g, ''))) return false
  if (CHANGE_IN_ANNOUNCEMENT.test(t) || NAMES_CONTENT.test(t) || NOT_OUT_YET.test(t) || DATED.test(t)) return false
  if (OTHER_PLATFORM_NAMED.test(t) && !PS5.test(t) && !CONSOLES_NAMED.test(t)) return false
  return !/^(?:edit|update)\b[^:]{0,20}\d+\/\d+/i.test(t)
}
const withoutLeadAnnouncement = <T extends { items: NoteItem[] }>(sections: T[]): T[] => {
  const first = sections.findIndex((s) => s.items.length > 0)
  if (first < 0) return sections
  const total = sections.reduce((n, s) => n + s.items.length, 0)
  const head = sections[first]!.items[0]!
  if (total < 2 || !isAnnouncementLine(head.text)) return sections
  return sections.map((s, k) => (k === first ? { ...s, items: s.items.slice(1) } : s)).filter((s) => s.items.length > 0)
}
/** Items of a release's notes without its sign-off: the trailing run of sign-off lines (thank-yous included), and signatures or survey invites anywhere. */
const withoutSignOff = <T extends { items: NoteItem[] }>(sections: T[]): T[] => {
  let atEnd = true
  const out = [...sections].reverse().map((sec) => {
    const kept: NoteItem[] = []
    for (const i of [...sec.items].reverse()) {
      if (isSignOffLine(i.text, atEnd)) continue
      atEnd = false
      kept.unshift(i)
    }
    return { ...sec, items: kept }
  })
  return out.reverse()
}

/** bug-153: a group label that is the post's lead-in sentence ("Addressed the following issues", "Made the following changes"), not a name. */
const LEAD_IN_TITLE = /(?:\bthe following(?: (?:changes|fixes|issues|updates|improvements|items|bugs))?|^the following [\p{L} ]{0,25} (?:have|has) been (?:made|fixed|addressed|implemented|applied|released))$/iu
const leadInTitle = (title: string) => (LEAD_IN_TITLE.test(title.trim()) ? (/\b(?:issues?|fix(?:es|ed)?|bugs?|addressed|resolved)\b/i.test(title) ? 'Fixes' : 'Changes') : title)

// Where an older parser deleted a studio's bracketed word, a backslash was left in its place (bug-092). Those the backfill
// couldn't restore are tidied on read:
// - a gap that isn't inside a sentence (one at the start, "\ FG42 bipod…", or one stuck to the end of a word, "…from the map\")
//   just loses the backslash;
// - a gap inside a sentence ("in the \ event", "in \, \, and \ difficulties") has lost the word that carries its meaning, so
//   the line is dropped (hasWordGap) and the "Read full notes" row has the full text.
// A drive or path backslash ("C:\ ", "C:\Users\Name") is never a gap.
/**
 * Whether the backslash at i sits inside a file path: its run of non-space characters starts with a drive ("C:") or a variable
 * ("%LocalAppData%"), or has another backslash ("Saved\SaveGames\"). Such a backslash is the path's, never a gap or an escape
 * (Quinn on #776: "%LocalAppData%\..\LocalLow", "C:\Users\ -your user name here-\AppData", "C:\Users\[username]\AppData").
 */
const inPath = (s: string, i: number) => {
  let a = i
  while (a > 0 && !/\s/.test(s[a - 1]!)) a--
  let b = i + 1
  while (b < s.length && !/\s/.test(s[b]!)) b++
  const token = s.slice(a, b)
  // Escaped brackets next to it ("\\[Kharkov]\\[H2]") are labels, not path separators.
  const slash = (t: string) => t.replace(/\\[[\]]/g, '').includes('\\')
  if (/^(?:[A-Za-z]:|%[^%\s]+%)/.test(token) || slash(s.slice(a, i) + s.slice(i + 1, b))) return true
  // A path with spaces in it ("C:\Users\Saved Games\id Software\ DOOMEternal\base"): the word before or after has a backslash.
  const before = s.slice(0, a).trimEnd().split(/\s+/).pop() ?? ''
  const after = s.slice(b).trimStart().split(/\s+/)[0] ?? ''
  return slash(before) || slash(after)
}
const LEADING_GAPS = /^(?:\\\s*)+/
const STUCK_GAP = /(?<![A-Za-z]:)(?<=[^\s\\])\\(?=[\s.,:;!?)]|$)/g
const WORD_GAP = /(?:^|\s)\\(?=[\s.,:;!?)]|$)/
// A gap right after a label and before a sentence ("PC: \ Fixed…", "[How to Play] \ Fixed…") sits between them, not inside one.
const LABEL_GAP = /(?<=[:\]])\s*\\\s+(?=\p{Lu})/gu
const tidyGaps = (t: string) =>
  t.replace(LEADING_GAPS, '').replace(LABEL_GAP, ' ').replace(STUCK_GAP, (m, i: number, all: string) => (inPath(all, i) ? m : '')).trim()
/** A line, title or headline that still has a gap where a word was: it reads as nonsense, so it is not shown. */
export const hasWordGap = (t: string) => WORD_GAP.test(t)
/** A group title after the same cleanup. One that was only markup (an image as a heading) reads "Changes". */
const cleanTitle = (title: string) => cleanText(title) || 'Changes'

/**
 * Re-applies the platform rules to notes stored earlier, so a rule change reaches old releases. Also keeps source
 * names out of the notes (Terry's rule): a line that names one (a quoted review in a studio's post, say) is dropped,
 * a heading that names one becomes "Changes", and a section left empty goes.
 */

/**
 * bug-123: notes stored before extractNotes treated a sentence in a heading tag as text still carry it as a group label (Elden Ring 1.17:
 * "Patch 1.17 has been released for ELDEN RING. This patch aims to bring…"). On read it is the post's intro, as in bug-099: dropped when
 * it leads, other groups follow and it names no change, otherwise it is the group's first note under "Changes".
 */
const INTRO_CHANGE = /^(?:fixed|added|improved|removed|changed|updated|resolved|reduced|increased|adjusted|corrected|enabled|disabled)\b/i
// A notice to players ("Alert: Mods need to be updated…", "WARNING! The Sawmill event is bugged", server maintenance, a rollback) is a note, never an intro.
const PLAYER_NOTICE = /^(?:alert|warning|important|attention|note|edit|update\b[ :\d-]*:)|\b(?:maintenance|downtime|roll(?:ed)? ?back|known issues?|out of date|apolog\w+|bugged|we(?:'|’)re (?:looking|investigating)|looking into|need(?:s)? to be updated|please (?:update|re-?download|back ?up))\b/i
const demoteSentenceTitles = (sections: NoteSection[]): NoteSection[] =>
  sections.map((s, n) => {
    const t = s.title.trim()
    // A question ("Will there be any giraffes in the game?") is a heading whose items answer it: it stays a label.
    if (!isSentenceHeading(t) || /\?$/.test(t)) return s
    if (n === 0 && sections.length > 1 && !INTRO_CHANGE.test(t) && !PS5.test(t) && !CHANGE_WORD.test(t) && !PLAYER_NOTICE.test(t)) return { ...s, title: 'Changes' }
    return { ...s, title: 'Changes', items: [{ text: t, ps5ProOnly: false, pcOnly: false, category: 'other' } as NoteItem, ...s.items] }
  })

/**
 * bug-215: a list mark the post wrote in front of a line ("· Fixed …" on Hades II: doubled bullets on the page and a leading dot in every
 * headline). Dot-like marks go whatever follows; a dash, star, plus or arrow goes only before a space, so "-10% damage" and "+10 health" stay.
 */
export const stripListMark = (text: string) => text.replace(/^(?:[\s\u00b7\u2022\u2219\u25cf\u25e6\u25aa\u2023\u2043\u25ba\u25b6\u27a4\u27a2\u2794]|[*+\-\u2013\u2014>]+(?=\s))+/, '')

/**
 * A source heading that was stored as a change ("General", "Stability", "Miscellaneous" in Blood of Dawnwalker 1.2.1; 3,200 updates in
 * 928 games on the 29 Dec feed): a bare label from this list, with another line after it, opens a group named by it and its following
 * lines go under it, until the next such label. A label with nothing under it is dropped. Only these labels, so a table cell ("Price",
 * "Base Stats") or a one-word change is never taken for a heading. New posts are grouped as they are read; this repairs the stored ones.
 */
const HEADING_LABEL = /^(?:general|miscellaneous|misc|others?|stability|performance|stability (?:&|and) performance|performance (?:&|and) stability|bug ?fix(?:es)?|fixed bugs|fixes|fixes (?:&|and) improvements|improvements|gameplay|ui|user interface|interface|audio|sound|graphics|visuals|localization|localisation|content|controls|multiplayer|balance|balancing|accessibility|quests|combat|new features|new content|technical|optimization|optimisation|miscellaneous fixes|general fixes|other changes|other fixes)$/i
/** bug-263: words that are a heading only when they stand alone between two long lines ("Highlights" in Dawnwalker 1.1); anywhere else they may be a table cell or a change. */
const LONE_LABEL = /^(?:highlights|key features|what(?:'|’)?s new|overview|summary)$/i
export const regroupBareHeadings = <T extends { title: string; items: NoteItem[] }>(sections: T[]): T[] => {
  const bare = (i: NoteItem) => i.text.trim().replace(/[:.]+$/, '')
  const label = (i: NoteItem, k = -1, all: NoteItem[] = []) =>
    HEADING_LABEL.test(bare(i)) || (k > 0 && k < all.length - 1 && LONE_LABEL.test(bare(i)) && all[k - 1]!.text.length >= 40 && all[k + 1]!.text.length >= 40)
  if (!sections.some((s) => s.items.some((i, k) => label(i, k, s.items)))) return sections
  const out: T[] = []
  for (const s of sections) {
    if (!s.items.some((i, k) => label(i, k, s.items))) { out.push(s); continue }
    let cur: T | null = null
    const lead: NoteItem[] = []
    const groups: T[] = []
    for (const [k, i] of s.items.entries()) {
      if (label(i, k, s.items)) { cur = { ...s, title: i.text.trim().replace(/[:.]+$/, ''), items: [] }; groups.push(cur); continue }
      if (cur) cur.items.push(i)
      else lead.push(i)
    }
    // bug-331: a warning title with only sub-headings under it stays, empty, until flagWarned has read it.
    if (lead.length || spoilerReach(s.title, true)) out.push({ ...s, items: lead })
    for (const g of groups) if (g.items.length) out.push(g)
  }
  return out
}

/**
 * bug-329 (WWE 2K26 1.07 "4 changes", one of them "----"): a line with no letter or digit is a divider, a stray bracket or a row of emoji, and is
 * dropped. Of 5,802 such lines none said anything on its own. What joins two lines stays, as a note that is never counted: a lone arrow between an
 * old and a new value (Monster Hunter: World "Deviljho α", "↓", "Deviljho Set α"), "&" or "+" between two parts, or "???" where a name is hidden.
 */
const JOINS = /^\s*(?:-+>|=+>|[→↓➜➔⇒]|&|\+|\?{3})\s*$/u
export const isJoiner = (text: string, k: number, all: { text: string }[]) =>
  JOINS.test(text) && !!all[k - 1] && !!all[k + 1] && HAS_WORD.test(all[k - 1]!.text) && HAS_WORD.test(all[k + 1]!.text)

export const tagNotes = (sections: NoteSection[], steamOnly = false, keepGapLines = false): NoteSection[] =>
  withoutLeadAnnouncement(withoutSignOff(flagWarned(regroupBareHeadings(demoteSentenceTitles(sections))))).map((s0) => {
    const s = { ...s0, title: leadInTitle(cleanTitle(s0.title)), items: stripStray(s0.items, keepGapLines) }
    const section = sectionPlatforms(s.title)
    const onlyLinks = s.items.length === 1 && isNewsTitle(s.title) && isLinkLine(s.items[0]!.text)
    return {
      ...s,
      title: SOURCE_NAMES.test(s.title) ? 'Changes' : s.title,
      items: withoutAdjacentRepeats(s.items.map((i) => ({ ...i, text: stripListMark(withoutSocialCalls(i.text)) })).filter((i) => i.text && !SOURCE_NAMES.test(i.text) && !isPromoLine(i.text) && !isCourtesyLine(i.text) && !isLinkLine(i.text) || (i.text && onlyLinks)).filter((i, k, all) => HAS_WORD.test(i.text) || isJoiner(i.text, k, all))).map(({ platforms: _old, note: _note, ...i }) => {
        const platforms = platformsFor(i.text, section, steamOnly)
        const note = isPlayerNote(i.text) || isSizeLine(i.text) || isWarningLine(i.text) || isStampLine(i.text) || onlyLinks || !HAS_WORD.test(i.text)
        const category: NoteCategory = note ? 'other' : itemCategoryOf(i.text, categoryOf(s.title))
        return { ...i, ...(platforms ? { platforms } : {}), pcOnly: !!platforms && isPcOnly(platforms), category, ...(note ? { note: true as const } : {}) }
      }),
    }
  }).filter((s) => s.items.length)

/**
 * bug-097: the same sentence twice in a row in one group is one note ("Fixed an issue where the player could cling to a friendly
 * NPC while airborne." twice, Crimson Desert 1.06). Only back to back and only a sentence of 3 words or more: a repeat further
 * down, or in another group, usually carries its heading's meaning ("Armor Damage increased from 1719 to 1733." under Level 04
 * and Level 05), and a short table cell ("0", "4") is not a sentence.
 */
export const withoutAdjacentRepeats = <T extends { text: string }>(items: T[]): T[] => {
  // Spacing and a closing full stop don't make a different sentence ("Can use Drizzle Water." then "Can use Drizzle Water").
  const same = (t: string) => t.replace(/\s+/g, ' ').trim().replace(/[.!]+$/, '')
  return items.filter((i, n) => n === 0 || same(i.text) !== same(items[n - 1]!.text) || same(i.text).split(' ').length < 3)
}

/**
 * Same-titled groups are one group, wherever they sit in the notes (bug-098: Minecraft 26.60 listed "Gameplay" twice, two other groups apart,
 * because the first rule only joined groups that were back to back). The first keeps its title and its place; the later items follow in order.
 * Returns the titles that were merged, for the feed's log. Groups with no title are never merged with each other.
 */
export const mergeSameTitledGroups = (sections: NoteSection[]): { notes: NoteSection[]; merged: string[] } => {
  const norm = (t: string) => t.replace(/\s+/g, ' ').replace(/^[^\p{L}\p{N}]+|[^\p{L}\p{N}]+$/gu, '').toLowerCase()
  const notes: NoteSection[] = []
  const at = new Map<string, number>()
  const merged: string[] = []
  for (const s of sections) {
    const k = norm(s.title)
    // A group titled with symbols only ("________", an emoji) is a divider: its items join the group above, or are "Changes" when it leads.
    if (s.title.trim() && !HAS_WORD.test(s.title)) {
      if (notes.length) {
        const last = notes.length - 1
        notes[last] = { ...notes[last]!, items: withoutAdjacentRepeats([...notes[last]!.items, ...s.items]) }
        merged.push(s.title)
        continue
      }
      notes.push({ ...s, title: 'Changes' })
      continue
    }
    const i = k ? at.get(k) : undefined
    if (i !== undefined) {
      // bug-097: the merge can put a repeat back to back (Ready or Not Patch 5 ends one "Fixed" group and starts the next with the same line).
      notes[i] = { ...notes[i]!, items: withoutAdjacentRepeats([...notes[i]!.items, ...s.items]) }
      merged.push(notes[i]!.title)
    } else {
      if (k) at.set(k, notes.length)
      notes.push(s)
    }
  }
  return { notes, merged }
}

export const mentionsPs5 = (text: string) => PS5.test(text)
export const mentionsPs4 = (text: string) => /\bPS4\b/i.test(text)
export const mentionsXbox = (text: string) => XBOX.test(text)

// Hosts that are never a studio's PS5 update page: Steam itself, stores, video and social sites, image CDNs.
const NOT_A_PS5_PAGE = /(^|\.)(steampowered\.com|steamcommunity\.com|steamstatic\.com|akamaihd\.net|store\.playstation\.com|youtube\.com|youtu\.be|twitter\.com|x\.com|discord\.gg|discord\.com|reddit\.com|facebook\.com|instagram\.com|tiktok\.com|twitch\.tv|bsky\.app)$/i

/** A picture or video file, not a page a reader can open for the notes (bug-268). An image service may add its sizes after "/:/". */
export const isPictureUrl = (url: string): boolean => {
  try {
    return /\.(?:png|jpe?g|gif|webp|avif|svg|bmp|mp4|webm|mov)(?=$|\/:)/i.test(new URL(url).pathname)
  } catch {
    return false
  }
}

/** The first link in a post to a studio page about this update on PS5 or consoles, judged by its address or link text. */
export const ps5PageOf = (body: string): string | null => {
  const links: { url: string; text: string }[] = []
  for (const m of body.matchAll(/\[url=["']?(https?:\/\/[^\]"'\s]+)["']?\]([\s\S]*?)\[\/url\]/gi)) links.push({ url: m[1]!, text: m[2]! })
  for (const m of body.matchAll(/<a\s[^>]*href=["'](https?:\/\/[^"']+)["'][^>]*>([\s\S]*?)<\/a>/gi)) links.push({ url: m[1]!, text: m[2]! })
  // A bare address counts with the line it sits on as its text ("PS5 patch notes: https://…").
  for (const line of body.split('\n')) for (const m of line.matchAll(/(?<![=["'])\bhttps?:\/\/[^\s\]\[<>"']+/gi)) links.push({ url: m[0], text: line })
  for (const { url, text } of links) {
    let host: string
    try {
      host = new URL(url).hostname
    } catch {
      continue
    }
    if (NOT_A_PS5_PAGE.test(host) || isPictureUrl(url)) continue
    if (/ps5|playstation|console/i.test(`${url} ${text.replace(/<[^>]+>/g, ' ')}`)) return url
  }
  return null
}

const MONTH_ABBR = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec']
/**
 * bug-update-name-us-date-format: a date a studio typed into an update name ("Apex Legends: Latest Update 11/25/2026", "Patch Notes for
 * 08/15/24", "Update 27.11.2024", "Latest Update: 2025/10/10") reads day month year in words, whatever order the studio used ("25 Nov 2026").
 * A date whose month and day could swap ("09/12/23") is read as the order that lands within 3 days of the post's own date; when neither does,
 * or the date is not within a year of the post (a version like "1.20.2024", a stat like "30/28/26"), the text stays as written.
 */
/**
 * bug-168: a title that ends in its own date ("Apex Legends: Latest Update 15 Dec 2026") while the post's UTC day is the next one
 * (16 Dec) shows two dates that disagree, because the studio wrote its local day. A trailing date exactly one day off the post's UTC
 * day is restated as that UTC day ("... Latest Update 16 Dec 2026") when the post's UTC hour fits a timezone skew (see below), so the title agrees with the date on the page and releases that
 * differ only by date stay apart. A date on the same day is left, and so is any other distance (a typo or a back-dated post is not
 * timezone skew), a date a sentence needs ("W/B 17 Mar", "from 29 Jan"), and a leading date. The words are the studio's; only the day moves.
 */
export const alignSkewedTitleDate = (name: string, announcedAt: string | null | undefined): string => {
  const at = announcedAt ? Date.parse(announcedAt) : NaN
  if (Number.isNaN(at)) return name
  const m = /(\b\d{1,2})(?:st|nd|rd|th)?([\s,]+)(Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)[a-z]*\.?,?\s+(\d{4})\s*$/i.exec(name)
  if (!m) return name
  const mon = MONTH_ABBR.findIndex((a) => a.toLowerCase() === m[3]!.toLowerCase())
  const dated = Date.UTC(Number(m[4]), mon, Number(m[1]))
  const post = new Date(at)
  const day = Date.UTC(post.getUTCFullYear(), post.getUTCMonth(), post.getUTCDate())
  if (Math.abs(dated - day) !== 86400e3) return name
  // Only where the post's own UTC hour fits skew (Quinn, #1043): a title the day BEFORE needs an early UTC hour (a studio in the Americas
  // posting in its evening, 00:00 to 09:59Z); a title the day AFTER needs a late one (Asia and the Pacific, 14:00Z on). A post at midday UTC
  // titled the day before is as likely a patch dated the day it was made as a skew, so it stays as written.
  const hour = post.getUTCHours()
  if (dated < day ? hour > 9 : hour < 14) return name
  const before = name.slice(0, m.index).replace(/[\s,:|\u2013\u2014-]+$/, '')
  if (/(?:\bw\/[bce]|\bweek|\bfrom|\buntil|\bby|\bthrough|\bto|\bends?|\bon|\bsince|\bbefore|\bafter|\bof)$/i.test(before)) return name
  if (!/[A-Za-z]/.test(before)) return name
  return `${name.slice(0, m.index)}${post.getUTCDate()} ${MONTH_ABBR[post.getUTCMonth()]} ${post.getUTCFullYear()}`
}

export const dayMonthDates = (name: string, announcedAt: string | null | undefined): string => {
  const at = announcedAt ? Date.parse(announcedAt) : NaN
  if (Number.isNaN(at)) return name
  const DAY = 86400e3
  const valid = (y: number, m: number, d: number) => {
    const t = Date.UTC(y, m - 1, d)
    const back = new Date(t)
    return m >= 1 && m <= 12 && back.getUTCMonth() === m - 1 && back.getUTCDate() === d ? t : NaN
  }
  const year = (t: string) => (t.length === 2 ? 2000 + Number(t) : Number(t))
  return name.replace(/(?<![\d./-])(?:(\d{4})([/.-])(\d{1,2})\2(\d{1,2})|(\d{1,2})([/.-])(\d{1,2})\6(\d{4}|\d{2}))(?![\w]|\.\d)/g, (whole, y4, s1, m1, d1, a, sep, b, yr) => {
    const cands: number[] = []
    // "2026.4.1" is as likely a calendar version as a date: a dotted date counts only when it lands near the post's day.
    if (y4) cands.push(valid(Number(y4), Number(m1), Number(d1)))
    else if (sep === '.') cands.push(...(yr.length === 4 ? [valid(year(yr), Number(b), Number(a)), valid(year(yr), Number(a), Number(b))] : [NaN])) // "1.2.25" is a version, not a date; dd.mm.yyyy and mm.dd.yyyy both occur
    else cands.push(valid(year(yr), Number(a), Number(b)), valid(year(yr), Number(b), Number(a)))
    const ok = cands.filter((t) => !Number.isNaN(t) && Math.abs(t - at) <= (s1 === '.' || sep === '.' ? 3 : 370) * DAY)
    const distinct = [...new Set(ok)]
    const near = distinct.filter((t) => Math.abs(t - at) <= 3 * DAY)
    const pick = distinct.length === 1 ? distinct[0]! : near.length === 1 ? near[0]! : NaN
    if (Number.isNaN(pick)) return whole
    const d = new Date(pick)
    return `${d.getUTCDate()} ${MONTH_ABBR[d.getUTCMonth()]} ${d.getUTCFullYear()}`
  })
}
