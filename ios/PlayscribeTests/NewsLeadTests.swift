import Foundation
import Testing
@testable import Playscribe

/// s-news-rich-02 (Iris, 24 Dec): the newest story leads, unless an Official one is within 24 hours of it.
@Suite struct NewsLeadTests {
    let now = Date(timeIntervalSince1970: 1_798_070_400)
    func s(_ hoursAgo: Double, _ tag: String, _ id: String) -> NewsItem {
        NewsItem(title: id, date: now.addingTimeInterval(-hoursAgo * 3600), url: URL(string: "https://example.com/\(id)")!, verification: tag)
    }

    @Test func newestLeads() {
        #expect(NewsLead.pick([s(5, "official", "a"), s(1, "official", "b")])?.title == "b")
    }

    @Test func officialWithinADayLeadsOverNewerPress() {
        #expect(NewsLead.pick([s(1, "reported", "press"), s(20, "official", "studio")])?.title == "studio")
    }

    @Test func officialOlderThanADayDoesNotLead() {
        #expect(NewsLead.pick([s(1, "reported", "press"), s(30, "official", "studio")])?.title == "press")
    }

    @Test func emptyHasNoLead() {
        #expect(NewsLead.pick([]) == nil)
    }

    @Test @MainActor func splitTakesTheLeadOutOfTheRows() {
        let list = [("g1", s(1, "reported", "press")), ("g2", s(3, "official", "studio")), ("g1", s(40, "official", "old"))]
        let parts = NewsView.split(list.map { (game: $0.0, item: $0.1) })
        #expect(parts.lead?.item.title == "studio")
        #expect(parts.rows.map(\.item.title) == ["press", "old"])
    }
}
