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
        override func viewWillDisappear(_ animated: Bool) { super.viewWillDisappear(animated); Self.note("willDisappear"); dump(after: 0.7) }

        /// What lies behind the shrinking Library, and where: the views of the navigation controller mid-swipe.
        private func dump(after s: Double) {
            guard let nav = navigationController?.view else { return Self.note("no nav") }
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(s))
                Self.note("-- mid-swipe views --")
                var top: UIView = nav
                for _ in 0..<3 { if let up = top.superview { top = up } }
                Self.walk(top, 0)
            }
        }
        private static func walk(_ v: UIView, _ depth: Int) {
            guard depth < 14, !v.isHidden else { return }
            let l = v.layer.presentation() ?? v.layer, t = l.affineTransform(), big = v.bounds.width > 300 && v.bounds.height > 300
            if big {
                let inWindow = l.convert(l.bounds, to: nil)
                let fill = v.backgroundColor.map { c -> String in
                    var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
                    c.resolvedColor(with: v.traitCollection).getRed(&r, green: &g, blue: &b, alpha: &a)
                    return String(format: "%.2f,%.2f,%.2f,%.2f", r, g, b, a)
                } ?? "-"
                note(String(repeating: " ", count: depth) + "\(type(of: v)) bounds=\(l.bounds) win=\(inWindow) scale=\(t.a) fill=\(fill) alpha=\(l.opacity) clips=\(v.clipsToBounds)")
                for s in v.subviews { walk(s, depth + 1) }
            }
        }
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

/// EVIDENCE ONLY: the Simulator's Slow Animations (Debug menu), from inside the app, and what UIKit says it makes of it.
@MainActor enum SlowMotion {
    private static var token: Int32 = -1
    static func on() {
        guard token == -1, let all = dlopen(nil, RTLD_NOW) else { return }
        typealias Register = @convention(c) (UnsafePointer<CChar>, UnsafeMutablePointer<Int32>) -> UInt32
        typealias SetState = @convention(c) (Int32, UInt64) -> UInt32
        typealias Post = @convention(c) (UnsafePointer<CChar>) -> UInt32
        typealias Drag = @convention(c) () -> Float
        let name = "com.apple.UIKit.SimulatorSlowMotionAnimationState"
        guard let r = dlsym(all, "notify_register_check"), let s = dlsym(all, "notify_set_state"), let p = dlsym(all, "notify_post") else {
            return ShelfTrace.Probe.note("slow motion: no notify functions")
        }
        let a = unsafeBitCast(r, to: Register.self)(name, &token), b = unsafeBitCast(s, to: SetState.self)(token, 1)
        let c = unsafeBitCast(p, to: Post.self)(name)
        var drag: Float = -1
        if let d = dlsym(all, "UIAnimationDragCoefficient") { drag = unsafeBitCast(d, to: Drag.self)() }
        ShelfTrace.Probe.note("slow motion: \(a) \(b) \(c), drag \(drag)")
    }
}
