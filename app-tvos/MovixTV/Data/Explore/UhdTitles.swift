import Foundation

/// Listes de la page 4K, dans l'ordre du filtre.
nonisolated enum UhdQuality: String, Sendable {
    case all, uhd = "4k", fhd = "1080p", other

    /// `nil` : la liste mélange les qualités.
    var label: String? {
        switch self {
        case .uhd: "4K"
        case .fhd: "1080p"
        case .all, .other: nil
        }
    }
}

/// Avancement de chaque étape, de 0 à 100 ; `eta` : secondes avant la fin du téléchargement.
nonisolated struct UhdSteps: Sendable, Equatable {
    var download = 0.0
    var transfer = 0.0
    var encoding = 0.0
    var eta: Double?

    /// Où en est un titre qui arrive ; `time` en minutes.
    enum Soon: Equatable, Sendable { case ready, waiting, working, time(Int), days(Int) }

    /// Le temps restant ne se sait que pendant l'encodage, une fois sa vitesse vue depuis `before`, lu `seconds` plus tôt.
    func soon(before: UhdSteps?, seconds: Double) -> Soon {
        guard let current = [download, transfer, encoding].first(where: { $0 < 100 }) else { return .ready }
        if current <= 0, !(download < 100 && (eta ?? 0) > 0) { return .waiting }
        let speed = before.map { seconds > 0 ? (encoding - $0.encoding) / seconds : 0 } ?? 0
        guard download >= 100, transfer >= 100, speed > 0 else { return .working }
        let minutes = max(1, Int(((100 - encoding) / speed / 60).rounded(.up)))
        return minutes / 60 < 48 ? .time(minutes) : .days(Int((Double(minutes / 60) / 24).rounded()))
    }
}

/// `best` : sa meilleure qualité, en clair ; `steps` : pour un titre qui arrive.
nonisolated struct UhdTitle: Sendable, Decodable {
    let item: MediaItem
    let best: String?
    let steps: UhdSteps
    /// Minutes d'un film, si le serveur les donne.
    let runtime: Int?
    let added: Date?

    /// « Nouveau » pendant une semaine, comme sur le site.
    func isNew(_ now: Date = .now) -> Bool { added.map { now.timeIntervalSince($0) < 7 * 86_400 } ?? false }

    private enum CodingKeys: String, CodingKey { case kind, tmdb, title, poster, backdrop, year, overview, best, download, transfer, encoding, eta, runtime, addedAt }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func text(_ key: CodingKeys) -> String? { try? c.decode(String.self, forKey: key) }
        func number(_ key: CodingKeys) -> Double? { try? c.decode(Double.self, forKey: key) }
        guard let type = text(.kind).flatMap(MediaType.init(rawValue:)) else {
            throw DecodingError.dataCorruptedError(forKey: .kind, in: c, debugDescription: "type inconnu")
        }
        item = MediaItem(id: try c.decode(Int.self, forKey: .tmdb), type: type, title: text(.title) ?? "", posterPath: text(.poster),
                         backdropPath: text(.backdrop), overview: text(.overview) ?? "", rating: nil, year: text(.year).flatMap { $0.isEmpty ? nil : $0 })
        best = text(.best).flatMap { ["4k": "4K", "1080p": "1080p", "720p": "720p", "sd": "SD"][$0] }
        runtime = number(.runtime).flatMap { (1...1_440).contains($0) ? Int($0) : nil }
        added = text(.addedAt).flatMap(Self.date)
        let download = number(.download) ?? 0
        // Un serveur pas encore à jour ne rend pas la copie : elle suit alors le téléchargement.
        steps = UhdSteps(download: download, transfer: number(.transfer) ?? (download >= 100 ? 100 : 0), encoding: number(.encoding) ?? 0, eta: number(.eta))
    }
}

extension UhdTitle {
    /// « 2027-01-02T10:00:00.000Z », avec ou sans millièmes.
    nonisolated static func date(_ text: String) -> Date? {
        (try? Date(text, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true))) ?? (try? Date(text, strategy: .iso8601))
    }
}

/// Page 4K du site : ce que rend `/api/vodix/4k` (`uhdBoard.ts` et `uhdProgress.ts`).
nonisolated struct UhdBoard: Sendable, Decodable {
    let quality: UhdQuality
    let qualities: [UhdQuality]
    let available: [UhdTitle]
    let upcoming: [UhdTitle]

    private enum CodingKeys: String, CodingKey { case quality, qualities, available, upcoming }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func titles(_ key: CodingKeys) -> [UhdTitle] { ((try? c.decode([Lenient<UhdTitle>].self, forKey: key)) ?? []).compactMap(\.value) }
        // Un serveur pas encore à jour ignore la qualité demandée et rend la 4K.
        quality = (try? c.decode(String.self, forKey: .quality)).flatMap(UhdQuality.init(rawValue:)) ?? .uhd
        let known = ((try? c.decode([String].self, forKey: .qualities)) ?? []).compactMap(UhdQuality.init(rawValue:))
        qualities = known.isEmpty ? [.uhd] : known
        available = titles(.available)
        upcoming = titles(.upcoming)
    }
}

/// Rangée lue par paquets : pour un profil limité, chaque titre demande sa fiche à TMDB.
nonisolated struct UhdRow: Sendable {
    let titles: [UhdTitle]
    private(set) var items: [MediaItem] = []
    /// Premier titre pas encore lu.
    private(set) var next = 0

    init(_ titles: [UhdTitle]) { self.titles = titles }

    var hasMore: Bool { next < titles.count }

    func longer(_ permitted: @Sendable ([MediaItem]) async -> [MediaItem]) async -> UhdRow {
        var row = self
        while row.hasMore, row.items.count < items.count + 10 {
            let found = await permitted(titles[row.next...].prefix(20).map(\.item))
            row.items += found
            row.next += 20
        }
        return row
    }
}

extension MovixApi {
    nonisolated func uhdBoard(_ quality: UhdQuality, language: String) async throws -> UhdBoard {
        let (data, code) = try await request("GET", "api/vodix/4k", query: ["quality": quality.rawValue, "lang": language])
        guard (200..<300).contains(code) else { throw MovixApiError.http(code) }
        return try JSONDecoder().decode(UhdBoard.self, from: data)
    }
}
