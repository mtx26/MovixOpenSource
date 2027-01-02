import Observation
import SwiftUI

/// Filtre du calendrier.
enum CalendarScope: CaseIterable, Hashable {
    case all, mine, movies, series

    var label: LocalizedStringKey {
        switch self {
        case .all: "Tout"
        case .mine: "Mes titres"
        case .movies: "Films"
        case .series: "Séries"
        }
    }

    func keeps(_ event: CalendarEvent) -> Bool {
        switch self {
        case .all: true
        case .mine: event.mine
        case .movies: event.medium == .movie
        case .series: event.medium == .tv
        }
    }
}

/// Sorties des trente prochains jours, ou d'un mois entier, lues par étapes : la page se montre dès la première.
@Observable
final class CalendarFeed {
    enum LoadState { case loading, done, failed }

    private(set) var lists: [(source: CalendarSource, events: [CalendarEvent])] = []
    private(set) var state = LoadState.loading
    /// Une source n'a pas répondu : il manque ses lignes.
    private(set) var partial = false

    /// Mois montré ; `nil` : les trente prochains jours.
    var month: Date?

    private var span: (from: Date, to: Date) {
        guard let month, let whole = Calendar.current.dateInterval(of: .month, for: month) else {
            return (Date(), Date().addingTimeInterval(Double(ReleaseCalendar.days) * 86_400))
        }
        return (whole.start, whole.end.addingTimeInterval(-1))
    }

    var window: (from: String, to: String) { (RowSpec.isoDay(span.from), RowSpec.isoDay(span.to)) }

    func days(_ scope: CalendarScope) -> [(day: String, events: [CalendarEvent])] {
        days { _, event in scope.keeps(event) }
    }

    /// Une sortie connue de plusieurs sources reste montrée tant que l'une d'elles est gardée.
    func days(keeping keeps: (CalendarSource, CalendarEvent) -> Bool) -> [(day: String, events: [CalendarEvent])] {
        ReleaseCalendar.merge(lists.map { list in list.events.filter { keeps(list.source, $0) } }, from: window.from, to: window.to)
    }

    /// Dates personnelles ; l'iPhone les montre à part, avec de quoi les changer.
    private func personal(_ model: AppModel, from: String, to: String) async -> [(source: CalendarSource, events: [CalendarEvent])] {
        #if os(tvOS)
        let all = CalendarEntry.read(model.store[CalendarEntry.key]).flatMap { $0.events(from: from, to: to) }
        // Sans fiche liée, rien à vérifier : c'est le texte du profil.
        let linked = await model.catalog.allowedOnly(all.filter { $0.item.id != 0 }) { TitleRef(type: $0.item.type, id: $0.item.id) }
        let events = all.filter { $0.item.id == 0 } + linked
        return events.isEmpty ? [] : [(.custom, events)]
        #else
        return []
        #endif
    }

    /// Épisodes des séries suivies, à la fois d'« À voir » et de « Reprendre » pour certaines.
    private func followed(_ episodes: [CalendarEvent], _ model: AppModel) -> [(source: CalendarSource, events: [CalendarEvent])] {
        let listed = Set(Library.entries(model.store.values, .watchlist, .tv).map(\.id)), watching = Set(model.continueWatching.filter { $0.type == .tv }.map(\.id))
        return [(.watchlistEpisodes, episodes.filter { listed.contains($0.item.id) }), (.continueWatching, episodes.filter { watching.contains($0.item.id) })]
    }

    func load(_ model: AppModel) async {
        (state, partial) = (.loading, false)
        let (from, to) = window, days = span
        let shows = model.followedShows
        async let episodes = model.catalog.upcomingEpisodes(shows, from: from, to: to)
        let own = await personal(model, from: from, to: to)
        do {
            let releases = try await model.catalog.releases(from: from, to: to).map { marked($0, model) }
            let mine = await episodes
            guard !Task.isCancelled else { return }
            lists = own + followed(mine, model) + releases.map { (source: CalendarSource.newReleases, events: $0) }
            state = .done
            await loadMore(model, shows, from: from, to: to, days)
        } catch {
            let mine = await episodes
            guard !Task.isCancelled else { return }
            lists = own + followed(mine, model)
            guard !mine.isEmpty || !own.isEmpty else { return state = .failed }
            // Les épisodes suivis suffisent ; la page dit qu'il manque le reste.
            (state, partial) = (.done, true)
            await loadMore(model, shows, from: from, to: to, days)
        }
    }

    /// Le plus long, une fois la page déjà montrée : alertes, animés et séries populaires non suivies.
    private func loadMore(_ model: AppModel, _ shows: [Int], from: String, to: String, _ days: (from: Date, to: Date)) async {
        let alerted = await model.catalog.alertedEpisodes(Library.alerts(model.store.values), from: from, to: to)
        let movies = await model.catalog.alertedMovies(model.store[ReleaseAlerts.moviesKey], from: from, to: to)
        guard !Task.isCancelled else { return }
        lists.append((.alerts, alerted))
        // En premier : la sortie attendue passe avant une autre sortie du même film.
        lists.insert((.alerts, movies), at: 0)
        let awaited = Library.entries(model.store.values, .watchlist, .movie).prefix(100).map(\.id)
        let listed = await model.catalog.watchlistMovies(awaited, from: from, to: to)
        guard !Task.isCancelled else { return }
        lists.append((.watchlistMovies, listed))
        let planned = await model.movix.animePlanning(from: days.from, to: days.to)
        let animes = await marked(model.catalog.animeReleases(planned ?? [], from: from, to: to), model)
        guard !Task.isCancelled else { return }
        lists.append((.animeReleases, animes))
        if planned == nil { partial = true }
        let found = await model.catalog.airingShows(from: from, to: to)
        guard !Task.isCancelled else { return }
        if found.partial { partial = true }
        let others = found.shows.filter { !shows.contains($0) }
        let airing = await model.catalog.upcomingEpisodes(others, from: from, to: to, mine: false)
        guard !Task.isCancelled else { return }
        // Une série suivie et en diffusion appartient aux deux sources.
        let popular = Set(found.shows)
        let known = lists.filter { $0.source == .watchlistEpisodes || $0.source == .continueWatching }.flatMap(\.events)
        lists.append((.airingEpisodes, airing + known.filter { popular.contains($0.item.id) }))
    }

    /// Titres d'« À voir » : en tête de leur jour.
    private func marked(_ events: [CalendarEvent], _ model: AppModel) -> [CalendarEvent] {
        let followed = Set(model.entries(.watchlist).map { "\($0.type):\($0.id)" })
        return events.map { event in
            var event = event
            event.mine = followed.contains(event.item.key)
            return event
        }
    }
}

extension CalendarEvent {
    /// `values` : bibliothèque du profil, pour l'anti-spoil.
    func detail(_ values: [String: String]) -> Text {
        switch kind {
        case .cinema: return Text("Sortie cinéma")
        case .digital: return Text("Sortie numérique")
        case .series: return Text("Nouvelle série")
        case .episode(let season, let number, _, let last?) where last > number:
            return Text("S\(season) É\(number)–É\(last)")
        case .episode(let season, let number, let name, _):
            let place = Text("S\(season) É\(number)")
            return Episode.name(name, show: item.id, season: season, number: number, values: values)
                .map { place + Text(verbatim: " · \($0)") } ?? place
        case .own(_, let time, let custom):
            let name = custom.map { Text(verbatim: $0) } ?? Text(category.label)
            return time.map { Text(verbatim: "\($0) · ") + name } ?? name
        case .anime(_, let note, let time, let label):
            let line = Text(verbatim: [time, label].compactMap { $0 }.joined(separator: " · "))
            guard let note else { return line }
            return line + Text(verbatim: " · ") + (note == .delayed ? Text("Reporté") : Text("Prévu"))
        }
    }
}
