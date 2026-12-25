#!/usr/bin/env python3
"""s-tour-b-07: fail loudly when a tour step in a QA UI dump (the *-ui.txt a Duo scenario writes) is missing or sits where a control must not.

Usage: check_tour_step.py <ui.txt> <step> <pose: tabletop|book|other> <required id> [<required id> ...]

Fails when
  - the dump has no element whose id (the #name in its label) is each required id: the step is not on screen. A container's own id
    (tourPick, poseTip-tabletop) is not listed by the outline, so name a control inside it;
  - in Tabletop any tappable element starts above the fold (y < 414 is the stage and the fold band 374-414): nothing tappable sits above the fold;
  - in Book any tappable element intersects the hinge band, x 455 to 495.
Other poses get only the first check. The pose comes from the scenario, not from the dump's size (a dump's first line can report the display, not the container). Tappable means Button, Switch, TextField, SearchField, Link or Slider, 10 pt wide or more.
Exit 0 pass, 1 fail, 2 bad usage."""
import re, sys, pathlib

TAPPABLE = {"Button", "Switch", "TextField", "SecureTextField", "SearchField", "Link", "Slider"}
ROW = re.compile(r"^\s*@\d+(?:\s+#\d+(?:@\d+)?)?\s+(\w+)\s+(.*)\((-?[\d.]+),(-?[\d.]+) ([\d.]+)x([\d.]+)\)\s*$")
ID = re.compile(r"#([\w.\-]+)")
TABLETOP_FOLD = (374, 414)
BOOK_HINGE = (455, 495)

def check(path, step, pose, required):
    lines = pathlib.Path(path).read_text().splitlines()
    m = re.search(r"(\d+)x(\d+)", lines[0]) if lines else None
    if not m:
        return [f"{step}: {path} has no screen size on its first line"]
    ids, bad = set(), []
    for line in lines[1:]:
        r = ROW.match(line)
        if not r:
            continue
        kind, label = r.group(1), r.group(2)
        x, y, w, h = (float(r.group(i)) for i in (3, 4, 5, 6))
        for i in ID.findall(label):
            ids.add(i)
        if kind not in TAPPABLE or w < 10 or h <= 1:
            continue
        name = (ID.search(label).group(1) if ID.search(label) else label.strip()[:40])
        if pose == "tabletop" and y < TABLETOP_FOLD[1]:
            bad.append(f"{step}: {kind} {name!r} starts at y={y:g}, above the Tabletop fold (tappable controls belong in the lower half)")
        if pose == "book" and x < BOOK_HINGE[1] and x + w > BOOK_HINGE[0]:
            bad.append(f"{step}: {kind} {name!r} x={x:g} w={w:g} crosses the Book hinge band {BOOK_HINGE[0]}-{BOOK_HINGE[1]}")
    bad += [f"{step}: {req!r} is not on screen" for req in required if req not in ids]
    return bad

if __name__ == "__main__":
    if len(sys.argv) < 5:
        print(__doc__); sys.exit(2)
    out = check(sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4:])
    for o in out:
        print("FAIL " + o)
    if not out:
        print(f"PASS {sys.argv[2]}: {', '.join(sys.argv[4:])} on screen, no control on the fold or hinge")
    sys.exit(1 if out else 0)
