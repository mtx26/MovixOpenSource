import Foundation

/// Quand proposer l'épisode suivant, et quand le lancer : réglage du site,
/// suivi d'un appareil à l'autre. Même règle que `nextContentPrefs.ts`, avec
/// les mêmes cas (`tests/fixtures/episode-suivant.json`).
nonisolated struct NextContent: Equatable, Sendable {
    static let key = "playerNextContent"

    /// Au générique, s'il est connu ; sinon, toujours au temps choisi.
    var onCredits = true
    /// Seuil en pourcentage : choisi sur le site seulement.
    var byPercentage = false
    var percentage = 99
    var timeBeforeEnd = 25
    /// Secondes entre la carte et l'épisode suivant ; 0 : la carte attend un choix ou la fin de la vidéo.
    var autoplaySeconds = 10

    /// Une valeur absente ou illisible garde le choix par défaut.
    init(_ stored: String? = nil) {
        let root = Self.object(stored)
        func number(_ field: String, _ range: ClosedRange<Double>, _ fallback: Int) -> Int {
            (root[field] as? NSNumber).map { Int(min(max($0.doubleValue, range.lowerBound), range.upperBound).rounded()) } ?? fallback
        }
        onCredits = root["trigger"] as? String != "threshold"
        byPercentage = root["thresholdMode"] as? String == "percentage"
        percentage = number("percentage", 50...99, percentage)
        timeBeforeEnd = number("timeBeforeEnd", 25...300, timeBeforeEnd)
        let after = number("autoplaySeconds", 0...30, autoplaySeconds)
        autoplaySeconds = (1...2).contains(after) ? 3 : after
    }

    /// La suite est à proposer. `creditsStart` nil : générique inconnu.
    func due(creditsStart: Double?, at t: Double, duration: Double) -> Bool {
        if onCredits, let creditsStart { return t >= creditsStart }
        guard duration > 0 else { return false }
        return byPercentage ? t / duration * 100 >= Double(percentage) : duration - t <= Double(timeBeforeEnd)
    }

    /// Valeur à enregistrer : les autres champs restent, le site y range aussi l'affichage de sa proposition.
    static func changing(_ stored: String?, _ changes: [String: Any]) -> String {
        let next = object(stored).merging(changes) { $1 }
        return String(decoding: (try? JSONSerialization.data(withJSONObject: next, options: .sortedKeys)) ?? Data("{}".utf8), as: UTF8.self)
    }

    private static func object(_ stored: String?) -> [String: Any] {
        stored.flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) } as? [String: Any] ?? [:]
    }
}
