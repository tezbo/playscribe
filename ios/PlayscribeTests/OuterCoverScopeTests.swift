import Foundation
import Testing
@testable import Playscribe

/// The kind of run this test process was started as, declared independently of the flag under test. Every ordinary run (CI,
/// Xcode, the Mac) declares nothing and is a normal run; a Scan lab run must say so with `SCAN_LAB_RUN=lab` (from xcodebuild:
/// `TEST_RUNNER_SCAN_LAB_RUN=lab`). So a SCAN_LAB flag that leaks into an ordinary build is caught, not skipped.
/// `nonisolated`: `.enabled(if:)` conditions run outside the main actor, and this target defaults to MainActor.
nonisolated enum DeclaredRun {
    static var isLab: Bool { ProcessInfo.processInfo.environment["SCAN_LAB_RUN"] == "lab" }
}

/// Scan lab (experiment, Terry 16 Dec): build isolation plus the registration plan. Pure: these prove the rules, the build's
/// compiled state and the value the root reads, never SwiftUI's registration lifecycle or what the system presents on a Duo.
@MainActor
struct OuterCoverScopeTests {
    /// Always compiled, whatever the flags. The app module and this test module must both match the declared run: a normal run
    /// with SCAN_LAB in either target fails here, and so does a lab run built without it.
    @Test func buildMatchesDeclaredRun() {
        let testsCompiledWithLab: Bool = {
            #if SCAN_LAB
            true
            #else
            false
            #endif
        }()
        // The raw app-side flag, independent of INTERNAL, and the lab gate the app uses (SCAN_LAB && INTERNAL).
        #expect(OuterCoverScope.scanLabFlagCompiled == DeclaredRun.isLab, "app target SCAN_LAB flag does not match the declared run")
        #expect(OuterCoverScope.labCompiled == DeclaredRun.isLab, "app target lab gate does not match the declared run")
        #expect(testsCompiledWithLab == DeclaredRun.isLab, "test target SCAN_LAB flag does not match the declared run")
        if !DeclaredRun.isLab {
            #expect(!OuterCoverScope.atLaunch)
            #expect(OuterCoverScope.rootKinds(scannerScoped: OuterCoverScope.atLaunch) == [.external, .camera])
        }
    }

    /// A normal process LAUNCHED with the opt-in present (`PLAYSCRIBE_SCAN_LAB_OPT_IN=1` in its environment from the start, so it
    /// is there before anything reads `atLaunch`) still launches on the production path. Runs only in that process.
    @Test(.enabled(if: !DeclaredRun.isLab && ProcessInfo.processInfo.environment[OuterCoverScope.optInEnvironmentKey] == "1"))
    func normalLaunchWithTheOptInStaysOff() throws {
        try #require(OuterCoverScope.currentOptIn(), "the launch-time opt-in did not reach the test host")
        #expect(!OuterCoverScope.atLaunch)
        #expect(OuterCoverScope.rootKinds(scannerScoped: OuterCoverScope.atLaunch) == [.external, .camera])
    }

    /// Setting the stored opt-in mid-launch changes nothing in a normal build. On its own this does not prove a launch that
    /// started opted in (atLaunch may already be frozen when it runs); normalLaunchWithTheOptInStaysOff covers that.
    /// Not run in a lab process, where it would change the launch test's inputs.
    @Test(.enabled(if: !DeclaredRun.isLab)) func normalBuildIgnoresTheOptIn() {
        // Freeze the launch value from the untouched launch inputs first, so storing the opt-in below can never become another
        // test's first read (tests run in any order); in a leaked build that would make buildMatchesDeclaredRun's result depend
        // on order.
        let launch = OuterCoverScope.atLaunch
        let had = UserDefaults.standard.object(forKey: OuterCoverScope.qaKey)
        defer { if let had { UserDefaults.standard.set(had, forKey: OuterCoverScope.qaKey) } else { UserDefaults.standard.removeObject(forKey: OuterCoverScope.qaKey) } }
        UserDefaults.standard.set(true, forKey: OuterCoverScope.qaKey)
        #expect(OuterCoverScope.atLaunch == launch)
        #expect(!OuterCoverScope.atLaunch)
    }

    @Test func defaultOffWithoutTheBuildOrTheOptIn() {
        #expect(!OuterCoverScope.scannerScoped(labCompiled: false, optIn: false))
        #expect(!OuterCoverScope.scannerScoped(labCompiled: false, optIn: true))    // an opt-in alone never enables it
        #expect(!OuterCoverScope.scannerScoped(labCompiled: true, optIn: false))
        #expect(OuterCoverScope.scannerScoped(labCompiled: true, optIn: true))
    }

    @Test func externalAccessoryAlwaysStaysAtTheRoot() {
        #expect(OuterCoverScope.rootKinds(scannerScoped: true) == [.external])
        for scoped in [false, true] { #expect(OuterCoverScope.rootKinds(scannerScoped: scoped).contains(.external)) }
    }

    @Test func onlyTheGenuineScannerRegisters() {
        #expect(OuterCoverScope.scannerKinds(scannerScoped: true, genuineScanner: true) == [.camera])
        #expect(OuterCoverScope.scannerKinds(scannerScoped: true, genuineScanner: false).isEmpty)   // the simulator's fixed feed
        #expect(OuterCoverScope.scannerKinds(scannerScoped: false, genuineScanner: true).isEmpty)
    }

    /// At most one camera registration in every combination; none when scoped with no scanner on screen.
    @Test func neverTwoCameraRegistrations() {
        for scoped in [false, true] {
            for scannerShown in [false, true] {
                let root = OuterCoverScope.rootKinds(scannerScoped: scoped).filter { $0 == .camera }.count
                let scan = OuterCoverScope.scannerKinds(scannerScoped: scoped, genuineScanner: scannerShown).filter { $0 == .camera }.count
                #expect(root + scan <= 1)
                if scoped && !scannerShown { #expect(root + scan == 0) }
            }
        }
    }
}
