import Darwin
import os
import SwiftUI

/// bug-pop-start-stall DIAGNOSTIC (not for merge). A background thread pings the main queue every 20 ms. While a ping has gone
/// unanswered for over 150 ms it sends SIGUSR1 to the main thread every 100 ms; the handler logs the main thread's own call stack
/// (backtrace + symbols), so the log names what runs during the stall. Read with `log stream --predicate 'category == "swipeback"'`.
nonisolated let hangLog = Logger(subsystem: "co.codeconnectors.playscribe", category: "swipeback")

nonisolated enum MainHangWatch {
    nonisolated(unsafe) static var started = false
    nonisolated(unsafe) static var mainThread: pthread_t?

    static func start() {
        guard !started else { return }
        started = true
        mainThread = pthread_self()
        signal(SIGUSR1) { _ in
            var frames = [UnsafeMutableRawPointer?](repeating: nil, count: 90)
            let n = backtrace(&frames, 90)
            guard let syms = backtrace_symbols(&frames, n) else { return }
            var out = "EDGESTACK"
            for i in 0..<Int(n) { if let s = syms[i] { out += "\n" + String(cString: s) } }
            hangLog.notice("\(out, privacy: .public)")
            free(syms)
        }
        Thread.detachNewThread {
            while true {
                let sem = DispatchSemaphore(value: 0)
                let t0 = DispatchTime.now().uptimeNanoseconds
                DispatchQueue.main.async { sem.signal() }
                var sent = 0
                while sem.wait(timeout: .now() + .milliseconds(150 + 100 * sent)) == .timedOut, sent < 25 {
                    if let mt = mainThread { pthread_kill(mt, SIGUSR1) }
                    sent += 1
                }
                sem.wait()
                let ms = Int((DispatchTime.now().uptimeNanoseconds - t0) / 1_000_000)
                if ms > 100 { hangLog.notice("EDGEAPP hang \(ms) ms (stacks sent \(sent))") }
                Thread.sleep(forTimeInterval: 0.02)
            }
        }
    }
}
