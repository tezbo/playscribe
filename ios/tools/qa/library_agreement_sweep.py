#!/usr/bin/env python3
"""mf-03 sweep: do a game's Library tile, deck card and game page agree on its newest PS5 update?

A port of the app's own rules, run over every game in the feed (a checkout of the `feed` branch, or
any folder holding v1/index.json and v1/games/<id>.json):

  PatchData.swift   Release.ps5State, isLikelyOnPS5, staleLikely, isPS5Listed, ps5Date, latestDate
  AppModel.swift    releases (drops pending and not-yet-arrived rows), ps5Releases, latestOnPS5,
                    newestReportedPS5, newestPCStory, LibraryRow.updatedKey (the "Recently updated" sort)
  LibraryView.swift tileDate (default sort; a read game, so no "New update" mark)
  LatestUpdatesDeck latestDeckAll (On PS5 rows only, the last 90 days, one card per game, newest)
  GameBookParts     the page's update list leads with the newest PS5 row that is not stale

Usage: library_agreement_sweep.py <feed checkout> [--now 2026-12-29] [--list N] [--fixed]
(--fixed models the deck after mf-03, which leaves out likely rows 30+ days old; without it, the deck before.)
Prints the counts per finding, then up to N examples of each. Exit 0 always: it is evidence, not a gate.
Curated fixtures the app bundles for a few games are not merged here; the feed is what a player gets.
"""
import argparse
import json
import os
import sys
from collections import Counter, defaultdict
from datetime import datetime, timedelta, timezone

LIKELY_DAYS = 30
DECK_DAYS = 90
# The app before mf-03 kept 30-day-old likely rows in the deck; --fixed models the deck without them.
STALE_IN_DECK = True


def day(s):
    if not s:
        return None
    d = datetime.fromisoformat(s.replace("Z", "+00:00"))
    return d if d.tzinfo else d.replace(tzinfo=timezone.utc)


def plat(r, name):
    return next((p for p in r.get("platforms", []) if p.get("platform") == name), None)


def live_at(p):
    la = p.get("liveAt") if p else None
    return day(la.get("value")) if isinstance(la, dict) else None


def announced(r):
    return day(r["announcedAt"])


def ps5_date(r):
    return live_at(plat(r, "ps5")) or announced(r)


def latest_date(r):
    ds = [live_at(p) for p in r.get("platforms", [])]
    ds = [d for d in ds if d]
    return max(ds) if ds else announced(r)


def ps5_state(r):
    p = plat(r, "ps5")
    if p is None:
        return "pending"
    live_elsewhere = any(q.get("platform") != "ps5" and q.get("status") == "live" for q in r.get("platforms", []))
    ver, st = p.get("verification"), p.get("status")
    if ver == "pending" and st != "live":
        return "pending"
    if st == "live":
        links = r.get("links") or {}
        has_source = bool(links.get("steamNotes") or links.get("ps5Page"))
        return "onPS5" if (ver != "reported" or live_elsewhere or has_source) else "reported"
    if st == "announced":
        return "announced" if ver == "official" else ("onPS5" if live_elsewhere else "pending")
    if st == "notPlanned":
        return "notPlanned" if ver == "official" else ("onPS5" if live_elsewhere else "pending")
    return "onPS5" if live_elsewhere else "pending"


def is_likely(r):
    if ps5_state(r) != "onPS5":
        return False
    p = plat(r, "ps5")
    return p.get("verification") in ("assumed", "pending") or p.get("status") != "live"


def stale_likely(r, now):
    """None, or (kind, day) as Release.staleLikely."""
    if not is_likely(r) or (now - ps5_date(r)) < timedelta(days=LIKELY_DAYS):
        return None
    p = plat(r, "ps5")
    pc = next((q for q in r.get("platforms", []) if q.get("platform") == "pc" and q.get("status") == "live"), None)
    if (p.get("verification") == "pending" and p.get("status") == "live") or pc is None:
        return ("announced", announced(r))
    return ("outOnPC", live_at(pc) or ps5_date(r))


def listed(r):
    return ps5_state(r) in ("onPS5", "announced", "reported")


def newer_key(datefn):
    return lambda r: (datefn(r), announced(r), r["id"])


def sweep_game(doc, now):
    g = doc["game"]
    rels = [r for r in doc.get("releases", [])
            if ps5_state(r) != "pending" and (day(r.get("arrivesAt")) or datetime.min.replace(tzinfo=timezone.utc)) <= now]
    ps5 = sorted([r for r in rels if listed(r)], key=newer_key(ps5_date), reverse=True)
    latest = next((r for r in ps5 if ps5_state(r) == "onPS5" and stale_likely(r, now) is None), None)
    rep = next((r for r in ps5 if ps5_state(r) == "reported" and r.get("ps4") is not True and stale_likely(r, now) is None), None)
    if rep and latest and not ps5_date(rep) > ps5_date(latest):
        rep = None
    nonlaunch = [r for r in rels if r.get("launch") is not True]
    stories = [latest_date(r) for r in nonlaunch if not listed(r)]
    stories += [s[1] for s in (stale_likely(r, now) for r in nonlaunch) if s]
    pc_story = max(stories) if stories else None
    release_day = day(g.get("ps5Release"))

    # LibraryView.tileDate, default sort.
    if rep:
        tile = ("reported", ps5_date(rep).date(), rep["id"])
    elif latest:
        d = ps5_date(latest)
        if pc_story and pc_story.date() > d.date():
            tile = ("pcOnly", pc_story.date(), None)
        elif is_likely(latest):
            tile = ("likely", d.date(), latest["id"])
        else:
            tile = ("updated", d.date(), latest["id"])
    elif pc_story and (release_day is None or pc_story > release_day):
        tile = ("pcOnly", pc_story.date(), None)
    else:
        tile = ("release", release_day.date() if release_day else None, None)

    # LibraryRow.updatedKey: max of the On PS5 and the reported dates, else the release day.
    sort_dates = [ps5_date(r) for r in (latest, rep) if r]
    sort_day = (max(sort_dates) if sort_dates else release_day)
    sort_day = sort_day.date() if sort_day else None

    # LatestUpdatesDeck: On PS5 rows, not launch markers, from the last 90 days; the game's newest.
    cutoff = now - timedelta(days=DECK_DAYS)
    deck = next((r for r in ps5 if ps5_state(r) == "onPS5" and r.get("launch") is not True and ps5_date(r) > cutoff
                 and (STALE_IN_DECK or stale_likely(r, now) is None)), None)

    # The page's update list: the PS5 group (listed, not stale), newest first.
    page = next((r for r in ps5 if stale_likely(r, now) is None and r.get("launch") is not True), None)
    return dict(id=g["id"], name=g["name"], tile=tile, sort_day=sort_day, deck=deck, page=page, now=now)


def findings(s):
    out = []
    kind, tday, tid = s["tile"]
    if kind in ("reported", "likely", "updated") and s["sort_day"] != tday:
        out.append(("sort-date-differs-from-tile", f"tile {kind} {tday}, sort {s['sort_day']}"))
    if kind == "pcOnly" and s["sort_day"] != tday:
        out.append(("tile-pc-story-sorts-by-older-date", f"tile Out on PC {tday}, sort {s['sort_day']}"))
    d = s["deck"]
    if d is not None and stale_likely(d, s["now"]) is not None:
        out.append(("deck-card-is-a-stale-likely-row", f"deck {d['id']} {ps5_date(d).date()} reads as {stale_likely(d, s['now'])[0]}, tile {kind} {tday}"))
    if d is not None and kind in ("reported", "likely", "updated", "pcOnly") and ps5_date(d).date() != tday:
        out.append((f"deck-card-differs-from-tile ({kind})", f"deck {d['id']} {ps5_date(d).date()}, tile {kind} {tday}"))
    p = s["page"]
    if p is not None:
        pstate, pday = ps5_state(p), ps5_date(p).date()
        if kind in ("reported", "likely", "updated"):
            if p["id"] != tid and pday > tday:
                out.append((f"page-leads-newer-{pstate}-than-tile", f"page {p['id']} {pstate} {pday}, tile {kind} {tday}"))
        elif kind == "release" and pstate != "announced":
            out.append((f"tile-release-but-page-has-{pstate}", f"page {p['id']} {pday}, tile release {tday}"))
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("feed")
    ap.add_argument("--now")
    ap.add_argument("--list", type=int, default=5)
    ap.add_argument("--fixed", action="store_true", help="model the mf-03 deck (no stale likely rows)")
    a = ap.parse_args()
    global STALE_IN_DECK
    STALE_IN_DECK = not a.fixed
    now = datetime.fromisoformat(a.now).replace(tzinfo=timezone.utc) if a.now else datetime.now(timezone.utc)
    root = os.path.join(a.feed, "v1") if os.path.isdir(os.path.join(a.feed, "v1")) else a.feed
    index = json.load(open(os.path.join(root, "index.json")))
    counts, examples, kinds = Counter(), defaultdict(list), Counter()
    swept = 0
    for g in index["games"]:
        path = os.path.join(root, "games", f"{g['id']}.json")
        if not os.path.exists(path):
            continue
        s = sweep_game(json.load(open(path)), now)
        swept += 1
        kinds[s["tile"][0]] += 1
        for key, detail in findings(s):
            counts[key] += 1
            examples[key].append(f"{s['name']} ({s['id']}): {detail}")
    print(f"feed {index.get('updatedAt')}  now {now.date()}  games swept {swept}")
    print("tile kinds: " + ", ".join(f"{k} {v}" for k, v in sorted(kinds.items())))
    print(f"games with a finding: {sum(1 for _ in set(e.split(' (')[0] for v in examples.values() for e in v))}")
    for key, n in counts.most_common():
        print(f"\n{key}: {n}")
        for e in examples[key][: a.list]:
            print(f"  {e}")
    if not counts:
        print("no findings")


if __name__ == "__main__":
    sys.exit(main())
