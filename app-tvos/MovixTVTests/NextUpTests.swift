import Foundation
import Testing
@testable import MovixTV

struct NextUpTests {
    /// Secondes jusqu'à la fin du décompte.
    private func run(_ up: inout NextUp, _ seconds: Int, playing: Bool = true, autoplay: Bool = true) -> Bool {
        (0..<seconds).contains { _ in up.second(ending: true, playing: playing, autoplay: autoplay) }
    }

    @Test func countsTenSecondsWhilePlaying() {
        var up = NextUp()
        #expect(!run(&up, 5))
        #expect(up.countdown == 6)
        #expect(!run(&up, 30, playing: false))
        #expect(up.countdown == 6)
        #expect(!run(&up, 5))
        #expect(run(&up, 1))
    }

    @Test func creditsKeptAndSettingOffStopTheCountdown() {
        var up = NextUp()
        #expect(!run(&up, 60, autoplay: false))
        _ = run(&up, 3)
        up.keepCredits()
        #expect(!run(&up, 60))
        // Retour avant le générique : le choix vaut pour tout l'épisode.
        _ = up.second(ending: false, playing: true, autoplay: true)
        #expect(!run(&up, 60))
        up.episodeStarted()
        #expect(run(&up, 11))
    }

    @Test func countdownWaitsWhileChoosing() {
        var up = NextUp()
        _ = run(&up, 3)
        let left = up.countdown
        for _ in 0..<30 { _ = up.second(ending: true, playing: true, autoplay: true, choosing: true) }
        #expect(up.countdown == left)
        #expect(run(&up, 11))
    }

    @Test func asksAfterThreeEpisodesWithoutTheRemote() {
        var up = NextUp()
        for _ in 0..<3 {
            let launched = up.advance()
            #expect(launched)
            up.episodeStarted()
        }
        _ = up.advance()
        #expect(up.stillWatching)
        #expect(!run(&up, 60))
        up.touched()
        up.episodeStarted()
        _ = up.advance()
        #expect(!up.stillWatching)
    }

    /// Comme sur le site : les trois premières recommandations ; les titres « similaires », montrés sur la fiche, ne sont pas proposés à la fin.
    @Test func ideasAreTheFirstRecommendations() throws {
        func details(_ recommended: [Int]) throws -> Details {
            func list(_ ids: [Int]) -> String { ids.map { #"{"id":\#($0),"title":"F\#($0)","poster_path":"/\#($0).jpg"}"# }.joined(separator: ",") }
            let json = #"{"id":7,"title":"F","recommendations":{"results":[\#(list(recommended))]},"similar":{"results":[\#(list([10]))]}}"#
            return try JSONDecoder().decode(TmdbDetails.self, from: Data(json.utf8)).toDetails(type: .movie)
        }
        #expect(try details([8, 9, 11, 12]).ideas.map(\.id) == [8, 9, 11])
        let without = try details([])
        #expect(without.similar.map(\.id) == [10])
        #expect(without.ideas.isEmpty)
    }

    /// Cas communs aux trois télés.
    @Test func endOfTheVideo() throws {
        let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let data = try Data(contentsOf: root.appending(path: "tests/fixtures/fin-video.json"))
        let cases = try #require(JSONSerialization.jsonObject(with: data) as? [[String: Any]])
        #expect(!cases.isEmpty)
        for c in cases {
            let end = VideoEnd(hasNext: try #require(c["next"] as? Bool), autoplay: try #require(c["autoplay"] as? Bool),
                               film: c["film"] as? Bool ?? false)
            #expect(end.rawValue == c["expected"] as? String, "\(c["name"] ?? "")")
        }
    }
}
