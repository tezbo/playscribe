#!/usr/bin/env python3
"""s-tour-b-07: fail loudly when a tour step in a QA UI dump (the *-ui.txt a Duo scenario writes) is missing or sits where a control must not.

Usage: check_tour_step.py <ui.txt> <step> <pose: tabletop|book|other> <required id> [<required id> ...]

Fails when
  - the dump has no element whose id (the #name in its label) is each required id: the step is not on screen. A container's own id
    (tourPick, poseTip-tabletop) is not listed by the outline, so name a control inside it;
  - in Tabletop any tappable element starts above the fold (y < 414 is the stage and the fold band 374-414): nothing tappable sits above the fold;
  - in Book any tappable element intersects the hinge band, x 455 to 495.
A required token "A<B" asks that the element A sits above B (A's top is above B's top), as the outer cover notice's warnings must be read before Turn on (bug-226). Env TOUR_WITHIN=1 also requires every required id to be fully inside the screen of the first line (bug-227: Not now is always on screen); use it only where the dump's size is the container's.
Other poses get only the first check. The pose comes from the scenario, not from the dump's size (a dump's first line can report the display, not the container). Tappable means Button, Switch, TextField, SearchField, Link or Slider, 10 pt wide or more.
Exit 0 pass, 1 fail, 2 bad usage."""
import os, re, sys, pathlib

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
    ids, bad, frames = set(), [], {}
    sw, sh = float(m.group(1)), float(m.group(2))
    for line in lines[1:]:
        r = ROW.match(line)
        if not r:
            continue
        kind, label = r.group(1), r.group(2)
        x, y, w, h = (float(r.group(i)) for i in (3, 4, 5, 6))
        for i in ID.findall(label):
            ids.add(i)
            frames[i] = (x, y, w, h)
        if kind not in TAPPABLE or w < 10 or h <= 1:
            continue
        name = (ID.search(label).group(1) if ID.search(label) else label.strip()[:40])
        if pose == "tabletop" and y < TABLETOP_FOLD[1]:
            bad.append(f"{step}: {kind} {name!r} starts at y={y:g}, above the Tabletop fold (tappable controls belong in the lower half)")
        if pose == "book" and x < BOOK_HINGE[1] and x + w > BOOK_HINGE[0]:
            bad.append(f"{step}: {kind} {name!r} x={x:g} w={w:g} crosses the Book hinge band {BOOK_HINGE[0]}-{BOOK_HINGE[1]}")
    within = os.environ.get("TOUR_WITHIN") == "1"
    for req in required:
        if "<" in req:
            a, b = req.split("<", 1)
            if a not in frames or b not in frames:
                bad.append(f"{step}: {req!r}: {a if a not in frames else b!r} is not on screen")
            elif frames[a][1] >= frames[b][1]:
                bad.append(f"{step}: {a!r} (y={frames[a][1]:g}) is not above {b!r} (y={frames[b][1]:g}): read it before the button")
            continue
        if req not in ids:
            bad.append(f"{step}: {req!r} is not on screen")
        elif within:
            x, y, w, h = frames[req]
            if y < 0 or y + h > sh or x < 0 or x + w > sw:
                bad.append(f"{step}: {req!r} frame ({x:g},{y:g} {w:g}x{h:g}) is not inside the {sw:g}x{sh:g} screen")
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
