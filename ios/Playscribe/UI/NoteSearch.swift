import SwiftUI

/// GR-4: "did they fix X?" Search inside PS5 notes, scoped to this game or all my games.
enum NoteScope: String, CaseIterable, Hashable {
    case thisGame, allGames
    var label: String { self == .thisGame ? "This game" : "All my games" }
}

struct NoteHit: Identifiable {
    var id: String
    var release: Release
    var line: String
    var section: String
    var pcOnly: Bool
}

extension AppModel {
    func noteHits(_ query: String, scope: NoteScope, gameID: String?) -> [NoteHit] {
        let q = PS5Index.fold(query)
        guard q.count >= 2 else { return [] }
        return noteHits(scope: scope, gameID: gameID) { text, section in Self.noteMatches(text, section, folded: q) }
    }

    /// bug-175 (Jun, Leah): "quest" found "Requested". A search matches where a word starts, as typing it would expect: "quest" finds
    /// "Quest log" and "Questline", never the middle of "Requested". fold() leaves single spaces between words, so a leading space
    /// marks a word start; a phrase ("power to") still matches as a phrase. `folded` is the query already through PS5Index.fold.
    nonisolated static func noteMatches(_ text: String, _ section: String, folded q: String) -> Bool {
        (" " + PS5Index.fold(text + " " + section)).contains(" " + q)
    }

    /// Tabletop: the notes whose line starts with `letter` (the keyboard never opens there).
    func noteHits(letter: String, scope: NoteScope, gameID: String?) -> [NoteHit] {
        noteHits(scope: scope, gameID: gameID) { text, _ in LetterIndex.matches(text, letter) }
    }

    private func noteHits(scope: NoteScope, gameID: String?, matching test: (_ text: String, _ section: String) -> Bool) -> [NoteHit] {
        let games = scope == .thisGame ? [gameID].compactMap { $0 } : data.collection.map(\.gameID)
        var hits: [NoteHit] = []
        for g in games {
            for r in releases(g) {
                let ps5 = r.isPS5Listed
                // A5: update titles match too, shown as the update's own headline.
                let title = [r.displayName, r.headline].compactMap { $0 }.joined(separator: " ")
                if test(title, "") {
                    hits.append(NoteHit(id: "\(r.id)#title", release: r, line: r.ps5Headline ?? r.displayName, section: "Update",
                                        pcOnly: !ps5))
                }
                for (si, section) in r.notes.enumerated() {
                    for (ii, item) in section.items.enumerated() where item.spoiler != true {
                        guard test(item.text, section.title) else { continue }
                        hits.append(NoteHit(id: "\(r.id)#\(si).\(ii)", release: r, line: item.text, section: section.title,
                                            pcOnly: !ps5 || item.isPCOnly))
                    }
                }
                for (ki, k) in (r.keyChanges ?? []).enumerated() where test(k, "Key changes") {
                    hits.append(NoteHit(id: "\(r.id)#k\(ki)", release: r, line: k, section: "Key changes", pcOnly: !ps5 || PCOnly.matches(k)))
                }
            }
        }
        return hits.sorted { $0.release.latestDate > $1.release.latestDate }
    }

    func rememberSearch(_ q: String) {
        let t = q.trimmingCharacters(in: .whitespaces)
        guard t.count >= 2 else { return }
        recentSearches.removeAll { $0.caseInsensitiveCompare(t) == .orderedSame }
        recentSearches.insert(t, at: 0)
        recentSearches = Array(recentSearches.prefix(6))
    }
}

/// Results grouped by release, newest first; PC-only matches last under "PC only".
struct NoteSearchResults: View {
    @Environment(AppModel.self) private var model
    var query: String
    var scope: NoteScope
    var gameID: String?
    var onSwitchScope: () -> Void

    var body: some View {
        let hits = model.noteHits(query, scope: scope, gameID: gameID)
        let ps5 = hits.filter { !$0.pcOnly }
        let pc = hits.filter(\.pcOnly)
        List {
            if hits.isEmpty {
                let name = gameID.flatMap { model.game($0)?.name } ?? "your games"
                VStack(alignment: .leading, spacing: 10) {
                    Text(scope == .thisGame ? "No mention of ‘\(query)’ in \(name)’s PS5 notes" : "No mention of ‘\(query)’ in your games’ PS5 notes")
                        .font(PlayscribeFont.headline)
                    if scope == .thisGame {
                        Button("Search all my games", action: onSwitchScope).hitTarget()
                    }
                }
            }
            group(ps5)
            if !pc.isEmpty {
                Section("PC only") { rows(pc) }
            }
        }
        .scrollContentBackground(.hidden)
        .background(PlayscribeRole.bg)
    }

    @ViewBuilder private func group(_ hits: [NoteHit]) -> some View {
        let byRelease = Dictionary(grouping: hits, by: \.release.id)
        let order = hits.map(\.release.id).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
        ForEach(order, id: \.self) { id in
            if let rs = byRelease[id], let r = rs.first?.release {
                Section {
                    rows(rs)
                } header: {
                    SideBySideUntilAX(spacing: 8) {
                        Text(versionsTogether: r.displayName)
                        Text(model.game(r.gameID)?.name ?? "").foregroundStyle(PlayscribeRole.textSecondary)
                        // The year on every hit, as on every update row: a hit must read on its own (Ezra, copy-update-list-year-and-reported).
                        DateText((r.isPS5Listed ? r.ps5Date : r.latestDate).shortDay).foregroundStyle(PlayscribeRole.textSecondary)
                        ReleaseTag(release: r)
                    }
                }
            }
        }
    }

    private func rows(_ hits: [NoteHit]) -> some View {
        ForEach(hits) { h in
            Button {
                model.rememberSearch(query)
                model.openGame(h.release.gameID, chapter: .updates, releaseID: h.release.id)
                model.highlight = h.release.id
                model.noteQuery = ""
            } label: {
                VStack(alignment: .leading, spacing: 3) {
                    Text(bolded(h.line)).font(PlayscribeFont.subheadline)
                    Text(h.section).font(PlayscribeFont.caption).foregroundStyle(PlayscribeRole.textSecondary)
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .tappableFrame()
        }
    }

    private func bolded(_ line: String) -> AttributedString { NoteHit.bolded(line, query: query) }
}

extension NoteHit {
    /// The matching text in bold ember (A5).
    static func bolded(_ line: String, query: String) -> AttributedString {
        var a = AttributedString(line)
        // The notes have curly apostrophes (DisplayText), so a typed straight one is tried in its curly form too.
        if let r = a.range(of: query, options: [.caseInsensitive, .diacriticInsensitive])
            ?? a.range(of: DisplayText.curly(query), options: [.caseInsensitive, .diacriticInsensitive]) {
            a[r].font = PlayscribeFont.subheadline.bold()
            a[r].foregroundColor = PlayscribeRole.action
        }
        return a
    }
}
