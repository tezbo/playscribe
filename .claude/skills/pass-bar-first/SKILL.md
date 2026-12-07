---
name: pass-bar-first
description: Use when starting, reviewing or signing any Playscribe change to layout, an edge, a pose or a gesture. Before round one, write the pass bar, the full list of what must be true, including every mirror (top and bottom edge, leading and trailing, every pose, std and AX5), so the fix lands in one round.
---

# Pass bar first

Write what "done" looks like before the first push, and make it symmetric.

## Who writes it
- **The author:** puts the pass bar in the PR body before the first sign request.
- **Quinn or Iris:** if a visual PR has none, the first review reply is the pass bar, and nothing else. After that, sign against it and don't add new bars in later rounds, unless a new finding shows the bar itself was wrong. Say so when that happens.

## What goes in it
For each thing the change touches, list every mirror:
- **Edges:** top and bottom, leading and trailing. A fade, inset or clip fixed on one edge is checked on the other.
- **Poses:** Closed portrait and landscape, Open landscape and portrait, Book, Tabletop (`five-pose-stills`). Say which poses the change can't reach and why.
- **Sizes:** standard and AX5 (`ax3-layout-check`).
- **States:** empty, one, many; light and dark; first run and returning.
- **Transitions:** fold, unfold and fold back with the thing on screen (#839: a sheet open in Open, then folded to Closed).
- **Rules:** the `docs/ux-acceptance.md` IDs it must meet (G-4, V-3, R-7 and so on).

Each line names the still or test that will prove it, and anything left unshot is said plainly.

## Why
- 12 Nov assessment, pattern 1: #455's header fade took three rounds, because the bottom edge was found only after the top was signed.
- #839: the unfold behaviour and the Open-to-Closed fold back were asked for in review, after the first stills. A bar that listed transitions would have put them in round one.
