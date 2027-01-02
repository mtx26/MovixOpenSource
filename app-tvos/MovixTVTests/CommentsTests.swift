import Foundation
import Testing
@testable import MovixTV

/// `tests/fixtures/commentaires.json`, les cas de toutes les plateformes.
struct CommentsTests {
    private struct Cases: Decodable {
        struct Age: Decodable { let nom, at, now, unit: String; let count: Int }
        struct Reading: Decodable { let nom: String; let raw: Lenient<MovixComment>; let comment: Expected? }
        struct Shown: Decodable { let nom: String; let age: Int; let values: [String: String]; let shown: Bool }
        struct Expected: Decodable {
            let id: Int, author: String, avatar: String?, vip: Bool, admin: Bool, spoiler: Bool, text: String, likes: Int, replies: Int, at: Double
        }
        let age: [Age], lecture: [Reading], montres: [Shown]
    }

    private let cases: Cases

    init() throws {
        let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        cases = try JSONDecoder().decode(Cases.self, from: Data(contentsOf: root.appending(path: "tests/fixtures/commentaires.json")))
    }

    @Test func age() throws {
        let iso = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
        for c in cases.age {
            let want: TimeAgo = switch c.unit {
            case "minutes": .minutes(c.count)
            case "hours": .hours(c.count)
            case "days": .days(c.count)
            case "date": .date
            default: .now
            }
            #expect(try TimeAgo.of(iso.parse(c.at).timeIntervalSince1970 * 1000, now: iso.parse(c.now)) == want, "\(c.nom)")
        }
    }

    @Test func reading() {
        for c in cases.lecture {
            let want = c.comment.map {
                MovixComment(id: $0.id, author: $0.author, avatar: $0.avatar, vip: $0.vip, admin: $0.admin, spoiler: $0.spoiler,
                             text: $0.text, likes: $0.likes, replies: $0.replies, at: $0.at)
            }
            #expect(c.raw.value == want, "\(c.nom)")
        }
    }

    @Test func shown() {
        for c in cases.montres { #expect(MovixComment.shown(c.values, ageLimit: c.age) == c.shown, "\(c.nom)") }
        #expect(!MovixComment.shown([:], ageLimit: nil) && SyncMerge.isSynced(MovixComment.hiddenKey))
    }
}
