#!/usr/bin/env python3
"""Backfill cycle time per board card from the cards' linked PRs (read-only; writes a JSON file, never the board).

  backfill.py --cards DIR --out FILE [--ci]

cycle_h = first linked PR opened -> last linked PR merged (work PLUS waiting; it is not actual_work).
ci_h    = (with --ci) the longest workflow run on each PR's head commit, summed over the card's PRs.
          Needs the `gh` CLI. A card with no merged linked PR is left out.
Card -> PR links come from the card's `pr`, `links`, `shipped`, `merged`, `done_note` and `note` fields ("#663", /pull/663)."""
import argparse, glob, json, os, re, subprocess, sys
from datetime import datetime

REPO = 'tezbo/playscribe'
FIELDS = ('pr', 'links', 'shipped', 'merged', 'done_note', 'note_done')


def gh(path):
    r = subprocess.run(['gh', 'api', path], capture_output=True, text=True)
    return json.loads(r.stdout) if r.returncode == 0 and r.stdout.strip() else None


def ts(s):
    return datetime.fromisoformat(s.replace('Z', '+00:00')).timestamp()


def merged_prs():
    out = {}
    for p in range(1, 20):
        page = gh(f'repos/{REPO}/pulls?state=closed&per_page=100&page={p}')
        if not page:
            break
        for x in page:
            if x.get('merged_at'):
                out[x['number']] = {'open': ts(x['created_at']), 'merge': ts(x['merged_at']), 'sha': x['head']['sha']}
    return out


def pr_numbers(card):
    text = ' '.join(json.dumps(card.get(f, '')) for f in FIELDS)
    nums = {int(n) for n in re.findall(r'(?:#|/pull/)(\d{2,4})\b', text)}
    m = re.match(r'pr-(\d+)', card.get('_id', ''))
    if m:
        nums.add(int(m.group(1)))
    return nums


def ci_hours(sha):
    runs = (gh(f'repos/{REPO}/actions/runs?head_sha={sha}&per_page=50') or {}).get('workflow_runs', [])
    best = 0.0
    for r in runs:
        if r.get('run_started_at') and r.get('updated_at'):
            best = max(best, ts(r['updated_at']) - ts(r['run_started_at']))
    return best / 3600


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--cards', required=True)
    ap.add_argument('--out', required=True)
    ap.add_argument('--ci', action='store_true')
    a = ap.parse_args()
    prs = merged_prs()
    rows = []
    for f in sorted(glob.glob(os.path.join(a.cards, '*.json'))):
        d = json.load(open(f))
        x = d.get('data', d)
        x['_id'] = d.get('id') or os.path.basename(f)[:-5]
        if x.get('col') != 'done':
            continue
        linked = sorted(n for n in pr_numbers(x) if n in prs)
        if not linked:
            continue
        opened = min(prs[n]['open'] for n in linked)
        merged = max(prs[n]['merge'] for n in linked)
        row = {'id': x['_id'], 'prs': linked, 'cycle_h': round((merged - opened) / 3600, 2)}
        if a.ci:
            row['ci_h'] = round(sum(ci_hours(prs[n]['sha']) for n in linked), 2)
        rows.append(row)
    json.dump(rows, open(a.out, 'w'), indent=1)
    print(f'{len(rows)} done cards with a merged linked PR -> {a.out}')


if __name__ == '__main__':
    main()
