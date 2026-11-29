import Foundation
import Testing
@testable import Playscribe

/// r070 (Nadia, 28 Nov): Apple's diagnostic payloads are kept on the phone as Apple wrote them, newest first, at most three.
@MainActor
struct CrashReportStoreTests {
    private func store() -> CrashReportStore {
        CrashReportStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent("crash-\(UUID().uuidString)"))
    }

    @Test("Keeps the payload bytes unchanged, nothing added")
    func keepsPayloadUnchanged() throws {
        let s = store()
        let payload = Data(#"{"crashDiagnostics":[{"diagnosticMetaData":{"appVersion":"0.7.0"}}]}"#.utf8)
        s.add([payload])
        #expect(s.files.count == 1)
        #expect(try Data(contentsOf: s.files[0]) == payload)
    }

    @Test("Keeps the newest three, newest first")
    func keepsNewestThree() throws {
        let s = store()
        for i in 0..<5 { s.add([Data("\(i)".utf8)], now: Date(timeIntervalSince1970: TimeInterval(1_000 + i))) }
        #expect(s.files.count == CrashReportStore.keep)
        #expect(try s.files.map { String(decoding: try Data(contentsOf: $0), as: UTF8.self) } == ["4", "3", "2"])
    }

    @Test("A launch that sees the folder finds what an earlier launch kept; clear empties it")
    func survivesRelaunchAndClears() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("crash-\(UUID().uuidString)")
        CrashReportStore(directory: dir).add([Data("a".utf8), Data("b".utf8)])
        let again = CrashReportStore(directory: dir)
        #expect(again.files.count == 2)
        again.clear()
        #expect(again.files.isEmpty)
        #expect(CrashReportStore(directory: dir).files.isEmpty)
    }
}
