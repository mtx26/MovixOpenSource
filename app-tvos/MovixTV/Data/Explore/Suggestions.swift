import Foundation

/// Questionnaire de « Suggestions », la règle du site (`suggestionQuiz.ts`).
nonisolated enum Suggestions {
    struct Option: Hashable, Sendable {
        let value: String
        /// Genres de films TMDB.
        var genres: [Int] = []
        var length: String?
        /// Première et dernière année ; sans la dernière, jusqu'à aujourd'hui.
        var first: Int?
        var last: Int?
    }

    struct Question: Sendable {
        let id: String
        var many = false
        let options: [Option]
    }

    /// Une recherche TMDB `/discover`.
    struct Search: Sendable {
        let type: MediaType
        let page: Int
        let params: [String: String]

        var spec: RowSpec { RowSpec(id: "suggestion", title: "", path: "/discover/\(type.path)", type: type, params: params) }
    }

    static let questions: [Question] = [
        Question(id: "mood", options: [
            Option(value: "happy", genres: [35, 12, 16]), Option(value: "sad", genres: [18, 10749]),
            Option(value: "relaxed", genres: [35, 10751, 99]), Option(value: "excited", genres: [28, 12, 53]),
        ]),
        Question(id: "company", options: [
            Option(value: "alone", genres: [53, 9648, 27, 878]), Option(value: "partner", genres: [10749, 35, 18]),
            Option(value: "friends", genres: [35, 28, 12, 27]), Option(value: "family", genres: [10751, 16, 12, 14]),
        ]),
        Question(id: "genres", many: true, options: [
            Option(value: "action", genres: [28]), Option(value: "adventure", genres: [12]), Option(value: "animation", genres: [16]),
            Option(value: "comedy", genres: [35]), Option(value: "crime", genres: [80]), Option(value: "documentary", genres: [99]),
            Option(value: "drama", genres: [18]), Option(value: "family", genres: [10751]), Option(value: "fantasy", genres: [14]),
            Option(value: "history", genres: [36]), Option(value: "horror", genres: [27]), Option(value: "music", genres: [10402]),
            Option(value: "mystery", genres: [9648]), Option(value: "romance", genres: [10749]), Option(value: "scifi", genres: [878]),
            Option(value: "thriller", genres: [53]), Option(value: "war", genres: [10752]), Option(value: "western", genres: [37]),
        ]),
        Question(id: "duration", options: [
            Option(value: "any"), Option(value: "short", length: "short"), Option(value: "medium", length: "medium"),
            Option(value: "long", length: "long"), Option(value: "series", length: "series"),
        ]),
        Question(id: "era", options: [
            Option(value: "recent", first: 2020), Option(value: "modern", first: 2010, last: 2019), Option(value: "2000s", first: 2000, last: 2009),
            Option(value: "90s", first: 1990, last: 1999), Option(value: "80s", first: 1980, last: 1989),
            Option(value: "classic", first: 1900, last: 1979), Option(value: "any"),
        ]),
        Question(id: "intention", options: [
            Option(value: "learn", genres: [99, 36, 878]), Option(value: "escape", genres: [14, 12, 878, 10752]),
            Option(value: "laugh", genres: [35, 10402]), Option(value: "netflix", genres: [10749, 18, 53]),
        ]),
    ]

    /// TMDB classe autrement les genres des séries ; un genre absent d'ici n'y existe pas.
    private static let tvGenres = [16: 16, 18: 18, 35: 35, 37: 37, 80: 80, 99: 99, 9648: 9648, 10751: 10751,
                                   12: 10759, 28: 10759, 14: 10765, 878: 10765, 10752: 10768]
    private static let runtimes = [
        "short": ["with_runtime.lte": "90"],
        "medium": ["with_runtime.gte": "90", "with_runtime.lte": "120"],
        "long": ["with_runtime.gte": "120"],
    ]

    /// Recherches à essayer dans l'ordre, jusqu'au premier titre qui convient : les trois genres les plus cités, puis le premier seul.
    static func searches(_ answers: [Option], now: Date = Date()) -> [Search] {
        let length = answers.lazy.compactMap(\.length).first
        let era = answers.first { $0.first != nil }
        let type: MediaType = length == "series" ? .tv : .movie
        let count = Dictionary(answers.flatMap(\.genres).compactMap { type == .tv ? tvGenres[$0] : $0 }.map { ($0, 1) }, uniquingKeysWith: +)
        let genres = count.sorted { ($1.value, $0.key) < ($0.value, $1.key) }.prefix(3).map(\.key)
        let date = type == .movie ? "primary_release_date" : "first_air_date"
        let today = RowSpec.isoDay(now)
        var base = ["sort_by": "popularity.desc", "include_adult": "false"]
        base["\(date).lte"] = era?.last.map { min("\($0)-12-31", today) } ?? today
        if let first = era?.first { base["\(date).gte"] = "\(first)-01-01" }
        base.merge(length.flatMap { runtimes[$0] } ?? [:]) { $1 }
        func search(_ ids: [Int], votes: Int, page: Int) -> Search {
            var params = base
            params["vote_count.gte"] = String(votes)
            if !ids.isEmpty { params["with_genres"] = ids.map(String.init).joined(separator: ",") }
            return Search(type: type, page: page, params: params)
        }
        return (1...3).map { search(genres, votes: 50, page: $0) } + (genres.count > 1 ? [search([genres[0]], votes: 100, page: 1)] : [])
    }
}
