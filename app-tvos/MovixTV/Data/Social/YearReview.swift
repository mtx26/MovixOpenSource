import Foundation

/// Bilan d'une année de visionnage (« Wrapped » du site, `wrappedRoutes.js`).
/// Il compte ce que le site a relevé ; l'appli n'envoie pas de statistiques.
nonisolated struct YearReview: Decodable, Sendable, Equatable {
    struct Persona: Decodable, Sendable, Equatable {
        /// Clé stable (« thriller »), pour les noms de l'appli.
        var id: String?
        let title: String
        let emoji: String
        let subtitle: String
    }

    struct Stats: Decodable, Sendable, Equatable {
        let totalMinutes: Int
        let uniqueTitles: Int
        var totalActiveDays: Int?
        var longestStreak: Int?
        /// Part des membres qui ont moins regardé.
        var percentile: Int?

        /// « Top 18 % » quand 82 % des membres ont moins regardé ; rien hors de la meilleure moitié.
        var topPercent: Int? { percentile.map { max(1, 100 - $0) }.flatMap { $0 <= 50 ? $0 : nil } }
    }

    struct Title: Decodable, Sendable, Equatable {
        let title: String
        let type: String
        let minutes: Int
        var tmdbId: Int?
        var poster_path: String?
        var year: Int?

        /// Fiche du titre ; la TV en direct n'en a pas, un animé est une série.
        var item: MediaItem? {
            guard let tmdbId, let kind = type == "anime" ? .tv : MediaType(rawValue: type) else { return nil }
            return MediaItem(id: tmdbId, type: kind, title: title, posterPath: poster_path, backdropPath: nil, overview: "", rating: nil, year: year.map(String.init))
        }
    }

    struct Genre: Decodable, Sendable, Equatable {
        let name: String
        let percent: Int
    }

    struct Month: Decodable, Sendable, Equatable {
        let month: Int
        let minutes: Int
    }

    struct Hour: Decodable, Sendable, Equatable {
        let hour: Int
        let minutes: Double
    }

    /// `dow` : 1 pour dimanche, comme `Calendar`.
    struct Weekday: Decodable, Sendable, Equatable {
        let dow: Int
        let minutes: Double
    }

    struct Record: Decodable, Sendable, Equatable {
        let date: String
        let minutes: Int
    }

    struct Community: Decodable, Sendable, Equatable {
        var commentsPosted: Int?
        var repliesPosted: Int?
        var count: Int { (commentsPosted ?? 0) + (repliesPosted ?? 0) }
    }

    /// Minutes de chaque titre, mois par mois.
    struct Race: Decodable, Sendable, Equatable {
        struct Month: Decodable, Sendable, Equatable {
            let month: Int
            let minutes: [Double]
        }

        let items: [Title]
        let months: [Month]
    }

    /// Mois d'affilée où un genre ou un format domine.
    struct Era: Decodable, Sendable, Equatable {
        let fromMonth: Int
        let toMonth: Int
        /// « genre » ou « format ».
        let kind: String
        let label: String
        let share: Double
        let coverage: Double
        var title: Title?
    }

    let year: Int
    let stats: Stats
    var persona: Persona?
    var topContent: [Title]
    var topGenres: [Genre]
    var monthlyGraph: [Month]
    var clock: [Hour]
    var weekdays: [Weekday]
    var record: Record?
    var community: Community?
    var race: Race?
    var eras: [Era]

    /// Titres de l'année qui ont une fiche, le premier d'abord.
    var top: [Title] { Array(topContent.filter { $0.item != nil }.prefix(5)) }

    /// Places dans `top` des trois affiches de la devinette, vide sous trois titres. Ordre de `wrappedQuizOptions`
    /// du site : stable pour un profil, autre d'un profil à l'autre.
    var quiz: [Int] {
        guard top.count >= 3 else { return [] }
        let keys = top.prefix(3).map { "\($0.type):\($0.tmdbId ?? 0)" }.joined()
        let shift = Int(keys.unicodeScalars.reduce(UInt32(0)) { $0 &* 31 &+ $1.value } % 3)
        return (0..<3).map { ($0 + shift) % 3 }
    }

    private enum CodingKeys: String, CodingKey {
        case year, stats, persona, topContent, topGenres, monthlyGraph, community, story
        case clock = "listeningClock", weekdays = "weekday", record = "recordDay"
    }
    private enum StoryKeys: String, CodingKey { case race, eras }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        year = try c.decode(Int.self, forKey: .year)
        stats = try c.decode(Stats.self, forKey: .stats)
        persona = try? c.decode(Persona.self, forKey: .persona)
        topContent = ((try? c.decode([Lenient<Title>].self, forKey: .topContent)) ?? []).compactMap(\.value)
        topGenres = ((try? c.decode([Lenient<Genre>].self, forKey: .topGenres)) ?? []).compactMap(\.value)
        monthlyGraph = ((try? c.decode([Lenient<Month>].self, forKey: .monthlyGraph)) ?? []).compactMap(\.value)
        clock = ((try? c.decode([Lenient<Hour>].self, forKey: .clock)) ?? []).compactMap(\.value)
        weekdays = ((try? c.decode([Lenient<Weekday>].self, forKey: .weekdays)) ?? []).compactMap(\.value)
        record = try? c.decode(Record.self, forKey: .record)
        community = try? c.decode(Community.self, forKey: .community)
        let story = try? c.nestedContainer(keyedBy: StoryKeys.self, forKey: .story)
        race = try? story?.decode(Race.self, forKey: .race)
        eras = ((try? story?.decode([Lenient<Era>].self, forKey: .eras)) ?? []).compactMap(\.value)
    }
}

/// Le bilan, ou l'avancement vers celui-ci quand l'année n'est pas assez remplie.
nonisolated struct YearAnswer: Decodable, Sendable {
    /// Ce qu'il faut pour un bilan, et ce que l'année compte déjà.
    struct Progress: Decodable, Sendable {
        struct Counts: Decodable, Sendable { var minutes: Double; var uniqueTitles: Int; var sessions: Int; var activeDays: Int }

        let completionPercent: Int
        var current: Counts?
        var requirements: Counts?
    }

    let wrapped: YearReview?
    let progress: Progress?

    static let firstYear = 2024

    /// En janvier, l'année qui vient de finir.
    static func defaultYear(_ now: Date = Date(), calendar: Calendar = .current) -> Int {
        max(firstYear, calendar.component(.year, from: now) - (calendar.component(.month, from: now) == 1 ? 1 : 0))
    }
}

extension AccountApi {
    func yearReview(_ year: Int, token: String, profileId: String) async throws -> YearAnswer {
        try decode(YearAnswer.self, await send("GET", "api/wrapped/generate/\(year)?profileId=\(Self.segment(profileId))", body: nil, token: token))
    }
}

/// « Ton année sur Movix est prête », à l'accueil. Même règle que `wrappedHomeBannerYear` du site.
nonisolated enum YearAnnouncement {
    /// Année dont la carte a été fermée.
    static let closedKey = "wrapped_home_banner_closed"

    /// Année annoncée : en décembre, pour un compte sans limite d'âge dont les données sont gardées.
    static func year(_ now: Date, closed: Int, account: Bool, ageLimit: Int?, values: [String: String], calendar: Calendar = .current) -> Int? {
        let year = calendar.component(.year, from: now)
        return account && ageLimit == 0 && values[Library.dataCollectionKey] != "false" && closed != year && calendar.component(.month, from: now) == 12 ? year : nil
    }
}
