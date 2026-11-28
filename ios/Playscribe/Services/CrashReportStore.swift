import Foundation
import MetricKit
import Observation

/// r070 (Nadia, 28 Nov): crash reports for players who don't share analytics with developers. MetricKit hands the app
/// Apple's own diagnostic payloads (crashes and hangs) on a later launch; the last few are kept on the phone only, as
/// Apple wrote them, with nothing added. Nothing leaves the phone unless the player sends one from Settings, from their
/// own mail app. No prompt or banner anywhere.
@Observable
final class CrashReportStore: NSObject, MXMetricManagerSubscriber {
    static let shared = CrashReportStore()

    /// How many reports are kept, newest first.
    static let keep = 3

    /// The kept reports' files, newest first.
    private(set) var files: [URL] = []

    @ObservationIgnored let directory: URL

    init(directory: URL? = nil) {
        self.directory = directory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("CrashReports", isDirectory: true)
        super.init()
        reload()
    }

    /// Called once at launch: MetricKit delivers any payloads it holds soon after.
    func start() {
        MXMetricManager.shared.add(self)
        #if INTERNAL
        // QA: `-qaCrashReport YES` seeds one sample report so the Settings row can be shot; `NO` clears them.
        // A launch argument arrives as the string "YES"/"NO", so read it with bool(forKey:), not `as? Bool`.
        if UserDefaults.standard.object(forKey: "qaCrashReport") != nil {
            if UserDefaults.standard.bool(forKey: "qaCrashReport") { if files.isEmpty { add([Data(Self.qaSample.utf8)]) } } else { clear() }
        }
        #endif
    }

    #if INTERNAL
    static let qaSample = #"{"crashDiagnostics":[{"diagnosticMetaData":{"appVersion":"0.7.0","appBuildVersion":"0","osVersion":"iPhone OS 27.1","deviceType":"iPhone Duo","exceptionType":1,"signal":11,"isTestFlightApp":true}}],"timeStampBegin":"2026-11-28 00:00:00","timeStampEnd":"2026-11-28 23:59:00"}"#
    #endif

    nonisolated func didReceive(_ payloads: [MXDiagnosticPayload]) {
        let reports = payloads
            .filter { !($0.crashDiagnostics ?? []).isEmpty || !($0.hangDiagnostics ?? []).isEmpty }
            .map { $0.jsonRepresentation() }
        guard !reports.isEmpty else { return }
        Task { @MainActor in self.add(reports) }
    }

    /// Saves Apple's payloads unchanged, then keeps only the newest `keep`.
    func add(_ reports: [Data], now: Date = .now) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let stamp = Int(now.timeIntervalSince1970 * 1000)
        for (i, data) in reports.enumerated() {
            try? data.write(to: directory.appendingPathComponent("crash-\(stamp)-\(i).json"), options: .atomic)
        }
        reload()
        for old in files.dropFirst(Self.keep) { try? FileManager.default.removeItem(at: old) }
        reload()
    }

    /// Deletes every kept report (after one is sent, or from Settings).
    func clear() {
        for f in files { try? FileManager.default.removeItem(at: f) }
        reload()
    }

    private func reload() {
        let all = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        // The name carries the time in ms and the payload's index, so a numeric sort puts the newest first.
        files = all.filter { $0.lastPathComponent.hasPrefix("crash-") && $0.pathExtension == "json" }
            .sorted { Self.order($1).lexicographicallyPrecedes(Self.order($0)) }
    }

    private static func order(_ url: URL) -> [Int] {
        url.deletingPathExtension().lastPathComponent.split(separator: "-").dropFirst().compactMap { Int($0) }
    }
}
