import SwiftUI

/// s-news-rich-02 (Iris's News and Updates design, 24 Dec): News reads like a magazine. The newest story leads, large, with its
/// game's name over a scrim on its picture; every other row has a picture at its leading side. Pictures come from the story's own
/// game (s-news-rich-01, never an outlet's) and are decorative: hidden from VoiceOver, no caption.
nonisolated enum NewsLead {
    /// An Official story within this long of the newest leads instead of it.
    static let officialWindow: TimeInterval = 24 * 3600

    /// The newest story, or the newest Official story when one is within 24 hours of the newest.
    static func pick(_ stories: [NewsItem]) -> NewsItem? {
        let day = { (s: NewsItem) in s.date ?? .distantPast }
        guard let newest = stories.max(by: { day($0) < day($1) }) else { return nil }
        if !newest.isReported { return newest }
        return stories.filter { !$0.isReported && day(newest).timeIntervalSince(day($0)) <= officialWindow }
            .max(by: { day($0) < day($1) }) ?? newest
    }

    /// The lead's picture band height: closed and open pages, Book pages, accessibility sizes (taller for the name's two lines).
    static func artHeight(book: Bool, accessibility: Bool) -> CGFloat { (book ? 120 : 150) + (accessibility ? 40 : 0) }
    /// A row's picture: beside the words at standard sizes, full width above them at accessibility sizes.
    static let rowPicture = CGSize(width: 80, height: 52)
    static let rowPictureAXHeight: CGFloat = 112
}

extension AppModel {
    /// The picture beside a story about `gameID`: its turn in the game's pool, over all of that game's stories (s-news-rich-01).
    func newsPicture(_ gameID: String?, story: NewsItem) -> NewsPictures.Picture {
        guard let gameID else { return .coverBlur }
        let feed = game(gameID)?.igdbID.flatMap { GameInfoStore.shared.basics[$0]?.stills }
        let pool = NewsPictures.pool(gallery(gameID), feed: feed)
        var stories = NewsStore.shared.items[gameID] ?? []
        if !stories.contains(where: { $0.id == story.id }) { stories.append(story) }
        return NewsPictures.assign(stories, pool: pool)[story.id] ?? .coverBlur
    }
}

/// One pool picture, filling the frame the caller sets. The cover on blur is the cover over a blurred, darkened copy of itself.
struct NewsPictureView: View {
    var gameID: String?
    var picture: NewsPictures.Picture
    @Environment(AppModel.self) private var model

    var body: some View {
        let game = gameID.flatMap { model.game($0) }
        GeometryReader { geo in
            ZStack {
                LinearGradient(colors: (game?.tones ?? ["#1b1d24", "#0b0d12"]).map(Color.init(hex:)), startPoint: .topLeading, endPoint: .bottomTrailing)
                switch picture {
                case .still(let s):
                    if let a = s.asset { Image(a).resizable().scaledToFill() }
                    else if let u = s.url { CachedCoverImage(url: u, maxPixel: 640) }
                case .videoFrame(let u):
                    // The 4:3 image letterboxes a 16:9 frame: size it so the 16:9 part covers the frame, then clip the bars off.
                    let w = max(geo.size.width, geo.size.height * 16 / 9)
                    CachedCoverImage(url: u, maxPixel: 640)
                        .frame(width: w, height: w * 3 / 4)
                        .frame(width: w, height: w * 9 / 16)
                        .clipped()
                case .coverBlur:
                    if let game {
                        CoverView(game: game, cornerRadius: 0, maxPixel: 480).scaledToFill()
                            .frame(width: geo.size.width, height: geo.size.height)
                            .blur(radius: 18).brightness(-0.25).clipped()
                        CoverView(game: game, cornerRadius: 4, maxPixel: 480).padding(.vertical, 6)
                    }
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
        }
        .accessibilityHidden(true)
    }
}

/// The lead story: its picture full width with the game's name on a flat scrim at its foot (as #1084: hero ground at 55%, held under
/// the words, then faded), then the headline, date and tag. One target that opens the story; view only on the Tabletop stage (G-4).
struct NewsLeadCard: View {
    var gameID: String
    var item: NewsItem
    var touchable: Bool
    var book = false
    /// The Tabletop stage (Iris 25 Dec): the picture and the game's name only, so the card ends above the fold; the panel below
    /// carries the whole card.
    var compact = false
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let name = model.gameDisplayName(gameID)
        let card = VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .bottomLeading) {
                NewsPictureView(gameID: gameID, picture: model.newsPicture(gameID, story: item))
                VStack(alignment: .leading, spacing: 0) {
                    LinearGradient(colors: [.clear, PlayscribeColor.heroGround.opacity(WorldReel.scrim)], startPoint: .top, endPoint: .bottom)
                        .frame(height: 24)
                    WholeWordText(text: name, font: PlayscribeFont.headline, lines: 2, color: PlayscribeColor.onDarkText)
                        .padding(.horizontal, 14).padding(.bottom, 10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(PlayscribeColor.heroGround.opacity(WorldReel.scrim))
                }
            }
            .frame(height: NewsLead.artHeight(book: book, accessibility: typeSize.isAccessibilitySize))
            .clipped()
            if !compact {
                VStack(alignment: .leading, spacing: 6) {
                    // The lead is the one story we promise in full (Iris 25 Dec): no line limit, it wraps whole with date and tag below.
                    Text(item.title).font(PlayscribeFont.title3.weight(.semibold))
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 8) { meta }
                        VStack(alignment: .leading, spacing: 4) { meta }
                    }
                    .font(PlayscribeFont.caption).foregroundStyle(PlayscribeRole.textSecondary)
                }
                .padding(14)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(PlayscribeRole.chipFill.opacity(0.5))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .contentShape(Rectangle())
        Group {
            if touchable {
                Button { openURL(item.url) } label: { card }
                    .buttonStyle(.plain)
                    .tappableFrame()
                    .accessibilityAddTraits(.isLink)
                    .accessibilityHint("Opens in your browser")
            } else {
                card
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name), \(item.title), \(item.tagText)")
        .accessibilityIdentifier("newsLead")
    }

    @ViewBuilder private var meta: some View {
        if let d = item.date { Text(d.shortDay) }
        Tag(text: item.tagText)
    }
}

/// A row's picture at its leading side, or full width above the words at accessibility sizes.
struct NewsRowPicture: View {
    var gameID: String?
    var item: NewsItem
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let pic = NewsPictureView(gameID: gameID, picture: model.newsPicture(gameID, story: item))
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        if typeSize.isAccessibilitySize {
            pic.frame(maxWidth: .infinity).frame(height: NewsLead.rowPictureAXHeight)
        } else {
            pic.frame(width: NewsLead.rowPicture.width, height: NewsLead.rowPicture.height)
        }
    }
}
