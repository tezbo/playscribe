import Testing
@testable import Playscribe

/// bug-159 (beta 4 on a real Duo: the open cover shows nothing outside). The Settings check names the cause from what iPhone reported.
struct OuterCoverCheckTests {
    typealias A = OuterCoverAvailability

    @Test("Off asks for nothing")
    func off() {
        #expect(A.verdict(mode: .off, registered: true, camera: nil, external: nil, everOffered: false, drawCount: 0).hasPrefix("Outer display is set to Off"))
    }

    @Test("Never offered is cause A")
    func neverOffered() {
        let v = A.verdict(mode: .animated, registered: true, camera: false, external: false, everOffered: false, drawCount: 0)
        #expect(v.hasPrefix("Cause A: iPhone has never offered"))
        #expect(A.verdict(mode: .still, registered: true, camera: nil, external: nil, everOffered: false, drawCount: 0).hasPrefix("Cause A: iPhone has not answered"))
    }

    @Test("Offered with nothing drawn is cause B; offered and drawn is cause C")
    func offered() {
        #expect(A.verdict(mode: .animated, registered: true, camera: true, external: false, everOffered: true, drawCount: 0).hasPrefix("Cause B"))
        #expect(A.verdict(mode: .animated, registered: true, camera: true, external: nil, everOffered: true, drawCount: 2).hasPrefix("Cause C"))
        #expect(A.verdict(mode: .animated, registered: true, camera: false, external: false, everOffered: true, drawCount: 0).hasPrefix("Offered before"))
    }

    @Test("Not registered says so first")
    func unregistered() {
        #expect(A.verdict(mode: .animated, registered: false, camera: nil, external: nil, everOffered: false, drawCount: 0).hasPrefix("The cover was never registered"))
    }

    @Test("The check shows on TestFlight and development builds, never the App Store")
    func channel() {
        #expect(BuildChannel.showsCrashTest(receiptName: "sandboxReceipt"))
        #expect(!BuildChannel.showsCrashTest(receiptName: "receipt"))
    }
}
