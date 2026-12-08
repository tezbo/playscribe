#if INTERNAL
import SwiftUI
import UIKit

/// QA only, internal builds. docs/cover-motion-open.md: does a scene accessory draw on the Duo's OUTER display while the
/// device is open? With `-qaOuterProbe YES` the root view registers an `ExternalNonInteractiveAccessory` (view only) and a
/// `CameraCaptureAccessory` (expected unavailable: no camera session), each showing a loud full-bleed colour, and appends
/// every availability change to `Documents/outer-probe.txt` and the system log. Throwaway: remove with the probe.
enum OuterProbeLog {
    static func write(_ line: String) {
        NSLog("[outer-probe] %@", line)
        guard let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
        let url = dir.appendingPathComponent("outer-probe.txt")
        let stamp = ISO8601DateFormatter().string(from: Date())
        let data = Data("\(stamp) \(line)\n".utf8)
        if let h = try? FileHandle(forWritingTo: url) { h.seekToEndOfFile(); h.write(data); try? h.close() }
        else { try? data.write(to: url) }
    }
}

struct OuterProbeCover: View {
    let label: String
    let color: Color
    var body: some View {
        ZStack {
            color
            VStack(spacing: 12) {
                Text(label).font(.largeTitle.bold()).multilineTextAlignment(.center)
                Text("PLAYSCRIBE OUTER PROBE").font(.headline)
            }.foregroundStyle(.white).padding()
        }
        .ignoresSafeArea()
        .onAppear { OuterProbeLog.write("\(label) content appeared") }
    }
}

extension View {
    @ViewBuilder func outerDisplayProbe(model: AppModel) -> some View {
        if UserDefaults.standard.bool(forKey: "qaOuterProbe") {
            self.sceneAccessory {
                ExternalNonInteractiveAccessory { OuterProbeCover(label: "EXTERNAL NON-INTERACTIVE", color: .red) }
                    .onAvailabilityChange { OuterProbeLog.write("external available=\($0)") }
                CameraCaptureAccessory { OuterProbeCover(label: "CAMERA CAPTURE", color: .blue) }
                    .onAvailabilityChange { OuterProbeLog.write("camera available=\($0)") }
            }
        } else {
            self.outerDisplayCover(model: model)
        }
    }
}
#endif
