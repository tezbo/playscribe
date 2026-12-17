import SwiftUI

/// Share an update as a card (0.5.0 item 20): a 4:5 picture of the game's art, name, update and
/// three top changes, rendered on the device and handed to the system share sheet. No source names,
/// no addresses on the card.
struct ShareCard: View {
    var gameName: String
    var updateName: String
    var version: String?
    var changes: [String]
    var art: UIImage
    /// False when the game has no key art of its own: the card gets a designed ground and a centred
    /// title block instead of an empty top half.
    var hasArt = true

    /// True when the PS5 number is a build-list one, not the publisher's ("Reported as", Iris on #619).
    var versionReported = false

    var updateLine: String { Self.updateLine(updateName, version: version, reported: versionReported) }

    /// "Patch 9.9", not "Patch 9.9 9.9": the version is added only when the update's name does not already carry it.
    /// When it is added it says it is the PS5 number, so a name with its own version never sits beside a bare second one
    /// ("Update 1.4.2, PS5 version 01.004.002", Iris on #909). `version` is only ever the PS5 row's number, never a PC one.
    static func updateLine(_ updateName: String, version: String?, reported: Bool) -> String {
        guard let version = version?.trimmingCharacters(in: .whitespaces), !version.isEmpty,
              !updateName.contains(version) else { return updateName }
        // Non-breaking spaces: the number never sits alone on a line (Iris, #441 follow-up).
        let number = reported ? "reported as PS5\u{00A0}version\u{00A0}\(version)" : "PS5\u{00A0}version\u{00A0}\(version)"
        return updateName.isEmpty ? number : "\(updateName), \(number)"
    }

    /// The text column: the card's 1080 pt width less 72 pt padding a side.
    static let column: CGFloat = 1080 - 2 * 72
    private static let nameFont = UIFont(name: "Literata24pt-SemiBold", size: 76) ?? .systemFont(ofSize: 76, weight: .semibold)
    private static let changeFont = UIFont.systemFont(ofSize: 36)

    /// The placeholder's own colour around its baked-in mark (sampled from default-header-tall), so the veil is invisible.
    private let groundTone = Color(red: 57 / 255, green: 47 / 255, blue: 41 / 255)

    var body: some View {
        ZStack(alignment: hasArt ? .bottomLeading : .leading) {
            Color.black
            Image(uiImage: art).resizable().scaledToFill()
                .frame(width: 1080, height: 1350).clipped()
            if !hasArt {
                // No key art: the placeholder keeps its glow and book silhouette as the ground, but its own mark (baked in
                // at 60% down, under the centred body text; Iris, 9dcb197) is veiled with a soft patch of the ground tone,
                // and the sparkle is drawn again in the empty band above the title block.
                RadialGradient(colors: [groundTone, groundTone, .clear], center: .center, startRadius: 0, endRadius: 110)
                    .frame(width: 220, height: 220).position(x: 540, y: 869)
                RadialGradient(colors: [PlayscribeColor.ember300.opacity(0.28), .clear],
                               center: .center, startRadius: 0, endRadius: 900)
                Text("\u{2726}").font(.system(size: 72)).foregroundStyle(PlayscribeColor.ember300.opacity(0.9))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top).padding(.top, 160)
            }
            LinearGradient(colors: [.black.opacity(0.1), .black.opacity(0.55), .black.opacity(0.92)],
                           startPoint: .top, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 20) {
                // Trimmed to whole words before drawing (bug-111): the card is rendered offscreen in one pass, so a capped Text
                // would cut inside a word and WholeWordText (measured by a state update) has no second pass to settle.
                Text(ShareText.wholeWords(gameName, lines: 3, width: Self.column, font: Self.nameFont))
                    .font(.custom("Literata24pt-SemiBold", size: 76)).lineLimit(3)
                Text(updateLine).font(.custom("Literata24pt-SemiBold", size: 44))
                    .foregroundStyle(PlayscribeColor.ember300)
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(changes.prefix(3), id: \.self) {
                        Text(ShareText.wholeWords($0, lines: 2, width: Self.column, font: Self.changeFont)).font(.system(size: 36)).lineLimit(2) // wholeword-ok: trimmed to whole words above
                    }
                }
                .padding(.top, 8)
            }
            .foregroundStyle(PlayscribeColor.textPrimary)
            .padding(72)
        }
        .frame(width: 1080, height: 1350)
    }
}

extension AppModel {
    /// Up to three lines: the release's key changes, else the first lines of its PS5 notes.
    func shareChanges(_ r: Release) -> [String] {
        let raw: [String]
        if let top = r.digest?.topNew?.filter({ !FeedLine.isNotAChange($0) }), !top.isEmpty { raw = top }
        else if let k = r.keyChanges, !k.isEmpty {
            // bug-097: the feed leaves out the key change the headline quotes, so the headline leads.
            raw = [r.headline].compactMap { $0 }.filter { !PCOnly.matches($0) } + k
        }
        else {
            // Real changes only: never a spoiler line, a sub-heading or a lead-in that is shown as a line.
            raw = r.notes.flatMap(\.items).filter { !$0.isPCOnly && $0.spoiler != true }.map(\.text)
                .filter { ShareText.line($0).count <= 120 && !FeedLine.isNotAChange($0) }
        }
        var seen = Set<String>()
        return Array(raw.map(ShareText.line).filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }.prefix(3))
    }

    @MainActor func shareCardImage(for r: Release) -> UIImage? {
        let game = game(r.gameID)
        let own = game?.keyArtAsset.flatMap { UIImage(named: $0) }
        guard let art = own ?? UIImage(named: "default-header-tall") else { return nil }
        var card = ShareCard(gameName: gameDisplayName(r.gameID), updateName: r.displayName, version: r.ps5Version,
                             changes: shareChanges(r), art: art, hasArt: own != nil)
        card.versionReported = PS5StatusLines.isReportedBuild(r)
        let renderer = ImageRenderer(content: card)
        renderer.scale = 1
        return renderer.uiImage
    }

    /// Message beside the card: one title line, the top change, then a link that opens this update in
    /// Playscribe (universal link, with a web fallback page). No blank gaps, no doubled full stops.
    func shareText(_ r: Release) -> String {
        let name = gameDisplayName(r.gameID)
        // The same update line as the card, so the message never shows a bare second number either.
        let update = ShareCard.updateLine(r.displayName, version: r.ps5Version, reported: PS5StatusLines.isReportedBuild(r))
            .replacingOccurrences(of: "\u{00A0}", with: " ")
        var lines = ["\(name) \(update)".trimmingCharacters(in: .whitespaces)]
        if let first = shareChanges(r).first { lines.append(first.hasSuffix(".") || first.hasSuffix("!") || first.hasSuffix("?") ? first : first + ".") }
        if let url = ShareText.link(gameID: r.gameID, releaseID: r.id) { lines.append(url.absoluteString) }
        return lines.joined(separator: "\n")
    }
}

struct ShareUpdateButton: View {
    @Environment(AppModel.self) private var model
    var release: Release
    @State private var image: Image?
    @State private var failed = false
    /// The Share control's touch height: above the 44 pt minimum by a point, so float rounding never reads it under 44 (bug-162).
    static let touchHeight: CGFloat = 45

    var body: some View {
        Group {
            if let image {
                ShareLink(item: image, message: Text(model.shareText(release)),
                          preview: SharePreview(model.gameDisplayName(release.gameID).nonEmpty ?? "Update", image: image)) {
                    // Same disc and weight as the rail's other buttons (Quinn: it looked paler, as if disabled).
                    Image(systemName: "square.and.arrow.up")
                        // Fixed 22 pt glyph inside the 44 pt disc: it never scales past the rail icons at AX (Iris).
                        .font(.system(size: 22, weight: .regular))
                        .foregroundStyle(PlayscribeRole.textPrimary)
                        .frame(width: 44, height: 44)
                        .floatingControl(in: Circle())
                        // bug-162: a 44.0 pt frame reads back as 43.99999999999997 once the row sits on a fractional y (the layout
                        // change in #996), under the 44 pt target. The disc stays 44; the touch frame is half a point taller each
                        // side, so the control's frame is 45 pt at any position, every pose and size.
                        .frame(height: ShareUpdateButton.touchHeight)
                        .contentShape(Rectangle())
                }
                .buttonStyle(RailPressStyle())
            } else if failed {
                Button { render() } label: { Text("Retry").frame(minWidth: 44, minHeight: Self.touchHeight).contentShape(Rectangle()) }.font(PlayscribeFont.footnote)
                    .accessibilityHint("Couldn’t make the card. Try again.")
            } else {
                ProgressView().frame(width: 44, height: Self.touchHeight).accessibilityLabel("Making your card")
            }
        }
        .tappableFrame()
        .accessibilityLabel("Share update")
        .accessibilityHint("Opens the share sheet with a card")
        .task(id: release.id) { render() }
    }

    private func render() {
        failed = false
        if let ui = model.shareCardImage(for: release) { image = Image(uiImage: ui) } else { failed = true }
    }
}

/// Share wording helpers (kept pure so they are unit-testable).
extension String { fileprivate var nonEmpty: String? { isEmpty ? nil : self } }

enum ShareText {
    static let host = "playscribe.codeconnectors.co"

    /// One tidy line: markup stripped, whitespace and newlines collapsed, no doubled full stops.
    static func line(_ raw: String) -> String {
        var s = LinkedText.clean(raw)
        s = s.replacingOccurrences(of: #"\[/?[A-Za-z*][^\]]*\]"#, with: "", options: .regularExpression)
        s = s.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        s = s.replacingOccurrences(of: #"([.!?])\.+"#, with: "$1", options: .regularExpression)
        s = s.replacingOccurrences(of: #"\.{2,}"#, with: ".", options: .regularExpression)
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// `text` cut to at most `lines` lines of `width`, on whole words, ending "…" when anything was left out (bug-111). Wraps
    /// greedily as Text does, with 4% of the width spare so SwiftUI's own wrap never needs one more line than counted here.
    /// A single word wider than the line is the one thing broken by letter, as Text would.
    static func wholeWords(_ text: String, lines: Int, width: CGFloat, measure: (String) -> CGFloat) -> String {
        let words = text.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
        guard lines > 0, !words.isEmpty else { return text }
        let room = width * 0.96
        var rows: [String] = []
        var current = ""
        for word in words {
            let candidate = current.isEmpty ? word : current + " " + word
            if measure(candidate) <= room { current = candidate; continue }
            if !current.isEmpty { rows.append(current) }
            current = word
            if rows.count == lines {
                // Out of lines: the last row keeps as many whole words as fit with "…" after them.
                var last = rows.removeLast().split(separator: " ").map(String.init)
                while last.count > 1, measure(last.joined(separator: " ") + "…") > room { last.removeLast() }
                rows.append(last.joined(separator: " ") + "…")
                return rows.joined(separator: " ")
            }
        }
        return text
    }

    static func wholeWords(_ text: String, lines: Int, width: CGFloat, font: UIFont) -> String {
        wholeWords(text, lines: lines, width: width) { ($0 as NSString).size(withAttributes: [.font: font]).width }
    }

    static func link(gameID: String, releaseID: String) -> URL? {
        var c = URLComponents()
        c.scheme = "https"; c.host = host
        c.percentEncodedPath = "/r/" + [gameID, releaseID].map { $0.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed.subtracting(CharacterSet(charactersIn: "/"))) ?? $0 }.joined(separator: "/")
        return c.url
    }
}

/// More > Share (0.5.6 hotfix): the system share sheet with the update's card and its text, the same as the Share button's link.
struct ShareActivitySheet: UIViewControllerRepresentable {
    var items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}
