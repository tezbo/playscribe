#!/usr/bin/env python3
"""Pose comes from the container and its reserved regions (DuoReader), never from device or
screen checks (CLAUDE.md, G-4/pose rules). Fails when app code reads UIDevice, UIScreen,
userInterfaceIdiom or screen bounds. Add `pose-ok: <reason>` on a line to allow one use."""
import pathlib, re, sys
BAN = re.compile(r'UIDevice\.current\.(?:userInterfaceIdiom|orientation|model)|UIScreen\.(?:main|screens)|userInterfaceIdiom|\.nativeBounds')
bad = []
for root in ('ios/Playscribe', 'ios/PlayscribeWidget', 'ios/Shared'):
    for p in sorted(pathlib.Path(root).rglob('*.swift')):
        for i, line in enumerate(p.read_text(encoding='utf8').split('\n'), 1):
            s = line.lstrip()
            if s.startswith('//') or 'pose-ok' in line:
                continue
            if BAN.search(line):
                bad.append(f'{p}:{i}: device/screen check, use DuoReader instead: {s[:100]}')
gha = '--gha' in sys.argv
for b in bad:
    print(('::error::' if gha else '') + b)
print('pose source guard:', 'FAIL' if bad else 'ok')
sys.exit(1 if bad else 0)
