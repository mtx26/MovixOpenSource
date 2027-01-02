import Foundation

/// Qualité d'image réelle des sources : chacune est mesurée une fois, et son
/// résultat gardé jusqu'au changement d'épisode. Repris d'Android TV.
final class QualityChecker {
    typealias Measure = @MainActor (PlaybackSource) async -> QualityResult

    /// Mesures à la fois pendant la lecture : la vidéo garde la connexion.
    private static let atOnce = 2

    /// Résultat par source (`PlaybackSource.id`).
    private(set) var results: [String: QualityResult] = [:]
    private var tasks: [Task<Void, Never>] = []
    private var queue: [PlaybackSource] = []
    private var running = 0

    /// Notes des sources déjà mesurées, pour les ranger.
    var ratings: [String: SourceSelector.Rating] { results.compactMapValues(\.rating) }

    /// Autre épisode, ou lecteur fermé : tout s'arrête et repart de zéro.
    func reset() {
        tasks.forEach { $0.cancel() }
        (tasks, queue, running, results) = ([], [], 0, [:])
    }

    /// Avant le lancement : toutes ensemble. Rend la main après `wait` au plus ;
    /// un lien lent reste inconnu et sa mesure continue derrière.
    func first(_ sources: [PlaybackSource], wait: Duration = .seconds(4), measure: @escaping Measure, onChange: @escaping @MainActor () -> Void) async {
        let asked = adopt(sources)
        for s in asked {
            tasks.append(Task { [weak self] in
                let result = await measure(s)
                guard !Task.isCancelled else { return }
                self?.results[s.id] = result
                onChange()
            })
        }
        let clock = ContinuousClock()
        let deadline = clock.now + wait
        while asked.contains(where: { results[$0.id] == .checking }), clock.now < deadline, !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(50))
        }
    }

    /// Pendant la lecture : celles qui ne le sont pas encore, quelques-unes à la fois.
    func rest(_ sources: [PlaybackSource], measure: @escaping Measure, onChange: @escaping @MainActor () -> Void) {
        let asked = adopt(sources)
        guard !asked.isEmpty else { return }
        queue += asked
        onChange()
        while running < Self.atOnce {
            running += 1
            tasks.append(Task { [weak self] in
                while let s = self?.next() {
                    let result = await measure(s)
                    guard !Task.isCancelled else { return }
                    self?.results[s.id] = result
                    onChange()
                }
            })
        }
    }

    /// Celles à mesurer, marquées « en cours ». Une source à la demande
    /// (VoltaFlux) garde sa qualité annoncée : la sonder brûlerait son URL.
    private func adopt(_ sources: [PlaybackSource]) -> [PlaybackSource] {
        let new = sources.filter { !$0.onDemand && results[$0.id] == nil }
        for s in new { results[s.id] = .checking }
        return new
    }

    private func next() -> PlaybackSource? {
        guard !Task.isCancelled else { return nil }
        guard !queue.isEmpty else {
            running -= 1
            return nil
        }
        return queue.removeFirst()
    }
}
