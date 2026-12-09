#!/usr/bin/env python3
"""Weekly PR-body audit (oia-0207-12c): does each merged PR's "Estimate:" line match its card's est_work on the board?

  body_audit.py --cards DIR --since 2026-12-01 [--until 2026-12-08] [--prs FILE.json] [--out FILE.md]

--cards   a board export of the `cards` collection (one JSON file per card), as for estimate.py calibrate.
--prs     a JSON list of merged PRs ({number, merged_at, title, body, user}); without it the script reads them with
          `gh api repos/tezbo/playscribe/pulls?state=closed` (REST only) and keeps those merged in the window.
Dates are UTC days; --until is inclusive. One row per PR: PR, card, body estimate, board estimate, result.
Results: match (same hours within 0.05 h, or both n/e), mismatch, missing (no Card or Estimate line in the body), card-not-on-board,
l0-exempt (a body whose first line is `Lane: L0`). Numbers only; nobody is judged here."""
import argparse, glob, json, os, subprocess, sys, datetime
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from body_check import CARD, EST
from estimate import hours


def board_cards(d):
    out = {}
    for f in glob.glob(os.path.join(d, '*.json')):
        j = json.load(open(f))
        x = j.get('data', j)
        out[j.get('id') or os.path.basename(f)[:-5]] = x
    return out


def is_ne(v):
    return str(v or '').strip().lower().startswith('n/e')


def audit_row(pr, cards):
    body = pr.get('body') or ''
    if body.lstrip().lower().startswith('lane: l0'):
        return pr['number'], '', '', '', 'l0-exempt'
    c, e = CARD.search(body), EST.search(body)
    if not c or not e:
        return pr['number'], c.group(1) if c else '', e.group(1)[:30] if e else '', '', 'missing'
    cid, bv = c.group(1), e.group(1)
    card = cards.get(cid)
    if card is None:
        return pr['number'], cid, bv[:30], '', 'card-not-on-board'
    wv = card.get('est_work')
    if wv is None and isinstance(card.get('data'), dict):
        wv = card['data'].get('est_work')
    if is_ne(bv) and is_ne(wv):
        res = 'match'
    elif is_ne(bv) or is_ne(wv) or hours(bv) is None or hours(wv) is None:
        res = 'mismatch'
    else:
        res = 'match' if abs(hours(bv) - hours(wv)) <= 0.05 else 'mismatch'
    return pr['number'], cid, bv[:30], str(wv)[:30] if wv is not None else 'none', res


def merged_prs(since, until):
    out, page = [], 1
    while True:
        r = subprocess.run(['gh', 'api', '-X', 'GET', 'repos/tezbo/playscribe/pulls', '-f', 'state=closed', '-f', 'base=main', '-f', 'sort=updated',
                            '-f', 'direction=desc', '-f', 'per_page=100', '-f', f'page={page}'], capture_output=True, text=True, check=True)
        batch = json.loads(r.stdout)
        if not batch:
            break
        for p in batch:
            if p.get('merged_at') and since <= p['merged_at'][:10] <= until:
                out.append(p)
        if batch[-1]['updated_at'][:10] < since:
            break
        page += 1
    return out


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    ap.add_argument('--cards', required=True)
    ap.add_argument('--since', required=True)
    ap.add_argument('--until', default=datetime.date.today().isoformat())
    ap.add_argument('--prs')
    ap.add_argument('--out')
    a = ap.parse_args(argv)
    prs = json.load(open(a.prs)) if a.prs else merged_prs(a.since, a.until)
    prs = [p for p in prs if a.since <= p['merged_at'][:10] <= a.until]
    cards = board_cards(a.cards)
    day = {p['number']: p['merged_at'][:10] for p in prs}
    rows = sorted(audit_row(p, cards) for p in prs)
    counts = {}
    for r in rows:
        counts[r[4]] = counts.get(r[4], 0) + 1
    lines = [f'# PR body audit, {a.since} to {a.until}', '', f'{len(rows)} PRs merged to main. ' + ', '.join(f'{k} {v}' for k, v in sorted(counts.items())) + '.', '',
             '| PR | Merged (UTC) | Card | Body estimate | Board est_work | Result |', '|---:|---|---|---|---|---|']
    lines += [f'| #{r[0]} | {day[r[0]]} | {r[1]} | {r[2]} | {r[3]} | {r[4]} |' for r in rows]
    text = '\n'.join(lines) + '\n'
    if a.out:
        os.makedirs(os.path.dirname(os.path.abspath(a.out)), exist_ok=True)
        open(a.out, 'w').write(text)
    print(text if not a.out else lines[2])
    return 0


if __name__ == '__main__':
    sys.exit(main())
