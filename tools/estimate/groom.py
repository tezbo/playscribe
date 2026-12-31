#!/usr/bin/env python3
"""Grooming checks on a board `cards` export (one JSON per card), read-only.

  groom.py ready --cards DIR [--col backlog,todo] [--sprint S2]   Definition of Ready: flags cards that lack a field
  groom.py size  --cards DIR --sprint S2 [--capacity 72]         sprint sizing: est_work and est_wait per owner against capacity
  groom.py stale --cards DIR --since 2026-12-01 [--prs FILE]     open cards whose PR already merged, done cards with a merged PR and no
                                                                 actual_work, merged PRs naming no card, and open PRs idle over 48 h
  groom.py find  --cards DIR --id bug-278                        the one card whose id starts so, with its title; more than one is an error
  groom.py unsized --cards DIR [--hours 2]                       ready or doing cards made over 2 h ago with no usable est_work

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


def find_card(cards, start):
    """The cards an id or the start of one can mean: the exact id alone if there is one, else every id that carries on from it at a
    `-` (so bug-27 never means bug-278)."""
    exact = [c for c in cards if c['_id'] == start]
    return exact or [c for c in cards if c['_id'].startswith(start.rstrip('-') + '-')]


def close_rows(cards, prs):
    """Merged PRs against the board. Returns (no_actual, no_card): done cards a merged PR names that have no actual_work; and merged PRs
    whose `Card:` line is no card's id, with the ids it could have meant."""
    by_id = {c['_id']: c for c in cards}
    no_actual, no_card = {}, []
    for p in prs:
        if not p.get('merged_at'):
            continue
        for i in CARD_LINE.findall(p.get('body') or ''):
            if i not in by_id:
                no_card.append((p['number'], i, sorted(c['_id'] for c in find_card(cards, i))))
            elif by_id[i].get('col') == 'done' and not str(by_id[i].get('actual_work') or '').strip():
                no_actual.setdefault(i, []).append(p['number'])
    return [(i, sorted(set(n))) for i, n in sorted(no_actual.items())], sorted(no_card)


CREATED = re.compile(r'^(\d{4}-\d\d-\d\d)(?:[ T](\d{1,2}:\d\d)\s*([AP]M)?)?')
AEDT = datetime.timezone(datetime.timedelta(hours=11))


def created_at(x):
    """`created` as the board writes it ("2026-12-31 9:14 AM AEDT"); a date alone is its midnight. None when it can't be read."""
    m = CREATED.match(str(x.get('created') or ''))
    if not m:
        return None
    day, clock, half = m.groups()
    text, form = f"{day} {clock or '0:00'}", '%Y-%m-%d %H:%M'
    if half:
        text, form = f'{text} {half}', '%Y-%m-%d %I:%M %p'
    try:
        return datetime.datetime.strptime(text, form).replace(tzinfo=AEDT)
    except ValueError:
        return None


def unsized_rows(cards, now, after_hours=2):
    """Ready or doing cards with no usable est_work, older than `after_hours`: (id, owner, hours old, or None when `created` can't be read)."""
    from card_check import estimate_problem
    out = []
    for c in cards:
        if c.get('col') not in ('ready', 'doing') or not estimate_problem(c):
            continue
        made = created_at(c)
        h = (now - made).total_seconds() / 3600 if made else None
        if h is None or h > after_hours:
            out.append((c['_id'], owner(c), None if h is None else round(h)))
    return sorted(out)


def find(a):
    if not a.id:
        sys.exit('find needs --id')
    hits = find_card(list(load(a.cards)), a.id)
    for c in hits:
        print(f"{c['_id']}: {c.get('title')} ({c.get('col')})")
    if len(hits) != 1:
        print(f"{len(hits)} cards fit {a.id}" + ('; use the full id' if hits else ''))
    return 0 if len(hits) == 1 else 1


def unsized(a):
    rows = unsized_rows(list(load(a.cards)), datetime.datetime.now(datetime.timezone.utc), a.hours)
    for i, who, h in rows:
        print(f'UNSIZED {i}: {who}, ' + ('created time not readable' if h is None else f'{h} h old'))
    print(f'{len(rows)} ready or doing cards with no size after {a.hours:g} h')
    return 1 if rows else 0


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
    cards = list(load(a.cards))
    st, old = stale_rows(cards, prs, datetime.datetime.now(datetime.timezone.utc))
    no_actual, no_card = close_rows(cards, [p for p in prs if (p.get('merged_at') or '') >= a.since])
    for i, col, ns in st:
        print(f"STALE {i}: still {col}, merged in " + ', '.join(f'#{n}' for n in ns) + ' (matched on the PR body Card: line)')
    for i, ns in no_actual:
        print(f"NO ACTUAL {i}: done, merged in " + ', '.join(f'#{n}' for n in ns) + ', no actual_work')
    for n, i, could in no_card:
        print(f"NO CARD #{n}: names {i}, not on the board" + (f"; could be {', '.join(could)}" if could else ''))
    for n, h in old:
        print(f'IDLE PR #{n}: open, no update for {h} h')
    print(f'{len(st)} open cards with a merged PR, {len(no_actual)} done with no actual, {len(no_card)} merged PRs with no card, {len(old)} open PRs idle over 48 h')
    return 1 if st or no_actual or no_card or old else 0


if __name__ == '__main__':
    ap = argparse.ArgumentParser()
    ap.add_argument('cmd', choices=['ready', 'size', 'stale', 'find', 'unsized'])
    ap.add_argument('--cards', required=True)
    ap.add_argument('--col')
    ap.add_argument('--sprint')
    ap.add_argument('--capacity', type=float, default=72)
    ap.add_argument('--include-done', action='store_true')
    ap.add_argument('--since', default='2026-12-01')
    ap.add_argument('--prs')
    ap.add_argument('--id')
    ap.add_argument('--hours', type=float, default=2)
    a = ap.parse_args()
    sys.exit({'ready': ready, 'size': size, 'stale': stale, 'find': find, 'unsized': unsized}[a.cmd](a))
