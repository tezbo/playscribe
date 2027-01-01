import SwiftUI
import UIKit

/// EVIDENCE ONLY (s-081): when the page came and went, in Documents/qa-shelf.txt (`-qaShelfTrace YES`), to prove a swipe back cut into
/// the opening.
struct ShelfTrace: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> Probe { Probe() }
    func updateUIViewController(_ c: Probe, context: Context) {}

    final class Probe: UIViewController {
        override func viewWillAppear(_ animated: Bool) { super.viewWillAppear(animated); Self.note("willAppear") }
        override func viewDidAppear(_ animated: Bool) { super.viewDidAppear(animated); Self.note("didAppear") }
        override func viewWillDisappear(_ animated: Bool) { super.viewWillDisappear(animated); Self.note("willDisappear") }
        override func viewDidDisappear(_ animated: Bool) { super.viewDidDisappear(animated); Self.note("didDisappear") }
        static func note(_ line: String) {
            guard UserDefaults.standard.bool(forKey: "qaShelfTrace"),
                  let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
            let url = dir.appendingPathComponent("qa-shelf.txt"), text = "\(Date().timeIntervalSince1970) \(line)\n"
            if let h = try? FileHandle(forWritingTo: url) { h.seekToEndOfFile(); h.write(Data(text.utf8)); try? h.close() }
            else { try? text.write(to: url, atomically: true, encoding: .utf8) }
        }
    }
}
