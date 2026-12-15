import Foundation
import Testing
@testable import Playscribe

#if SCAN_LAB
/// Scan lab builds only. One launch-level check, one test process per case; each process declares `SCAN_LAB_RUN=lab` and its
/// expectation, so the case can't be mixed up and nothing is shared between cases (from xcodebuild, every variable is given with
/// the TEST_RUNNER_ prefix, which xcodebuild strips before the test host sees it):
///   negative: SCAN_LAB_RUN=lab SCAN_LAB_EXPECT=off                                  (no opt-in anywhere)
///   positive: SCAN_LAB_RUN=lab SCAN_LAB_EXPECT=on  PLAYSCRIBE_SCAN_LAB_OPT_IN=1     (opt-in from the environment only)
/// It reads the frozen launch value, then turns the effective opt-in the OTHER way inside this process (positive: unset the
/// environment variable and the stored key; negative: store the opt-in), confirms with `currentOptIn()` that the inputs really
/// changed, and checks the launch value did not. A value recomputed from the inputs would flip and fail here. It proves nothing
/// about SwiftUI's registration or what the system presents.
@MainActor
struct ScanLabLaunchTests {
    @Test func launchValueIsFrozenAsStated() throws {
        let env = ProcessInfo.processInfo.environment
        try #require(env["SCAN_LAB_RUN"] == "lab", "SCAN_LAB_RUN=lab did not reach the test host")
        let expect = try #require(env["SCAN_LAB_EXPECT"], "SCAN_LAB_EXPECT did not reach the test host")
        try #require(expect == "on" || expect == "off", "SCAN_LAB_EXPECT must be on or off, got \(expect)")
        let on = expect == "on"
        #expect(OuterCoverScope.labCompiled)
        // Each case starts from exactly its stated inputs: no stored opt-in (erase the simulator first), and the environment
        // opt-in present only in the positive case.
        try #require(UserDefaults.standard.object(forKey: OuterCoverScope.qaKey) == nil, "a stored opt-in is left over; erase the simulator")
        try #require(OuterCoverScope.currentOptIn() == on, "the launch inputs do not match SCAN_LAB_EXPECT")

        let first = OuterCoverScope.atLaunch          // the root has normally read it already; this read is the same value
        // One marker line per process, so a log shows which case ran (the CI checker requires it).
        print("scan-lab-case expect=\(expect) launch=\(first ? "on" : "off")")
        #expect(first == on)
        #expect(OuterCoverScope.rootKinds(scannerScoped: first) == (on ? [.external] : [.external, .camera]))
        #expect(OuterCoverScope.scannerKinds(scannerScoped: first, genuineScanner: true) == (on ? [.camera] : []))

        let envBefore = getenv(OuterCoverScope.optInEnvironmentKey).map { String(cString: $0) }
        defer {
            UserDefaults.standard.removeObject(forKey: OuterCoverScope.qaKey)
            if let envBefore { setenv(OuterCoverScope.optInEnvironmentKey, envBefore, 1) } else { unsetenv(OuterCoverScope.optInEnvironmentKey) }
        }
        if on {
            unsetenv(OuterCoverScope.optInEnvironmentKey)
            UserDefaults.standard.removeObject(forKey: OuterCoverScope.qaKey)
        } else {
            UserDefaults.standard.set(true, forKey: OuterCoverScope.qaKey)
        }
        #expect(OuterCoverScope.currentOptIn() == !on, "the stimulus did not change the effective opt-in")
        #expect(OuterCoverScope.atLaunch == first, "the launch value moved after the opt-in changed")
    }
}
#endif
