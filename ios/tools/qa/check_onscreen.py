#!/usr/bin/env python3
"""bug-095: fail when any element in a QA UI dump (the *-ui.txt files the Duo scenarios write) starts left of the screen or runs
past its right edge. Usage: check_onscreen.py <dir or file> ... Exit 1 and list the offenders if there are any.

A dump's first line gives the screen ("App: Playscribe  669x951  (inner display)") and each element ends in "(x,y WxH)".
One-point probes (the fold audit's, the Library's) and elements under 10 pt wide are ignored: they are not UI.

Sideways-scrolling rows are exempt by name, never by shape: a fixed row of equal chips that overflows looks the same in a dump
as a scroll row, and that is the bug this check is for. A child of a row listed in SCROLL_ROWS may run past an edge only while
at least one other child of the same row is wholly on screen (the row is there and scrolls). Anything else past an edge fails.
Add a row here only when its view is a ScrollView(.horizontal) and its children carry the id prefix."""
import re, sys, pathlib

# id prefix -> the scrolling view it belongs to
SCROLL_ROWS = {
    "letter-": "TabletopLetterStrip (UI/TabletopSearch.swift), ScrollView(.horizontal) with an edge fade (R-7)",
    "similarGame": "similar games row (UI/GameBookParts.swift), ScrollView(.horizontal)",
}
ID = re.compile(r"#([\w.\-]+)")

def scroll_row(label):
    m = ID.search(label)
    if not m:
        return None
    return next((p for p in SCROLL_ROWS if m.group(1).startswith(p)), None)

ROW = re.compile(r"^\s*@\d+(?:\s+#\d+)?\s+(\w+)\s+(.*)\((-?[\d.]+),(-?[\d.]+) ([\d.]+)x([\d.]+)\)\s*$")

def check(path):
    lines = pathlib.Path(path).read_text().splitlines()
    m = re.search(r"(\d+)x(\d+)", lines[0]) if lines else None
    if not m:
        return [f"{path}: no screen size on the first line"]
    screen_w = float(m.group(1))
    off, on_rows = [], set()
    for line in lines[1:]:
        r = ROW.match(line)
        if not r:
            continue
        kind, label, x, _y, w, h = r.group(1), r.group(2).strip(), float(r.group(3)), float(r.group(4)), float(r.group(5)), float(r.group(6))
        if w < 10 or h <= 1:
            continue
        row = scroll_row(label)
        if x < -0.5 or x + w > screen_w + 0.5:
            off.append((row, f"{pathlib.Path(path).name}: {kind} {label[:48]!r} x={x:g} w={w:g} (screen {screen_w:g})"))
        elif row:
            on_rows.add(row)
    return [msg for row, msg in off if row is None or row not in on_rows]

def main(args):
    files = []
    for a in args:
        p = pathlib.Path(a)
        files += sorted(p.rglob("*-ui.txt")) if p.is_dir() else [p]
    if not files:
        print("no UI dumps found"); return 2
    bad = [b for f in files for b in check(f)]
    for b in bad:
        print(b)
    print(f"{len(files)} dumps, {len(bad)} elements off screen")
    return 1 if bad else 0

if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
