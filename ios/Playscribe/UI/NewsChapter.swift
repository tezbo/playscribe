import OSLog
import SwiftUI

/// Official news headlines per game (0.5.0 item 17, PR 1): title, date, "Official", opens in the
/// default browser. Headlines only; no source names, no article text.
nonisolated struct NewsItem: Codable, Hashable, Identifiable {
    var title: String
    var date: Date?
    var url: URL
    /// "official" (the studio's own post) or "reported" (a press headline). The tag says which; there is no source name.
    var verification: String?
    var id: String { url.absoluteString }
    var isReported: Bool { verification == "reported" }
    var tagText: String { isReported ? "Reported" : "Official" }
}

@MainActor @Observable
final class NewsStore {
    static let shared = NewsStore()
    private(set) var items: [String: [NewsItem]] = [:]
    private(set) var failed: Set<String> = []
    private(set) var loaded: Set<String> = []
    /// Each game's newest story date from the feed (s-news-quiet-01).
    private(set) var newestAt: [String: Date] = [:]
    /// Each game's series stories from the feed (s-news-quiet-03).
    private(set) var series: [String: NewsSeries] = [:]
    /// QA (route `news-quiet/<game>[/none]`): games whose stories were set by the route; no download replaces them.
    @ObservationIgnored private var qaFixed: Set<String> = []
    func qaSet(_ gameID: String, items list: [NewsItem], newestAt date: Date?, series block: NewsSeries? = nil) {
        qaFixed.insert(gameID); items[gameID] = list; newestAt[gameID] = date; series[gameID] = block; failed.remove(gameID); loaded.insert(gameID)
    }
    @ObservationIgnored private var index: FeedClient.Index?
    nonisolated static let log = Logger(subsystem: "co.codeconnectors.playscribe", category: "news")

    private struct File: Decodable {
        var items: [NewsItem]
        /// The newest story's date (#1079), for the quiet line; absent when there are no stories.
        var newestAt: Date?
        var series: NewsSeries?
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            newestAt = try? c.decodeIfPresent(Date.self, forKey: .newestAt)
            series = try? c.decodeIfPresent(NewsSeries.self, forKey: .series)
            // One malformed item never costs the list.
            var list = try c.nestedUnkeyedContainer(forKey: .items)
            var out: [NewsItem] = []
            while !list.isAtEnd { if let i = try? list.decode(NewsItem.self) { out.append(i) } else { _ = try? list.decode(Skip.self) } }
            items = out
        }
        enum CodingKeys: String, CodingKey { case items, newestAt, series }
        struct Skip: Decodable {}
    }

    private static func cacheURL(_ id: String) -> URL { URL.cachesDirectory.appending(path: "news-\(id).json") }

    /// QA (route `news-error/<game>`): every load fails, so the "Couldn’t load news" line shows whatever the network does.
    var qaAlwaysFail = false

    /// Why a load failed. Only a device with no connection is told to check it (bug-192).
    enum Failure: Equatable { case offline, other }
    private(set) var failures: [String: Failure] = [:]
    func failure(_ gameID: String) -> Failure? { failures[gameID] }
    /// One download per game and one for the index, shared by every caller and never cancelled with a view.
    @ObservationIgnored private var inFlight: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var indexTask: Task<FeedClient.Index?, Never>?

    /// bug-192: a view's `.task` is cancelled when the view leaves (the section bar switching away, the page scrolling News out of a
    /// lazy stack). The download ran inside it, so leaving mid-download threw `cancelled` and the game was marked failed for good:
    /// "Couldn’t load news. Check your connection" on a working connection, on every game whose News was opened and left before
    /// the 2.5 MB index arrived. Now the download is its own task, which the view only waits on, and a cancellation is never a failure.
    static func failure(for error: Error) -> Failure? {
        if error is CancellationError { return nil }
        guard let u = error as? URLError else { return .other }
        switch u.code {
        case .cancelled: return nil
        case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed, .internationalRoamingOff, .cannotFindHost,
             .cannotConnectToHost, .dnsLookupFailed, .timedOut: return .offline
        default: return .other
        }
    }

    func load(gameID: String, igdbID: Int?) async {
        if qaAlwaysFail { failed.insert(gameID); failures[gameID] = .offline; loaded.insert(gameID); return }
        if qaFixed.contains(gameID) { return }
        if let running = inFlight[gameID] { await running.value; return }
        failed.remove(gameID); failures[gameID] = nil
        let t = Task { await run(gameID: gameID, igdbID: igdbID) }
        inFlight[gameID] = t
        await t.value
    }

    private func fetchIndex() async throws -> FeedClient.Index {
        if let index { return index }
        if indexTask == nil {
            indexError = nil
            indexTask = Task {
                do { return try await FeedClient.fetch("index.json", as: FeedClient.Index.self).0 }
                catch { Self.log.error("news: index failed: \(String(describing: error), privacy: .public)"); self.indexError = error; return nil }
            }
        }
        let got = await indexTask?.value
        indexTask = nil
        guard let got else { throw indexError ?? URLError(.unknown) }
        index = got
        return got
    }
    @ObservationIgnored private var indexError: Error?

    private func run(gameID: String, igdbID: Int?) async {
        defer { inFlight[gameID] = nil; loaded.insert(gameID) }
        if items[gameID] == nil, let raw = try? Data(contentsOf: Self.cacheURL(gameID)),
           let f = try? JSONCoding.decoder.decode(File.self, from: raw) { items[gameID] = f.items; newestAt[gameID] = f.newestAt; series[gameID] = f.series }
        let idx: FeedClient.Index
        do { idx = try await fetchIndex() } catch { record(gameID, error); return }
        guard let entry = idx.games.first(where: { $0.id == gameID }) ?? idx.games.first(where: { igdbID != nil && $0.igdbId == igdbID }) else {
            items[gameID] = items[gameID] ?? []
            clear(gameID)
            return
        }
        do {
            let (file, raw) = try await FeedClient.fetch("news/\(entry.id).json", as: File.self)
            try? raw.write(to: Self.cacheURL(gameID), options: .atomic)
            items[gameID] = file.items
            newestAt[gameID] = file.newestAt
            series[gameID] = file.series
            clear(gameID)
            Self.log.notice("news: \(gameID, privacy: .public) as \(entry.id, privacy: .public): \(file.items.count) items")
        } catch {
            Self.log.error("news: \(gameID, privacy: .public) as \(entry.id, privacy: .public) failed: \(String(describing: error), privacy: .public)")
            record(gameID, error)
        }
    }

    private func clear(_ gameID: String) { failed.remove(gameID); failures[gameID] = nil }

    /// Cached headlines stay on screen; a failure shows only when there is nothing to show.
    private func record(_ gameID: String, _ error: Error) {
        guard let kind = Self.failure(for: error) else { return }
        if items[gameID] == nil { failed.insert(gameID); failures[gameID] = kind } else { clear(gameID) }
    }

    /// The line a failed News load shows: it blames the connection only when the device has none (bug-192).
    static func failureText(_ kind: Failure?) -> String {
        kind == .offline ? "Couldn’t load news. Check your connection and try again." : "Couldn’t load news. Try again in a moment."
    }
}

extension View {
    /// Reports the frame to the fold audit only where the control can be touched. In Tabletop every chapter but
    /// What's new sits on the standing half, which is view only (G-4, TT-1): nothing there is tappable.
    @ViewBuilder func tappableFrame(when touchable: Bool) -> some View {
        if touchable { tappableFrame() } else { self }
    }
}

/// A one-line failure with its Retry. At accessibility sizes the text takes the whole width and Retry goes under it: side by side,
/// the Retry button's own width squeezed the text until it broke inside a word ("connectio / n", Book AX5, Quinn on #724).
struct RetryLine: View {
    var text: String
    var touchable = true
    var retry: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let ax = typeSize.isAccessibilitySize
        let layout = ax ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout())
        layout {
            Text(text).font(PlayscribeFont.subheadline).foregroundStyle(PlayscribeRole.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            if !ax { Spacer(minLength: 0) }
            Button(action: retry) { Text("Retry").frame(minWidth: 44, minHeight: 44, alignment: .leading).contentShape(Rectangle()) }
                .font(PlayscribeFont.subheadline.weight(.semibold)).foregroundStyle(PlayscribeRole.action)
                .tappableFrame(when: touchable)
                .accessibilityHidden(!touchable)  // Tabletop's standing half is view only
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension NewsStore {
    /// The game's quiet state once its news is known; `.normal` while loading or failed with nothing cached.
    func quiet(_ gameID: String) -> NewsQuiet.State {
        guard loaded.contains(gameID) || items[gameID] != nil, !failed.contains(gameID) || items[gameID] != nil else { return .normal }
        return NewsQuiet.state(items: items[gameID] ?? [], newestAt: newestAt[gameID])
    }
}

/// The quiet or never-covered line (s-news-quiet-01): one element, first in order; whole words, the date never split.
struct NewsQuietLine: View {
    var gameID: String
    var padded: Bool
    @Environment(AppModel.self) private var model
    private var store: NewsStore { .shared }

    var body: some View {
        if store.loaded.contains(gameID) || store.items[gameID] != nil,
           let line = NewsQuiet.line(store.quiet(gameID), game: model.gameDisplayName(gameID)) {
            VStack(alignment: .leading, spacing: 4) {
                Text(line).font(PlayscribeFont.headline).foregroundStyle(PlayscribeRole.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(NewsQuiet.looksLine).font(PlayscribeFont.subheadline).foregroundStyle(PlayscribeRole.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, padded ? 20 : 4)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("newsQuietLine")
        }
    }
}

/// Tabletop's lower panel: the whole News section, first in its scroll under the section bar (bug-220; the quiet line first,
/// Iris on #1102). The stage above the fold is view only and cannot scroll, so it keeps only the newest story; here every story,
/// the series block and Older stories can be reached, and opened, at any text size.
struct NewsPanelRows: View {
    @Environment(AppModel.self) private var model
    var gameID: String

    var body: some View {
        if model.section(gameID) == .news { NewsChapter(gameID: gameID, placement: .panel) }
    }
}

struct NewsChapter: View {
    var gameID: String
    @Environment(AppModel.self) private var model
    @Environment(\.duo) private var duo
    @Environment(\.openURL) private var openURL
    @Environment(\.dynamicTypeSize) private var typeSize
    private var store: NewsStore { .shared }
    @State private var seriesExpanded = false
    /// bug-220: where this copy of News sits. In Tabletop the stage can't scroll, so stories past the fold were lost: the stage
    /// keeps only the newest story, view only, and the lower panel (`.panel`) carries the whole section, which can be touched.
    var placement: Placement = .page

    enum Placement { case page, panel }

    private var quiet: NewsQuiet.State { store.quiet(gameID) }
    /// The Tabletop stage: view only, the newest story alone (the panel below has the rest).
    private var onStage: Bool { duo.pose == .tabletop && placement == .page }

    var body: some View {
        let list = store.items[gameID] ?? []
        VStack(alignment: .leading, spacing: 12) {
            if onStage {
                // Plain stage text, hidden from VoiceOver: the panel below reads every story once, where it can be tapped (Iris, bug-220).
                // s-news-rich-02: the compact lead card (picture and name, Iris 25 Dec) takes the stage spot while News is not quiet, else the newest story.
                let shown = Array(list.prefix(NewsQuiet.cap(quiet)))
                if quiet == .normal, let lead = NewsLead.pick(shown) {
                    NewsLeadCard(gameID: gameID, item: lead, touchable: false, compact: true).accessibilityHidden(true)
                } else if let first = list.first {
                    storyRow(first, game: nil, pictureGame: gameID).accessibilityHidden(true)
                }
            } else {
                full(list)
            }
        }
        .task(id: gameID) { await store.load(gameID: gameID, igdbID: model.game(gameID)?.igdbID) }
        // The pictures use the game's feed stills (s-news-rich-01). Opened straight on News (a route, an alert) nothing else had
        // loaded its info shard, so the stills never came (newsleadhold run 51841976265: the next visit matched the first).
        .task(id: gameID) { if let id = model.game(gameID)?.igdbID { await GameInfoStore.shared.load(igdbID: id) } }
        .onChange(of: gameID) { seriesExpanded = false }
    }

    @ViewBuilder private func full(_ list: [NewsItem]) -> some View {
            if list.isEmpty {
                if store.failed.contains(gameID) {
                    RetryLine(text: NewsStore.failureText(store.failure(gameID)), touchable: true) {
                        Task { await store.load(gameID: gameID, igdbID: model.game(gameID)?.igdbID) }
                    }
                } else if !store.loaded.contains(gameID) {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("Loading news").font(PlayscribeFont.subheadline).foregroundStyle(PlayscribeRole.textSecondary)
                    }
                    .frame(minHeight: 44)
                    .accessibilityElement(children: .combine)
                }
            }
            if store.loaded.contains(gameID) || !list.isEmpty, NewsQuiet.line(quiet, game: model.gameDisplayName(gameID)) != nil {
                NewsQuietLine(gameID: gameID, padded: list.isEmpty && placement == .page)
                if let block = store.series[gameID], NewsQuiet.showsSeries(quiet, series: block) {
                    seriesBlock(block)
                }
                if case .quiet = quiet {
                    SectionHeader(title: NewsQuiet.olderHeading).padding(.top, 12).accessibilityIdentifier("newsOlderHeading")
                }
            }
            // s-news-rich-02: the same lead as the News tab while News is not quiet; the quiet design stays as it is.
            let shown = Array(list.prefix(NewsQuiet.cap(quiet)))
            let lead = quiet == .normal ? NewsLead.pick(shown) : nil
            if let lead { NewsLeadCard(gameID: gameID, item: lead, touchable: true, book: duo.pose == .book) }
            ForEach(shown.filter { $0.id != lead?.id }) { item in storyRow(item, game: nil, pictureGame: gameID) }
    }

    /// "From the <Series> series" (s-news-quiet-03): 5 rows, each leading with the game it is about, then "Show all n".
    /// In Tabletop the block is in the lower panel (bug-220), where Show all can be touched.
    @ViewBuilder private func seriesBlock(_ block: NewsSeries) -> some View {
        let shown = NewsQuiet.seriesRows(block, expanded: seriesExpanded)
        SectionHeader(title: NewsQuiet.seriesHeading(block.name)).padding(.top, 12).accessibilityIdentifier("newsSeriesHeading")
        ForEach(shown.rows) { row in
            let name = row.gameId.map { model.gameDisplayName($0) }.flatMap { $0.isEmpty ? nil : $0 } ?? row.gameName
            storyRow(row.story, game: name, pictureGame: row.gameId)
        }
        if let n = shown.more {
            Button(NewsQuiet.showAll(n)) { seriesExpanded = true }
                .font(PlayscribeFont.subheadline.weight(.semibold))
                .hitTarget()
                .tappableFrame()
                .accessibilityLabel(NewsQuiet.showAllSpoken(n))
                .accessibilityIdentifier("newsSeriesShowAll")
        }
    }

    /// One story: its game's picture (s-news-rich-01/02), its game first when it is another game's (the series block), the
    /// headline, then date and tag. The picture sits at the leading side, or above the words at accessibility sizes.
    @ViewBuilder private func storyRow(_ item: NewsItem, game: String?, pictureGame: String?) -> some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
        let row = layout {
            NewsRowPicture(gameID: pictureGame, item: item)
            VStack(alignment: .leading, spacing: 4) {
                if let game {
                    WordFitText(text: game.gluingTrailingNumeral, font: PlayscribeFont.subheadline.weight(.semibold)).foregroundStyle(PlayscribeRole.textSecondary)
                }
                WordFitText(text: item.title, font: PlayscribeFont.headline).multilineTextAlignment(.leading)
                HStack(spacing: 8) {
                    if let d = item.date { DateText(d.shortDay) }
                    Tag(text: item.tagText)
                }
                .font(PlayscribeFont.caption).foregroundStyle(PlayscribeRole.textSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility3)   // as the lead card, so no row is larger than the lead (bug-285, Iris)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
        if onStage {
            // View only means no touch, never hidden from VoiceOver (Iris, 7 Nov): the headline is read as text, in order,
            // and is not a link here (no Button, no link trait, no hint), so there is no action to activate.
            row.accessibilityElement(children: .combine)
        } else {
            Button { openURL(item.url) } label: { row }
                .buttonStyle(.plain)
                .tappableFrame()
                .accessibilityAddTraits(.isLink)
                .accessibilityHint("Opens in your browser")
        }
    }
}

/// The News tab (Terry, 9 Nov): headlines about the games in the library, newest first, from the studios' own posts and the
/// press. One row per story, a cover and the game's name, "Official" or "Reported" (V-3: never an outlet name). No game takes
/// the page: each is capped, so a run of near-identical posts from one franchise cannot push every other game out.
struct NewsView: View {
    static let perGameCap = 3
    static let totalCap = 60
    @Environment(AppModel.self) private var model
    @Environment(\.railWidth) private var railWidth
    @Environment(\.duo) private var duo
    private var store: NewsStore { .shared }

    private var ids: [String] { model.data.collection.map(\.gameID) }

    /// Newest first across the library, at most `perGameCap` per game, the same story (same words) listed once per game.
    static func merge(_ perGame: [(game: String, items: [NewsItem])]) -> [(game: String, item: NewsItem)] {
        var out: [(game: String, item: NewsItem)] = []
        for (game, items) in perGame {
            var seen = Set<String>()
            for item in items.sorted(by: { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }) {
                let key = item.title.lowercased().filter { $0.isLetter || $0.isNumber }
                guard seen.insert(key).inserted else { continue }
                out.append((game, item))
                if seen.count >= perGameCap { break }
            }
        }
        return Array(out.sorted { ($0.item.date ?? .distantPast) > ($1.item.date ?? .distantPast) }.prefix(totalCap))
    }

    private var posts: [(game: String, item: NewsItem)] {
        Self.merge(ids.map { ($0, store.items[$0] ?? []) })
    }

    private var stillLoading: Bool { ids.contains { !store.loaded.contains($0) } }

    /// s-news-rich-02: the lead post (the newest, or an Official one within 24 h of it) and the rows after it.
    static func split(_ list: [(game: String, item: NewsItem)]) -> (lead: (game: String, item: NewsItem)?, rows: [(game: String, item: NewsItem)]) {
        guard let pick = NewsLead.pick(list.map(\.item)), let i = list.firstIndex(where: { $0.item.id == pick.id }) else { return (nil, list) }
        var rows = list; let lead = rows.remove(at: i)
        return (lead, rows)
    }

    var body: some View {
        let list = posts
        let parts = Self.split(list)
        let badgeExtra = duo.occlusions.filter { $0.minY < 190 && $0.maxY > 40 }
            .map { max(0, duo.size.width - $0.minX) }.max() ?? 0
        Group {
            if ids.isEmpty {
                ContentUnavailableView {
                    Label("No news for your games yet", systemImage: "newspaper")
                } actions: {
                    Button("Add a game") { model.nav.tab = .library }.buttonStyle(.borderedProminent).foregroundStyle(PlayscribeRole.onAction)
                }
            } else if list.isEmpty {
                // Never a blank page: loading, then the empty copy, or Retry when nothing could be fetched.
                VStack(spacing: 12) {
                    if stillLoading {
                        ProgressView()
                        Text("Loading news").font(PlayscribeFont.subheadline).foregroundStyle(PlayscribeRole.textSecondary)
                    } else if ids.contains(where: { store.failed.contains($0) }) {
                        Text(NewsStore.failureText(ids.lazy.compactMap { store.failure($0) }.first)).font(PlayscribeFont.subheadline).foregroundStyle(PlayscribeRole.textSecondary).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                        Button { Task { await load() } } label: { Text("Retry").frame(minWidth: 44, minHeight: 44).contentShape(Rectangle()) }
                            .font(PlayscribeFont.subheadline.weight(.semibold)).foregroundStyle(PlayscribeRole.action)
                            .tappableFrame(when: duo.pose != .tabletop)
                            .accessibilityHidden(duo.pose == .tabletop)
                    } else {
                        Text("No news yet").font(PlayscribeFont.headline)
                        Text("No headlines about your games yet.").font(PlayscribeFont.subheadline).foregroundStyle(PlayscribeRole.textSecondary).multilineTextAlignment(.center)
                    }
                }
                .padding(24)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityElement(children: .combine)
            } else if duo.pose == .book, let fold = duo.division {
                // TT-0: nothing across the fold. s-news-rich-02 (Iris): the lead on the left page, the rows on the right; each page
                // scrolls on its own.
                HStack(alignment: .top, spacing: 0) {
                    ScrollView {
                        if let lead = parts.lead {
                            NewsLeadCard(gameID: lead.game, item: lead.item, touchable: true, book: true)
                                .padding([.leading, .vertical], 16).padding(.trailing, DuoContext.hingeGap)
                        }
                    }
                    .frame(width: max(0, fold.minX))
                    Color.clear.frame(width: fold.width).accessibilityHidden(true)
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 12) {
                            ForEach(parts.rows, id: \.item.id) { post in NewsRow(gameID: post.game, item: post.item) }
                        }
                        .padding([.trailing, .vertical], 16).padding(.leading, DuoContext.hingeGap)
                    }
                    .frame(maxWidth: .infinity)
                }
                .clearsMessages()
                .frame(width: duo.size.width)
            } else {
                List {
                    // Tabletop: the lead also shows on the stage, view only (G-4); here it is the first row, so it can be opened.
                    if let lead = parts.lead {
                        if duo.pose == .tabletop {
                            NewsRow(gameID: lead.game, item: lead.item)
                        } else {
                            NewsLeadCard(gameID: lead.game, item: lead.item, touchable: true)
                                .listRowSeparator(.hidden)
                        }
                    }
                    ForEach(parts.rows, id: \.item.id) { post in NewsRow(gameID: post.game, item: post.item) }
                }
                // The list's own ground is the page's bg (Iris on #563: the system grouped grey met the cream stage at the fold).
                .scrollContentBackground(.hidden)
                .padding(.trailing, railWidth + (duo.pose == .tabletop ? 0 : badgeExtra))
                .clearsMessages()
                .refreshable { await load(force: true) }
            }
        }
        // Tabletop: the list lives on the flat half; the standing half only titles it (G-4, TT-0).
        .frame(maxHeight: duo.pose == .tabletop ? max(0, duo.size.height - (duo.division?.maxY ?? 0)) : .infinity)
        .frame(maxHeight: .infinity, alignment: .bottom)
        // The standing half is the stage: on the bg token like every other page, never the window's black (cream in light).
        .background(PlayscribeRole.bg.ignoresSafeArea())
        .overlay(alignment: .topLeading) {
            if duo.pose == .tabletop {
                // The standing half: the title, then the lead, view only (G-4, Iris's design).
                VStack(alignment: .leading, spacing: 12) {
                    Text("News").font(PlayscribeFont.largeTitle)
                    if let lead = parts.lead, let fold = duo.division {
                        // The whole card, or the picture and name alone when the headline does not fit above the fold: never a part of it
                        // (bug-287). The first row below the fold carries the headline.
                        ViewThatFits(in: .vertical) {
                            NewsLeadCard(gameID: lead.game, item: lead.item, touchable: false)
                            NewsLeadCard(gameID: lead.game, item: lead.item, touchable: false, compact: true)
                        }
                        .frame(maxHeight: max(0, fold.minY - 110), alignment: .top)
                        .clipped()
                    }
                }
                .padding(24)
                .padding(.trailing, railWidth)
                .allowsHitTesting(false)
            }
        }
        .navigationTitle("News")
        .task(id: ids) { await load() }
    }

    private func load(force: Bool = false) async {
        for id in ids.prefix(40) where force || !store.loaded.contains(id) || store.failed.contains(id) {
            await NewsStore.shared.load(gameID: id, igdbID: model.game(id)?.igdbID)
        }
    }
}

struct NewsRow: View {
    var gameID: String
    var item: NewsItem
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let g = model.game(gameID)
        let game = g?.name ?? ""
        Button { openURL(item.url) } label: {
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(alignment: .top, spacing: 16))
            layout {
                // s-news-rich-02: the story's picture from its game's own pool, decorative (the row reads as one element).
                NewsRowPicture(gameID: g == nil ? nil : gameID, item: item)
                VStack(alignment: .leading, spacing: 4) {
                    // Whole words then "…", never a cut word (G-8; Iris): 4 lines at accessibility sizes.
                    WholeWordText(text: item.title, font: PlayscribeFont.subheadline.weight(.semibold), lines: typeSize.isAccessibilitySize ? 4 : 3)
                    WordFitText(text: game.gluingTrailingNumeral, font: PlayscribeFont.caption).foregroundStyle(PlayscribeRole.textSecondary)
                    // Chips wrap, never drop, at accessibility sizes.
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 8) { meta }
                        VStack(alignment: .leading, spacing: 4) { meta }
                    }
                    .font(PlayscribeFont.caption).foregroundStyle(PlayscribeRole.textSecondary)
                }
                Spacer(minLength: 0)
            }
            .dynamicTypeSize(...DynamicTypeSize.accessibility3)   // as the lead card, so no row is larger than the lead (bug-285, Iris)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .tappableFrame()
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isLink)
        .accessibilityLabel("\(game), \(item.title), \(item.tagText), opens in browser")
    }

    @ViewBuilder private var meta: some View {
        if let d = item.date { DateText(d.shortDay) }
        Tag(text: item.tagText)
    }
}
