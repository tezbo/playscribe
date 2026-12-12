#!/usr/bin/env python3
"""Motion guard (m-motion-haptics-2-reduce-motion, T-4): anything that slides, springs, bounces, scales or loops honours
Reduce Motion. Fails (exit 1) when app Swift (ios/Playscribe) uses a moving transition (.move, .slide, .push, .scale, .offset),
a spring or bouncy animation (.spring, .snappy, .bouncy, .interactiveSpring), or repeatForever, and neither that line nor the
6 lines above it read Reduce Motion (`reduceMotion`, `Motion.`, `isReduceMotionEnabled`, `ReduceMotion`).
Fades (.opacity, .easeOut, .easeInOut, .linear, .default) are not motion and pass. `motion-ok: <why>` on the line skips it,
for motion the player drives (a drag that follows the finger) or a change too small to move anything (a button press).
Run from the repo root; --gha prints GitHub annotations.
"""
import pathlib, re, sys

MOVING = re.compile(r"\.transition\(\s*\.(?:move|slide|push|scale|offset)\b|\.(?:spring|snappy|bouncy|interactiveSpring)\b|repeatForever")
READS = re.compile(r"reduceMotion|Motion\.|isReduceMotionEnabled|ReduceMotion|reduce\b")
problems = []
for p in sorted(pathlib.Path('ios/Playscribe').rglob('*.swift')):
    if p.name == 'Motion.swift':
        continue
    lines = p.read_text(encoding='utf8').split('\n')
    for i, line in enumerate(lines):
        code = line.split('//')[0]
        if not MOVING.search(code) or 'motion-ok' in line:
            continue
        if any(READS.search(l) for l in lines[max(0, i - 6):i + 1]):
            continue
        problems.append((p, i + 1, line.strip()[:110]))

for p, n, text in problems:
    msg = f"moves without a Reduce Motion fallback (use Motion.moving, .slideTransition, or // motion-ok: why): {text}"
    print(f"::error file={p},line={n}::{msg}" if '--gha' in sys.argv else f"{p}:{n}: {msg}")
print(f"motion guard: {len(problems)} problem(s)")
sys.exit(1 if problems else 0)
