#!/usr/bin/env python3
"""Plan a Duo run that shoots several branches on one booted simulator, with no compile.

Input `apps`: items separated by newlines or semicolons, each `<branch-or-sha>[:<route>,<route>...]` (routes are -qaRoute values;
default library/playing). For each item this works out the commit and the git tree hash of its ios/ directory, and looks for the
products Precheck kept for exactly that tree and the same Xcode (.github/actions/prebuilt names them `ios-build-<tree>-<xcode hash>`).
An item with no such artifact is SKIPPED and named; it is never built, and never shot from another tree, so every still is of that
branch's own commit.

  duo_multi.py plan   reads APPS, REPO, XC from the environment; writes OUT/plan.json and OUT/run.tsv (sha7, artifact, run id, routes);
                      exits 0 even when items are skipped (the workflow fails the run at the end, after shooting the rest).
"""
import json
import os
import re
import subprocess
import sys

DEFAULT_ROUTES = ["library/playing"]


def parse_apps(text):
    items = []
    for raw in re.split(r"[\n;]+", text or ""):
        raw = raw.strip()
        if not raw:
            continue
        ref, _, routes = raw.partition(":")
        rl = [r for r in re.split(r"[,\s]+", routes.strip()) if r] or list(DEFAULT_ROUTES)
        items.append({"ref": ref.strip(), "routes": rl})
    return items


def artifact_name(tree, xc):
    return f"ios-build-{tree}-{xc}"


def plan(items, resolve, find_artifact, xc):
    """resolve(ref) -> (sha, tree) or None; find_artifact(name) -> run id or None. Pure: the reads are passed in."""
    out = []
    for it in items:
        r = resolve(it["ref"])
        if not r:
            out.append({**it, "status": "skip", "reason": "the ref could not be fetched"})
            continue
        sha, tree = r
        name = artifact_name(tree, xc)
        run_id = find_artifact(name)
        base = {**it, "sha": sha, "sha7": sha[:7], "tree": tree, "artifact": name}
        if run_id:
            out.append({**base, "status": "run", "run_id": str(run_id)})
        else:
            out.append({**base, "status": "skip",
                        "reason": "no Precheck PASS products for this ios/ tree (push the branch and read PRECHECK PASS first)"})
    return out


def sh(*args):
    r = subprocess.run(list(args), capture_output=True, text=True)
    return r.stdout.strip() if r.returncode == 0 else ""


def main():
    repo, xc, out = os.environ["REPO"], os.environ["XC"], os.environ.get("OUT", "out")
    os.makedirs(out, exist_ok=True)

    def resolve(ref):
        if subprocess.run(["git", "fetch", "--depth=1", "origin", ref], capture_output=True).returncode != 0:
            return None
        sha = sh("git", "rev-parse", "FETCH_HEAD")
        tree = sh("git", "rev-parse", "FETCH_HEAD:ios")
        return (sha, tree) if sha and tree else None

    def find_artifact(name):
        v = sh("gh", "api", f"repos/{repo}/actions/artifacts?name={name}&per_page=10", "--jq",
               "[.artifacts[] | select(.expired == false)][0].workflow_run.id // empty")
        return v or None

    items = parse_apps(os.environ.get("APPS", ""))
    result = plan(items, resolve, find_artifact, xc)
    json.dump(result, open(os.path.join(out, "plan.json"), "w"), indent=1)
    with open(os.path.join(out, "run.tsv"), "w") as f:
        for p in result:
            if p["status"] == "run":
                f.write("\t".join([p["sha7"], p["artifact"], p["run_id"], " ".join(p["routes"])]) + "\n")
    for p in result:
        if p["status"] == "run":
            print(f"{p['ref']}: {p['sha7']} tree {p['tree'][:10]} products from run {p['run_id']}; routes {' '.join(p['routes'])}")
        else:
            print(f"SKIPPED {p['ref']}: {p['reason']}")
    return 0


if __name__ == "__main__":
    sys.exit(main() if sys.argv[1:] == ["plan"] else 2)
