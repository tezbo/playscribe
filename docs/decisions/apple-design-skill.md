# apple-design-skill

Short form. 2026-12-02 / design thread / asked by Terry (link to dickwu/apple-design-skill). Skill: decision-review.

1. Why. The taste gate needs a "does it look good" judgment against Apple's HIG and quality apps; the pending SwiftUI App Design plugin never arrived, and design:design-critique has no HIG text behind it.
3. Value and worth. One free MIT skill, 123 HIG pages from developer.apple.com, held in project files not the public repo as Apple's text is not MIT (including `designing-for-iphone-duo.md`, `layout.md`, `accessibility.md`) and a craft lens, Duo-aware code-audit list. Description only in context until used. Read through before vendoring: no commands, no network calls in the skill itself.
4. Alternatives. Install with `npx skills add` (skipped: cloud agents have no Node, a vendored copy keeps licence in the repo). Sosumi fetches (hosted, queries leave the org). Keep design:design-critique alone (no HIG text). Skipped the re-pull script and the Cursor/Codex/Gemini rule files.
5. Decision. Do it: vendor SKILL.md, LICENSE and references. Iris cites "Skill: apple-design" with file and heading in each design sign. Measure: count design signs citing it and defects it finds that design-critique missed; scrap if unused in the next 3 trains.
6. Learning. A skill that bundles its sources (HIG pages in the folder) beats one that tells agents to browse; check its refresh script is manual and only talks to the source.
