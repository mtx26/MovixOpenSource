import Foundation

/// Sortie d'un jour : film, nouvelle série ou épisode d'une série suivie.
nonisolated struct CalendarEvent: Sendable, Hashable, Identifiable {
    enum Kind: Hashable, Sendable {
        case cinema, digital, series
        /// `last` : dernier épisode, quand plusieurs sortent le même jour.
        case episode(season: Int, number: Int, name: String, last: Int? = nil)
        /// Sortie annoncée par anime-sama ; `id` : œuvre, saison et langue.
        case anime(id: String, note: AnimeNote?, time: String?, label: String)
    }

    enum AnimeNote: Hashable, Sendable {
        case delayed
        /// Recopiée de la semaine d'avant : pas encore annoncée.
        case estimated
    }

    /// `AAAA-MM-JJ`.
    var day: String
    var item: MediaItem
    var kind: Kind
    /// Titre de Ma liste, des favoris, des alertes ou de « Reprendre ».
    var mine: Bool

    var id: String {
        switch kind {
        case .episode(let season, let number, _, _): "\(item.key):\(season):\(number)"
        case .anime(let id, _, _, _): "\(id):\(day)"
        default: item.key
        }
    }
}

nonisolated enum ReleaseCalendar {
    static let days = 30

    /// Un titre une seule fois (la première liste l'emporte), triés par jour, titres suivis d'abord.
    static func merge(_ lists: [[CalendarEvent]], from: String, to: String) -> [(day: String, events: [CalendarEvent])] {
        var seen = Set<String>()
        let kept = lists.joined().filter { $0.day >= from && $0.day <= to && seen.insert($0.id).inserted }
        let byDay = Dictionary(grouping: kept, by: \.day)
        return byDay.keys.sorted().map { day in
            (day, grouped(byDay[day]!.filter(\.mine) + byDay[day]!.filter { !$0.mine }))
        }
    }

    /// Plusieurs épisodes d'une saison le même jour : une seule carte, comme sur le site.
    private static func grouped(_ events: [CalendarEvent]) -> [CalendarEvent] {
        var all: [CalendarEvent] = [], places: [String: Int] = [:]
        for event in events {
            guard case .episode(let season, let number, _, _) = event.kind else { all.append(event); continue }
            let key = "\(event.item.key):\(season)"
            guard let place = places[key], case .episode(_, let first, let name, let last) = all[place].kind else {
                places[key] = all.count
                all.append(event)
                continue
            }
            let numbers = [first, last ?? first, number]
            all[place].kind = .episode(season: season, number: numbers.min()!, name: name, last: numbers.max()!)
        }
        return all
    }

    /// Nom du jour montré : « Mercredi 30 décembre ».
    static func label(_ day: String, locale: Locale) -> String {
        date(day)?.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(locale)).capitalizedFirst ?? day
    }

    /// « sort aujourd'hui », « sort demain », « sort le 12 janvier » : une alerte peut être montrée des jours avant.
    static func outOn(_ day: String, now: Date = Date(), locale: Locale = L10n.locale, bundle: Bundle = L10n.bundle) -> String {
        if day == RowSpec.isoDay(now) { return String(localized: "sort aujourd'hui", bundle: bundle) }
        if day == RowSpec.isoDay(now.addingTimeInterval(86_400)) { return String(localized: "sort demain", bundle: bundle) }
        let name = date(day)?.formatted(.dateTime.day().month(.wide).locale(locale)) ?? day
        return String(localized: "sort le \(name)", bundle: bundle)
    }

    /// « Diffusion prévue le 13 janv. 2027 » ; `nil` pour un épisode sorti (dès le jour même) ou sans date lisible.
    static func scheduled(_ day: String?, today: String = RowSpec.isoDay(Date()), locale: Locale = L10n.locale, bundle: Bundle = L10n.bundle) -> String? {
        shortDate(day, after: today, locale: locale).map { String(localized: "Diffusion prévue le \($0)", bundle: bundle) }
    }

    /// « Sortie prévue le 13 janv. 2027 » ; `nil` pour un film sorti ou sans date lisible.
    static func releasing(_ day: String?, today: String = RowSpec.isoDay(Date()), locale: Locale = L10n.locale, bundle: Bundle = L10n.bundle) -> String? {
        shortDate(day, after: today, locale: locale).map { String(localized: "Sortie prévue le \($0)", bundle: bundle) }
    }

    /// « 13 janv. 2027 », si ce jour vient après `today`.
    static func shortDate(_ day: String?, after today: String, locale: Locale) -> String? {
        guard let day, day > today else { return nil }
        return date(day)?.formatted(.dateTime.day().month(.abbreviated).year().locale(locale))
    }

    private static func date(_ day: String) -> Date? {
        let parser = DateFormatter()
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.dateFormat = "yyyy-MM-dd"
        return parser.date(from: day)
    }
}

nonisolated extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}

extension Catalog {
    /// Sorties de `from` à `to` : cinéma, plateformes, nouvelles séries.
    func releases(from: String, to: String) async throws -> [[CalendarEvent]] {
        func query(_ path: String, _ params: [String: String], _ kind: CalendarEvent.Kind, pages: Int) async throws -> [CalendarEvent] {
            var events: [CalendarEvent] = []
            for page in 1...pages {
                let found = try await client.list(path: path, params: params.merging(["sort_by": "popularity.desc"]) { $1 }, page: page)
                events += found.results.compactMap { raw in
                    guard let day = raw.releaseDate ?? raw.firstAirDate, raw.posterPath != nil,
                          let item = raw.toMediaItem(fallback: path.hasSuffix("tv") ? .tv : .movie) else { return nil }
                    return CalendarEvent(day: day, item: item, kind: kind, mine: false)
                }
                if page >= found.totalPages { break }
            }
            return await allowedOnly(events) { TitleRef(type: $0.item.type, id: $0.item.id, adult: $0.item.adult) }
        }
        let window = ["release_date.gte": from, "release_date.lte": to, "region": "FR"]
        async let cinema = query("/discover/movie", window.merging(["with_release_type": "3|2"]) { $1 }, .cinema, pages: 3)
        async let digital = query("/discover/movie", window.merging(["with_release_type": "4|5"]) { $1 }, .digital, pages: 2)
        // Sans les journaux, talk-shows et feuilletons quotidiens.
        async let series = query("/discover/tv", ["first_air_date.gte": from, "first_air_date.lte": to, "without_genres": "10763,10766,10767"],
                                 .series, pages: 2)
        return try await [cinema, digital, series]
    }

    /// Séries populaires ou connues qui diffusent un épisode dans la période, suivies ou non.
    func airingShows(from: String, to: String) async -> [Int] {
        func ids(_ sort: String) async -> [Int] {
            var found: [Int] = []
            for page in 1...2 {
                let list = try? await client.list(path: "/discover/tv", params: [
                    "air_date.gte": from, "air_date.lte": to, "sort_by": sort, "include_adult": "false",
                    // Sans les journaux, talk-shows, téléréalités et feuilletons quotidiens.
                    "without_genres": "10763,10767,10764,10766",
                ], page: page)
                found += list?.results.filter { $0.posterPath != nil }.compactMap { $0.toMediaItem(fallback: .tv) }
                    // Un titre écrit dans un autre alphabet n'a pas été traduit : personne ici ne le cherche.
                    .filter { $0.title.contains { $0.isLetter && $0.unicodeScalars.allSatisfy { $0.value < 0x250 } } }.map(\.id) ?? []
            }
            return found
        }
        // La popularité grimpe après une sortie, pas avant : le nombre de votes dit quelle série est connue.
        async let popular = ids("popularity.desc")
        async let known = ids("vote_count.desc")
        var seen = Set<Int>()
        return await (Array(popular.prefix(40)) + known).filter { seen.insert($0).inserted }
    }

    /// Sorties du planning d'anime-sama ; sans fiche TMDB, une ligne ne mènerait nulle part.
    func animeReleases(_ entries: [AnimePlanning.Entry], from: String, to: String) async -> [CalendarEvent] {
        let events = entries.compactMap { $0.event(from: from, to: to) }
        return await allowedOnly(events) { TitleRef(type: $0.item.type, id: $0.item.id, adult: $0.item.adult) }
    }

    /// Prochains épisodes de ces séries ; une série illisible est ignorée.
    func upcomingEpisodes(_ shows: [Int], from: String, to: String, mine: Bool = true) async -> [CalendarEvent] {
        var events: [CalendarEvent] = []
        for start in stride(from: 0, to: shows.count, by: 6) {
            let found = await withTaskGroup(of: (Int, [CalendarEvent]).self) { group in
                for (place, id) in shows[start..<min(start + 6, shows.count)].enumerated() {
                    group.addTask {
                        guard let details = try? await self.details(type: .tv, id: id), !details.ended, let last = details.seasonNumbers.last else { return (place, []) }
                        var found: [CalendarEvent] = []
                        // La prochaine saison existe souvent sans épisode daté : l'avant-dernière peut être en cours.
                        for season in Set([last, max(1, last - 1)]).sorted() {
                            for e in (try? await self.episodes(tvId: id, season: season)) ?? [] {
                                guard let day = e.airDate, day >= from, day <= to else { continue }
                                found.append(CalendarEvent(day: day, item: details.item,
                                                           kind: .episode(season: season, number: e.number, name: e.title), mine: mine))
                            }
                        }
                        return (place, found)
                    }
                }
                var byPlace: [Int: [CalendarEvent]] = [:]
                for await (place, events) in group { byPlace[place] = events }
                return byPlace
            }
            // L'ordre des séries suivies, pas celui des réponses, qui change d'une ouverture à l'autre.
            for place in found.keys.sorted() { events += found[place] ?? [] }
        }
        return await allowedOnly(events) { TitleRef(type: .tv, id: $0.item.id, adult: $0.item.adult) }
    }
}

/// Planning d'anime-sama relu par la Main API (`/anime/planning`).
nonisolated struct AnimePlanning: Decodable, Sendable {
    struct Title: Decodable, Sendable { var type: String; var id: Int }

    struct Entry: Decodable, Sendable {
        var day: String
        var slug: String
        var name: String
        var seasonPath: String
        var lang: String
        var releaseAt: Double?
        var label: String?
        var state: String?
        var estimated: Bool?
        var tmdb: Title?
        var posterPath: String?

        /// L'heure est celle d'ici : une sortie de 23 h 30 à Paris tombe le lendemain plus à l'est.
        func event(from: String, to: String, in zone: TimeZone = .current) -> CalendarEvent? {
            guard let tmdb else { return nil }
            let released = releaseAt.map { Date(timeIntervalSince1970: $0) }
            let day = released.map { RowSpec.isoDay($0, in: zone) } ?? day
            guard day >= from, day <= to else { return nil }
            var style = Date.FormatStyle(date: .omitted, time: .shortened, locale: L10n.locale)
            style.timeZone = zone
            let note: CalendarEvent.AnimeNote? = state == "delayed" ? .delayed : estimated == true ? .estimated : nil
            // « Saison 1 · Épisode 6 » : la saison ne tient pas sous l'affiche.
            let short = (label ?? "").components(separatedBy: " · ").last ?? ""
            return CalendarEvent(day: day,
                                 item: MediaItem(id: tmdb.id, type: tmdb.type == "movie" ? .movie : .tv, title: name, posterPath: posterPath,
                                                 backdropPath: nil, overview: "", rating: nil, year: nil),
                                 kind: .anime(id: "\(slug):\(seasonPath):\(lang)", note: note, time: released?.formatted(style),
                                              label: [short, lang.uppercased()].filter { !$0.isEmpty }.joined(separator: " · ")),
                                 mine: false)
        }
    }

    var entries: [Lenient<Entry>]
}

extension MovixApi {
    /// `nil` : panne. Un jour de marge de chaque côté, le tri se fait ensuite sur la date d'ici.
    func animePlanning(from: Date, to: Date) async -> [AnimePlanning.Entry]? {
        let query = ["from": RowSpec.isoDay(from.addingTimeInterval(-86_400)), "to": RowSpec.isoDay(to.addingTimeInterval(86_400))]
        guard let (data, code) = try? await request("GET", "anime/planning", query: query), code == 200 else { return nil }
        return (try? JSONDecoder().decode(AnimePlanning.self, from: data))?.entries.compactMap(\.value)
    }
}

// MARK: - Alertes

/// Alerte de sortie d'un épisode, au format du site (`episodeReleaseAlerts`).
nonisolated struct EpisodeAlert: Sendable, Equatable, Identifiable {
    var id: String
    var showId: Int
    var showName: String
    var season: Int
    var episode: Int
    var airDate: String
}

nonisolated extension Library {
    static let alertsKey = "episodeReleaseAlerts"

    /// Séries suivies, la règle du site : « À voir » et reprises. Un favori seul ne compte pas, une alerte vaut pour son épisode.
    static func followedShows(_ values: [String: String], watching: [Int] = []) -> [Int] {
        var seen = Set<Int>()
        let listed = entries(values, .watchlist, .tv).map(\.id)
        return (Array(listed.prefix(100)) + watching.prefix(100)).filter { seen.insert($0).inserted }
    }

    static func alertId(_ showId: Int, _ season: Int, _ episode: Int) -> String { "\(showId)_s\(season)_e\(episode)" }

    private static func alertMap(_ values: [String: String]) -> [String: [String: Any]] {
        (json(values[alertsKey]) as? [String: Any] ?? [:]).compactMapValues { $0 as? [String: Any] }
    }

    private static func int(_ any: Any?) -> Int? { (any as? NSNumber)?.intValue ?? (any as? String).flatMap { Int($0) } }

    static func alerts(_ values: [String: String]) -> [EpisodeAlert] {
        return alertMap(values).compactMap { id, raw in
            guard let show = int(raw["showId"]), let season = int(raw["season"]), let episode = int(raw["episode"]),
                  let date = raw["airDate"] as? String else { return nil }
            return EpisodeAlert(id: id, showId: show, showName: raw["showName"] as? String ?? "", season: season, episode: episode,
                                airDate: String(date.prefix(10)))
        }.sorted { ($0.airDate, $0.id) < ($1.airDate, $1.id) }
    }

    /// Prévenue un jour avant la sortie, comme sur le site.
    static func toggleAlert(_ values: [String: String], show: MediaItem, season: Int, episode: Episode, airDate: String,
                            now: String = now()) -> [String: String?] {
        var map = alertMap(values)
        let id = alertId(show.id, season, episode.number)
        if map.removeValue(forKey: id) == nil {
            var alert: [String: Any] = ["id": id, "showId": String(show.id), "showName": show.title, "season": season, "episode": episode.number,
                                        "airDate": airDate, "notifyBeforeDays": 1, "createdAt": now, "dismissed": false]
            if !episode.title.isEmpty { alert["episodeName"] = episode.title }
            map[id] = alert
        }
        return [alertsKey: text(map)]
    }

    /// Alertes à montrer maintenant, et la liste mise à jour : celles d'un
    /// épisode sorti hier ou avant partent, une alerte montrée attend 12 h.
    static func dueAlerts(_ values: [String: String], now date: Date = Date(), in zone: TimeZone = .current) -> (due: [EpisodeAlert], changes: [String: String?]) {
        var map = alertMap(values)
        let before = map.count
        let today = RowSpec.isoDay(date, in: zone)
        var due: [EpisodeAlert] = []
        for alert in alerts(values) {
            guard alert.airDate >= today else { map[alert.id] = nil; continue }
            let raw = map[alert.id] ?? [:]
            if raw["dismissed"] as? Bool == true { continue }
            let days = (raw["notifyBeforeDays"] as? NSNumber)?.doubleValue ?? 0
            guard RowSpec.isoDay(date.addingTimeInterval(days * 86_400), in: zone) >= alert.airDate else { continue }
            if let last = raw["lastNotified"] as? String, last > iso(date.addingTimeInterval(-12 * 3600)) { continue }
            due.append(alert)
            map[alert.id]?["lastNotified"] = iso(date)
        }
        return (due, due.isEmpty && map.count == before ? [:] : [alertsKey: text(map)])
    }
}
