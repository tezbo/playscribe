#!/usr/bin/env python3
"""Playscribe copy lint (Ezra). Flags UI-string mistakes in Swift sources.
Rules: C1 straight apostrophe, C2 dot separator, C3 date without a year, C4 promise words, C5 Checked line with a clock time, C6 bare "No updates yet".
Usage: copy_lint.py PATH... [--baseline FILE] [--write-baseline FILE]
Exit 1 if there are findings not in the baseline. Suppress one line with `// copy-lint: ok`.
Python 3 standard library only."""
import re, sys, os, argparse

MONTH = r'(?:Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Sept|Oct|Nov|Dec)[a-z]*'
LIT = re.compile(r'"((?:[^"\\\n]|\\.)*)"')
C1 = re.compile(r"[A-Za-z]'[A-Za-z]")                       # don't, isn't, game's
C2 = re.compile(r'[·•∙⋅]')                # middle dot, bullet
C3 = re.compile(r'\b\d{1,2}\s+' + MONTH + r'\b(?!,?\s+(?:19|20)\d\d)(?!\s*\\\()')  # 22 Oct with no year
C3F = re.compile(r'\bd{1,2}\s+MMM+\b(?!.*y)')                # date format without y
C4 = re.compile(r"\b(?:coming soon|(?<!as )soon(?! as)|we'll|we’ll|will)\b", re.I)  # "as soon as" is not a promise
C5 = re.compile(r'Checked.*(\d{1,2}:\d\d|HH:mm|h:mm)')   # Checked line is relative under 24 h, else a date, never a clock time
C6 = re.compile(r'\bNo updates yet\b')                    # reads as a claim about the game; use "No PS5 updates found yet."
SKIP_PATH = re.compile(r'(Tests?|UITests?|Fixtures?|Preview|\.build)(/|$)')

def is_ui_string(s):
    if len(s) < 4 or ' ' not in s.strip(): return False
    if re.match(r'^(https?://|/|[A-Za-z0-9_.-]+\.[a-z]{2,4}$)', s): return False
    if re.search(r'[{}$]|%[@dfs0-9.]|^\w+(\.\w+)+$', s) and not re.search(r'[a-z]{3,} [a-z]{3,}', s): return False
    return bool(re.search(r'[A-Za-z]{2,}', s))

def scan_file(path):
    out = []
    try: lines = open(path, encoding='utf-8').read().split('\n')
    except Exception: return out
    for n, line in enumerate(lines, 1):
        if 'copy-lint: ok' in line: continue
        code = line.split('//')[0] if '"' not in line.split('//')[0] else line
        for m in LIT.finditer(code):
            s = m.group(1)
            if C3F.search(s) and 'MMM' in s:
                out.append((path, n, 'C3', 'date format has no year', s)); continue
            if not is_ui_string(s): continue
            if C1.search(s): out.append((path, n, 'C1', "straight apostrophe, use ’", s))
            if C2.search(s): out.append((path, n, 'C2', 'dot separator, use words, a comma or a label', s))
            if C3.search(s): out.append((path, n, 'C3', 'date without a year, write 22 Oct 2026', s))
            if C5.search(s): out.append((path, n, 'C5', 'Checked line with a clock time, use relative under 24 h, else a date with the year', s))
            if C6.search(s): out.append((path, n, 'C6', 'reads as a claim about the game, write No PS5 updates found yet.', s))
            if C4.search(s): out.append((path, n, 'C4', 'promise word (soon, will), state facts only', s))
    return out

def walk(paths):
    for p in paths:
        if os.path.isfile(p): yield p; continue
        for root, _, files in os.walk(p):
            if SKIP_PATH.search(root + '/'): continue
            for f in files:
                if f.endswith('.swift'): yield os.path.join(root, f)

def key(f): return f'{os.path.basename(f[0])}|{f[2]}|{f[4]}'

def main():
    ap = argparse.ArgumentParser(); ap.add_argument('paths', nargs='+')
    ap.add_argument('--baseline'); ap.add_argument('--write-baseline')
    a = ap.parse_args()
    found = [f for p in walk(a.paths) for f in scan_file(p)]
    if a.write_baseline:
        open(a.write_baseline, 'w').write('\n'.join(sorted({key(f) for f in found})) + '\n')
        print(f'baseline written: {len(found)} findings'); return 0
    base = set(open(a.baseline).read().split('\n')) if a.baseline and os.path.exists(a.baseline) else set()
    new = [f for f in found if key(f) not in base]
    for p, n, r, why, s in new: print(f'{p}:{n}: {r} {why}: "{s}"')
    print(f'copy-lint: {len(new)} new finding(s), {len(found)-len(new)} in baseline')
    return 1 if new else 0

if __name__ == '__main__': sys.exit(main())
