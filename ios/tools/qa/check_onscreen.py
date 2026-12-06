#!/usr/bin/env python3
"""bug-095: fail when any element in a QA UI dump (the *-ui.txt files the Duo scenarios write) starts left of the screen or runs
past its right edge. Usage: check_onscreen.py <dir or file> ... Exit 1 and list the offenders if there are any.

A dump's first line gives the screen ("App: Playscribe  669x951  (inner display)") and each element ends in "(x,y WxH)".
One-point probes (the fold audit's, the Library's) and elements under 10 pt wide are ignored: they are not UI."""
import re, sys, pathlib

ROW = re.compile(r"^\s*@\d+(?:\s+#\d+)?\s+(\w+)\s+(.*)\((-?[\d.]+),(-?[\d.]+) ([\d.]+)x([\d.]+)\)\s*$")

def check(path):
    lines = pathlib.Path(path).read_text().splitlines()
    m = re.search(r"(\d+)x(\d+)", lines[0]) if lines else None
    if not m:
        return [f"{path}: no screen size on the first line"]
    screen_w = float(m.group(1))
    bad = []
    for line in lines[1:]:
        r = ROW.match(line)
        if not r:
            continue
        kind, label, x, _y, w, h = r.group(1), r.group(2).strip(), float(r.group(3)), float(r.group(4)), float(r.group(5)), float(r.group(6))
        if w < 10 or h <= 1:
            continue
        if x < -0.5 or x + w > screen_w + 0.5:
            bad.append(f"{pathlib.Path(path).name}: {kind} {label[:48]!r} x={x:g} w={w:g} (screen {screen_w:g})")
    return bad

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
