import Foundation
import Testing
@testable import MovixTV

/// `tests/fixtures/suggestions.json`, les cas de toutes les plateformes.
struct SuggestionsTests {
    private struct Cases: Decodable {
        struct Search: Decodable, Equatable { let type: String; let page: Int; let params: [String: String] }
        struct Case: Decodable { let nom, now: String; let answers: [String: [String]]; let searches: [Search] }
        let recherches: [Case]
    }

    @Test func searches() throws {
        let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let cases = try JSONDecoder().decode(Cases.self, from: Data(contentsOf: root.appending(path: "tests/fixtures/suggestions.json")))
        for c in cases.recherches {
            let answers = Suggestions.questions.flatMap { q in q.options.filter { c.answers[q.id]?.contains($0.value) == true } }
            let now = try Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(c.now)
            #expect(Suggestions.searches(answers, now: now).map { Cases.Search(type: $0.type.rawValue, page: $0.page, params: $0.params) } == c.searches, "\(c.nom)")
        }
    }
}
