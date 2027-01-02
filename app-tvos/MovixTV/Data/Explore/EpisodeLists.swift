import Foundation

/// Listes d'épisodes d'une série : TMDB, TVmaze (21 chapitres au lieu de 10 épisodes) ou le découpage de Netflix.
/// Mêmes règles et mêmes réglages que `tvmazeEpisodes.ts` du site.
nonisolated struct EpisodeLists: Sendable {
    /// Liste montrée.
    enum Kind: String, CaseIterable, Sendable {
        case tmdb, tvmaze, netflix

        var name: String {
            switch self {
            case .tmdb: "TMDB"
            case .tvmaze: "TVmaze"
            case .netflix: "Netflix"
            }
        }
    }

    /// Choix enregistré. `tvmaze` : seulement quand ses numéros vont avec ceux de TMDB ; `tvmaze_all` : toujours.
    private enum Source: String { case tvmaze, all = "tvmaze_all", tmdb, netflix }

    struct Listed: Sendable {
        var season: Int
        var episode: Episode
    }

    static let key = "settings_episode_list_source"
    static func key(_ show: Int) -> String { "\(key)_tv_\(show)" }

    var tmdb: [Int: Int]
    var tvmaze: [Listed] = []
    var netflix: [Listed] = []
    var onNetflix = false

    private func list(_ kind: Kind) -> [Listed] {
        switch kind {
        case .tmdb: []
        case .tvmaze: tvmaze
        case .netflix: netflix
        }
    }

    func episodes(_ kind: Kind, season: Int) -> [Episode] {
        list(kind).filter { $0.season == season }.map(\.episode).sorted { $0.number < $1.number }
    }

    private static func counts(_ list: [Listed]) -> [Int: Int] { Dictionary(grouping: list, by: \.season).mapValues(\.count) }

    private var knownTmdb: [Int: Int] { tmdb.filter { $0.key >= 1 && $0.value > 0 } }

    /// Listes à proposer : TMDB, et celles qui comptent autrement.
    var options: [Kind] {
        Kind.allCases.filter { $0 == .tmdb || (!list($0).isEmpty && Self.counts(list($0)) != knownTmdb) }
    }

    /// Mêmes saisons, et au moins un épisode de plus sur TVmaze : sinon les sources, numérotées comme TMDB, ne suivraient pas.
    private var compatible: Bool {
        let found = Self.counts(tvmaze), known = knownTmdb
        return !known.isEmpty && Set(found.keys) == Set(known.keys)
            && known.allSatisfy { found[$0.key] ?? 0 >= $0.value } && found != known
    }

    private static func global(_ values: [String: String]) -> Source {
        let source = values[key].flatMap(Source.init)
        return source == .netflix ? .tvmaze : source ?? .tvmaze
    }

    private func resolve(_ source: Source, _ values: [String: String]) -> Kind {
        switch source {
        case .netflix: netflix.isEmpty ? resolve(Self.global(values), values) : .netflix
        case .tvmaze: compatible ? .tvmaze : .tmdb
        case .all: tvmaze.isEmpty ? .tmdb : .tvmaze
        case .tmdb: .tmdb
        }
    }

    /// Une série Netflix suit d'office son découpage, sauf avec le choix général « TMDB ».
    private func usual(_ values: [String: String]) -> Kind {
        let source = Self.global(values)
        return source != .tmdb && onNetflix && !netflix.isEmpty ? .netflix : resolve(source, values)
    }

    /// Liste d'une série : son propre choix, sinon le choix général.
    func kind(_ show: Int, _ values: [String: String]) -> Kind {
        values[Self.key(show)].flatMap(Source.init).map { resolve($0, values) } ?? usual(values)
    }

    /// Valeur à enregistrer pour montrer `kind` ; `nil` : le choix général y mène déjà.
    func choice(_ kind: Kind, _ values: [String: String]) -> String? {
        if usual(values) == kind { return nil }
        return switch kind {
        case .tmdb: Source.tmdb.rawValue
        case .tvmaze: Source.all.rawValue
        case .netflix: Source.netflix.rawValue
        }
    }

    /// Saisons et épisodes que montre une liste, sans les épisodes spéciaux.
    func size(_ kind: Kind) -> (seasons: Int, episodes: Int) {
        let counts = Self.counts(list(kind))
        let shown = (kind == .netflix && !counts.isEmpty ? counts : tmdb.merging(counts) { $1 }).filter { $0.key > 0 && $0.value > 0 }
        return (shown.count, shown.values.reduce(0, +))
    }

    /// Saisons, nombres d'épisodes et dernier épisode sorti de la liste montrée.
    func apply(_ kind: Kind, to details: inout Details, today: String = RowSpec.isoDay(Date())) {
        guard kind != .tmdb else { return }
        let list = list(kind), counts = Self.counts(list), ended = details.ended
        let aired = list.filter { $0.episode.airDate.map { $0 <= today } ?? ended }
        // TVmaze complète TMDB ; Netflix remplace toutes ses saisons.
        let kept = kind == .netflix ? [:] : details.episodeCounts.filter { counts[$0.key] == nil }
        let started = details.startedSeasons.filter { kept[$0] != nil }
        let last = details.lastAired.flatMap { kept[$0.season] == nil ? nil : $0 }
        details.seasonNumbers = Set(details.seasonNumbers.filter { kept[$0] != nil } + counts.keys).sorted()
        details.startedSeasons = started.union(aired.map(\.season))
        details.episodeCounts = kept.merging(counts) { $1 }
        details.airedCount = aired.count + started.reduce(0) { $0 + (kept[$1] ?? 0) }
        details.lastAired = (aired.map { ($0.season, $0.episode.number) } + [last].compactMap { $0 }.map { ($0.season, $0.episode) })
            .max { $0 < $1 }.map { (season: $0.0, episode: $0.1) } ?? details.lastAired
    }
}

// MARK: TVmaze

nonisolated extension EpisodeLists {
    private struct Named: Decodable, Sendable { var name: String? }

    private struct Show: Decodable {
        struct Externals: Decodable { var imdb: String?, thetvdb: Int? }
        var id: Int
        var externals: Externals?
        var webChannel: Named?
        var network: Named?
    }

    private struct Alternate: Decodable, Sendable {
        var id: Int
        var webChannel: Named?
        var premiere: Bool?
        enum CodingKeys: String, CodingKey { case id, webChannel, premiere = "streaming_premiere" }
    }

    private struct Entry: Decodable, Sendable {
        struct Picture: Decodable, Sendable { var original: String?, medium: String? }
        struct Embedded: Decodable, Sendable { var episodes: [Lenient<Entry>]? }
        var season: Int?
        var number: Int?
        var name: String?
        var airdate: String?
        var runtime: Int?
        var image: Picture?
        var summary: String?
        var embedded: Embedded?
        enum CodingKeys: String, CodingKey { case season, number, name, airdate, runtime, image, summary, embedded = "_embedded" }
    }

    /// `nil` : série inconnue de TVmaze, ou TVmaze en panne ; TMDB reste alors la seule liste.
    static func load(imdb: String?, tvdb: Int?, tmdb: [Int: Int], session: URLSession = .shared) async -> EpisodeLists? {
        guard let show = await show(imdb: imdb, tvdb: tvdb, session) else { return nil }
        async let netflix = netflix(show.id, session)
        guard let data = await Airing.get("shows/\(show.id)/episodes", session) else { return nil }
        return EpisodeLists(tmdb: tmdb, tvmaze: entries(data), netflix: await netflix,
                            onNetflix: [show.webChannel, show.network].contains { $0?.name == "Netflix" })
    }

    private static func show(imdb: String?, tvdb: Int?, _ session: URLSession) async -> Show? {
        if let imdb, imdb.wholeMatch(of: /tt\d+/) != nil, let data = await Airing.get("lookup/shows?imdb=\(imdb)", session) {
            return (try? JSONDecoder().decode(Show.self, from: data)).flatMap { $0.externals?.imdb == imdb ? $0 : nil }
        }
        guard let tvdb, tvdb > 0, let data = await Airing.get("lookup/shows?thetvdb=\(tvdb)", session) else { return nil }
        return (try? JSONDecoder().decode(Show.self, from: data)).flatMap { $0.externals?.thetvdb == tvdb ? $0 : nil }
    }

    /// La liste de mise en ligne d'abord, sinon une autre liste de Netflix.
    private static func netflix(_ show: Int, _ session: URLSession) async -> [Listed] {
        guard let data = await Airing.get("shows/\(show)/alternatelists", session), let id = netflixList(data),
              let list = await Airing.get("alternatelists/\(id)/alternateepisodes?embed=episodes", session) else { return [] }
        return entries(list)
    }

    static func netflixList(_ data: Data) -> Int? {
        let lists = ((try? JSONDecoder().decode([Lenient<Alternate>].self, from: data)) ?? []).compactMap(\.value).filter { $0.webChannel?.name == "Netflix" }
        return (lists.first { $0.premiere == true } ?? lists.first)?.id
    }

    /// Titre, résumé et image viennent de l'épisode d'origine ; numéro et date, de la liste.
    static func entries(_ data: Data) -> [Listed] {
        ((try? JSONDecoder().decode([Lenient<Entry>].self, from: data)) ?? []).compactMap(\.value).compactMap { entry in
            guard let season = entry.season, season >= 1, let number = entry.number, number >= 1 else { return nil }
            let text = entry.embedded?.episodes?.lazy.compactMap(\.value).first ?? entry
            return Listed(season: season, episode: Episode(
                number: number, title: text.name ?? "",
                overview: (text.summary ?? "").replacing(/<[^>]*>/, with: "").trimmingCharacters(in: .whitespacesAndNewlines),
                stillPath: (text.image?.original ?? text.image?.medium).flatMap { $0.hasPrefix("https://") ? $0 : nil },
                runtime: text.runtime, airDate: entry.airdate.flatMap { $0.isEmpty ? nil : $0 }
            ))
        }
    }
}
