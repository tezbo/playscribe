import Testing
import Foundation
@testable import Playscribe

/// copy-alerts-offer-and-about-wording and copy-alerts-promise-vs-14-hours-setting (Jun's beta 4, Aiko 14 and 15, Takashi 5; Iris).
struct AlertsOfferWordingTests {
    @Test("The alerts offer says the two alerts it sends, with no 'first' and no slang")
    func offerWords() {
        #expect(AlertsOfferCopy.headline == "Know when your games update on PS5")
        #expect(AlertsOfferCopy.body == "One alert when a PS5 update is out, and another when its patch notes are added.")
        #expect(!AlertsOfferCopy.headline.lowercased().contains("first"))
    }

    @Test("The hourly card says what it gains before the privacy line; the Settings caption is unchanged")
    func keepCurrentCard() {
        #expect(KeepCurrentCopy.cardTitle == "Check your games every hour?")
        #expect(KeepCurrentCopy.cardGain == "When this is off, a new update can take up to 14 hours to show up here.")
        #expect(KeepCurrentCopy.cardVoiceOver.hasPrefix("Check your games every hour? When this is off"))
        #expect(KeepCurrentCopy.settingsCaption.hasPrefix("Sends the games you follow, and a random code"), "approved privacy words stay")
    }

    @Test("bug-269: no hourly-check line claims 'only' or 'nothing is sent', which alerts make false")
    func keepCurrentClaimsHoldWithAlertsOn() {
        let lines = [KeepCurrentCopy.cardIntro, KeepCurrentCopy.cardVoiceOver, KeepCurrentCopy.neverBody, KeepCurrentCopy.connectionBody,
                     KeepCurrentCopy.keptBody, KeepCurrentCopy.turnOnVoiceOver, KeepCurrentCopy.notNowVoiceOver, KeepCurrentCopy.settingsCaption,
                     KeepCurrentCopy.settingsHint, KeepCurrentCopy.settingsOnVoiceOver, KeepCurrentCopy.shortLine]
        for line in lines {
            let words = line.lowercased()
            for claim in ["only these", "only the games", "nothing is sent", "nothing else", "sends nothing"] {
                #expect(!words.contains(claim), "\(claim): \(line)")
            }
        }
        #expect(KeepCurrentCopy.settingsCaption.split(separator: " ").count <= 45, "five lines at the largest text")
    }

    @Test("About drops 'upcoming' from its first sentence only, with the article fixed")
    func aboutUpcoming() {
        #expect(CatalogGame.withoutUpcoming("Silver Palace is an upcoming open-world RPG. It is upcoming in spirit.")
                == "Silver Palace is an open-world RPG. It is upcoming in spirit.")
        #expect(CatalogGame.withoutUpcoming("An upcoming racing game. More.") == "A racing game. More.")
        #expect(CatalogGame.withoutUpcoming("The upcoming sequel to Hades.") == "The sequel to Hades.")
        #expect(CatalogGame.withoutUpcoming("Upcoming action game from a small studio.") == "Action game from a small studio.")
        #expect(CatalogGame.withoutUpcoming("A roguelike about upcoming storms") == "A roguelike about storms")
        #expect(CatalogGame.withoutUpcoming("A roguelike. Nothing upcoming here.") == "A roguelike. Nothing upcoming here.")
    }

    @Test("Only a game that is out loses the word")
    func onlyWhenOut() {
        var g = CatalogGame(id: "x", name: "Silver Palace", platforms: [.ps5], coverage: .none)
        let text = "Silver Palace is an upcoming open-world RPG."
        #expect(g.aboutText(text) == text, "no release date: kept")
        g.releaseDate = "2026-12-14"; g.releasePrecision = .day
        let now = ISO8601DateFormatter().date(from: "2026-12-16T00:00:00Z")!
        #expect(g.aboutText(text, now: now) == "Silver Palace is an open-world RPG.")
        let before = ISO8601DateFormatter().date(from: "2026-12-01T00:00:00Z")!
        #expect(g.aboutText(text, now: before) == text, "not out yet: kept")
    }
}
