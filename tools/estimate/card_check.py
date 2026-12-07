#!/usr/bin/env python3
"""No card, no merge (oia-0207-12): a PR body must name its board card, and that card must carry an estimate.

  card_check.py --body-file FILE|- --cards DIR [--exempt-l0]

FILE is the PR body (`-` reads stdin); DIR is a board `cards` export, one JSON per card (the same export groom.py reads).
The card is the id on a line `Card: <id>` in the body; with no such line, a known card id written anywhere in the body
as a whole word counts. The estimate is `est_work`: a number of hours ("1.5 h", "45 min"), or `n/e` plus a reason
(text after n/e, or the card's `basis`). The placeholder "n/e until estimate.py is run" is not a reason.

Exit 0 = pass. Exit 1 = fail; each failure is one line that starts `FAIL no-card:` (no card named, or not on the board)
or `FAIL no-estimate:` (the card has no usable est_work). Exit 2 = bad call. With --exempt-l0 a body whose first line is
`Lane: L0` passes without a card (docs-only PRs, only when the coordinator allows it)."""
import argparse, os, re, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from estimate import hours
from groom import load


def card_id(body, known):
    m = re.search(r'^\s*card\s*:\s*`?([A-Za-z0-9][A-Za-z0-9._-]*)`?\s*$', body, re.I | re.M)
    if m:
        return m.group(1), True
    for cid in sorted(known, key=len, reverse=True):
        if '-' in cid and re.search(r'(?<![A-Za-z0-9._-])' + re.escape(cid) + r'(?![A-Za-z0-9._-])', body):
            return cid, False
    return None, False


def estimate_problem(card):
    v = str(card.get('est_work') or '').strip()
    if not v:
        return 'est_work is empty'
    if hours(v) is not None:
        return None
    if v.lower().startswith('n/e'):
        reason = re.sub(r'^n/e\s*[:,;.-]?\s*', '', v, flags=re.I).strip()
        if re.search(r'until\s+estimate\.py', reason, re.I):
            reason = ''
        if len(reason) >= 8 or (not reason and str(card.get('basis') or '').strip() not in ('', 'none yet.', 'none yet')):
            return None
        return 'est_work is n/e with no reason'
    return f'est_work "{v[:40]}" is not a number of hours or n/e with a reason'


def check(body, cards, exempt_l0=False):
    """Returns a list of failure lines; empty means pass."""
    if exempt_l0 and re.match(r'\s*lane\s*:\s*l0\b', body, re.I):
        return []
    known = {c['_id']: c for c in cards}
    cid, explicit = card_id(body, known)
    if cid is None:
        return ['FAIL no-card: the PR body names no board card (add a line "Card: <card id>")']
    if cid not in known:
        return [f'FAIL no-card: "{cid}" is not a card on the board']
    p = estimate_problem(known[cid])
    return [f'FAIL no-estimate: card {cid}: {p} (run tools/estimate/estimate.py card and write est_work)'] if p else []


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    ap.add_argument('--body-file', required=True)
    ap.add_argument('--cards', required=True)
    ap.add_argument('--exempt-l0', action='store_true')
    a = ap.parse_args(argv)
    if not os.path.isdir(a.cards):
        print(f'card_check: {a.cards} is not a directory', file=sys.stderr)
        return 2
    body = sys.stdin.read() if a.body_file == '-' else open(a.body_file, encoding='utf-8').read()
    fails = check(body, list(load(a.cards)), a.exempt_l0)
    for f in fails:
        print(f)
    if not fails:
        print('ok: card and estimate found')
    return 1 if fails else 0


if __name__ == '__main__':
    sys.exit(main())
