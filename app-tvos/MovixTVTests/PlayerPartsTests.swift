import Foundation
import Testing
@testable import MovixTV

/// Pièces du lecteur qui se testent sans AVPlayer.
@MainActor
struct PlaybackSaverTests {
    let store = LocalStore(fileURL: nil)
    let episode = PlayTarget(request: PlayRequest(type: .tv, tmdbId: 7, season: 1, episode: 2), title: "Série", episodeTitle: "Deux")

    @Test func positionIsSavedAndResumed() {
        let saver = PlaybackSaver(store: store)
        #expect(saver.resumePosition(episode) == 0)
        saver.save(episode, position: 600, duration: 3000, ended: false)
        #expect(saver.resumePosition(episode) == 600)
        #expect(Library.watchedEpisodes(store.values, 7).isEmpty)
    }

    @Test func finishedTitleIsNotOverwrittenUntilTheNextEpisode() {
        let saver = PlaybackSaver(store: store)
        saver.save(episode, position: 2000, duration: 3000, ended: true)
        #expect(Library.watchedEpisodes(store.values, 7).contains("S1E2"))
        // Fermeture juste après un générique sauté : la vraie position ne revient pas.
        saver.save(episode, position: 2000, duration: 3000, ended: false)
        #expect(saver.resumePosition(episode) == 0)
        saver.episodeChanged()
        saver.save(episode, position: 900, duration: 3000, ended: false)
        #expect(saver.resumePosition(episode) == 900)
    }

    @Test func watchedRemovedDuringTheCreditsStaysRemoved() {
        let saver = PlaybackSaver(store: store)
        saver.save(episode, position: 2900, duration: 3000, ended: false)
        #expect(Library.watchedEpisodes(store.values, 7) == ["S1E2"])
        store.setAll(Library.unmarkEpisodes(store.values, tvId: 7, ["S1E2"]))
        saver.save(episode, position: 2950, duration: 3000, ended: false)
        #expect(Library.watchedEpisodes(store.values, 7).isEmpty)
    }

    @Test func aFewSecondsOfErrorVideoIsNotWatched() {
        PlaybackSaver(store: store).save(episode, position: 8, duration: 8, ended: true)
        #expect(Library.watchedEpisodes(store.values, 7).isEmpty)
    }

    @Test func nothingIsSavedWithoutADuration() {
        PlaybackSaver(store: store).save(episode, position: 10, duration: 0, ended: true)
        #expect(store[episode.progressKey] == nil)
    }

    @Test func resumeCardIsWrittenOncePerTitle() {
        let saver = PlaybackSaver(store: store)
        saver.titleStarted()
        saver.writeMetaOnce(episode)
        #expect(Library.watchMeta(store.values)[episode.progressKey]?.episodeName == "Deux")
        var renamed = episode
        renamed.episodeTitle = "Autre"
        saver.writeMetaOnce(renamed)
        #expect(Library.watchMeta(store.values)[episode.progressKey]?.episodeName == "Deux")
        saver.titleStarted()
        saver.writeMetaOnce(renamed)
        #expect(Library.watchMeta(store.values)[episode.progressKey]?.episodeName == "Autre")
    }
}

@MainActor
struct QualityCheckerTests {
    private func source(_ n: Int) -> PlaybackSource {
        PlaybackSource(provider: .vodix, label: "S\(n)", language: .vf, streamUrl: "https://cdn.example/\(n).m3u8")
    }

    @Test func everySourceIsMeasuredOnce() async {
        let checker = QualityChecker()
        var asked: [String] = []
        var busy = 0, most = 0
        let measure: QualityChecker.Measure = { s in
            asked.append(s.id)
            busy += 1
            most = max(most, busy)
            try? await Task.sleep(for: .milliseconds(20))
            busy -= 1
            return .unavailable
        }
        await checker.first([source(0)], measure: measure, onChange: {})
        #expect(checker.ratings[source(0).id]?.dead == true)
        most = 0
        checker.rest((0..<6).map(source), measure: measure, onChange: {})
        checker.rest((0..<6).map(source), measure: measure, onChange: {})
        #expect(checker.results[source(5).id] == .checking)
        while checker.results.values.contains(.checking) { try? await Task.sleep(for: .milliseconds(10)) }
        #expect(asked.sorted() == (0..<6).map { source($0).id }.sorted())
        #expect(most == 2)
        checker.reset()
        #expect(checker.results.isEmpty)
    }

    /// Un lien lent ne retient pas le lancement : il reste inconnu, puis sa mesure arrive.
    @Test func slowLinkKeepsGoingAfterTheLaunch() async {
        let checker = QualityChecker()
        await checker.first([source(1)], wait: .milliseconds(50), measure: { _ in
            try? await Task.sleep(for: .milliseconds(400))
            return .unavailable
        }, onChange: {})
        #expect(checker.results[source(1).id] == .checking)
        #expect(checker.ratings.isEmpty)
        while checker.results[source(1).id] == .checking { try? await Task.sleep(for: .milliseconds(10)) }
        #expect(checker.ratings[source(1).id]?.dead == true)
    }

    @Test func resultsOfAnotherEpisodeAreDropped() async {
        let checker = QualityChecker()
        checker.rest([source(1)], measure: { _ in
            try? await Task.sleep(for: .milliseconds(50))
            return .unknown
        }, onChange: {})
        checker.reset()
        try? await Task.sleep(for: .milliseconds(200))
        #expect(checker.results.isEmpty)
    }
}
