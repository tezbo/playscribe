# Source

Vendored from https://github.com/dickwu/apple-design-skill (commit ab027f0, 27 Nov 2026), retrieved 2026-12-02. MIT, Copyright (c) 2026 Peilin Wu (`LICENSE`). Includes `SKILL.md` and `references/` (123 HIG pages pulled from developer.apple.com, plus curated guides).
Changes: the `scripts/pull-hig.mjs` row removed from the SKILL.md table, and the script not copied (it only fetches developer.apple.com and is not needed for reviews). The upstream agent files (`.cursorrules`, `AGENTS.md`, `GEMINI.md`, `.github`) are not copied.
Read-through before vendoring: SKILL.md and the script read; no commands, no network calls, no instructions outside design review. Refresh by re-vendoring a newer commit, not by running the script in a session.
Playscribe rules win where they differ (CLAUDE.md: Tabletop view-only stage, reserved regions, pose from the container, no source names in UI). The HIG says a tab bar for top-level navigation and a template check "point of view"; Iris judges those against `docs/ux-acceptance.md` first. Duo API statements: check against the installed SDK's swiftinterface, as CLAUDE.md requires.
Requested by Terry 2 Dec 2026. Decision: `docs/decisions/apple-design-skill.md`.
