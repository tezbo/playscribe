import SwiftUI

/// s-081-page-turn-back-animation (Terry, 29 Dec: "a shelf mode and book mode ... with whole page swipe being the other one"). How a
/// page goes back, chosen in Settings (Iris's spec: design/motion/page-turn-back.md, "Setting"). Only choices built into this build are
/// offered; Page turn joins later (s-082-going-back-book) as one more case, chosen per push like these.
enum GoingBack: String, Codable, CaseIterable, Identifiable {
    case shelf, slide
    var id: String { rawValue }
    static let `default` = GoingBack.shelf

    var title: String {
        switch self {
        case .shelf: "Shelf"
        case .slide: "Slide"
        }
    }
    var detail: String {
        switch self {
        case .shelf: "The page shrinks back into its game on your shelf."
        case .slide: "The page slides away."
        }
    }

    /// The motion one push gets, from the setting and the page's rules: Shelf zooms only from a Library tile the player tapped (so a
    /// tile they can see), and never in Tabletop, where the zoom would scale the view-only stage too. Everything else slides, so
    /// nothing zooms from nowhere. Both keep bug-261's rule: the pages never re-lay out while they move.
    static func zooms(setting: GoingBack, pose: Pose, openedFromTile: Bool) -> Bool {
        setting == .shelf && pose != .tabletop && openedFromTile
    }
}

extension EnvironmentValues {
    /// The Library stack's namespace for the Shelf zoom: tiles are its sources, game pages its destinations.
    @Entry var shelfNamespace: Namespace.ID?
}

extension View {
    /// A Library tile: the place a Shelf page shrinks back into.
    @ViewBuilder func shelfSource(_ gameID: String, in namespace: Namespace.ID?) -> some View {
        if let namespace { matchedTransitionSource(id: gameID, in: namespace) } else { self }
    }

    /// A game page pushed in the Library stack: the zoom when this push gets it, else the stack's own slide.
    @ViewBuilder func shelfDestination(_ gameID: String, in namespace: Namespace.ID?, zooms: Bool) -> some View {
        if zooms, let namespace { navigationTransition(.zoom(sourceID: gameID, in: namespace)) } else { self }
    }
}

extension AppModel {
    /// The setting, default Shelf.
    var goingBack: GoingBack {
        get { data.goingBack ?? .default }
        set { data.goingBack = newValue == .default ? nil : newValue }
    }

    /// A Library tile's tap: the game opens with its tile as the place Shelf returns to. Any other way in (search, an alert, the deck,
    /// a link inside another game) goes through openGame alone, which forgets the tile, so that page slides.
    func openFromTile(_ gameID: String) {
        openGame(gameID)
        shelfTileGameID = gameID
        shelfTileOnScreen = true   // it was just tapped
    }

    /// Whether this game page's push gets the Shelf zoom now.
    func shelfZooms(_ gameID: String) -> Bool {
        let z = GoingBack.zooms(setting: goingBack, pose: livePose, openedFromTile: shelfTileGameID == gameID && shelfTileOnScreen)
        ShelfTrace.note("page \(gameID) zooms=\(z) setting=\(goingBack.rawValue) pose=\(livePose.rawValue) tile=\(shelfTileGameID ?? "-") onScreen=\(shelfTileOnScreen)")
        return z
    }
}

/// QA (INTERNAL, `-qaShelfTrace YES`), for the s-081 trial run: each tile visibility change and each zoom decision, appended to
/// Documents/qa-shelf.txt so a Duo scenario can print what a still can't show. Remove before the signs.
enum ShelfTrace {
    static func note(_ line: String) {
        #if INTERNAL
        guard UserDefaults.standard.bool(forKey: "qaShelfTrace"),
              let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
        let url = dir.appendingPathComponent("qa-shelf.txt")
        let text = "\(Date().timeIntervalSince1970) \(line)\n"
        if let h = try? FileHandle(forWritingTo: url) { h.seekToEndOfFile(); h.write(Data(text.utf8)); try? h.close() }
        else { try? text.write(to: url, atomically: true, encoding: .utf8) }
        #endif
    }
}
