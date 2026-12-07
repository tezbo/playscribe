#!/usr/bin/env python3
"""No card, no merge, body edition (oia-0207-12): a PR body must carry two lines, and the gate needs no board access.

  body_check.py --body-file FILE|-  [--exempt-l0]

  Card: <board card id>
  Estimate: <number> h        or        Estimate: n/e: <reason>

Exit 0 = pass. Exit 1 = fail; each missing or bad line is reported on its own line that starts `FAIL card-line:` or
`FAIL estimate-line:`, so the message says which line to fix. Exit 2 = bad call. With --exempt-l0 a body whose first line is
`Lane: L0` passes (docs-only PRs, only where the coordinator allows it). The estimate is audited against the board weekly by hand;
this script only checks that the lines exist and are well formed."""
import argparse, os, re, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from estimate import hours

CARD = re.compile(r'^\s*card\s*:\s*`?([A-Za-z0-9][A-Za-z0-9._-]*)`?\s*$', re.I | re.M)
EST = re.compile(r'^\s*estimate\s*:\s*(.*?)\s*$', re.I | re.M)
PLACEHOLDER = re.compile(r'<[^>]*>|\btbd\b|\btodo\b', re.I)


def check(body, exempt_l0=False):
    """Returns a list of failure lines; empty means pass."""
    if exempt_l0 and re.match(r'\s*lane\s*:\s*l0\b', body, re.I):
        return []
    fails = []
    m = CARD.search(body)
    if not m:
        fails.append('FAIL card-line: no "Card: <board card id>" line in the PR body')
    elif PLACEHOLDER.search(m.group(1)) or '-' not in m.group(1):
        fails.append(f'FAIL card-line: "Card: {m.group(1)}" is not a real card id')
    e = EST.search(body)
    if not e:
        fails.append('FAIL estimate-line: no "Estimate: <number> h" or "Estimate: n/e: <reason>" line in the PR body')
    else:
        v = e.group(1)
        if PLACEHOLDER.search(v) and not re.search(r'\d', v):
            fails.append(f'FAIL estimate-line: "Estimate: {v}" is a placeholder')
        elif v.lower().startswith('n/e'):
            reason = re.sub(r'^n/e\s*[:,;.-]?\s*', '', v, flags=re.I).strip()
            if len(reason) < 8:
                fails.append('FAIL estimate-line: "n/e" needs a reason, as "Estimate: n/e: <reason>"')
        elif hours(v) is None:
            fails.append(f'FAIL estimate-line: "Estimate: {v[:40]}" is not a number of hours (like "1.5 h") or n/e with a reason')
    return fails


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    ap.add_argument('--body-file', required=True)
    ap.add_argument('--exempt-l0', action='store_true')
    a = ap.parse_args(argv)
    body = sys.stdin.read() if a.body_file == '-' else open(a.body_file, encoding='utf-8').read()
    fails = check(body, a.exempt_l0)
    for f in fails:
        print(f)
    if not fails:
        print('ok: Card and Estimate lines found')
    return 1 if fails else 0


if __name__ == '__main__':
    sys.exit(main())
