import Testing
@testable import Playscribe

/// bug-159 / Terry 17 Dec ("Yes, TestFlight only"): on TestFlight and development device builds the camera accessory is
/// declared on Scan with camera's live scanner, not at the app root; the App Store keeps #916's root registration.
/// Pure logic only: whether a real Duo then offers the outer display is a real-device check.
struct OuterCoverScopeTests {
    typealias S = OuterCoverScope

    @Test("TestFlight and development builds scope the camera kind to the scanner; the App Store does not")
    func channels() {
        #expect(S.scannerScoped(receiptName: "sandboxReceipt"))
        #expect(S.scannerScoped(receiptName: nil))
        #expect(!S.scannerScoped(receiptName: "receipt"))
    }

    @Test("Scoped: the root keeps only the external kind; unscoped: both, as #916")
    func root() {
        #expect(S.rootKinds(scannerScoped: true) == [.external])
        #expect(S.rootKinds(scannerScoped: false) == [.external, .camera])
    }

    @Test("Only the genuine scanner in a scoped build declares the camera kind")
    func scanner() {
        #expect(S.scannerKinds(scannerScoped: true, genuineScanner: true) == [.camera])
        #expect(S.scannerKinds(scannerScoped: true, genuineScanner: false).isEmpty)
        #expect(S.scannerKinds(scannerScoped: false, genuineScanner: true).isEmpty)
    }

    @Test("Never two camera declarations, and never none in a build that can show the camera kind")
    func exactlyOneCamera() {
        for scoped in [true, false] {
            let n = (S.rootKinds(scannerScoped: scoped) + S.scannerKinds(scannerScoped: scoped, genuineScanner: true))
                .filter { $0 == .camera }.count
            #expect(n == 1)
        }
    }

    @Test("The simulator keeps the root registration, so CI's open-cover stills are unchanged")
    func simulator() {
        #if targetEnvironment(simulator)
        #expect(!S.scannerScoped)
        #endif
    }

    @Test("Beta reading camera: only on scoped builds with the switch on, and then the scanner declares nothing")
    func readingCamera() {
        #expect(S.readingKinds(scannerScoped: true, readingCamera: true) == [.camera])
        #expect(S.readingKinds(scannerScoped: true, readingCamera: false).isEmpty)
        #expect(S.readingKinds(scannerScoped: false, readingCamera: true).isEmpty)
        #expect(S.scannerKinds(scannerScoped: true, genuineScanner: true, readingCamera: true).isEmpty)
        for scoped in [true, false] {
            for reading in [true, false] {
                let n = (S.rootKinds(scannerScoped: scoped) + S.scannerKinds(scannerScoped: scoped, genuineScanner: true, readingCamera: reading)
                         + S.readingKinds(scannerScoped: scoped, readingCamera: reading)).filter { $0 == .camera }.count
                #expect(n == 1)
            }
        }
    }

    @Test("The reading preview is hidden unless the tester shows it")
    func readingPreviewSize() {
        #expect(ReadingCamera.side(visible: false) == 2)
        #expect(ReadingCamera.opacity(visible: false) < 0.05)
        #expect(ReadingCamera.side(visible: true) == 44)
        #expect(ReadingCamera.opacity(visible: true) == 1)
    }

    @Test("The outer cover's shade is the Closed cover's plate-following scrim: 88 percent or more from the plate's top down")
    func shade() {
        let stops = OuterCoverView.shadeStops(plateTop: 500, pageHeight: 678)
        let top = 500.0 / 678
        #expect(stops.filter { $0.location >= top - 0.0001 }.allSatisfy { $0.opacity >= 0.879 })
        #expect(stops.last?.opacity == 1)
        #expect(stops.contains { $0.location < top - 0.1 && $0.opacity == 0 })   // clear art above the ramp
        #expect(!OuterCoverView.shadeStops(plateTop: 0, pageHeight: 0).isEmpty)
    }
}
