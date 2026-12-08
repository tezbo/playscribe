#!/usr/bin/env python3
"""Grooming checks on a board `cards` export (one JSON per card), read-only.

  groom.py ready --cards DIR [--col backlog,todo] [--sprint S2]   Definition of Ready: flags cards that lack a field
  groom.py size  --cards DIR --sprint S2 [--capacity 72]         sprint sizing: est_work and est_wait per owner against capacity
  groom.py stale --cards DIR --since 2026-12-01 [--prs FILE]     open cards whose PR already merged, and open PRs idle over 48 h

Ready = acceptance criteria (ac), a reason (why or epic), a shape, est_work and est_wait (a number, or n/e with a basis).
Sizing: work is serial per owner, so the sum of est_work is held against the capacity (default 72 h); the sum of
est_work+est_wait is the worst case if every wait blocks the owner. Cards without est_work are listed, not guessed."""
import argparse, datetime, glob, json, os, re, subprocess, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from estimate import hours

SHAPES = json.load(open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'shapes.json')))


def load(d):
    for f in sorted(glob.glob(os.path.join(d, '*.json'))):
        j = json.load(open(f))
        x = j.get('data', j)
        x['_id'] = j.get('id') or os.path.basename(f)[:-5]
        yield x


def owner(x):
    return re.split(r'\s*[(\-–,/]\s*', (x.get('owner') or 'unowned').strip())[0] or 'unowned'


def missing(x):
    m = []
    if not (x.get('ac') or x.get('acceptance')):
        m.append('acceptance criteria')
    if not (x.get('why') or x.get('epic')):
        m.append('why/epic')
    if not (x.get('shape') or SHAPES.get(x['_id'])):
        m.append('shape')
    for k in ('est_work', 'est_wait'):
        v = str(x.get(k) or '')
        if hours(v) is None and not v.lower().startswith('n/e'):
            m.append(k)
        elif v.lower().startswith('n/e') and not x.get('basis'):
            m.append(k + ' n/e without basis')
    return m


def pick(a):
    cols = set(a.col.split(',')) if getattr(a, 'col', None) else None
    for x in load(a.cards):
        if a.sprint and x.get('sprint') != a.sprint:
            continue
        if cols and x.get('col') not in cols:
            continue
        yield x


def ready(a):
    bad = 0
    n = 0
    for x in pick(a):
        n += 1
        m = missing(x)
        if m:
            bad += 1
            print(f"NOT READY {x['_id']}: needs {', '.join(m)}")
    print(f'{n - bad} of {n} cards ready')
    return 1 if bad else 0


def size(a):
    per = {}
    for x in pick(a):
        if x.get('col') == 'done' and not a.include_done:
            continue
        o = per.setdefault(owner(x), {'work': 0.0, 'wait': 0.0, 'n': 0, 'none': []})
        w, t = hours(x.get('est_work')), hours(x.get('est_wait'))
        o['n'] += 1
        if w is None:
            o['none'].append(x['_id'])
            continue
        o['work'] += w
        o['wait'] += t or 0
    over = 0
    for name, o in sorted(per.items(), key=lambda kv: -kv[1]['work']):
        flag = 'OVER' if o['work'] > a.capacity else ('tight' if o['work'] + o['wait'] > a.capacity else 'ok')
        over += flag == 'OVER'
        print(f"{name:12} {o['n']:3} cards  work {o['work']:5.1f} h  work+wait {o['work'] + o['wait']:5.1f} h  of {a.capacity:g} h  {flag}"
              + (f"  no estimate: {len(o['none'])}" if o['none'] else ''))
    return 1 if over else 0


CARD_LINE = re.compile(r'^\s*card\s*:\s*`?([A-Za-z0-9][A-Za-z0-9._-]*)`?\s*$', re.I | re.M)


def stale_rows(cards, prs, now, idle_hours=48):
    """Pure check. cards: card dicts with `_id` and `col`; prs: {number, state, merged_at, created_at, updated_at, title, body}.
    Returns (stale_cards, old_prs): an open card (col not done) that a merged PR names on its body's `Card:` line (the only match used;
    an id in a title or body text does not count); and every open PR with no update for more than `idle_hours`."""
    open_cards = {c['_id']: c for c in cards if c.get('col') != 'done'}
    stale = {}
    for p in prs:
        if not p.get('merged_at'):
            continue
        ids = set(CARD_LINE.findall(p.get('body') or ''))
        for i in ids & set(open_cards):
            stale.setdefault(i, []).append(p['number'])
    old = []
    for p in prs:
        if p.get('merged_at') or p.get('state') != 'open':
            continue
        t = datetime.datetime.fromisoformat(p['updated_at'].replace('Z', '+00:00'))
        h = (now - t).total_seconds() / 3600
        if h > idle_hours:
            old.append((p['number'], round(h)))
    return ([(i, open_cards[i].get('col'), sorted(set(n))) for i, n in sorted(stale.items())], sorted(old))


def gh_prs(since):
    out = []
    for state in ('open', 'closed'):
        page = 1
        while True:
            r = subprocess.run(['gh', 'api', '-X', 'GET', 'repos/tezbo/playscribe/pulls', '-f', f'state={state}', '-f', 'base=main', '-f', 'sort=updated',
                                '-f', 'direction=desc', '-f', 'per_page=100', '-f', f'page={page}'], capture_output=True, text=True, check=True)
            b = json.loads(r.stdout)
            if not b:
                break
            out += b
            if b[-1]['updated_at'][:10] < since:
                break
            page += 1
    return out


def stale(a):
    prs = json.load(open(a.prs)) if a.prs else gh_prs(a.since)
    st, old = stale_rows(list(load(a.cards)), prs, datetime.datetime.now(datetime.timezone.utc))
    for i, col, ns in st:
        print(f"STALE {i}: still {col}, merged in " + ', '.join(f'#{n}' for n in ns) + ' (matched on the PR body Card: line)')
    for n, h in old:
        print(f'IDLE PR #{n}: open, no update for {h} h')
    print(f'{len(st)} open cards with a merged PR, {len(old)} open PRs idle over 48 h')
    return 1 if st or old else 0


if __name__ == '__main__':
    ap = argparse.ArgumentParser()
    ap.add_argument('cmd', choices=['ready', 'size', 'stale'])
    ap.add_argument('--cards', required=True)
    ap.add_argument('--col')
    ap.add_argument('--sprint')
    ap.add_argument('--capacity', type=float, default=72)
    ap.add_argument('--include-done', action='store_true')
    ap.add_argument('--since', default='2026-12-01')
    ap.add_argument('--prs')
    a = ap.parse_args()
    sys.exit({'ready': ready, 'size': size, 'stale': stale}[a.cmd](a))
