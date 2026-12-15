#!/usr/bin/env python3
"""Scan lab CI cases: judge one Swift Testing console log against its case's exact expectation.

Usage: scan_lab_check.py <case> <log>     (exit 0 = the case matched exactly, 1 = it did not)
       scan_lab_check.py --list

A case states the exact total test count, every test's outcome (passed / failed / skipped), and for each failing test the only
failure reasons allowed: every issue it records must carry one of them, and each listed reason must appear. Any other failure,
an extra or missing test, a different count, a missing summary or a wrong case marker (the launch test prints
`scan-lab-case expect=… launch=…`) fails the case. So a red control passes only by failing for
the intended reason, never by failing at all. Reads the swift-testing console lines (✔ / ✘ / ↳); source-comment lines (↳ //)
and diff lines (±) are ignored.
"""
import re, sys

PURE = ['defaultOffWithoutTheBuildOrTheOptIn', 'externalAccessoryAlwaysStaysAtTheRoot', 'onlyTheGenuineScannerRegisters',
        'neverTwoCameraRegistrations']
APP_FLAG = 'app target SCAN_LAB flag does not match the declared run'
APP_GATE = 'app target lab gate does not match the declared run'
TEST_FLAG = 'test target SCAN_LAB flag does not match the declared run'
NO_RUN = 'SCAN_LAB_RUN=lab did not reach the test host'
MOVED = 'the launch value moved after the opt-in changed'

def case(total, passed=(), skipped=(), failed=None, marker=None):
    return dict(total=total, passed=set(passed) | set(PURE), skipped=set(skipped), failed=failed or {}, marker=marker)

CASES = {
    # normal build, nothing declared (how every ordinary run looks)
    'normal': case(7, ['buildMatchesDeclaredRun', 'normalBuildIgnoresTheOptIn'], ['normalLaunchWithTheOptInStaysOff']),
    # normal build launched with PLAYSCRIBE_SCAN_LAB_OPT_IN=1
    'normal-optin': case(7, ['buildMatchesDeclaredRun', 'normalBuildIgnoresTheOptIn', 'normalLaunchWithTheOptInStaysOff']),
    # lab build, SCAN_LAB_RUN=lab, expectation off / on
    'lab-off': case(8, ['buildMatchesDeclaredRun', 'launchValueIsFrozenAsStated'], ['normalLaunchWithTheOptInStaysOff', 'normalBuildIgnoresTheOptIn'],
                    marker='scan-lab-case expect=off launch=off'),
    'lab-on': case(8, ['buildMatchesDeclaredRun', 'launchValueIsFrozenAsStated'], ['normalLaunchWithTheOptInStaysOff', 'normalBuildIgnoresTheOptIn'],
                   marker='scan-lab-case expect=on launch=on'),
    # RED1: SCAN_LAB in every target, nothing declared
    'red-leak-global': case(8, ['normalBuildIgnoresTheOptIn'], ['normalLaunchWithTheOptInStaysOff'],
                            {'buildMatchesDeclaredRun': [APP_FLAG, APP_GATE, TEST_FLAG], 'launchValueIsFrozenAsStated': [NO_RUN]}),
    # RED1a: SCAN_LAB in the app target only (test target clean, so ScanLabLaunchTests is not compiled)
    'red-leak-app': case(7, ['normalBuildIgnoresTheOptIn'], ['normalLaunchWithTheOptInStaysOff'],
                         {'buildMatchesDeclaredRun': [APP_FLAG, APP_GATE]}),
    # RED1b: SCAN_LAB in the test target only
    'red-leak-test': case(8, ['normalBuildIgnoresTheOptIn'], ['normalLaunchWithTheOptInStaysOff'],
                          {'buildMatchesDeclaredRun': [TEST_FLAG], 'launchValueIsFrozenAsStated': [NO_RUN]}),
    # RED1c (Linux only; every Xcode configuration has INTERNAL): SCAN_LAB without INTERNAL, both targets
    'red-leak-no-internal': case(8, ['normalBuildIgnoresTheOptIn'], ['normalLaunchWithTheOptInStaysOff'],
                                 {'buildMatchesDeclaredRun': [APP_FLAG, TEST_FLAG], 'launchValueIsFrozenAsStated': [NO_RUN]}),
    # RED2: lab declared, normal build (select OuterCoverScopeTests only)
    'red-declared-lab-normal-build': case(7, [], ['normalLaunchWithTheOptInStaysOff', 'normalBuildIgnoresTheOptIn'],
                                          {'buildMatchesDeclaredRun': [APP_FLAG, APP_GATE, TEST_FLAG]}),
    # RED3: lab build with atLaunch recomputed on every read
    'red-recompute-on': case(8, ['buildMatchesDeclaredRun'], ['normalLaunchWithTheOptInStaysOff', 'normalBuildIgnoresTheOptIn'],
                             {'launchValueIsFrozenAsStated': [MOVED]}, marker='scan-lab-case expect=on launch=on'),
    'red-recompute-off': case(8, ['buildMatchesDeclaredRun'], ['normalLaunchWithTheOptInStaysOff', 'normalBuildIgnoresTheOptIn'],
                              {'launchValueIsFrozenAsStated': [MOVED]}, marker='scan-lab-case expect=off launch=off'),
}

EVENT = re.compile(r'Test (\w+)\(\) (passed after|failed after|skipped|recorded an issue)')
SUMMARY = re.compile(r'Test run with (\d+) tests?(?: in \d+ suites?)? (passed|failed) after')

def parse(text):
    outcome, issues, total, last_issue = {}, {}, None, None
    for raw in text.splitlines():
        line = raw.strip()
        m = SUMMARY.search(line)
        if m: total = int(m.group(1)); last_issue = None; continue
        m = EVENT.search(line)
        if m:
            name, what = m.group(1), m.group(2)
            if what == 'recorded an issue':
                issues.setdefault(name, []).append(line); last_issue = (name, len(issues[name]) - 1)
            else:
                outcome[name] = {'passed after': 'passed', 'failed after': 'failed', 'skipped': 'skipped'}[what]; last_issue = None
            continue
        if line.startswith('↳') and last_issue and not line[1:].lstrip().startswith('//'):
            n, i = last_issue; issues[n][i] += ' ' + line
    return outcome, issues, total

def check(name, text):
    exp, problems = CASES[name], []
    outcome, issues, total = parse(text)
    if total is None: problems.append('no "Test run with N tests" summary: the run did not finish or was not Swift Testing output')
    elif total != exp['total']: problems.append(f'{total} tests ran, expected {exp["total"]}')
    want = {**{t: 'passed' for t in exp['passed']}, **{t: 'skipped' for t in exp['skipped']}, **{t: 'failed' for t in exp['failed']}}
    for t, o in sorted(want.items()):
        if outcome.get(t) != o: problems.append(f'{t}: expected {o}, got {outcome.get(t, "nothing")}')
    for t in sorted(set(outcome) - set(want)): problems.append(f'unexpected test {t} ({outcome[t]})')
    for t, reasons in exp['failed'].items():
        got = issues.get(t, [])
        for r in reasons:
            if not any(r in g for g in got): problems.append(f'{t}: intended reason missing: {r}')
        for g in got:
            if not any(r in g for r in reasons): problems.append(f'{t}: failed for another reason: {g[:200]}')
    for t in sorted(set(issues) - set(exp['failed'])): problems.append(f'{t}: issues recorded but none expected: {issues[t][0][:200]}')
    markers = set(re.findall(r'scan-lab-case expect=\w+ launch=\w+', text))
    if exp['marker'] and markers != {exp['marker']}: problems.append(f'case marker {sorted(markers) or "missing"}, expected {exp["marker"]!r}')
    if not exp['marker'] and markers: problems.append(f'unexpected case marker {sorted(markers)}')
    return problems

def main(argv):
    if argv[1:] == ['--list']: print('\n'.join(CASES)); return 0
    if len(argv) != 3 or argv[1] not in CASES: print(__doc__); return 2
    with open(argv[2], encoding='utf-8', errors='replace') as f: problems = check(argv[1], f.read())
    print(f'{argv[1]}: ' + ('MATCHED (exact tests, counts and failure reasons)' if not problems else 'DID NOT MATCH'))
    for p in problems: print('  - ' + p)
    return 0 if not problems else 1

if __name__ == '__main__':
    sys.exit(main(sys.argv))
