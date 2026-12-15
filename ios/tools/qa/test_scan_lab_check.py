#!/usr/bin/env python3
"""Self-test for scan_lab_check.py (python3 ios/tools/qa/test_scan_lab_check.py). Fixtures are Swift Testing console lines from a
Linux stand-in run of every case (16 Dec): only their shape and content are tested here, not Xcode or a simulator."""
import os, subprocess, sys, unittest
HERE = os.path.dirname(os.path.abspath(__file__)); FIX = os.path.join(HERE, 'scan_lab_fixtures')
sys.path.insert(0, HERE)
import scan_lab_check as K

def read(name):
    with open(os.path.join(FIX, name + '.log'), encoding='utf-8') as f: return f.read()

class Checker(unittest.TestCase):
    def test_each_fixture_matches_only_its_own_case(self):
        for case in K.CASES:
            for log in K.CASES:
                self.assertEqual(not K.check(case, read(log)), case == log, f'case {case} against log {log}')

    def test_a_red_control_failing_for_another_reason_is_rejected(self):
        t = read('red-recompute-on').replace(K.MOVED, 'the stimulus did not change the effective opt-in')
        p = K.check('red-recompute-on', t)
        self.assertTrue(any('intended reason missing' in x for x in p) and any('another reason' in x for x in p))

    def test_wrong_count_missing_summary_and_missing_marker_are_rejected(self):
        self.assertIn('6 tests ran, expected 7', K.check('normal', read('normal').replace('Test run with 7 tests', 'Test run with 6 tests')))
        self.assertTrue(any('summary' in x for x in K.check('red-leak-global', '** BUILD FAILED **\n')))
        self.assertTrue(any('case marker' in x for x in K.check('lab-on', read('lab-on').replace('scan-lab-case expect=on launch=on', ''))))

    def test_an_extra_issue_on_an_expected_pass_is_rejected(self):
        t = read('normal') + '\n✘ Test neverTwoCameraRegistrations() recorded an issue at X.swift:1:1: Expectation failed\n'
        self.assertTrue(any('neverTwoCameraRegistrations' in x for x in K.check('normal', t)))

    def test_cli(self):
        r = subprocess.run([sys.executable, os.path.join(HERE, 'scan_lab_check.py'), 'normal', os.path.join(FIX, 'normal.log')], capture_output=True, text=True)
        self.assertEqual(r.returncode, 0, r.stdout)

if __name__ == '__main__':
    unittest.main()
