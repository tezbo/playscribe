#!/usr/bin/env python3
"""Grooming checks on a board `cards` export (one JSON per card), read-only.

  groom.py ready --cards DIR [--col backlog,todo] [--sprint S2]   Definition of Ready: flags cards that lack a field
  groom.py size  --cards DIR --sprint S2 [--capacity 72]         sprint sizing: est_work and est_wait per owner against capacity

Ready = acceptance criteria (ac), a reason (why or epic), a shape, est_work and est_wait (a number, or n/e with a basis).
Sizing: work is serial per owner, so the sum of est_work is held against the capacity (default 72 h); the sum of
est_work+est_wait is the worst case if every wait blocks the owner. Cards without est_work are listed, not guessed."""
import argparse, glob, json, os, re, sys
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


if __name__ == '__main__':
    ap = argparse.ArgumentParser()
    ap.add_argument('cmd', choices=['ready', 'size'])
    ap.add_argument('--cards', required=True)
    ap.add_argument('--col')
    ap.add_argument('--sprint')
    ap.add_argument('--capacity', type=float, default=72)
    ap.add_argument('--include-done', action='store_true')
    a = ap.parse_args()
    sys.exit(ready(a) if a.cmd == 'ready' else size(a))
