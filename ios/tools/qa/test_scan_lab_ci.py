#!/usr/bin/env python3
"""Local mock tests for the Scan lab CI shell (scan_lab_ci.sh) and the step logic of scan-lab-ci.yml.

Runs on Linux with no Xcode: xcodebuild, xcrun simctl and xcodegen are mocks on PATH; git and python3 are real.
Each scenario runs the workflow's own `run:` lines, in order, each under `bash --noprofile --norc -eo pipefail`
(what `shell: bash` runs), with the step `if:` conditions this workflow uses, then checks exit files, the judge's
verdict, cleanup, and that only the all-good scenario ends green.

What it cannot show: macOS bash 3.2 behaviour, real xcodebuild exit codes, real simctl messages, GitHub's own
step evaluation and signal timing. Usage: python3 ios/tools/qa/test_scan_lab_ci.py [-k name]
"""
import json, os, shutil, signal, stat, subprocess, sys, tempfile, time, unittest

import hashlib
GOOD = hashlib.sha256(b"mock bottle xcodegen 2.48.0").hexdigest()      # the mock bottle's sha256, as in MOCK
HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, "..", "..", ".."))
WORKFLOW = os.path.join(ROOT, ".github", "workflows", "scan-lab-ci.yml")
CASES = ["normal", "normal-optin", "lab-off", "lab-on", "red-leak-global", "red-leak-app", "red-leak-test",
         "red-declared-lab-normal-build", "red-recompute-on", "red-recompute-off"]
# What the mock xcodebuild requires to see for each case, so a case run with the wrong build, selection or env fails.
EXPECT = {
    "normal": ("normal", 1, {}),
    "normal-optin": ("normal", 1, {"TEST_RUNNER_PLAYSCRIBE_SCAN_LAB_OPT_IN": "1"}),
    "lab-off": ("lab", 2, {"TEST_RUNNER_SCAN_LAB_RUN": "lab", "TEST_RUNNER_SCAN_LAB_EXPECT": "off"}),
    "lab-on": ("lab", 2, {"TEST_RUNNER_SCAN_LAB_RUN": "lab", "TEST_RUNNER_SCAN_LAB_EXPECT": "on",
                          "TEST_RUNNER_PLAYSCRIBE_SCAN_LAB_OPT_IN": "1"}),
    "red-leak-global": ("lab", 2, {}),
    "red-leak-app": ("leak-app", 1, {}),
    "red-leak-test": ("leak-test", 2, {}),
    "red-declared-lab-normal-build": ("normal", 1, {"TEST_RUNNER_SCAN_LAB_RUN": "lab", "TEST_RUNNER_SCAN_LAB_EXPECT": "off"}),
    "red-recompute-on": ("recompute", 2, {"TEST_RUNNER_SCAN_LAB_RUN": "lab", "TEST_RUNNER_SCAN_LAB_EXPECT": "on",
                                          "TEST_RUNNER_PLAYSCRIBE_SCAN_LAB_OPT_IN": "1"}),
    "red-recompute-off": ("recompute", 2, {"TEST_RUNNER_SCAN_LAB_RUN": "lab", "TEST_RUNNER_SCAN_LAB_EXPECT": "off"}),
}

MOCK = r'''#!/usr/bin/env python3
import json, os, sys, time, uuid
import hashlib
BOTTLE = b"mock bottle xcodegen 2.48.0"
GOOD = hashlib.sha256(BOTTLE).hexdigest()
FORMULA = {"name": "xcodegen", "full_name": "xcodegen", "tap": "homebrew/core", "revision": 0,
           "versions": {"stable": "2.48.0", "head": "HEAD", "bottle": True}, "dependencies": [], "build_dependencies": [],
           "installed": [], "deprecated": False, "disabled": False,
           "bottle": {"stable": {"rebuild": 0, "files": {"arm64_golden_gate": {"sha256": GOOD}, "arm64_sequoia": {"sha256": "bb" * 32}}}}}
tool = os.path.basename(sys.argv[0]); a = sys.argv[1:]
cfg = json.load(open(os.environ["MOCK_CONFIG"]))
state_path = os.environ["MOCK_STATE"]
def load(): return json.load(open(state_path))
def save(s): json.dump(s, open(state_path, "w"))
def calls(line):
    with open(os.environ["MOCK_CALLS"], "a") as f: f.write(line + "\n")
calls(tool + " " + " ".join(a))
if tool == "brew":
    calls("brew-env " + " ".join(k + "=" + os.environ.get(k, "") for k in ("HOMEBREW_NO_AUTO_UPDATE", "HOMEBREW_API_AUTO_UPDATE_SECS", "HOMEBREW_NO_INSTALL_UPGRADE")))
    f = dict(FORMULA, **cfg.get("formula", {}))
    cache = os.path.join(os.environ["MOCK_CACHE"], "0123abcd--xcodegen--%s.%s.bottle.tar.gz" % (f["versions"]["stable"], cfg.get("cache_tag", "arm64_golden_gate")))
    if a == ["info", "--json=v2", "--formula", "homebrew/core/xcodegen"]:
        if cfg.get("brew_info_fail"): print("Error: mock API unavailable", file=sys.stderr); sys.exit(1)
        if "brew_installed" in cfg: f["installed"] = [{"version": cfg["brew_installed"], "poured_from_bottle": cfg["poured"], "built_as_bottle": cfg["poured"]}]
        print(json.dumps({"formulae": [f], "casks": []})); sys.exit(0)
    if a == ["fetch", "--force-bottle", "--formula", "homebrew/core/xcodegen"]:
        if cfg.get("fetch_fail"): print("Error: mock download failed", file=sys.stderr); sys.exit(1)
        os.makedirs(os.path.dirname(cache), exist_ok=True)
        open(cache, "wb").write(cfg.get("bottle_content", BOTTLE.decode()).encode())
        print("==> Downloading bottle (mock, no network)"); sys.exit(0)
    if a == ["--cache", "--force-bottle", "--formula", "homebrew/core/xcodegen"]:
        print(cache); sys.exit(0)
    if a[:1] == ["install"] and a[-2:] == ["--formula", "homebrew/core/xcodegen"] and set(a[1:-2]) <= {"--force-bottle"}:
        forced = "--force-bottle" in a
        # Model: a bottle brew judges unusable for this OS is built from source unless --force-bottle is given.
        poured = (forced or not cfg.get("bottle_unusable")) and not cfg.get("pour_from_source")
        v = cfg.get("pour_version", f["versions"]["stable"])
        c = json.load(open(os.environ["MOCK_CONFIG"])); c.update(xcodegen_version=v, brew_installed=v, poured=poured)
        json.dump(c, open(os.environ["MOCK_CONFIG"], "w"))
        d = os.environ["MOCK_OTHERBIN"] if cfg.get("install_elsewhere") else os.path.dirname(sys.argv[0])
        os.symlink(os.path.realpath(sys.argv[0]), os.path.join(d, "xcodegen"))
        print("==> Pouring xcodegen--%s.arm64_golden_gate.bottle.tar.gz" % v if poured else "==> swift build (from source)"); sys.exit(0)
    print("mock brew: unexpected arguments " + " ".join(a), file=sys.stderr); sys.exit(2)
if tool == "xcodegen":
    if a[:1] == ["--version"]: print("Version: " + cfg.get("xcodegen_version", "2.48.0")); sys.exit(0)
    if a[:1] == ["generate"]:
        if not os.path.exists("project.yml"): print("no project.yml", file=sys.stderr); sys.exit(1)
        os.makedirs("Playscribe.xcodeproj", exist_ok=True); print("Created project"); sys.exit(0)
    sys.exit(2)
if tool == "xcrun":
    assert a[0] == "simctl", a
    a = a[1:]; s = load()
    if a[0] == "help": sys.exit(0)
    if a[:2] == ["list", "-j"]:
        if a[2:] == ["devicetypes", "runtimes"]:
            types = [{"name": "iPhone 17", "identifier": "com.apple.CoreSimulator.SimDeviceType.iPhone-17"}]
            if not cfg.get("no_duo"): types.append({"name": "iPhone Duo", "identifier": "com.apple.CoreSimulator.SimDeviceType.iPhone-Duo"})
            print(json.dumps({"devicetypes": types, "runtimes": [{"identifier": "com.apple.CoreSimulator.SimRuntime.iOS-27-1", "isAvailable": True}]})); sys.exit(0)
        if a[2:] == ["devices"]:
            print(json.dumps({"devices": {"com.apple.CoreSimulator.SimRuntime.iOS-27-1": s["devices"]}})); sys.exit(0)
    if a[0] == "create":
        name = a[1]
        if any(name.endswith("-" + c) for c in cfg.get("create_fail", [])):
            print("An error was encountered processing the command (domain=com.apple.CoreSimulator.SimError, code=405)", file=sys.stderr); sys.exit(1)
        u = str(uuid.uuid4()).upper(); s["devices"].append({"name": name, "udid": u, "state": "Shutdown"}); save(s); print(u); sys.exit(0)
    def find(u): return next((d for d in s["devices"] if d["udid"] == u), None)
    if a[0] == "shutdown":
        d = find(a[1])
        if d is None: print("Invalid device: " + a[1], file=sys.stderr); sys.exit(148)
        if d["state"] != "Booted": print("Unable to shutdown device in current state: Shutdown", file=sys.stderr); sys.exit(149)
        d["state"] = "Shutdown"; save(s); sys.exit(0)
    if a[0] == "delete":
        d = find(a[1])
        if d is None: print("Invalid device: " + a[1], file=sys.stderr); sys.exit(148)
        key = d["name"].split("-", 3)[-1]
        if key in cfg.get("delete_fail_always", []): print("delete refused (mock)", file=sys.stderr); sys.exit(1)
        if key in cfg.get("delete_fail_once", []) and not d.get("failed_once"):
            d["failed_once"] = True; save(s); print("delete refused once (mock)", file=sys.stderr); sys.exit(1)
        s["devices"].remove(d); save(s); sys.exit(0)
    sys.exit(2)
if tool == "xcodebuild":
    if a == ["-version"]:
        # Writes like a real process: line 1, a pause, line 2, and death by SIGPIPE if the reader has gone. This shows a
        # plausible mechanism for run 49757331992's preflight failure; that run's log never recorded the exit status.
        import signal; signal.signal(signal.SIGPIPE, signal.SIG_DFL)
        sys.stdout.write("Xcode " + cfg.get("xcode_version", "27.1") + "\n"); sys.stdout.flush(); time.sleep(0.3)
        if cfg.get("version_fail"):                              # a genuine failure: version line, diagnostic, nonzero
            sys.stderr.write("xcodebuild: error: mock diagnostic: unable to load the simulator runtime list\n"); sys.exit(72)
        sys.stdout.write("Build version 27A9275\n"); sys.stdout.flush(); sys.exit(0)
    def opt(k): return a[a.index(k) + 1]
    dd = opt("-derivedDataPath")
    if a[0] == "build-for-testing":
        name = os.path.basename(dd)
        lab = any(x == "OTHER_SWIFT_FLAGS=$(inherited) -DSCAN_LAB" for x in a)
        if lab != (name in ("lab", "recompute")): print("error: mock: lab flag mismatch for " + name); sys.exit(65)
        if name in cfg.get("build_fail", []): print("error: mock compile error"); print("** TEST BUILD FAILED **"); sys.exit(65)
        os.makedirs(dd, exist_ok=True); print("** TEST BUILD SUCCEEDED **"); sys.exit(0)
    if a[0] == "test-without-building":
        case = os.path.basename(os.readlink("/proc/self/fd/1"))[:-4]
        build, nsel, env = json.loads(os.environ["MOCK_EXPECT"])[case]
        sel = [x for x in a if x.startswith("-only-testing:")]
        if os.path.basename(dd) != build or len(sel) != nsel or not os.path.isdir(dd):
            print("mock: wrong build or selection for " + case + ": " + dd + " " + str(sel)); sys.exit(70)
        for k in ["TEST_RUNNER_PLAYSCRIBE_SCAN_LAB_OPT_IN", "TEST_RUNNER_SCAN_LAB_RUN", "TEST_RUNNER_SCAN_LAB_EXPECT"]:
            if os.environ.get(k) != env.get(k): print("mock: env " + k + " wrong for " + case); sys.exit(70)
        s = load(); u = opt("-destination")[3:]
        d = next((d for d in s["devices"] if d["udid"] == u), None)
        if d is None: print("mock: no such simulator"); sys.exit(70)
        if CASES_BOOTED := cfg.get("leave_booted", []):
            if case in CASES_BOOTED: d["state"] = "Booted"; save(s)
        if case == cfg.get("sleep_case"):
            open(os.environ["MOCK_STATE"] + ".sleeping", "w").write(case); time.sleep(60)
        if case in cfg.get("infra_case", []):
            print("xcodebuild: error: Failed to prepare device for impending launch. (Underlying Error: Unable to boot the Simulator.)"); print("** TEST EXECUTE FAILED **"); sys.exit(70)
        src = cfg.get("swap_log", {}).get(case, case)
        sys.stdout.write(open(os.path.join(os.environ["MOCK_FIXTURES"], src + ".log")).read())
        code = cfg.get("exit", {}).get(case, 65 if case.startswith("red-") else 0)
        print("** TEST EXECUTE " + ("SUCCEEDED" if code == 0 else "FAILED") + " **"); sys.exit(code)
    sys.exit(2)
sys.exit(2)
'''


def cond_true(cond, outcomes, cancelled):
    if cond is None:
        return not cancelled and all(o == "success" for o in outcomes.values() if o != "skipped") and all(o != "failure" for o in outcomes.values())
    c = cond.replace("${{", "").replace("}}", "").strip()
    if c == "always()":
        return True
    if c == "!cancelled() && steps.gen.outcome == 'success'":
        return not cancelled and outcomes.get("gen") == "success"
    raise AssertionError("condition this harness does not model: " + c)


class Run:
    def __init__(self, test, cfg, no_xcodegen=False, env=None, mutate=None, brew=False):
        self.t = tempfile.mkdtemp(prefix="sl-ci-")
        self.repo = os.path.join(self.t, "work", "playscribe")
        subprocess.run(["git", "clone", "-q", BASE, self.repo], check=True)
        subprocess.run(["git", "-C", self.repo, "config", "user.email", "t@example.invalid"], check=True)
        subprocess.run(["git", "-C", self.repo, "config", "user.name", "t"], check=True)
        if mutate:
            mutate(self.repo)
            subprocess.run(["git", "-C", self.repo, "commit", "-qam", "mutate"], check=True)
        self.bin = os.path.join(self.t, "bin"); os.makedirs(self.bin)
        mock = os.path.join(self.t, "mock.py"); open(mock, "w").write(MOCK)
        os.chmod(mock, 0o755)
        for tool in ["xcodebuild", "xcrun"] + ([] if no_xcodegen else ["xcodegen"]) + (["brew"] if brew else []):
            os.symlink(mock, os.path.join(self.bin, tool))
        for tool in ["git", "python3", "bash", "env", "cat", "grep", "sed", "sort", "head", "tr", "wc", "cut", "mkdir",
                     "sleep", "kill", "dirname", "basename", "ls"]:
            p = shutil.which(tool)
            if p: os.symlink(p, os.path.join(self.bin, tool))
        self.temp = os.path.join(self.t, "runner_temp"); os.makedirs(self.temp)
        # Not ours: another run's scratch folder and an unrelated worktree of the same checkout.
        self.other_temp = os.path.join(self.temp, "scanlab-999-1", "scratch", "keep"); os.makedirs(self.other_temp)
        self.user_wt = os.path.join(self.t, "user-worktree")
        subprocess.run(["git", "-C", self.repo, "worktree", "add", "-q", "--detach", self.user_wt, "HEAD"], check=True)
        self.state = os.path.join(self.t, "sim.json")
        json.dump({"devices": [
            {"name": "iPhone Duo", "udid": "USER-BOOTED", "state": "Booted"},
            {"name": "scanlab-999-1-normal", "udid": "OTHER-RUN", "state": "Shutdown"},
            {"name": "scanlab-4242-1-normal", "udid": "SAME-TAG-PREEXISTING", "state": "Shutdown"}]}, open(self.state, "w"))
        cfgp = os.path.join(self.t, "cfg.json"); json.dump(cfg, open(cfgp, "w"))
        self.calls = os.path.join(self.t, "calls.txt")
        self.summary = os.path.join(self.t, "summary.md")
        devdir = os.path.join(self.t, "Xcode_27.1.app", "Contents", "Developer"); os.makedirs(devdir)
        wf = YAML
        # Mocks first, then this machine's PATH (which has no xcodebuild, xcrun, xcodegen or brew; asserted below).
        self.otherbin = os.path.join(self.t, "otherbin"); os.makedirs(self.otherbin)   # empty unless a test installs there
        self.env = {"PATH": self.otherbin + os.pathsep + self.bin + os.pathsep + os.environ["PATH"], "HOME": self.t, "LANG": "C.UTF-8", "GITHUB_RUN_ID": "4242", "GITHUB_RUN_ATTEMPT": "1",
                    "RUNNER_TEMP": self.temp, "RUNNER_ENVIRONMENT": "github-hosted", "GITHUB_STEP_SUMMARY": self.summary,
                    "MOCK_CONFIG": cfgp, "MOCK_CACHE": os.path.join(self.t, "brew-cache"), "MOCK_OTHERBIN": self.otherbin, "MOCK_STATE": self.state, "MOCK_CALLS": self.calls,
                    "MOCK_FIXTURES": os.path.join(self.repo, "ios", "tools", "qa", "scan_lab_fixtures"),
                    "MOCK_EXPECT": json.dumps(EXPECT), "SCAN_LAB_RETRY_SLEEP": "0", "PYTHONDONTWRITEBYTECODE": "1"}
        self.env.update({k: str(v) for k, v in wf["jobs"]["scan-lab"]["env"].items()})
        self.env["DEVELOPER_DIR"] = devdir
        self.env["SCAN_LAB_BREW"] = os.path.join(self.bin, "brew")       # stands in for /opt/homebrew/bin/brew
        self.env.update(env or {})
        self.env = {k: v for k, v in self.env.items() if v is not None}        # a None value removes a variable
        assert wf["defaults"]["run"]["shell"] == "bash"
        for tool in ("xcodebuild", "xcrun", "xcodegen", "brew"):
            found = shutil.which(tool, path=self.env["PATH"])
            assert found is None or found.startswith(self.bin), "a real " + tool + " is on PATH: " + found
        self.steps = [s for s in wf["jobs"]["scan-lab"]["steps"] if "run" in s]
        self.outcomes, self.rc = {}, {}

    def run_step(self, step):
        script = os.path.join(self.t, "step.sh"); open(script, "w").write(step["run"])
        return subprocess.Popen(["bash", "--noprofile", "--norc", "-eo", "pipefail", script], cwd=self.repo, env=self.env,
                                stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)

    def play(self, cancel_in=None):
        cancelled = False
        for i, step in enumerate(self.steps):
            sid = step.get("id") or (step["run"].split("scan_lab_ci.sh ")[1].split()[0] if "scan_lab_ci.sh " in step["run"] else "s%d" % i)
            if not cond_true(step.get("if"), self.outcomes, cancelled):
                self.outcomes[sid] = "skipped"; continue
            p = self.run_step(step)
            if cancel_in and cancel_in in step["run"] and not cancelled:
                deadline = time.time() + 30
                while not os.path.exists(self.state + ".sleeping") and time.time() < deadline: time.sleep(0.05)
                t0 = time.time(); p.send_signal(signal.SIGINT)
                out, _ = p.communicate(timeout=7.5)     # GitHub escalates after 7.5 s; we must be out before that
                self.cancel_secs = time.time() - t0
                cancelled = True
            else:
                out, _ = p.communicate(timeout=120)
            self.rc[sid] = p.returncode
            self.out = getattr(self, "out", "") + "\n### " + step.get("name", sid) + " (exit %d)\n" % p.returncode + out
            self.outcomes[sid] = "success" if p.returncode == 0 else ("cancelled" if cancelled and p.returncode == 130 else "failure")
        ran = [o for o in self.outcomes.values() if o != "skipped"]
        self.conclusion = "cancelled" if cancelled else ("success" if all(o == "success" for o in ran) else "failure")
        return self

    def exitfile(self, case):
        p = os.path.join(self.repo, "logs", case + ".exit")
        return open(p).read().strip() if os.path.exists(p) else None

    def devices(self):
        return {d["udid"]: d for d in json.load(open(self.state))["devices"]}

    def verdicts(self):
        p = os.path.join(self.repo, "logs", "verdicts.txt")
        return open(p).read() if os.path.exists(p) else ""


class ScanLabCITests(unittest.TestCase):
    def go(self, cfg=None, **kw):
        cancel = kw.pop("cancel_in", None)
        r = Run(self, cfg or {}, **kw).play(cancel_in=cancel)
        self.addCleanup(shutil.rmtree, r.t, True)
        self.addCleanup(lambda: print(r.out[-6000:]) if self._outcome and not self._outcome.success else None)
        return r

    def assertConfined(self, r):
        """Cleanup left nothing of this run and touched nothing else."""
        dev = r.devices()
        self.assertEqual(sorted(dev), ["OTHER-RUN", "SAME-TAG-PREEXISTING", "USER-BOOTED"])
        self.assertEqual(dev["USER-BOOTED"]["state"], "Booted")
        for line in open(r.calls).read().splitlines():
            for u in ("USER-BOOTED", "OTHER-RUN", "SAME-TAG-PREEXISTING"):
                self.assertNotIn(u, line, "touched a simulator this run did not create")
        wts = subprocess.run(["git", "-C", r.repo, "worktree", "list", "--porcelain"], capture_output=True, text=True).stdout
        self.assertNotIn("scanlab-4242-1", wts)
        self.assertIn(r.user_wt, wts)
        self.assertTrue(os.path.isdir(r.user_wt))
        self.assertTrue(os.path.isdir(r.other_temp))
        self.assertFalse(os.path.exists(os.path.join(r.temp, "scanlab-4242-1", "scratch")))

    def test_all_good_is_the_only_green(self):
        r = self.go({"leave_booted": ["normal", "lab-on", "red-leak-app"], "delete_fail_once": ["lab-off"]})
        self.assertEqual(r.conclusion, "success", r.out[-3000:])
        self.assertEqual([r.exitfile(c) for c in CASES], ["0"] * 4 + ["65"] * 6)
        self.assertIn("ALL TEN CASES MATCHED", r.verdicts())
        self.assertIn("ALL TEN CASES MATCHED", open(r.summary).read())
        simlog = open(os.path.join(r.repo, "logs", "simctl.log")).read()
        self.assertIn("current state: Shutdown", simlog)       # already-shutdown simulators still got deleted
        self.assertIn("delete refused once", simlog)           # and a refused delete was retried
        self.assertConfined(r)

    def test_expected_red_exit_does_not_stop_later_cases(self):
        r = self.go({"exit": {"red-leak-global": 1}})          # any nonzero is "expected"; the log decides
        self.assertEqual(r.exitfile("red-leak-global"), "1")
        self.assertEqual(r.exitfile("red-recompute-off"), "65")
        self.assertEqual(r.rc["cases"], 0)
        self.assertEqual(r.conclusion, "success")

    def test_failed_build_makes_its_cases_infrastructure_and_others_still_run(self):
        r = self.go({"build_fail": ["lab"]})
        for c in ("lab-off", "lab-on", "red-leak-global"):
            self.assertEqual(r.exitfile(c), "infra:build-lab-65")
        self.assertEqual(r.exitfile("red-recompute-off"), "65")
        self.assertEqual(r.exitfile("normal"), "0")
        self.assertIn("lab-on: INFRASTRUCTURE build-lab-65", r.verdicts())
        self.assertIn("NOT MATCHED", r.verdicts())
        self.assertEqual(r.conclusion, "failure")
        self.assertConfined(r)

    def test_simulator_create_failure_is_infrastructure(self):
        r = self.go({"create_fail": ["red-leak-app"]})
        self.assertEqual(r.exitfile("red-leak-app"), "infra:simctl-create")
        self.assertEqual(r.exitfile("red-leak-test"), "65")
        self.assertNotEqual(r.rc["cases"], 0)
        self.assertIn("NOT MATCHED", r.verdicts())
        self.assertEqual(r.conclusion, "failure")
        self.assertConfined(r)

    def test_infrastructure_failure_inside_a_red_case_is_not_green(self):
        r = self.go({"infra_case": ["red-leak-app"]})
        self.assertEqual(r.exitfile("red-leak-app"), "70")
        self.assertIn("red-leak-app: exit 70 as expected", r.verdicts())   # the exit alone would pass...
        self.assertIn("NOT MATCHED", r.verdicts())                         # ...the exact-outcome checker does not
        self.assertEqual(r.conclusion, "failure")

    def test_red_case_that_passes_is_not_green(self):
        r = self.go({"exit": {"red-recompute-on": 0}})
        self.assertIn("red-recompute-on: xcodebuild exit 0, expected the intended test failure", r.verdicts())
        self.assertEqual(r.conclusion, "failure")

    def test_green_case_with_a_failing_log_is_not_green(self):
        r = self.go({"swap_log": {"lab-on": "red-recompute-on"}})
        self.assertIn("NOT MATCHED", r.verdicts())
        self.assertEqual(r.conclusion, "failure")

    def test_wrong_reason_is_not_green(self):
        r = self.go({"swap_log": {"red-leak-app": "red-declared-lab-normal-build"}})
        self.assertIn("NOT MATCHED", r.verdicts())
        self.assertEqual(r.conclusion, "failure")

    def test_undeletable_simulator_fails_the_job_and_others_are_still_deleted(self):
        r = self.go({"delete_fail_always": ["normal-optin"]})
        self.assertEqual(r.exitfile("red-recompute-off"), "65")      # later cases still ran
        self.assertNotEqual(r.rc["cases"], 0)                           # cases step reports the leak
        self.assertNotEqual(r.rc["cleanup"], 0)                           # so does cleanup
        left = [d["name"] for d in r.devices().values() if d["name"].startswith("scanlab-4242-1-") and d["udid"] != "SAME-TAG-PREEXISTING"]
        self.assertEqual(left, ["scanlab-4242-1-normal-optin"])
        self.assertEqual(r.conclusion, "failure")

    def test_scratch_failure_half_way_is_cleaned_and_not_green(self):
        def mutate(repo):
            p = os.path.join(repo, "ios", "project.yml"); s = open(p).read()
            open(p, "w").write(s.replace("SWIFT_ACTIVE_COMPILATION_CONDITIONS: INTERNAL\n", "SWIFT_ACTIVE_COMPILATION_CONDITIONS: INTERNAL OTHER\n"))
        r = self.go(mutate=mutate)
        self.assertNotEqual(r.rc["scratch"], 0)
        self.assertEqual(r.exitfile("red-leak-app"), "infra:build-leak-app-infra:no-project")
        self.assertEqual(r.exitfile("normal"), "0")
        self.assertEqual(r.conclusion, "failure")
        self.assertConfined(r)

    def test_cancel_records_the_case_deletes_its_simulator_and_cleanup_runs(self):
        r = self.go({"sleep_case": "red-leak-app"}, cancel_in="scan_lab_ci.sh cases")
        self.assertLess(r.cancel_secs, 7.5)
        self.assertEqual(r.rc["cases"], 130)
        self.assertEqual(r.exitfile("red-leak-app"), "infra:cancelled")
        self.assertIsNone(r.exitfile("red-leak-test"))
        self.assertEqual(r.outcomes["judge"], "skipped")                # judge does not run on cancel
        self.assertEqual(r.rc["cleanup"], 0)                              # cleanup does
        self.assertEqual(r.conclusion, "cancelled")
        self.assertConfined(r)

    def test_missing_prerequisites_fail_early_and_nothing_is_created(self):
        for name, kw in [("no xcodegen", {"no_xcodegen": True}),
                         ("wrong xcodegen", {"cfg": {"xcodegen_version": "2.49.0"}}),
                         ("wrong Xcode", {"cfg": {"xcode_version": "27.0"}}),
                         ("no DEVELOPER_DIR", {"env": {"DEVELOPER_DIR": "/nonexistent/Xcode_27.1.app/Contents/Developer"}}),
                         ("no Duo", {"cfg": {"no_duo": True}}),
                         ("self-hosted", {"env": {"RUNNER_ENVIRONMENT": "self-hosted"}})]:
            with self.subTest(name):
                r = self.go(kw.pop("cfg", None), **kw)
                failed = [k for k in ("xcodegen-fallback", "pre") if r.outcomes.get(k) == "failure"]
                self.assertEqual(len(failed), 1, r.outcomes)
                self.assertEqual(r.outcomes["gen"], "skipped")
                for s in ("scratch", "build", "cases", "judge"): self.assertEqual(r.outcomes[s], "skipped")
                self.assertEqual(r.rc["cleanup"], 0)
                self.assertNotIn("simctl create", open(r.calls).read())
                self.assertNotIn("brew install", open(r.calls).read())
                self.assertEqual(r.conclusion, "failure")
                self.assertConfined(r)

    def test_cleanup_alone_removes_leftovers_after_a_killed_step(self):
        r = Run(self, {})
        self.addCleanup(shutil.rmtree, r.t, True)
        names = [s["run"].split("scan_lab_ci.sh ")[1].split()[0] if "scan_lab_ci.sh " in s["run"] else s.get("id", "") for s in r.steps]
        for s in r.steps[:names.index("build") + 1]:                 # parse check, fallback (skips), preflight, gen, scratch, build
            p = r.run_step(s); p.communicate(timeout=120); self.assertEqual(p.returncode, 0)
        st = json.load(open(r.state))                                # a case's simulator, left behind by a kill
        st["devices"].append({"name": "scanlab-4242-1-lab-on", "udid": "LEFT-BEHIND", "state": "Booted"}); json.dump(st, open(r.state, "w"))
        p = r.run_step(r.steps[names.index("cleanup")]); out, _ = p.communicate(timeout=120)
        self.assertEqual(p.returncode, 0, out)
        self.assertNotIn("LEFT-BEHIND", r.devices())
        self.assertConfined(r)

    # ----- approval-gated XcodeGen fallback (fallback diff only) -----
    def fb(self, cfg=None, **kw):
        return self.go(cfg or {}, no_xcodegen=True, brew=True, **kw)

    def brew_calls(self, r):
        return [l for l in open(r.calls).read().splitlines() if l.startswith("brew ")]

    def assertRefusedBeforeInstall(self, r, why):
        self.assertEqual(r.outcomes["xcodegen-fallback"], "failure")
        self.assertIn(why, r.out)
        self.assertFalse(any(l.startswith("brew install") for l in self.brew_calls(r)), self.brew_calls(r))
        self.assertFalse(os.path.exists(os.path.join(r.bin, "xcodegen")) or os.path.exists(os.path.join(r.otherbin, "xcodegen")))
        self.assertEqual(r.outcomes["pre"], "skipped")
        self.assertNotIn("simctl create", open(r.calls).read())
        self.assertEqual(r.rc["cleanup"], 0)
        self.assertEqual(r.conclusion, "failure")
        self.assertConfined(r)

    def test_fallback_installs_exactly_the_pinned_version_then_the_run_is_green(self):
        r = self.fb()
        self.assertEqual(r.conclusion, "success", r.out[-3000:])
        self.assertEqual(self.brew_calls(r), ["brew info --json=v2 --formula homebrew/core/xcodegen",
                                              "brew fetch --force-bottle --formula homebrew/core/xcodegen",
                                              "brew --cache --force-bottle --formula homebrew/core/xcodegen",
                                              "brew install --force-bottle --formula homebrew/core/xcodegen",
                                              "brew info --json=v2 --formula homebrew/core/xcodegen"])
        envs = [l for l in open(r.calls).read().splitlines() if l.startswith("brew-env ")]
        self.assertTrue(all("HOMEBREW_NO_AUTO_UPDATE=1" in l and "HOMEBREW_API_AUTO_UPDATE_SECS=31536000" in l and "HOMEBREW_NO_INSTALL_UPGRADE=1" in l for l in envs))
        self.assertIn("installed and verified: xcodegen 2.48.0 poured from bottle arm64_golden_gate", r.out)
        self.assertIn("bottle verified before install", r.out)
        self.assertIn("ALL TEN CASES MATCHED", r.verdicts())

    def test_fallback_never_runs_brew_on_a_non_hosted_runner(self):
        r = self.fb(env={"RUNNER_ENVIRONMENT": "self-hosted"})
        self.assertEqual(self.brew_calls(r), [])
        self.assertRefusedBeforeInstall(r, "refusing to install anything")

    def test_fallback_refuses_before_install(self):
        cases = [("newer formula", {"formula": {"versions": {"stable": "2.49.0", "head": "HEAD", "bottle": True}}}, "formula stable version is 2.49.0"),
                 ("older formula", {"formula": {"versions": {"stable": "2.47.1", "head": "HEAD", "bottle": True}}}, "formula stable version is 2.47.1"),
                 ("dependencies", {"formula": {"dependencies": ["openssl@3"]}}, "runtime dependencies"),
                 ("other tap", {"formula": {"tap": "someone/tap", "full_name": "someone/tap/xcodegen"}}, "not homebrew/core xcodegen"),
                 ("revision", {"formula": {"revision": 1}}, "formula revision 1"),
                 ("no bottle for this image", {"formula": {"bottle": {"stable": {"files": {"arm64_sequoia": {"sha256": "bb" * 32}}}}}}, "no bottle for arm64_golden_gate"),
                 ("already brew-installed off PATH", {"formula": {"installed": [{"version": "2.40.0"}]}}, "already installed by brew"),
                 ("deprecated", {"formula": {"deprecated": True}}, "disabled or deprecated"),
                 ("brew info fails", {"brew_info_fail": True}, "brew info failed"),
                 ("bottle download fails", {"fetch_fail": True}, "brew fetch of the bottle failed"),
                 ("tampered bottle", {"bottle_content": "something else"}, "differs from the formula's"),
                 ("brew picks another bottle tag", {"cache_tag": "arm64_sequoia"}, "not the 2.48.0 arm64_golden_gate bottle")]
        for name, cfg, why in cases:
            with self.subTest(name):
                self.assertRefusedBeforeInstall(self.fb(cfg), why)
        with self.subTest("pinned sha256 differs"):
            self.assertRefusedBeforeInstall(self.fb(env={"XCODEGEN_BOTTLE_SHA256": "cc" * 32}), "pinned")
        with self.subTest("pinned sha256 matches"):
            self.assertEqual(self.fb(env={"XCODEGEN_BOTTLE_SHA256": GOOD}).conclusion, "success")
        with self.subTest("no Homebrew at the image path"):
            self.assertRefusedBeforeInstall(self.fb(env={"SCAN_LAB_BREW": "/nonexistent/brew"}), "no Homebrew at")

    def test_fallback_on_github_always_uses_the_image_brew(self):
        with self.subTest("override set on GitHub is refused, mock brew never called"):
            r = self.fb(env={"GITHUB_ACTIONS": "true"})                    # SCAN_LAB_BREW still points at the mock
            self.assertEqual(self.brew_calls(r), [])
            self.assertRefusedBeforeInstall(r, "SCAN_LAB_BREW is set on GitHub Actions: refusing")
        with self.subTest("no override on GitHub: only /opt/homebrew/bin/brew (absent here)"):
            r = self.fb(env={"GITHUB_ACTIONS": "true", "SCAN_LAB_BREW": None})
            self.assertEqual(self.brew_calls(r), [])
            self.assertRefusedBeforeInstall(r, "no Homebrew at /opt/homebrew/bin/brew")

    def test_fallback_forces_the_bottle(self):
        r = self.fb({"bottle_unusable": True})                             # unforced, brew would build from source
        self.assertEqual(r.conclusion, "success", r.out[-2000:])
        self.assertIn("brew install --force-bottle --formula homebrew/core/xcodegen", self.brew_calls(r))
        self.assertNotIn("swift build", r.out)

    def test_fallback_fails_if_brew_did_not_pour_a_bottle(self):
        r = self.fb({"pour_from_source": True})
        self.assertIn("after install: not poured from a bottle", r.out)
        self.assertEqual(r.outcomes["pre"], "skipped")
        self.assertEqual(r.conclusion, "failure")

    def test_fallback_fails_if_another_xcodegen_shadows_brews(self):
        r = self.fb({"install_elsewhere": True})
        self.assertIn("not brew's", r.out)
        self.assertEqual(r.outcomes["pre"], "skipped")
        self.assertEqual(r.conclusion, "failure")

    def test_fallback_fails_after_install_if_brew_pours_another_version(self):
        r = self.fb({"pour_version": "2.49.0"})
        self.assertIn("brew install --force-bottle --formula homebrew/core/xcodegen", self.brew_calls(r))
        self.assertIn("after install: brew records installed ['2.49.0']", r.out)
        self.assertEqual(r.outcomes["pre"], "skipped")
        self.assertEqual(r.outcomes["gen"], "skipped")              # the wrong XcodeGen is never used
        self.assertEqual(r.conclusion, "failure")
        self.assertConfined(r)

    def test_fallback_does_nothing_when_xcodegen_is_present(self):
        r = self.go({}, brew=True)
        self.assertEqual(self.brew_calls(r), [])
        self.assertEqual(r.conclusion, "success")

    # ----- bash 3.2 regressions (run 49754732533). bash 3.2 itself is not available here: these are static rules. -----
    def test_driver_has_no_case_inside_command_substitution(self):
        hits = case_in_command_substitution(open(os.path.join(ROOT, "ios", "tools", "qa", "scan_lab_ci.sh")).read())
        self.assertEqual(hits, [], "case inside $( ) breaks macOS /bin/bash 3.2")

    def test_case_rule_catches_the_line_that_broke_run_49754732533(self):
        bad = 'wts=$(git worktree list | while read -r p; do\n    case "$p" in "$SCRATCH"/*) echo "$p" ;; esac; done) || true\n'
        self.assertEqual(len(case_in_command_substitution(bad)), 1)                     # negative control: flagged
        self.assertEqual(case_in_command_substitution('x=$(f "case")\ncase "$1" in a) ;; esac\ny=$(echo \'case\')\n'), [])
        self.assertEqual(case_in_command_substitution('f() {\n  case "$1" in a) return 0 ;; esac\n}\nw=$(f x)\n'), [])

    # ----- run 49757331992 attempt 2 ("xcodebuild -version failed: Xcode 27.1"; exit status unrecorded). The slow
    # writer shows SIGPIPE as a plausible mechanism under pipefail, not the proven cause on the runner. -----
    def test_driver_never_ends_a_captured_pipeline_with_head(self):
        self.assertEqual(head_in_capture(open(os.path.join(ROOT, "ios", "tools", "qa", "scan_lab_ci.sh")).read()), [])

    def test_head_rule_catches_the_line_that_failed_attempt_2(self):
        self.assertEqual(len(head_in_capture('  xv=""; xv=$(xcodebuild -version 2>&1 | head -1) || { err x; }\n')), 1)
        self.assertEqual(head_in_capture('grep x f | sort -u | head -20 || true\nv=$(cmd | sed -n 1p)\n# a | head -1 note\n'), [])

    def test_old_preflight_line_fails_on_a_slow_xcodebuild_and_the_fix_passes(self):
        fixed = ('  xout=""; xrc=0; xout=$(xcodebuild -version 2>&1) || xrc=$?\n'
                 '  if [ "$xrc" != 0 ]; then\n'
                 '    err "xcodebuild -version exited $xrc; its complete output follows"\n'
                 "    printf '%s\\n' \"$xout\" | sed 's/^/  xcodebuild: /'\n"
                 '    return 1\n'
                 '  fi\n'
                 "  xv=$(printf '%s\\n' \"$xout\" | sed -n 1p)")
        def old(repo):
            p = os.path.join(repo, "ios", "tools", "qa", "scan_lab_ci.sh"); src = open(p).read()
            self.assertEqual(src.count(fixed), 1)
            open(p, "w").write(src.replace(fixed, '  xv=""; xv=$(xcodebuild -version 2>&1 | head -1) || { err "xcodebuild -version failed: $xv"; return 1; }'))
        r = self.go(mutate=old)                                             # negative control: the 491eff44 line
        self.assertEqual(r.outcomes["pre"], "failure")
        self.assertIn("xcodebuild -version failed: Xcode 27.1", r.out)
        self.assertEqual(self.go().outcomes["pre"], "success")             # the fix, same slow mock

    def test_a_genuine_xcodebuild_version_failure_reports_status_and_full_output(self):
        r = self.go({"version_fail": True})
        self.assertEqual(r.outcomes["pre"], "failure")
        self.assertIn("xcodebuild -version exited 72; its complete output follows", r.out)
        self.assertIn("xcodebuild: Xcode 27.1", r.out)                                 # the version line ...
        self.assertIn("xcodebuild: xcodebuild: error: mock diagnostic: unable to load the simulator runtime list", r.out)
        self.assertEqual(r.outcomes["gen"], "skipped")
        self.assertNotIn("simctl create", open(r.calls).read())
        self.assertEqual(r.conclusion, "failure")

    def test_workflow_parses_the_driver_with_runner_bash_first(self):
        steps = YAML["jobs"]["scan-lab"]["steps"]
        runs = [s for s in steps if "run" in s]
        self.assertIn("/bin/bash -n ios/tools/qa/scan_lab_ci.sh", runs[0]["run"])
        self.assertNotIn("if", runs[0])
        self.assertEqual(steps.index(runs[0]), 1)                                       # right after checkout


def head_in_capture(src):
    """Lines where a $( ... ) on that line pipes into head (code only, not comments)."""
    import re
    return [n for n, l in enumerate(src.split("\n"), 1)
            if not l.lstrip().startswith("#") and re.search(r"\$\([^#]*\|\s*head\b", l)]


def case_in_command_substitution(src):
    """Lines where the word `case` appears as code inside $( ... ), ignoring quoted text and comments."""
    hits, depth, q, i, line, word = [], [], None, 0, 1, ""
    while i < len(src):
        c = src[i]
        if c == "\n": line += 1
        if q:
            if c == "\\" and q == '"': i += 2; continue
            if c == q: q = None
            i += 1; continue
        if c in "'\"": q = c; i += 1; continue
        if c == "#" and (i == 0 or src[i - 1] in " \t\n;("):
            while i < len(src) and src[i] != "\n": i += 1
            continue
        if src.startswith("$(", i): depth.append(0); i += 2; continue
        if depth:
            if c == "(": depth[-1] += 1
            elif c == ")":
                if depth[-1] == 0: depth.pop()
                else: depth[-1] -= 1
        if c.isalnum() or c == "_": word += c
        else:
            if word == "case" and depth: hits.append(line)
            word = ""
        i += 1
    return hits


def make_base():
    base = tempfile.mkdtemp(prefix="sl-ci-base-")
    shutil.copytree(os.path.join(ROOT, "ios"), os.path.join(base, "ios"), ignore=shutil.ignore_patterns("__pycache__", "*.xcodeproj", "build", "DerivedData"))
    os.makedirs(os.path.join(base, ".github", "workflows"))
    shutil.copy(WORKFLOW, os.path.join(base, ".github", "workflows"))
    env = dict(os.environ, GIT_AUTHOR_NAME="t", GIT_AUTHOR_EMAIL="t@example.invalid", GIT_COMMITTER_NAME="t", GIT_COMMITTER_EMAIL="t@example.invalid")
    subprocess.run(["git", "init", "-q", base], check=True)
    subprocess.run(["git", "-C", base, "add", "-A"], check=True)
    subprocess.run(["git", "-C", base, "commit", "-qm", "base"], check=True, env=env)
    return base


if __name__ == "__main__":
    import yaml
    YAML = yaml.safe_load(open(WORKFLOW))
    BASE = make_base()
    try:
        unittest.main(verbosity=2)
    finally:
        shutil.rmtree(BASE, True)
