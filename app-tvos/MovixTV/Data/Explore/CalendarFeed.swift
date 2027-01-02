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
        case .movies: event.item.type == .movie
        case .series: event.item.type == .tv
        }
    }
}

/// Sorties des trente prochains jours, ou d'un mois entier, lues par étapes : la page se montre dès la première.
@Observable
final class CalendarFeed {
    enum LoadState { case loading, done, failed }

    private(set) var lists: [[CalendarEvent]] = []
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
        ReleaseCalendar.merge(lists.map { $0.filter(scope.keeps) }, from: window.from, to: window.to)
    }

    func load(_ model: AppModel) async {
        (state, partial) = (.loading, false)
        let (from, to) = window, days = span
        let shows = model.followedShows
        async let episodes = model.catalog.upcomingEpisodes(shows, from: from, to: to)
        do {
            let releases = try await model.catalog.releases(from: from, to: to).map { marked($0, model) }
            let mine = await episodes
            guard !Task.isCancelled else { return }
            lists = [mine] + releases
            state = .done
            await loadMore(model, shows, from: from, to: to, days)
        } catch {
            let mine = await episodes
            guard !Task.isCancelled else { return }
            lists = [mine]
            guard !mine.isEmpty else { return state = .failed }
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
        lists.append(alerted)
        // En premier : la sortie attendue passe avant une autre sortie du même film.
        lists.insert(movies, at: 0)
        let planned = await model.movix.animePlanning(from: days.from, to: days.to)
        let animes = await marked(model.catalog.animeReleases(planned ?? [], from: from, to: to), model)
        guard !Task.isCancelled else { return }
        lists.append(animes)
        if planned == nil { partial = true }
        let found = await model.catalog.airingShows(from: from, to: to)
        guard !Task.isCancelled else { return }
        if found.partial { partial = true }
        let others = found.shows.filter { !shows.contains($0) }
        let airing = await model.catalog.upcomingEpisodes(others, from: from, to: to, mine: false)
        guard !Task.isCancelled else { return }
        lists.append(airing)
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
    var detail: Text {
        switch kind {
        case .cinema: Text("Sortie cinéma")
        case .digital: Text("Sortie numérique")
        case .series: Text("Nouvelle série")
        case .episode(let season, let number, _, let last?) where last > number:
            Text("S\(season) É\(number)–É\(last)")
        case .episode(let season, let number, _, _): Text("S\(season) É\(number)")
        case .anime(_, let note, let time, let label):
            switch note {
            case .delayed: Text("Reporté") + Text(verbatim: " · \(label)")
            case .estimated: Text("Prévu") + Text(verbatim: " · \([time, label].compactMap { $0 }.joined(separator: " · "))")
            case nil: Text(verbatim: [time, label].compactMap { $0 }.joined(separator: " · "))
            }
        }
    }
}
