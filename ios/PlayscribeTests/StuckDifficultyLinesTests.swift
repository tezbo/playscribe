import Testing
import Foundation
@testable import Playscribe

/// s-082 (Nadia, Iris, 1 Jan 2027): for a stuck break, the studio's own lines that mention difficulty or a story mode lead "What these
/// updates bring", word for word, and no line shows twice on the page. The sentences are real ones from the feed of 31 December.
struct StuckDifficultyLinesTests {
    private static func at(_ s: String) -> Date { ISO8601DateFormatter().date(from: s + "T00:00:00Z") ?? .distantPast }
    private static let now = at("2026-12-24")
    private static let storyMode = "Update to the Story mode: Pick between the Forgiving game difficulty (previously called Story) and a new Story mode with additional combat assist."
    private static let overall = "Overall difficulty has been rebalanced."
    private static let abilities = "Adjusted how often enemies use their abilities during combat"

    private static func item(_ text: String, _ category: String? = nil, spoiler: Bool? = nil) -> NoteItem {
        var i = NoteItem(text: text, spoiler: spoiler)
        i.category = category
        return i
    }

    private static func rel(_ id: String, _ day: String, _ items: [NoteItem], headline: String? = nil, keys: [String] = []) -> Release {
        Release(id: id, gameID: "g", displayName: id, kind: .patch, kindBasis: .studio, announcedAt: at(day),
                notes: [NoteSection(title: "Changes", items: items)], sourceIDs: [],
                platforms: [PlatformRelease(platform: .ps5, status: .live, verification: .official)],
                headline: headline, summary: nil, keyChanges: keys)
    }

    private static func summary(_ rs: [Release]) -> ComebackSummary { ComebackSummary(releases: rs, since: at("2026-01-01"), now: now) }

    @Test func theyLeadUnchangedNewThenBalanceThenTheRestTwoAtMost() {
        let r = Self.rel("Update 1.1", "2026-10-22", [
            Self.item(Self.overall, "other"),
            Self.item("The difficulty of Elite tier dungeons has been decreased.", "balance"),
            Self.item(Self.storyMode, "new"),
        ], keys: ["Animal petting", "Added controller deadzone settings in Options"])
        let s = Self.summary([r])
        // The balance line already shows in the Balance group above, so the next one is used.
        #expect(s.brings(lead: .balance).first?.changes == [Self.storyMode, Self.overall, "Animal petting"])
        #expect(s.brings(lead: .new).first?.changes == ["Animal petting", "Added controller deadzone settings in Options"], "every other break is as it was")
    }

    @Test func aFixASpoilerAPCLineAndALongLineNeverLead() {
        let long = "You can access NG+ from the main menu. After choosing your base save and difficulty option, it will start from the beginning of the game. "
            + String(repeating: "All the perks and inventory from your original save will become available. ", count: 2)
        #expect(long.count > ComebackSummary.longestLead)
        var pc = Self.item("Added a new difficulty slider for Atlan Perfect Dodge Window", "new")
        pc.pcOnly = true
        #expect(pc.isPCOnly)
        let r = Self.rel("Update 1.2", "2026-11-17", [
            Self.item("Fixed issues that caused significant difficulty spikes during the quest.", "fixed"),
            Self.item("Fixed a typo in the difficulty menu of the game.", "new"),
            Self.item("Added a harder difficulty for the last boss of the story.", "new", spoiler: true),
            pc, Self.item(long, "new"),
        ], keys: ["Animal petting"])
        let s = Self.summary([r])
        #expect(s.difficultyLines.isEmpty)
        #expect(s.brings(lead: .balance).first?.changes == ["Animal petting"])
    }

    /// Real lines that mention the word and say nothing about how hard the game is to play, then real ones that do.
    @Test(arguments: [
        ("Does Disciples: Domination feature different difficulty levels?", false),
        ("Matriarch - charted by Loosiano (difficulty 45)", false),
        ("Difficulty Markers will now be applied properly during the Fall Before Dusk quest.", false),
        ("The Mission Failed screen now displays the correct number of difficulty skulls.", false),
        ("The higher the difficulty, the more Trial EXP you will earn upon clearing the corresponding room.", false),
        ("We will keep working on difficulty, especially for solo play.", false),
        ("Adjusted fishing difficulty for fishing spots in Sunreach and the World Tree area", false),
        ("overall game balance where the difficulty felt uneven.", false),
        ("Explosives now deal increased self damage within these difficulties", false),
        ("7. AI Gameplay Improvements (Story Mode and Rookie Mode)", false),
        // Quinn on #1220: five lines that read wrong at the top of a stuck page.
        ("Keep in mind that these changes apply to the default difficulty. You can still use Custom Difficulty Mode to make combat easier or more challenging to suit your playstyle.", false),
        ("You can now create RemiXD difficulty charts and add your own crazy high difficulty ratings.", false),
        ("A shortcut to Story Mode will be added.", false),
        ("Made changes so that completing the following elements in Enlightened One's Journey and higher difficulty modes will automatically mark those elements as completed in lower difficulty modes as well.", false),
        ("Difficulty Rebalance", false),
        ("Added a new Custom Difficulty option to enable or disable the electricity system.", true),
        ("7. Monster Stronghold Scaling: We've split the original Level 5 Strongholds into Level 5 and Level 8 for a smoother difficulty curve.", true),
        ("New Nightmare difficulty level", true),
        ("Added Story Mode as an option when starting a new game, as well as a preset in Assist Mode.", true),
        ("Difficulty pass with fewer markers and civilians on higher difficulties.", true),
        ("Bot combat is now easier and less frustrating on default difficulty.", true),
        ("Overall difficulty has been rebalanced.", true),
    ])
    func onlyALineAboutHowHardTheGameIsLeads(_ text: String, _ leads: Bool) {
        #expect((ComebackSummary.difficultyRank(Self.item(text, "new"), text: text) != nil) == leads, "\(text)")
    }

    @Test func anOlderUpdateWithOneTakesTheThirdPlaceOnlyWhenNoneOfTheThreeHasOne() {
        func plain(_ n: Int) -> Release { Self.rel("U\(n)", "2026-12-0\(n)", [], headline: "Headline \(n)") }
        func withLine(_ id: String, _ day: String) -> Release { Self.rel(id, day, [Self.item(Self.storyMode, "new")]) }
        let older = [withLine("Newer", "2026-10-22"), withLine("Oldest", "2026-09-22")]
        #expect(Self.summary([plain(5), plain(4), plain(3)] + older).brings(lead: .balance).map(\.title) == ["U5", "U4", "Newer"])
        #expect(Self.summary([plain(5), plain(4), plain(3)] + older).brings(lead: .new).map(\.title) == ["U5", "U4", "U3"])
        #expect(Self.summary([withLine("U6", "2026-12-06"), plain(4), plain(3)] + older).brings(lead: .balance).map(\.title) == ["U6", "U4", "U3"])
        #expect(Self.summary([plain(5), plain(4), plain(3)]).brings(lead: .balance) == Self.summary([plain(5), plain(4), plain(3)]).brings(lead: .new),
                "a game with no such line reads as it did")
    }

    @Test func noLineShowsTwice() {
        let rs = [
            Self.rel("Update 1.2", "2026-11-17", [Self.item(Self.abilities + ".", "balance")], headline: "New Game+", keys: [Self.abilities]),
            Self.rel("Update 1.1", "2026-10-22", [Self.item("Animal petting for every cat", "new"), Self.item(Self.storyMode, "new")]),
        ]
        let s = Self.summary(rs)
        let brings = s.brings(lead: .balance), groups = s.groups(lead: .balance)
        #expect(brings.first?.headline == "New Game+" && brings.first?.changes.isEmpty == true, "its only line is in the Balance group above: its name and headline stay")
        let all = brings.flatMap(\.changes) + groups.flatMap { $0.lines.map(\.text) }
        #expect(Set(all.map(ComebackSummary.lineKey)).count == all.count, "a line shows twice: \(all)")
        let new = groups.first { $0.heading == "New since your break" }
        #expect(new?.countLine == "Lists 2 new changes" && new?.lines.count == 1 && new?.more == 1, "the count still counts the line shown above")
    }

    /// Iris on #1229, the same for a stuck break: a New group with no line left to list isn't shown.
    @Test func aNewGroupWithNothingLeftIsNotShown() {
        let s = Self.summary([Self.rel("Update 1.1", "2026-10-22", [Self.item(Self.storyMode, "new")])])
        #expect(s.brings(lead: .balance).first?.changes == [Self.storyMode])
        #expect(s.groups(lead: .balance).isEmpty)
        #expect(s.groups(lead: .new).first?.lines.count == 1, "any other break is as it was")
        let both = Self.summary([Self.rel("Update 1.1", "2026-10-22", [Self.item(Self.storyMode, "new"), Self.item(Self.abilities, "balance")])])
        #expect(both.groups(lead: .balance).map(\.heading) == ["Balance since your break"])
    }

    /// Dawnwalker 1.1's bundled key change says the studio's line in other words; one about difficulty that is in the notes may stay.
    @Test func aKeyChangeThatSaysTheSameInOtherWordsIsLeftOut() {
        let bundled = "New Story mode with extra combat assist; the old Story setting is now Forgiving"
        let r = Self.rel("Update 1.1", "2026-10-22", [Self.item(Self.storyMode, "new"), Self.item(Self.overall, "other"), Self.item("New Nightmare difficulty level", "other")],
                         keys: [bundled, "New Nightmare difficulty level", "Animal petting"])
        #expect(Self.summary([r]).brings(lead: .balance).first?.changes == [Self.storyMode, Self.overall, "New Nightmare difficulty level"])
        #expect(Self.summary([r]).brings(lead: .new).first?.changes.first == bundled, "any other break is as it was")
        let plain = Self.rel("Update 1.0", "2026-10-22", [Self.item("Animal petting for every cat", "new")], keys: [bundled])
        #expect(Self.summary([plain]).brings(lead: .balance).first?.changes == [bundled], "with no line of the studio's own, it stays")
    }

    /// The feed shortens a long key change with "…": it is still the same line.
    @Test func aShortenedKeyChangeIsTheSameLine() {
        let r = Self.rel("Update 1.1", "2026-10-22", [Self.item(Self.storyMode, "new")], keys: [String(Self.storyMode.prefix(120)) + "…", "Animal petting"])
        #expect(Self.summary([r]).brings(lead: .balance).first?.changes == [Self.storyMode, "Animal petting"])
    }
}
