import SwiftUI
import UIKit

extension Release {
    /// The PS5 number exactly as the console shows it (no word joiners, no "Reported as"), or nil without one. Never a PC number.
    var copyablePS5Version: String? {
        guard let n = ps5Version?.trimmingCharacters(in: .whitespaces), !n.isEmpty else { return nil }
        return n
    }
}

extension View {
    /// Long-press Copy and a VoiceOver action on an update's PS5 version, so it can be pasted or checked against the console.
    @ViewBuilder func copyablePS5Version(_ r: Release, model: AppModel) -> some View {
        if r.copyablePS5Version != nil {
            self
                .contextMenu { Button { model.copyPS5Version(r) } label: { Label("Copy PS5 version", systemImage: "doc.on.doc") } }
                .accessibilityAction(named: "Copy PS5 version") { model.copyPS5Version(r) }
        } else {
            self
        }
    }
}

extension AppModel {
    /// Copies the update's PS5 number, then says so (toast; VoiceOver reads the toast text). One path for the More item, the
    /// long-press and the VoiceOver action. Never a PC number: `copyablePS5Version` reads the PS5 row only.
    func copyPS5Version(_ r: Release) {
        guard let v = r.copyablePS5Version else { return }
        UIPasteboard.general.string = v
        show(Toast(text: "Copied \(v)"))
    }
}
