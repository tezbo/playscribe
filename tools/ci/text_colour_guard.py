#!/usr/bin/env python3
"""Text colour guard (bug-293): named text colours must be readable on their grounds in light and in dark.

Fails (exit 1) when:
  1. a colour role in ios/Playscribe/UI/Roles.swift is not listed below as text (with the grounds it is drawn on) or as something
     that is not text, so a new role cannot arrive unchecked;
  2. a text role is under 4.5:1 (WCAG AA, small text) on any of its grounds, in either appearance; or
  3. app Swift paints text or a glyph with a fixed colour (a raw `PlayscribeColor`, `.white`, `Color(hex:)`...) outside the files that
     draw only on art, video or a dark panel. A fixed colour is right on a ground that is the same in both appearances: say so on the
     line or the line above with `fixed-ground: <the ground>`.

It cannot see: which ground a role is really drawn on (the table is what we say it is), text over art, opacity, or anything about
size. Stills and the design sign still cover those. Run from the repo root; --gha prints GitHub annotations.
"""
import pathlib, re, sys

PAGE = ['bg', 'surface', 'card']
TINT = 0.16  # Tag draws its words on their own colour at 16%.
TEXT = {
    'textPrimary': PAGE + ['chipFill'],
    'textSecondary': PAGE + ['chipFill', 'selectedChipFill', 'tint'],
    'textTertiary': PAGE + ['chipFill'],
    'newText': PAGE + ['chipFill'],
    'action': PAGE + ['chipFill'],
    'link': PAGE,
    'onAction': ['action'],
    'selectedChipText': ['selectedChipFill'],
    'destructive': PAGE,
    'tagText': ['tint'], 'tagOwned': ['tint'], 'tagWatching': ['tint'], 'tagSimulated': ['tint'],
}
NOT_TEXT = {'bg', 'surface', 'card', 'chipFill', 'selectedChipFill', 'newGraphic', 'controlBorder', 'hairline', 'cardEdge', 'tourRing'}
# Files whose every fixed colour is on art, video or a panel that is dark in both appearances.
FIXED_GROUND_FILES = {'Artwork', 'FrontCover', 'LatestUpdatesDeck', 'OuterCover', 'PlayerView', 'ShareCard', 'TabletopReader', 'SplashView'}
FIXED = r"[^\n]*?(?:PlayscribeColor\.(?!onDark)\w+|(?:\bColor|(?<=[\s(,:?]))\.(?:white|black|red|orange|yellow|green|blue|gray)\b|Color\((?:hex|red|white):)"
RAW = re.compile(r"(?:foregroundStyle\(|foregroundColor\s*=|WholeWordText\(.*\bcolor:)" + FIXED)
# Accepted by design (Iris, 31 Dec 2026): reported, not failed. The red rows in iOS's own menus are accepted too; iOS draws them, so there
# is no colour of ours to check.
ACCEPTED = {('RootView', 'Color.red'): 'white on the red alert badge, as iOS draws its own badges, about 3.6:1 in light'}

UI = pathlib.Path('ios/Playscribe/UI')
problems = []


def hexrgb(h): return tuple(int(h[i:i + 2], 16) / 255 for i in (0, 2, 4))
def over(top, under, a): return tuple(t * a + u * (1 - a) for t, u in zip(top, under))
def lum(c):
    f = lambda v: v / 12.92 if v <= 0.03928 else ((v + 0.055) / 1.055) ** 2.4
    return 0.2126 * f(c[0]) + 0.7152 * f(c[1]) + 0.0722 * f(c[2])
def ratio(a, b):
    x, y = sorted((lum(a), lum(b)))
    return (y + 0.05) / (x + 0.05)


brand = {m[1]: tuple(float(v) for v in m.groups()[1:]) for m in
         re.finditer(r"static let (\w+) = Color\(red: ([\d.]+), green: ([\d.]+), blue: ([\d.]+)\)", (UI / 'PlayscribeBrand.swift').read_text(encoding='utf8'))}
roles, where = {}, {}
for n, line in enumerate((UI / 'Roles.swift').read_text(encoding='utf8').split('\n'), 1):
    m = re.search(r'static let \w+Spec = Spec\(name: "(\w+)", light: 0x([0-9A-Fa-f]{6}), dark: (.+?)(?:, darkAlpha: ([\d.]+))?\)$', line.strip())
    if not m:
        if 'Spec = Spec(' in line:
            problems.append((UI / 'Roles.swift', n, 'this role does not read as `Spec(name:, light: 0x…, dark: …)` on one line, so its colours are not checked'))
        continue
    name, light, dark, alpha = m.groups()
    b, h = re.fullmatch(r'PlayscribeColor\.(\w+)', dark), re.search(r'hex: 0x([0-9A-Fa-f]{6})', dark)
    value = brand.get(b[1]) if b else hexrgb(h[1]) if h else None
    where[name] = n
    roles[name] = {'light': (hexrgb(light), 1.0), 'dark': (value, float(alpha or 1))}
    if name not in TEXT and name not in NOT_TEXT:
        problems.append((UI / 'Roles.swift', n, f'"{name}" is a new role: list it in tools/ci/text_colour_guard.py, as text with its grounds or as not text'))

# `destructive` is not a Spec: its light value is a constant, and dark is the system red (0xFF453A here, for the sum only).
m = re.search(r'static let destructiveLight: UInt32 = 0x([0-9A-Fa-f]{6})', (UI / 'Roles.swift').read_text(encoding='utf8'))
if m:
    where['destructive'] = (UI / 'Roles.swift').read_text(encoding='utf8')[:m.start()].count('\n') + 1
    roles['destructive'] = {'light': (hexrgb(m[1]), 1.0), 'dark': (hexrgb('FF453A'), 1.0)}

checked = 0
lowest = (99, '')
for name, grounds in TEXT.items():
    if name not in roles:
        problems.append((UI / 'Roles.swift', 1, f'"{name}" is listed as text but is not a role any more'))
        continue
    for mode in ('light', 'dark'):
        words = roles[name][mode][0]
        page = roles['bg'][mode][0]
        if words is None:
            problems.append((UI / 'Roles.swift', where[name], f'"{name}" has no {mode} colour this guard can read'))
            continue
        for g in grounds:
            if g == 'tint':
                fills = [(f'its own tint on {p}', over(words, roles[p][mode][0], TINT)) for p in PAGE]
            else:
                c, a = roles[g][mode]
                fills = [(g, over(c, page, a))]
            for label, fill in fills:
                r = ratio(words, fill)
                checked += 1
                lowest = min(lowest, (r, f'{name} on {label}, {mode}'))
                if r < 4.5:
                    problems.append((UI / 'Roles.swift', where[name], f'"{name}" on {label} is {r:.2f}:1 in {mode}; small text needs 4.5:1'))

for p in sorted(pathlib.Path('ios/Playscribe').rglob('*.swift')):
    if p.stem in FIXED_GROUND_FILES | {'Roles', 'PlayscribeBrand'}:
        continue
    lines = p.read_text(encoding='utf8').split('\n')
    for i, line in enumerate(lines):
        code = line.split('//')[0]
        if not RAW.search(code) or 'fixed-ground:' in line or (i and 'fixed-ground:' in lines[i - 1]):
            continue
        known = next((why for (stem, mark), why in ACCEPTED.items() if p.stem == stem and mark in code), None)
        if known:
            print(f"accepted: {p}:{i + 1}: {known}")
            continue
        problems.append((p, i + 1, f'text or a glyph in a fixed colour (use a PlayscribeRole, or say `fixed-ground: <the ground>`): {line.strip()[:110]}'))

for p, n, text in problems:
    print(f"::error file={p},line={n}::{text}" if '--gha' in sys.argv else f"{p}:{n}: {text}")
print(f"text colour guard: {len(problems)} problem(s), {checked} pairs checked, lowest {lowest[0]:.2f}:1 ({lowest[1]})")
sys.exit(1 if problems else 0)
