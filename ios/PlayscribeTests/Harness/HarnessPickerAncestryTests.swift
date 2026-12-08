import SwiftUI
import Testing
import UIKit
@testable import Playscribe

/// Diagnosis, not rules (qa-harness-open-width-matches-device). In Book and Open portrait the harness puts the Library's picker at
/// x -28 where the real hinge has 16 (HarnessRealWidthDriftTests ledger, dx -44). -28 is a 416 or 520 pt picker centred in a
/// column 88 pt narrower than the real one (360 for Book's left page, 464 for Open portrait), so one ancestor is laid out 88 pt
/// narrow, the width of the vertical tab bar the offscreen tab view draws. This prints the picker's UIKit ancestry (class, frame
/// in the window, safe area, margins) and every tab-bar-like view, for Book and Open portrait, with Open landscape as the control
/// (dx 0). One CI run names the ancestor. Prints only; asserts nothing.
@MainActor
struct HarnessPickerAncestryTests {
    @Test(.timeLimit(.minutes(3)), arguments: ["book", "openPortrait", "open"])
    func pickerAncestry(_ id: String) async throws {
        let p = HarnessPose.named(id)
        let r = try #require(await FoldHost.render(p))
        defer { FoldHost.dispose(r) }
        func box(_ f: CGRect) -> String { "\(Int(f.minX)),\(Int(f.minY)) \(Int(f.width))x\(Int(f.height))" }
        func ins(_ i: UIEdgeInsets) -> String { "t\(Int(i.top)) l\(Int(i.left)) b\(Int(i.bottom)) r\(Int(i.right))" }

        // The picker's own UIKit view: a segmented control, or failing that the widest 40-50 pt tall view under the band.
        var all: [UIView] = []
        func collect(_ v: UIView, _ depth: Int) {
            guard depth < 80, !v.isHidden else { return }
            all.append(v)
            for s in v.subviews { collect(s, depth + 1) }
        }
        collect(r.window, 0)
        let host = r.controller.view!
        let originInWindow = host.convert(CGPoint.zero, to: r.window)
        let seg = all.first { $0 is UISegmentedControl }
            ?? all.filter { let f = $0.convert($0.bounds, to: r.window); return f.width >= 200 && (40...50).contains(f.height) && f.minY - originInWindow.y > 60 }
                .min { $0.convert($0.bounds, to: r.window).minY < $1.convert($1.bounds, to: r.window).minY }
        guard let leaf = seg else {
            print("harness error: [info, ancestry] \(id): no picker view among \(all.count) views")
            return
        }
        var chain: [String] = []
        var v: UIView? = leaf
        while let cur = v, chain.count < 40 {
            let f = cur.convert(cur.bounds, to: r.window).offsetBy(dx: -originInWindow.x, dy: -originInWindow.y)
            chain.append("\(String(describing: Swift.type(of: cur)).prefix(60)) [\(box(f))] safe \(ins(cur.safeAreaInsets)) margins \(ins(cur.layoutMargins))")
            if cur === host { break }
            v = cur.superview
        }
        print("harness error: [info, ancestry] \(id): container \(Int(p.container.width))x\(Int(p.container.height)), picker ancestry (leaf first, host-relative):")
        for (i, line) in chain.enumerated() { print("harness error: [info, ancestry] \(id) #\(i) \(line)") }
        // Probe 2: the scroll view that holds the picker (its insets), and the tab bar controller (its mode and traits).
        var up: UIView? = leaf
        while let cur = up, !(cur is UIScrollView) { up = cur.superview }
        if let sv = up as? UIScrollView {
            print("harness error: [info, ancestry2] \(id) scroll contentInset \(ins(sv.contentInset)) adjusted \(ins(sv.adjustedContentInset)) behaviour \(sv.contentInsetAdjustmentBehavior.rawValue) offset \(sv.contentOffset) contentSize \(sv.contentSize) bounds \(box(sv.bounds)) superSafe \(ins(sv.superview?.safeAreaInsets ?? .zero)) superBounds \(box(sv.superview?.bounds ?? .zero))")
        }
        var tbc: UITabBarController?
        func findTBC(_ vc: UIViewController) {
            if tbc == nil, let t = vc as? UITabBarController { tbc = t }
            for c in vc.children where tbc == nil { findTBC(c) }
        }
        findTBC(r.controller)
        if let t = tbc {
            let tc = t.traitCollection
            print("harness error: [info, ancestry2] \(id) tabController mode \(t.mode.rawValue) h \(tc.horizontalSizeClass.rawValue) v \(tc.verticalSizeClass.rawValue) idiom \(tc.userInterfaceIdiom.rawValue) tabBar \(box(t.tabBar.convert(t.tabBar.bounds, to: r.window))) hidden \(t.isTabBarHidden) viewSafe \(ins(t.view.safeAreaInsets)) additional \(ins(t.additionalSafeAreaInsets)) selectedSafe \(ins(t.selectedViewController?.view.safeAreaInsets ?? .zero)) selectedAdditional \(ins(t.selectedViewController?.additionalSafeAreaInsets ?? .zero)) viewControllers \(t.viewControllers?.count ?? -1) children \(t.children.count) childAdditional \(t.children.map { Int($0.additionalSafeAreaInsets.right) })")
        } else {
            print("harness error: [info, ancestry2] \(id) no UITabBarController under the host")
        }
        let bars = all.filter { let n = String(describing: Swift.type(of: $0)); return n.contains("TabBar") || n.contains("Sidebar") || n.contains("Floating") }
        for b in bars.prefix(8) {
            let f = b.convert(b.bounds, to: r.window).offsetBy(dx: -originInWindow.x, dy: -originInWindow.y)
            print("harness error: [info, ancestry] \(id) bar \(String(describing: Swift.type(of: b)).prefix(60)) [\(box(f))]")
        }
    }
}
