import unittest
from rerun_dropped import DROPPED, LOOK_GAP, decide, look, together

REPO = "tezbo/playscribe"


def run(**kw):
    r = {"status": "completed", "conclusion": "cancelled", "run_attempt": 1, "head_branch": "claude/x", "head_sha": "abc",
         "head_repository": {"full_name": REPO}}
    r.update(kw)
    return r


def job(i, conclusion="cancelled", runner=None, steps=None):
    return {"id": i, "conclusion": conclusion, "runner_name": runner, "runner_id": None, "steps": steps or []}


def ann(msgs):
    return lambda job_id: [{"message": m} for m in msgs.get(job_id, [])]


LATEST = lambda b: "abc"


class Rerun(unittest.TestCase):
    def test_dropped_job_is_rerun(self):
        ids, _ = decide(run(), REPO, LATEST, [job(1)], ann({1: [DROPPED]}))
        self.assertEqual(ids, [1])

    def test_job_that_ran_and_failed_is_left_alone(self):
        jobs = [job(1, "failure", "GitHub Actions 7", [{"started_at": "t"}]), job(2)]
        ids, _ = decide(run(conclusion="failure"), REPO, LATEST, jobs, ann({1: ["tests failed"], 2: [DROPPED]}))
        self.assertEqual(ids, [2])

    def test_cancelled_after_it_started_is_left_alone(self):
        jobs = [job(1, "cancelled", "GitHub Actions 7", [{"started_at": "t"}])]
        ids, _ = decide(run(), REPO, LATEST, jobs, ann({1: [DROPPED]}))
        self.assertEqual(ids, [])

    def test_cancelled_by_a_newer_push_has_no_annotation(self):
        ids, _ = decide(run(), REPO, LATEST, [job(1)], ann({}))
        self.assertEqual(ids, [])

    def test_other_message_is_left_alone(self):
        ids, _ = decide(run(), REPO, LATEST, [job(1)], ann({1: ["The operation was canceled."]}))
        self.assertEqual(ids, [])

    def test_stale_commit_is_left_alone(self):
        ids, why = decide(run(), REPO, lambda b: "newer", [job(1)], ann({1: [DROPPED]}))
        self.assertEqual(ids, [])
        self.assertIn("latest", why)

    def test_dispatched_run_is_rerun_though_main_moved(self):
        r = run(event="workflow_dispatch", head_branch="main")
        ids, _ = decide(r, REPO, lambda b: "newer", [job(1)], ann({1: [DROPPED]}))
        self.assertEqual(ids, [1])

    def test_dispatched_run_still_obeys_the_attempt_cap(self):
        r = run(event="workflow_dispatch", head_branch="main", run_attempt=13)
        self.assertEqual(decide(r, REPO, lambda b: "newer", [job(1)], ann({1: [DROPPED]}))[0], [])

    def test_attempt_cap(self):
        self.assertEqual(decide(run(run_attempt=12), REPO, LATEST, [job(1)], ann({1: [DROPPED]}))[0], [1])
        self.assertEqual(decide(run(run_attempt=13), REPO, LATEST, [job(1)], ann({1: [DROPPED]}))[0], [])

    def test_fork_is_left_alone(self):
        r = run(head_repository={"full_name": "someone/playscribe"})
        self.assertEqual(decide(r, REPO, LATEST, [job(1)], ann({1: [DROPPED]}))[0], [])

    def test_success_and_running_are_left_alone(self):
        self.assertEqual(decide(run(conclusion="success"), REPO, LATEST, [job(1)], ann({1: [DROPPED]}))[0], [])
        self.assertEqual(decide(run(status="in_progress"), REPO, LATEST, [job(1)], ann({1: [DROPPED]}))[0], [])

    def test_unknown_branch_is_left_alone(self):
        self.assertEqual(decide(run(), REPO, lambda b: None, [job(1)], ann({1: [DROPPED]}))[0], [])

    def test_two_dropped_jobs_go_together(self):
        jobs = [job(1), job(2), job(3, "success", "GitHub Actions 7"), job(4, "skipped")]
        ids, _ = decide(run(conclusion="failure"), REPO, LATEST, jobs, ann({1: [DROPPED], 2: [DROPPED]}))
        self.assertTrue(together(jobs, ids))

    def test_never_together_when_another_job_ran_and_failed(self):
        for other in ("failure", "cancelled", "timed_out"):
            jobs = [job(1), job(2), job(3, other, "GitHub Actions 7", [{"started_at": "t"}])]
            ids, _ = decide(run(conclusion="failure"), REPO, LATEST, jobs, ann({1: [DROPPED], 2: [DROPPED]}))
            self.assertEqual(ids, [1, 2])
            self.assertFalse(together(jobs, ids), other)

    def test_one_dropped_job_is_not_a_group(self):
        self.assertFalse(together([job(1)], [1]))

    def looks(self, *reads):
        """look() over one (run, jobs, notes) per look; returns its answer and the seconds it slept."""
        slept, left = [], list(reads)

        def read():
            r, jobs, notes = left.pop(0)
            return r, REPO, LATEST, jobs, ann(notes)
        ids, why, _, log = look(read, slept.append)
        return ids, why, slept, log

    def test_a_note_that_comes_late_is_seen_on_the_next_look(self):   # run 53205974534
        ids, _, slept, log = self.looks((run(), [job(1)], {}), (run(), [job(1)], {1: [DROPPED]}))
        self.assertEqual((ids, slept, len(log)), ([1], [LOOK_GAP], 1))

    def test_a_note_that_never_comes_is_not_a_drop(self):
        ids, _, slept, log = self.looks(*[(run(), [job(1)], {})] * 3)
        self.assertEqual((ids, slept, len(log)), ([], [LOOK_GAP] * 2, 3))

    def test_no_second_look_when_the_answer_is_known(self):
        ran = job(1, "failure", "GitHub Actions 7", [{"started_at": "t"}])
        for r, jobs, notes in ((run(), [job(1)], {1: [DROPPED]}), (run(), [job(1)], {1: ["The operation was canceled."]}),
                               (run(conclusion="failure"), [ran], {}), (run(head_sha="old"), [job(1)], {})):
            self.assertEqual(self.looks((r, jobs, notes))[2], [])

    def test_a_push_between_looks_stops_it(self):
        ids, why, _, _ = self.looks((run(), [job(1)], {}), (run(head_sha="old"), [job(1)], {1: [DROPPED]}))
        self.assertEqual(ids, [])
        self.assertIn("latest", why)


if __name__ == "__main__":
    unittest.main()
