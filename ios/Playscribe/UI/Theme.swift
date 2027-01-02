import SwiftUI

nonisolated enum Brand {
    /// The product name. One constant, so a rename is one line.
    static let name = "Playscribe"
    static let trademarkNotice = "PlayStation, PS5, PlayStation Plus and the PlayStation Family Mark, and their logos, icons and branding, are trademarks of Sony Interactive Entertainment Inc. Playscribe is not affiliated with or endorsed by Sony Interactive Entertainment."
}

extension Color {
    init(hex: String) {
        let s = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        let v = UInt64(s, radix: 16) ?? 0
        self.init(.sRGB, red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
    }

    // Brand v1 (brand/tokens.json): ink is the ground, vellum the pages, ember the accent.
    static let ink0 = PlayscribeColor.ink950
    static let ink1 = PlayscribeColor.ink900
    static let ink2 = PlayscribeColor.ink800
    static let ink3 = PlayscribeColor.ink700
    static let ink4 = PlayscribeColor.ink600
    /// Wishlist (Iris, 0.5.1): a clear yellow, lighter than the amber ember so the two never read as one.
    static let wishlist = Color(hex: "#F5C84B")
    static let spark = PlayscribeColor.ember500
}

extension OwnershipStatus {
    /// The rail's Status button keeps one symbol whatever the status (bug-198, Iris): it changed shape with the status and read as a
    /// different control. The status itself is a word under the game's title; its spoken label says it too.
    var symbol: String { "gamecontroller" }

    /// The colour role of the status's tag.
    var tagRole: PlayscribeRole.Spec {
        switch self {
        case .owned: PlayscribeRole.tagOwnedSpec
        case .wishlist: PlayscribeRole.tagTextSpec
        case .watching: PlayscribeRole.tagWatchingSpec
        }
    }
}

/// A small capsule label. Text uses .caption2 so it never drops below 11 pt (G-7).
struct Tag: View {
    var text: String
    /// A role and never a plain colour, so the words have a light and a dark value that `tools/ci/text_colour_guard.py` has checked (bug-293).
    var role: PlayscribeRole.Spec = PlayscribeRole.textSecondarySpec
    var body: some View {
        let tint = PlayscribeRole.color(role)
        Text(text)
            .font(PlayscribeFont.caption2.weight(.semibold))
            // Never broken mid-word ("Reporte/d"): one line at its natural width; rows stack tags under the title at AX.
            .lineLimit(1).fixedSize()
            .foregroundStyle(tint)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(tint.opacity(0.16), in: Capsule())
    }
}


struct StatusPill: View {
    var status: OwnershipStatus
    var body: some View { Tag(text: status.label, role: status.tagRole) }
}

struct UnreadDot: View {
    var body: some View {
        Circle().fill(PlayscribeRole.newGraphic).frame(width: 8, height: 8)
            .accessibilityLabel("Unread")
    }
}

extension View {
    /// Keeps hit areas at least 44 × 44 pt (G-7).
    func hitTarget() -> some View {
        frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
    }
}

extension Text {
    /// An update's name or a line that carries one, with each version number kept whole when it wraps ("Hotfix" then "1.4.2",
    /// never "Hotfix 1." then "4.2", bug-113). VoiceOver and UI tests read the plain string, without the word joiners.
    init(versionsTogether s: String) {
        self = Text(verbatim: s.keepingVersionsTogether).accessibilityLabel(s)
    }
}

extension Date {
    /// Playscribe writes dates day-first ("19 Nov 2026") in every locale, so copy reads the same
    /// everywhere and tests don't depend on the runner's region.
    static let dayFirst = Locale(identifier: "en_GB")
    private static let utc: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = .gmt; return c }()
    /// Patch and release dates are facts about the patch, not the reader: the UTC calendar day, whatever the device's zone
    /// (Nadia, 7 Nov 2026; docs/decisions/release-date-timezone.md). The same patch reads the same on every phone, shared card and runner.
    /// Building a Date.FormatStyle and formatting with it costs far more than a tile can spare while scrolling (Upcoming formats
    /// two dates per tile on every redraw), and the result depends only on the date, so it is remembered (scroll lag, 13 Nov).
    var shortDay: String { DayLabelMemo.shared.label(self, short: true) }
    var dayMonth: String { DayLabelMemo.shared.label(self, short: false) }
    fileprivate var shortDayUncached: String { formatted(Date.FormatStyle(locale: Self.dayFirst, timeZone: .gmt).day().month(.abbreviated).year()) }
    fileprivate var dayMonthUncached: String { formatted(Date.FormatStyle(locale: Self.dayFirst, timeZone: .gmt).day().month(.abbreviated)) }
    /// "22 October 2026": the day VoiceOver reads for a patch date (UTC day, day first, the month in full).
    var spokenDay: String { formatted(Date.FormatStyle(locale: Self.dayFirst, timeZone: .gmt).day().month(.wide).year()) }
    /// "16 Oct" this year, "16 Oct 2025" before (years counted in UTC too).
    var dayMonthOrYear: String { dayMonthOrYear(now: .now) }
    /// The same, with the year counted from `now` (tests pin it).
    func dayMonthOrYear(now: Date) -> String { Self.utc.isDate(self, equalTo: now, toGranularity: .year) ? dayMonth : shortDay }
    /// A moment on this device ("Checked 7 Nov, 11:20"): the device's own zone, not the patch rule above.
    var localDayMonth: String { formatted(Date.FormatStyle(locale: Self.dayFirst).day().month(.abbreviated)) }
    var localShortDay: String { formatted(Date.FormatStyle(locale: Self.dayFirst).day().month(.abbreviated).year()) }
    /// The UTC calendar, for anything counted in days against a printed patch date ("Out today", "3 days ago"), so a label never disagrees with it.
    static var utcCalendar: Calendar { utc }
    /// Whether `a` and `b` fall on the same UTC calendar day.
    static func sameUTCDay(_ a: Date, _ b: Date) -> Bool { utc.isDate(a, inSameDayAs: b) }
    /// Whether `a` and `b` fall in the same UTC calendar year.
    static func sameUTCYear(_ a: Date, _ b: Date) -> Bool { utc.isDate(a, equalTo: b, toGranularity: .year) }
    /// Whether this release day is today or in the next six UTC days: the "coming this week" window. A day-precision release
    /// date is a UTC day, so the window is counted in UTC days and never disagrees with the printed date (r060-utc-day-labels).
    func isInUTCWeek(from now: Date = .now) -> Bool {
        let start = Self.utc.startOfDay(for: now)
        return self >= start && self < start.addingTimeInterval(7 * 86400)
    }
}

/// Remembers the printed day for each date (UTC day, en_GB), so the same date is formatted once.
final class DayLabelMemo: @unchecked Sendable {
    static let shared = DayLabelMemo()
    private let lock = NSLock()
    private var short: [Date: String] = [:]
    private var medium: [Date: String] = [:]

    func label(_ d: Date, short isShort: Bool) -> String {
        lock.lock(); let hit = isShort ? short[d] : medium[d]; lock.unlock()
        if let hit { return hit }
        let text = isShort ? d.shortDayUncached : d.dayMonthUncached
        lock.lock()
        if short.count + medium.count > 2000 { short.removeAll(); medium.removeAll() }
        if isShort { short[d] = text } else { medium[d] = text }
        lock.unlock()
        return text
    }
}

extension String {
    /// "Deliverance II" with a no-break space before a trailing Roman numeral, so the numeral never wraps onto a line of its own
    /// (Open portrait showed "II ✓" alone under "Deliverance"; r060-nbsp-roman-numerals). Only a numeral up to XX after at least one
    /// other word; every other title is returned unchanged.
    var gluingTrailingNumeral: String {
        guard let space = lastIndex(of: " ") else { return self }
        let last = self[index(after: space)...]
        let numerals: Set<Substring> = ["I", "II", "III", "IV", "V", "VI", "VII", "VIII", "IX", "X", "XI", "XII", "XIII", "XIV", "XV", "XVI", "XVII", "XVIII", "XIX", "XX"]
        guard numerals.contains(last), self[..<space].contains(where: { !$0.isWhitespace }) else { return self }
        return String(self[..<space]) + "\u{00A0}" + last
    }

    private static let isoDayCalendar = Calendar(identifier: .gregorian)

    /// A version number ("01.004.000", "v1.1") with a word joiner after each dot, so it drops to the next line whole and never breaks
    /// at a dot ("01.002." then "000"). Only digit.digit runs change; every other string is returned unchanged. Display only.
    var keepingVersionsTogether: String {
        var out = ""
        var prev: Character?
        let chars = Array(self)
        for (i, c) in chars.enumerated() {
            out.append(c)
            if c == ".", let p = prev, p.isNumber, i + 1 < chars.count, chars[i + 1].isNumber { out.append("\u{2060}") }
            prev = c
        }
        return out
    }

    /// A version chip as VoiceOver should say it ("v1.012" → "version 1 point 012"), so it is never read as a number or a date.
    var spokenVersion: String {
        var t = self.replacingOccurrences(of: "\u{2060}", with: "")
        if let f = t.first, f == "v" || f == "V", t.dropFirst().first?.isNumber == true { t.removeFirst() }
        return "version " + t.replacingOccurrences(of: ".", with: " point ")
    }

    /// ISO day ("2026-09-03") to a Date at noon UTC.
    var isoDay: Date? {
        var c = DateComponents()
        let p = split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return nil }
        c.year = p[0]; c.month = p[1]; c.day = p[2]; c.hour = 12
        c.timeZone = .gmt
        // One shared calendar: a new one per call was the cost when a list sorted or labelled many games.
        return Self.isoDayCalendar.date(from: c)
    }
}


/// QA (internal builds, launch with `-qaReduceTransparency YES`): every material is drawn solid, as under
/// Reduce Transparency, which the simulator cannot switch on (Iris, 0.5.0 accessibility pass).
private struct QASolidKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    var qaSolid: Bool {
        get { self[QASolidKey.self] }
        set { self[QASolidKey.self] = newValue }
    }
}

/// Glass that becomes solid ink with a 1 pt vellum border under Reduce Transparency or Increase
/// Contrast (Iris, 0.5.0 accessibility pass).
private struct AdaptiveGlass<S: InsettableShape>: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.qaSolid) private var qaSolid
    var shape: S
    var interactive: Bool

    func body(content: Content) -> some View {
        if reduceTransparency || contrast == .increased || qaSolid {
            content
                .background(PlayscribeRole.card, in: shape)
                .controlBorder(.solidGlass, in: shape, keepingDark: PlayscribeColor.vellum500)
        } else {
            content.glassEffect(interactive ? .regular.interactive() : .regular, in: shape)
        }
    }
}

extension View {
    func adaptiveGlass<S: InsettableShape>(in shape: S, interactive: Bool = false) -> some View {
        modifier(AdaptiveGlass(shape: shape, interactive: interactive))
    }

    /// One rule for anything over art (Iris, design/taste-fixes/over-art-materials.md), role 1: a control that floats over
    /// content (rail, Back, Share, the View menu, action discs, the play button) is Liquid Glass, solid ink with a 1 pt border
    /// under Reduce Transparency or Increase Contrast. The only way a control gets a material (MaterialLintTests).
    func floatingControl<S: InsettableShape>(in shape: S) -> some View {
        adaptiveGlass(in: shape, interactive: true)
    }

    /// Role 2: a label that sits on art (version chip, tile status circle, date pills, the cover's "1 of 3" pill) is ink950 at
    /// 75%, the hero scrim's ink: ember on it over pure white art is 5.2:1, and 75% is the floor (60% falls to 2.9:1). Solid ink
    /// under Reduce Transparency or Increase Contrast. Never glass: glass reads as tappable, and a label is not.
    func artLabel<S: Shape>(in shape: S) -> some View {
        modifier(ArtLabel(shape: shape))
    }
}

/// See `artLabel(in:)`.
struct ArtLabel<S: Shape>: ViewModifier {
    static var opacity: Double { 0.75 }
    var shape: S
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.qaSolid) private var qaSolid
    func body(content: Content) -> some View {
        let solid = reduceTransparency || contrast == .increased || qaSolid
        content.background(shape.fill(PlayscribeColor.ink950.opacity(solid ? 1 : Self.opacity)))
    }
}
