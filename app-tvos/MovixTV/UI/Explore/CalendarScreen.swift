import SwiftUI

/// Calendrier des trente prochains jours : épisodes des séries suivies, cinéma, plateformes, nouvelles séries.
struct CalendarScreen: View {
    private enum Scope: CaseIterable, Hashable {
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

    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @State private var scope = Scope.all
    @State private var lists: [[CalendarEvent]] = []
    @State private var state = LoadState.loading
    @FocusState private var card: String?

    private enum LoadState { case loading, done, failed }

    private var window: (from: String, to: String) {
        (RowSpec.isoDay(Date()), RowSpec.isoDay(Date().addingTimeInterval(Double(ReleaseCalendar.days) * 86_400)))
    }

    var body: some View {
        let days = ReleaseCalendar.merge(lists.map { $0.filter(scope.keeps) }, from: window.from, to: window.to)
        ZStack {
            Theme.background.ignoresSafeArea()
            ScrollView(.vertical) {
                LazyVStack(alignment: .leading, spacing: 28) {
                    ScreenTitle(text: Text("Calendrier"))
                    HStack(spacing: Theme.Layout.choiceSpacing) {
                        ForEach(Scope.allCases, id: \.self) { value in
                            Button { scope = value } label: { Text(value.label) }.buttonStyle(PillButtonStyle(selected: value == scope, compact: true))
                        }
                    }
                    .focusSection()
                    .padding(.bottom, 16)
                    if days.isEmpty {
                        switch state {
                        case .loading: ProgressView().frame(maxWidth: .infinity, minHeight: 400)
                        case .failed:
                            LoadFailure("Calendrier injoignable") { Task { await load() } }
                        case .done:
                            Text(lists.allSatisfy(\.isEmpty) ? "Rien de prévu dans les trente prochains jours." : "Rien à afficher avec ces filtres.")
                                .font(Theme.body(30))
                                .foregroundStyle(Theme.textMuted)
                        }
                    }
                    ForEach(days, id: \.day) { day, events in
                        VStack(alignment: .leading, spacing: 16) {
                            (day == window.from ? Text("Aujourd'hui") : Text(verbatim: ReleaseCalendar.label(day, locale: model.language.locale)))
                                .font(Theme.body(30, weight: .semibold))
                                .foregroundStyle(day == window.from ? Theme.accent : Theme.text)
                            ScrollView(.horizontal) {
                                LazyHStack(alignment: .top, spacing: Theme.Layout.rowSpacing) {
                                    ForEach(events) { event in
                                        Button { router.open(event.item) } label: { CalendarCard(event: event) }
                                            .buttonStyle(CardButtonStyle())
                                            .focused($card, equals: event.id)
                                            .titleMenu(event.item)
                                    }
                                }
                                .padding(.vertical, 20)
                            }
                            .scrollClipDisabled()
                        }
                        .focusSection()
                    }
                }
                .padding(.leading, Theme.Layout.pageLeading)
                .padding(.vertical, 72)
            }
            .scrollClipDisabled()
        }
        .ignoresSafeArea()
        .toolbar(.hidden, for: .navigationBar)
        .opensOnCard(days.first?.events.first?.id, $card)
        .task(id: model.catalogRevision) { await load() }
    }

    private func load() async {
        state = .loading
        let (from, to) = window
        let shows = model.followedShows
        async let episodes = model.catalog.upcomingEpisodes(shows, from: from, to: to)
        let followed = Set(model.entries(.watchlist).map { "\($0.type):\($0.id)" })
        do {
            let releases = try await model.catalog.releases(from: from, to: to).map { list in
                list.map { event in
                    var event = event
                    event.mine = followed.contains(event.item.key)
                    return event
                }
            }
            let mine = await episodes
            guard !Task.isCancelled else { return }
            lists = [mine] + releases
            state = .done
            await loadMore(shows, from: from, to: to)
        } catch {
            let mine = await episodes
            guard !Task.isCancelled else { return }
            lists = [mine]
            state = mine.isEmpty ? .failed : .done
        }
    }

    /// Le plus long, une fois la page déjà montrée : alertes, animés et séries populaires non suivies.
    private func loadMore(_ shows: [Int], from: String, to: String) async {
        let alerts = Library.alerts(model.store.values).filter { !shows.contains($0.showId) }
        let ids = Set(alerts.map(\.id))
        let alerted = await model.catalog.upcomingEpisodes(Array(Set(alerts.map(\.showId))).sorted(), from: from, to: to).filter { event in
            guard case .episode(let season, let number, _, _) = event.kind else { return false }
            return ids.contains(Library.alertId(event.item.id, season, number))
        }
        guard !Task.isCancelled else { return }
        lists.append(alerted)
        let planned = await model.movix.animePlanning(from: Date(), to: Date().addingTimeInterval(Double(ReleaseCalendar.days) * 86_400)) ?? []
        let animes = await model.catalog.animeReleases(planned, from: from, to: to)
        guard !Task.isCancelled else { return }
        lists.append(animes)
        let others = await model.catalog.airingShows(from: from, to: to).filter { !shows.contains($0) }
        let airing = await model.catalog.upcomingEpisodes(others, from: from, to: to, mine: false)
        guard !Task.isCancelled else { return }
        lists.append(airing)
    }
}

private struct CalendarCard: View {
    let event: CalendarEvent
    @Environment(AppModel.self) private var model
    @Environment(\.cardState) private var state

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            PosterCard(item: event.item)
                .overlay(alignment: .topTrailing) {
                    if event.mine {
                        Image(systemName: "bookmark.fill").foregroundStyle(Theme.accent).padding(10)
                            .accessibilityLabel(Text("Mes titres"))
                    }
                }
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: event.item.title).foregroundStyle(Theme.text)
                detail.foregroundStyle(Theme.textMuted)
            }
            .font(Theme.body(22, weight: .medium))
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .frame(width: Theme.Layout.poster.width, alignment: .leading)
            .offset(y: state.focused ? 14 : 0)
        }
    }

    private var detail: Text {
        switch event.kind {
        case .cinema: Text("Au cinéma")
        case .digital: Text("En numérique")
        case .series: Text("Nouvelle série")
        case .episode(let season, let number, _, let last?) where last > number:
            Text("S\(season) É\(number)–É\(last) · \(last - number + 1) épisodes")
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

extension AppModel {
    /// Séries dont les prochains épisodes intéressent : listes, reprises et alertes.
    var followedShows: [Int] {
        Library.followedShows(store.values, watching: continueWatching.filter { $0.type == .tv }.map(\.id))
    }

    func hasAlert(_ show: MediaItem, season: Int, episode: Int) -> Bool {
        let id = Library.alertId(show.id, season, episode)
        return Library.alerts(store.values).contains { $0.id == id }
    }

    func toggleAlert(_ show: MediaItem, season: Int, episode: Episode) {
        guard let day = episode.airDate else { return }
        store.setAll(Library.toggleAlert(store.values, show: show, season: season, episode: episode, airDate: day))
    }
}

/// Alertes du jour, montrées quelques secondes en haut de l'écran.
struct AlertBanner: ViewModifier {
    @Environment(AppModel.self) private var model
    let active: Bool
    @State private var shown: [EpisodeAlert] = []

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .top) {
                if active, let first = shown.first {
                    Label {
                        let out = ReleaseCalendar.outOn(first.airDate)
                        switch shown.count {
                        case 1: Text("\(first.showName) S\(first.season) É\(first.episode) \(out)")
                        case 2: Text("\(first.showName) S\(first.season) É\(first.episode) \(out), et une autre sortie")
                        default: Text("\(first.showName) S\(first.season) É\(first.episode) \(out), et \(shown.count - 1) autres sorties")
                        }
                    } icon: { Image(systemName: "bell.fill").foregroundStyle(Theme.accent) }
                    .font(Theme.body(28, weight: .semibold))
                    .foregroundStyle(Theme.text)
                    .padding(.horizontal, 36)
                    .frame(height: 80)
                    .background(Capsule().fill(Theme.surface))
                    .padding(.top, 48)
                    .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            // Relu quand la synchro apporte les alertes posées sur le site.
            .task(id: "\(active)|\(model.store[Library.alertsKey] ?? "")") {
                guard active, shown.isEmpty else { return }
                let (due, changes) = Library.dueAlerts(model.store.values)
                model.store.setAll(changes)
                guard !due.isEmpty else { return }
                Task {
                    withAnimation { shown = due }
                    try? await Task.sleep(for: .seconds(8))
                    withAnimation { shown = [] }
                }
            }
    }
}
