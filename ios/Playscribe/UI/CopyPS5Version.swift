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
    @ViewBuilder func copyablePS5Version(_ r: Release) -> some View {
        if let v = r.copyablePS5Version {
            self
                .contextMenu { Button { UIPasteboard.general.string = v } label: { Label("Copy PS5 version", systemImage: "doc.on.doc") } }
                .accessibilityAction(named: "Copy PS5 version") { UIPasteboard.general.string = v }
        } else {
            self
        }
    }
}
