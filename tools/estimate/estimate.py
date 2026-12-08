#!/usr/bin/env python3
"""Playscribe estimates from our own recorded actuals (playscribe-estimate skill).

  calibrate --cards DIR       board `cards` export (one JSON per card) -> tools/estimate/history.json
  card --shape S "scope"      comparable past cards with actuals, a PERT from them, the wait range, a basis line
  backtest                    leave-one-out accuracy of each method on recorded cards

Why: agent-estimate 0.10.0 returns one fixed PERT per task type (coding is always 25/50/90 min), so it cannot
tell a one-flag change from a new alert path. Our anchored estimates beat it on Sprint 1, so this tool makes
anchoring fast and the same for everyone, and gives sign-queue wait its own line from history.
Shapes: backend (feed, data, relay, push), tooling (CI, harness, scripts), ui_fix (app bug or polish),
feature (a new app or cross-stack path), copy (words only).
"""
import argparse, glob, json, math, os, re, statistics as st, subprocess, sys

HERE = os.path.dirname(os.path.abspath(__file__))
HIST = os.path.join(HERE, 'history.json')
SHAPES = os.path.join(HERE, 'shapes.json')
CLI_TYPE = {'backend': 'coding', 'tooling': 'config', 'ui_fix': 'app_dev', 'feature': 'app_dev', 'copy': 'frontend'}


def hours(v):
    """A card's free-text hours ("1.1 h (spread 0.25 h)", "about 5 h", "45 min", "3-6 h") as a number, or None."""
    if v is None or v == '':
        return None
    if isinstance(v, (int, float)):
        return float(v)
    s = str(v).lower()
    if s.startswith(('n/e', 'shared')) or 'did not report' in s:
        return None
    m = re.search(r'(\d+(?:\.\d+)?)\s*(?:-|to|–)\s*(\d+(?:\.\d+)?)\s*(h|hour|min)', s)
    if m:
        x = (float(m.group(1)) + float(m.group(2))) / 2
        return x / 60 if m.group(3) == 'min' else x
    m = re.search(r'(\d+(?:\.\d+)?)\s*(h\b|hour|min)', s)
    if not m:
        return None
    x = float(m.group(1))
    return x / 60 if m.group(2) == 'min' else x


def words(s):
    return set(w for w in re.findall(r'[a-z0-9]+', s.lower()) if len(w) > 2)


def calibrate(cards_dir):
    labels = json.load(open(SHAPES))
    rows = []
    for f in sorted(glob.glob(os.path.join(cards_dir, '*.json'))):
        d = json.load(open(f))
        x = d.get('data', d)
        cid = d.get('id') or os.path.basename(f)[:-5]
        shape = x.get('shape') or labels.get(cid)
        act, actw = hours(x.get('actual_work')), hours(x.get('actual_wait'))
        if not shape or (act is None and actw is None):
            continue
        rows.append({'id': cid, 'shape': shape, 'sprint': x.get('sprint'), 'title': (x.get('title') or '')[:120],
                     'est': hours(x.get('est_work')), 'act': act, 'est_wait': hours(x.get('est_wait')), 'act_wait': actw})
    json.dump(rows, open(HIST, 'w'), indent=1)
    print(f'{len(rows)} cards with actuals -> {HIST}')


def load():
    return json.load(open(HIST))


def pert(a):
    a = sorted(a)
    o, m, p = a[0], st.median(a), a[-1]
    return o, m, p, (o + 4 * m + p) / 6


def comparables(rows, shape, text, k=5, exclude=None):
    pool = [r for r in rows if r['act'] and r['id'] != exclude and r['shape'] == shape]
    if len(pool) < 3:
        pool = [r for r in rows if r['act'] and r['id'] != exclude]
    w = words(text)
    pool.sort(key=lambda r: -len(w & words(r['id'] + ' ' + r['title'])) / max(1, len(w | words(r['id'] + ' ' + r['title']))))
    return pool[:k]


def wait_range(rows, shape, exclude=None):
    w = sorted(r['act_wait'] for r in rows if r['shape'] == shape and r['act_wait'] is not None and r['id'] != exclude)
    if len(w) < 4:
        return None
    q = st.quantiles(w, n=10)  # p10 and p90: a range that should hold about 8 in 10 waits
    return round(q[0], 1), round(st.median(w), 1), round(q[8], 1), len(w)


def cli_hours(shape, text):
    try:
        out = subprocess.run(['agent-estimate', 'estimate', '--format', 'json', '--type', CLI_TYPE[shape], text],
                             capture_output=True, text=True, timeout=60).stdout
        return json.loads(out)['tasks'][0]['effective_duration_minutes'] / 60
    except Exception:
        return None


def card(shape, text):
    rows = load()
    comp = comparables(rows, shape, text)
    o, m, p, e = pert([r['act'] for r in comp])
    print(f'Comparable cards ({shape}), actual work:')
    for r in comp:
        est = f"est {r['est']:.1f} h, " if r['est'] else ''
        print(f"  {r['id']}: {est}actual {r['act']:.1f} h")
    print(f'Suggested PERT from them: O {o:.1f} / M {m:.1f} / P {p:.1f} h -> {e:.1f} h. Adjust O, M and P for what differs, then say why.')
    c = cli_hours(shape, text)
    if c is not None:
        print(f'agent-estimate {CLI_TYPE[shape]} prior, cross-check only (fixed per type): {c:.1f} h')
    w = wait_range(rows, shape)
    if w:
        print(f'est_wait ({shape}, n={w[3]}): {w[0]}-{w[2]} h, median {w[1]} h (CI, stills, signs)')
    print('basis: "' + f"{shape}; comparables " + ', '.join(f"{r['id']} {r['act']:.1f} h" for r in comp) + f'; wait from {shape} history"')


def score(pairs, floor=0.05):
    lg = [abs(math.log(max(a, floor) / max(e, floor))) for e, a in pairs]
    return f'median {math.exp(st.median(lg)):.2f}x off, {sum(x <= math.log(2) for x in lg)}/{len(lg)} within 2x' if lg else 'n=0'


def backtest(sprint=None):
    rows = load()
    sub = [r for r in rows if r['act'] and r['est'] and (sprint is None or r['sprint'] == sprint)]
    cli = {'backend': 52 / 60, 'tooling': 21 / 60, 'ui_fix': 101 / 60, 'feature': 101 / 60, 'copy': 26 / 60, 'qa_tooling': 21 / 60, 'ui_feature': 101 / 60}
    comp = lambda r: pert([q['act'] for q in comparables(rows, r['shape'], r['id'] + ' ' + r['title'], exclude=r['id'])])[3]
    print(f'Work, {len(sub)} cards' + (f' in {sprint}' if sprint else ''))
    print('  agent-estimate prior alone:  ', score([(cli[r['shape']], r['act']) for r in sub]))
    print('  comparables alone:           ', score([(comp(r), r['act']) for r in sub]))
    print('  estimate on the card:        ', score([(r['est'], r['act']) for r in sub]))
    print('  by shape, estimate on the card (n, median actual/estimate, median x off):')
    for sh in sorted({r['shape'] for r in sub}):
        g = [r for r in sub if r['shape'] == sh]
        print(f"    {sh}: n={len(g)}, actual/est {st.median([r['act'] / r['est'] for r in g]):.2f}, {score([(r['est'], r['act']) for r in g])}")
    sw = [r for r in rows if r['act_wait'] is not None and (sprint is None or r['sprint'] == sprint)]
    inside = [r for r in sw if (w := wait_range(rows, r['shape'], r['id'])) and w[0] <= r['act_wait'] <= w[2]]
    print(f'Wait, {len(sw)} cards: card estimate', score([(r['est_wait'], r['act_wait']) for r in sw if r['est_wait'] is not None]),
          f'| inside the shape range: {len(inside)}/{len(sw)}')


if __name__ == '__main__':
    ap = argparse.ArgumentParser()
    sp = ap.add_subparsers(dest='cmd', required=True)
    a = sp.add_parser('calibrate'); a.add_argument('--cards', required=True)
    b = sp.add_parser('card'); b.add_argument('--shape', required=True, choices=sorted(CLI_TYPE)); b.add_argument('scope')
    c = sp.add_parser('backtest'); c.add_argument('--sprint')
    args = ap.parse_args()
    if args.cmd == 'calibrate':
        calibrate(args.cards)
    elif args.cmd == 'card':
        card(args.shape, args.scope)
    else:
        backtest(args.sprint)
