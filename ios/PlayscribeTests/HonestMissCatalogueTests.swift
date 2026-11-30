import Foundation
import Testing
@testable import Playscribe

/// Honest-miss acceptance (design/honest-miss/spec.md): every game in the catalogue fixture shows either its newest PS5 patch with
/// notes or exactly one honest state. Zero blank pages, zero PC patches presented as PS5.
@MainActor
struct HonestMissCatalogueTests {
    private func model() -> AppModel {
        let m = AppModel(storeURL: URL.temporaryDirectory.appending(path: "honest-\(UUID().uuidString).json"))
        if m.data.collection.isEmpty { m.data = PersistedState(collection: Fixtures.shared.seedCollection) }
        return m
    }

    @Test func everyGameShowsNotesOrExactlyOneHonestState() {
        let m = model()
        #expect(!m.games.isEmpty)
        var seen: [HonestMiss.Lead: Int] = [:]
        for id in m.games.keys.sorted() {
            let all = m.releases(id)
            let lead = HonestMiss.lead(all)
            seen[lead, default: 0] += 1
            let ps5 = all.filter(\.isPS5Listed).sorted { AppModel.newer($0, $1, by: \.ps5Date) }
            switch lead {
            case .notes:
                guard let r = ps5.first else { Issue.record("\(id): .notes without a PS5 patch"); continue }
                #expect(!HonestMiss.hasNoNotes(r), "\(id) leads with notes")
                #expect(HonestMiss.pcOnlyLine(all) == nil, "\(id) shows no PC-only line over a PS5 lead")
            case .noNotes:
                #expect(HonestMiss.hasNoNotes(ps5[0]), "\(id)")
                #expect(HonestMiss.pcOnlyLine(all) == nil, "\(id): one state, not two")
            case .pcOnlyLatest:
                #expect(HonestMiss.pcOnlyLine(all) != nil, "\(id)")
                #expect(all.first.map { !$0.isPS5Listed } == true, "\(id): the newest patch is PC only")
            case .noRelease:
                #expect(ps5.isEmpty, "\(id): GR-1 only when no PS5 release is known")
            }
            for r in all {
                let t = UpdateRowText(r)
                #expect(!t.title.isEmpty, "\(id): a row is never blank")
                // V-2: a PC patch never gets a PS5 status, a PS5 version or a "No notes" PS5 line.
                if !r.isPS5Listed { #expect(!t.noNotes, "\(id) \(r.id)"); #expect(r.ps5Version == nil || t.status == nil, "\(id) \(r.id)") }
            }
        }
        // The fixture is useful only if it exercises the normal case.
        #expect((seen[.notes] ?? 0) > 0)
    }
}
