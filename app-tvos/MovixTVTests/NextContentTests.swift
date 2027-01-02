import Foundation
import Testing
@testable import MovixTV

/// `tests/fixtures/episode-suivant.json`, les cas de toutes les plateformes.
struct NextContentTests {
    private func cases(_ rule: String) throws -> [[String: Any]] {
        let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let all = try JSONSerialization.jsonObject(with: Data(contentsOf: root.appending(path: "tests/fixtures/episode-suivant.json"))) as? [String: Any]
        return try #require(all?[rule] as? [[String: Any]])
    }

    private func stored(_ c: [String: Any]) throws -> String? {
        guard let raw = c["stored"], !(raw is NSNull) else { return nil }
        return String(decoding: try JSONSerialization.data(withJSONObject: raw), as: UTF8.self)
    }

    @Test func reads() throws {
        for c in try cases("lire") {
            let got = NextContent(try stored(c)), want = try #require(c["expected"] as? [String: Any]), name = "\(c["name"] ?? "")"
            #expect(got.onCredits == (want["trigger"] as? String == "segment"), "\(name)")
            #expect(got.byPercentage == (want["thresholdMode"] as? String == "percentage"), "\(name)")
            #expect([got.percentage, got.timeBeforeEnd, got.autoplaySeconds] == ["percentage", "timeBeforeEnd", "autoplaySeconds"].map { want[$0] as? Int }, "\(name)")
        }
    }

    @Test func due() throws {
        for c in try cases("moment") {
            func number(_ field: String) -> Double? { (c[field] as? NSNumber)?.doubleValue }
            let got = NextContent(try stored(c)).due(creditsStart: number("creditsStart"), at: try #require(number("position")), duration: try #require(number("duration")))
            #expect(got == c["due"] as? Bool, "\(c["name"] ?? "")")
        }
    }

    @Test func keepsOtherFields() throws {
        for c in try cases("ecrire") {
            let saved = NextContent.changing(try stored(c), try #require(c["changes"] as? [String: Any]))
            let got = try JSONSerialization.jsonObject(with: Data(saved.utf8)) as? NSDictionary
            #expect(got == c["saved"] as? NSDictionary, "\(c["name"] ?? "")")
        }
    }

    @Test func neverCountsDown() {
        var up = NextUp()
        for _ in 0..<40 {
            let over = up.second(ending: true, playing: true, autoplay: true, after: 0)
            #expect(!over)
        }
        #expect(up.countdown == nil)
    }
}
