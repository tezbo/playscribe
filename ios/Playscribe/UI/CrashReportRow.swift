import MessageUI
import SwiftUI

/// r070 (Nadia, Ezra, Iris, 28 Nov): a quiet Settings row, shown only while the device keeps one of Apple's crash reports.
/// It opens the mail sheet (the player's own Mail account) with the reports attached; nothing is sent until they tap Send,
/// and only a completed send clears them. With no mail account an alert says where to send it and offers the share sheet.
struct CrashReportRow: View {
    var store = CrashReportStore.shared
    @State private var mailOpen = false
    @State private var noMail = false
    @State private var shareOpen = false

    var body: some View {
        if !store.files.isEmpty {
            Button {
                if MFMailComposeViewController.canSendMail() { mailOpen = true } else { noMail = true }
            } label: {
                VStack(alignment: .leading, spacing: 4) {
                    Text(CrashReportCopy.title).foregroundStyle(PlayscribeRole.textPrimary)
                    Text(CrashReportCopy.caption)
                        .font(PlayscribeFont.footnote)
                        .foregroundStyle(PlayscribeRole.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(CrashReportCopy.title)
            .accessibilityHint(CrashReportCopy.hint)
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier("crashReportRow")
            .sheet(isPresented: $mailOpen) {
                CrashMailSheet(files: store.files) { sent in
                    mailOpen = false
                    if sent { store.clear() }
                }
                .ignoresSafeArea()
            }
            .alert(CrashReportCopy.noMailTitle, isPresented: $noMail) {
                Button(CrashReportCopy.shareButton) { shareOpen = true }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(CrashReportCopy.noMailMessage)
            }
            .sheet(isPresented: $shareOpen) {
                CrashShareSheet(files: store.files) { completed in
                    shareOpen = false
                    if completed { store.clear() }
                }
            }
        }
    }
}

/// Ezra's copy (/mnt/project-files/design/crash-report-copy.md, 28 Nov).
enum CrashReportCopy {
    static let title = "Send a crash report"
    static let caption = "Playscribe closed unexpectedly. Nothing is sent until you tap Send."
    static let hint = "Opens your mail app with the report attached"
    static let recipient = "feedback@codeconnectors.co"
    static let body = """
        We will see the email address you send from.

        This email has Apple’s crash report for Playscribe attached. It lists technical details such as your device model, \
        iOS version, region format and what the app was doing when it closed. It does not include your name, email or \
        library. You can read the attachment before you send.
        """
    static let noMailTitle = "No mail account set up"
    static let noMailMessage = "Playscribe can’t open Mail on this device. You can share the report instead, then send it to feedback@codeconnectors.co."
    static let shareButton = "Share report"

    static func subject(version: String, build: String) -> String { "Playscribe crash report (\(version), build \(build))" }

    static var subject: String {
        let info = Bundle.main.infoDictionary
        return subject(version: info?["CFBundleShortVersionString"] as? String ?? "", build: info?["CFBundleVersion"] as? String ?? "")
    }
}

private struct CrashMailSheet: UIViewControllerRepresentable {
    var files: [URL]
    var done: (Bool) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(done: done) }

    func makeUIViewController(context: Context) -> MFMailComposeViewController {
        let mail = MFMailComposeViewController()
        mail.mailComposeDelegate = context.coordinator
        mail.setToRecipients([CrashReportCopy.recipient])
        mail.setSubject(CrashReportCopy.subject)
        mail.setMessageBody(CrashReportCopy.body, isHTML: false)
        for f in files {
            if let data = try? Data(contentsOf: f) { mail.addAttachmentData(data, mimeType: "application/json", fileName: f.lastPathComponent) }
        }
        return mail
    }

    func updateUIViewController(_ controller: MFMailComposeViewController, context: Context) {}

    final class Coordinator: NSObject, MFMailComposeViewControllerDelegate {
        let done: (Bool) -> Void
        init(done: @escaping (Bool) -> Void) { self.done = done }

        nonisolated func mailComposeController(_ controller: MFMailComposeViewController, didFinishWith result: MFMailComposeResult, error: Error?) {
            let sent = result == .sent
            Task { @MainActor in self.done(sent) }
        }
    }
}

private struct CrashShareSheet: UIViewControllerRepresentable {
    var files: [URL]
    var done: (Bool) -> Void

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let share = UIActivityViewController(activityItems: files, applicationActivities: nil)
        share.completionWithItemsHandler = { _, completed, _, _ in done(completed) }
        return share
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
