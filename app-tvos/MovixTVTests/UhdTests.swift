import Foundation
import Testing
@testable import MovixTV

/// `tests/fixtures/page-4k.json`, les cas de toutes les plateformes.
struct UhdTests {
    private func cases(_ rule: String) throws -> [[String: Any]] {
        let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let all = try JSONSerialization.jsonObject(with: Data(contentsOf: root.appending(path: "tests/fixtures/page-4k.json"))) as? [String: Any]
        return try #require(all?[rule] as? [[String: Any]])
    }

    private func steps(_ raw: Any?) -> UhdSteps? {
        (raw as? [Any]).map { all in
            let n = all.map { ($0 as? NSNumber)?.doubleValue }
            return UhdSteps(download: n[0] ?? 0, transfer: n[1] ?? 0, encoding: n[2] ?? 0, eta: n[3])
        }
    }

    @Test func board() throws {
        for c in try cases("liste") {
            let got = try JSONDecoder().decode(UhdBoard.self, from: JSONSerialization.data(withJSONObject: #require(c["reponse"])))
            let want = try #require(c["attendu"] as? [String: Any]), name = "\(c["nom"] ?? "")"
            #expect(got.quality.rawValue == want["quality"] as? String, "\(name)")
            #expect(got.qualities.map(\.rawValue) == want["qualities"] as? [String], "\(name)")
            let available = try #require(want["available"] as? [[Any]]), upcoming = try #require(want["upcoming"] as? [[Any]])
            #expect(got.available.map { [$0.item.key, $0.best?.lowercased()] } == available.map { [$0[0] as? String, $0[1] as? String] }, "\(name)")
            #expect(got.upcoming.map(\.item.key) == upcoming.map { $0[0] as? String }, "\(name)")
            #expect(got.upcoming.map(\.steps) == upcoming.compactMap { steps(Array($0.dropFirst())) }, "\(name)")
        }
    }

    @Test func newForAWeek() throws {
        func title(_ added: String) throws -> UhdTitle {
            try JSONDecoder().decode(UhdTitle.self, from: Data(#"{"kind":"movie","tmdb":1,"title":"A","runtime":167,"addedAt":"\#(added)"}"#.utf8))
        }
        let now = try #require(UhdTitle.date("2027-01-09T09:59:59Z"))
        #expect(try title("2027-01-02T10:00:00.000Z").isNew(now))
        #expect(try !title("2027-01-02T09:59:59Z").isNew(now))
        #expect(try !title("").isNew(now))
        #expect(try title("").runtime == 167)
    }

    @Test func soon() throws {
        for c in try cases("bientot") {
            let count = (c["nombre"] as? Int) ?? 0
            let want: UhdSteps.Soon? = ["ready": .ready, "waiting": .waiting, "working": .working, "minute": .time(1), "time": .time(count), "days": .days(count)][c["etat"] as? String ?? ""]
            let got = try #require(steps(c["maintenant"])).soon(before: steps(c["avant"]), seconds: (c["secondes"] as? Double) ?? 0)
            #expect(got == want, "\(c["nom"] ?? "")")
        }
    }

    @Test func rowGrowsUntilEnough() async throws {
        let raw = (1...70).map { ["kind": "movie", "tmdb": $0, "title": "\($0)"] as [String: Any] }
        let titles = try JSONDecoder().decode([UhdTitle].self, from: JSONSerialization.data(withJSONObject: raw))
        let fifth: @Sendable ([MediaItem]) async -> [MediaItem] = { $0.filter { $0.id % 5 == 0 } }
        let one = await UhdRow(titles).longer(fifth)
        #expect(one.items.count == 12 && one.next == 60)
        let two = await one.longer(fifth)
        #expect(two.items.count == 14 && !two.hasMore)
    }
}
