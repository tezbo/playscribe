#!/usr/bin/env python3
"""Re-run only the jobs GitHub dropped before they got a runner.

GitHub cancels a queued macOS job with the annotation "The job was not acquired by Runner of type hosted even after multiple
attempts" (24 Dec: runs 51583052059, 51587525546, 51577720772, 51589028721). Such a job never started a step, so re-running it
repeats nothing. When several jobs of a run were dropped and nothing else in it went wrong, it re-runs them together
(rerun-failed-jobs): re-running one job sets the run going, and GitHub then refuses the next one with a 403, so the others waited
for a whole extra attempt (runs 52616703200, 52389866514). When another job ran and failed it re-runs one dropped job, so the
failed job is never repeated; the next finish picks up the next. It acts only when ALL of these hold:
  - the run is finished with a cancelled or failure conclusion, on this repository (not a fork);
  - the run has been attempted at most 12 times (so a job gets the original plus at most 12 re-runs; only a job that never got a runner can be re-run, so the cap bounds waiting, not cost);
  - the commit is still the latest on its branch, for push and pull_request runs (a newer push makes the run stale, and its own concurrency rule cancels it);
  - the job's conclusion is cancelled, it never had a runner, it started no step, and its annotation is exactly the message above.
A dropped job that stays dropped after the last attempt stays cancelled: nothing here turns it into a pass.
Never exits non-zero: a failed run of this workflow would email the account that pushed.
"""
import json
import os
import subprocess
import sys
import time

DROPPED = "The job was not acquired by Runner of type hosted even after multiple attempts"
NONE_DROPPED = "no job was dropped before a runner"
MAX_RUN_ATTEMPT = 12  # re-run while the run is on attempt 1 to 12: at most 12 re-runs per job
LOOKS, LOOK_GAP = 3, 60  # the note can be missing for a while after the job is cancelled (run 53205974534 looked 9 s after): look again, a minute apart


def dropped_jobs(jobs, annotations_of):
    out = []
    for j in jobs:
        if j.get("conclusion") != "cancelled":
            continue
        if j.get("runner_name") or j.get("runner_id"):
            continue  # it had a runner: it ran, and a re-run is not ours to decide
        if any(s.get("started_at") for s in (j.get("steps") or [])):
            continue  # it started a step
        if any((a.get("message") or "").strip() == DROPPED for a in annotations_of(j["id"])):
            out.append(j)
    return out


def without_a_note(jobs, annotations_of):
    """Cancelled jobs that never got a runner, started no step and carry no note at all: perhaps dropped, with the note still to come."""
    return [j["id"] for j in jobs if j.get("conclusion") == "cancelled" and not (j.get("runner_name") or j.get("runner_id"))
            and not any(s.get("started_at") for s in (j.get("steps") or [])) and not annotations_of(j["id"])]


def look(read, sleep=time.sleep, looks=LOOKS):
    """decide(), again after a minute while a job may be dropped but has no note yet. `read` gives decide()'s arguments afresh, so a run
    that was re-run or overtaken by a push in the meantime is judged as it is now. Returns (ids, reason, jobs, what it logged)."""
    log = []
    for n in range(1, looks + 1):
        args = read()
        jobs, annotations_of = args[3], args[4]
        ids, reason = decide(*args)
        bare = without_a_note(jobs, annotations_of) if not ids and reason == NONE_DROPPED else []
        if not bare:
            break
        log.append(f"  look {n}: jobs {bare} never got a runner and have no note yet")
        if n < looks:
            sleep(LOOK_GAP)
    return ids, reason, jobs, log


def decide(run, repo, branch_sha, jobs, annotations_of):
    """Returns (job ids to re-run, reason). Pure: every GitHub read is passed in."""
    if run.get("status") != "completed":
        return [], "run not finished"
    if run.get("conclusion") not in ("cancelled", "failure"):
        return [], f"run concluded {run.get('conclusion')}"
    if (run.get("head_repository") or {}).get("full_name") != repo:
        return [], "not a branch of this repository"
    if int(run.get("run_attempt") or 1) > MAX_RUN_ATTEMPT:
        return [], f"already attempted {run.get('run_attempt')} times"
    if run.get("event") != "workflow_dispatch":
        # The stale-run guard is for push and pull_request runs. A dispatched run is somebody's deliberate ask: its
        # head_sha is the dispatch ref's sha (often main, which moves with every merge), so it is never "the branch's latest".
        sha = branch_sha(run.get("head_branch"))
        if not sha or sha != run.get("head_sha"):
            return [], "commit is no longer the branch's latest"
    ids = [j["id"] for j in dropped_jobs(jobs, annotations_of)]
    return ids, ("re-running dropped jobs" if ids else NONE_DROPPED)


def together(jobs, ids):
    """True when every job that isn't green or skipped is a dropped one, so rerun-failed-jobs repeats nothing that ran."""
    bad = {j["id"] for j in jobs if j.get("conclusion") not in ("success", "skipped", "neutral")}
    return len(ids) > 1 and bad == set(ids)


def gh(*args, method="GET"):
    r = subprocess.run(["gh", "api", "-X", method, *args], capture_output=True, text=True)
    if r.returncode != 0:
        raise RuntimeError(r.stderr.strip()[:200])
    return json.loads(r.stdout) if r.stdout.strip() else {}


def main():
    repo = os.environ["REPO"]
    run_id = os.environ["RUN_ID"]
    dry = os.environ.get("DRY_RUN") == "true"
    lines = []
    try:
        if os.environ.get("DRY_RUN") not in (None, "", "true", "false"):
            raise ValueError("DRY_RUN must be true or false; nothing re-run")
        def branch_sha(branch):
            try:
                return gh(f"repos/{repo}/git/ref/heads/{branch}").get("object", {}).get("sha")
            except RuntimeError:
                return None

        def annotations_of(job_id):
            try:
                return gh(f"repos/{repo}/check-runs/{job_id}/annotations?per_page=50")
            except RuntimeError as e:
                print(f"  could not read job {job_id}'s notes: {e}")
                return []

        run = {}

        def read():
            nonlocal run
            run = gh(f"repos/{repo}/actions/runs/{run_id}")
            jobs = gh(f"repos/{repo}/actions/runs/{run_id}/jobs?filter=latest&per_page=100").get("jobs", [])
            return run, repo, branch_sha, jobs, annotations_of

        ids, reason, jobs, looked = look(read)
        lines.append(f"run {run_id} ({run.get('name')}, attempt {run.get('run_attempt')}): {reason}")
        lines += looked
        if together(jobs, ids):
            if dry:
                lines.append(f"  dry run: would re-run jobs {ids} together")
            else:
                gh(f"repos/{repo}/actions/runs/{run_id}/rerun-failed-jobs", method="POST")
                lines.append(f"  re-ran jobs {ids} together")
            ids = []
        for i in ids[:1]:
            if dry:
                lines.append(f"  dry run: would re-run job {i}")
                continue
            try:
                gh(f"repos/{repo}/actions/jobs/{i}/rerun", method="POST")
                lines.append(f"  re-ran job {i}")
            except RuntimeError as e:
                lines.append(f"  could not re-run job {i}: {e}")
    except Exception as e:  # never fail this workflow: a failed run emails the account that pushed
        lines.append(f"rerun-dropped: {e}")
    print("\n".join(lines))
    summary = os.environ.get("GITHUB_STEP_SUMMARY")
    if summary:
        with open(summary, "a") as f:
            f.write("\n".join(lines) + "\n")
    return 0


if __name__ == "__main__":
    sys.exit(main())
