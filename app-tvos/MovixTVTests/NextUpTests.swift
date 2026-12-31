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
        // Retour avant le générique : il compte de nouveau.
        _ = up.second(ending: false, playing: true, autoplay: true)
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
}
