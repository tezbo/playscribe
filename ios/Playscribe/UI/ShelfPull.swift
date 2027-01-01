import SwiftUI
import UIKit

/// EVIDENCE ONLY (s-081): two public ways to stop the system zoom closing a page that is pulled down, chosen with `-qaShelfPull
/// options|blocker` (none: the system's own behaviour), and a list of the gestures UIKit put on the page (`-qaShelfTrace YES`).
struct ShelfPullGuard: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> Probe { Probe() }
    func updateUIViewController(_ c: Probe, context: Context) {}

    final class Probe: UIViewController, UIGestureRecognizerDelegate {
        private var done = false
        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            guard !done, let page = pushedPage else { return Self.note("no pushed page") }
            done = true
            list("appeared", page)
            switch UserDefaults.standard.string(forKey: "qaShelfPull") ?? "" {
            case "options":
                let options = UIViewController.Transition.ZoomOptions()
                options.interactiveDismissShouldBegin = { c in
                    let sideways = abs(c.velocity.dx) > abs(c.velocity.dy)
                    Self.note("shouldBegin v=\(c.velocity) will=\(c.willBegin) -> \(c.willBegin && sideways)")
                    return c.willBegin && sideways
                }
                Self.note("had transition \(String(describing: page.preferredTransition))")
                page.preferredTransition = .zoom(options: options) { [weak page] _ in page?.navigationController?.viewControllers.first?.view }
                list("options set", page)
            case "blocker":
                let pan = UIPanGestureRecognizer(target: nil, action: nil)
                pan.name = "shelfPullBlocker"; pan.delegate = self; pan.cancelsTouchesInView = false
                page.view.addGestureRecognizer(pan)
            default: break
            }
            Task { @MainActor [weak self, weak page] in
                try? await Task.sleep(for: .seconds(1)); if let page { self?.list("after 1 s", page) }
            }
        }
        /// The ancestor the navigation controller pushed.
        private var pushedPage: UIViewController? {
            var c: UIViewController? = self
            while let p = c?.parent, !(p is UINavigationController) { c = p }
            return c?.parent is UINavigationController ? c : nil
        }
        func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
            guard let pan = g as? UIPanGestureRecognizer else { return true }
            let v = pan.velocity(in: pan.view); return v.y > abs(v.x)
        }
        func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
        func gestureRecognizer(_ g: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            other.view === g.view && other is UIPanGestureRecognizer
        }
        private func list(_ when: String, _ page: UIViewController) {
            for v in [page.navigationController?.view].compactMap({ $0 }) + (page.navigationController?.view.subviews ?? []) {
                Self.note("\(when) ground \(type(of: v)) \(String(describing: v.backgroundColor))")
            }
            for (n, v) in [("page", page.view), ("nav", page.navigationController?.view)] {
                for g in v?.gestureRecognizers ?? [] {
                    Self.note("\(when) \(n): \(type(of: g)) pan=\(g is UIPanGestureRecognizer) name=\(g.name ?? "-") on=\(g.isEnabled)")
                }
            }
        }
        static func note(_ line: String) {
            guard UserDefaults.standard.bool(forKey: "qaShelfTrace"),
                  let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
            let url = dir.appendingPathComponent("qa-shelf.txt"), text = "\(Date().timeIntervalSince1970) \(line)\n"
            if let h = try? FileHandle(forWritingTo: url) { h.seekToEndOfFile(); h.write(Data(text.utf8)); try? h.close() }
            else { try? text.write(to: url, atomically: true, encoding: .utf8) }
        }
    }
}
