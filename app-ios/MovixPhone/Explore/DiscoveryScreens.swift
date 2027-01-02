import SwiftUI

/// « Top 10 de Movix » : ce que regardent les membres, par type et par période.
struct TopTenScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @State private var kind = TopTen.Kind.movies
    @State private var period = TopTen.Period.week
    @State private var ranking = TopTen.Ranking.viewers
    @State private var items: [MediaItem]?
    @State private var failed = false

    var body: some View {
        Page(title: "Top 10 de Movix") {
            Picker("Type", selection: $kind) { ForEach(TopTen.Kind.allCases, id: \.self) { Text($0.label).tag($0) } }
                .pickerStyle(.segmented).padding(.horizontal, Ink.side)
            ChipRow { ForEach(TopTen.Period.allCases, id: \.self) { value in Chip(label: Text(value.label), selected: value == period) { period = value } } }
            Menu {
                Picker("Classé par", selection: $ranking) {
                    Text("Spectateurs uniques").tag(TopTen.Ranking.viewers)
                    Text("Heures visionnées").tag(TopTen.Ranking.hours)
                    Text("Vues (sessions)").tag(TopTen.Ranking.sessions)
                }
            } label: { MenuLabel(Text(rankingName)) }
            .padding(.horizontal, Ink.side)
            if failed {
                StateView(icon: "wifi.slash", title: "Classement injoignable", movix: true, action: "Réessayer") { Task { await load() } }
            } else if let items {
                if items.isEmpty {
                    StateView(icon: "trophy", title: model.accounts.ageLimit == 0 ? "Pas encore de classement" : "Rien pour ce profil ici",
                              detail: model.accounts.ageLimit == 0 ? "Il se remplit au fur et à mesure que les membres regardent." : nil)
                }
                LazyVStack(spacing: 12) { ForEach(Array(items.enumerated()), id: \.element.key) { row($0 + 1, $1) } }.padding(.horizontal, Ink.side)
            } else {
                ProgressView().frame(maxWidth: .infinity).padding(60)
            }
        }
        .task(id: "\(kind)|\(period)|\(ranking)|\(model.catalogRevision)") { await load() }
    }

    private var rankingName: LocalizedStringKey {
        switch ranking {
        case .viewers: "Spectateurs uniques"
        case .hours: "Heures visionnées"
        case .sessions: "Vues (sessions)"
        }
    }

    private func row(_ rank: Int, _ item: MediaItem) -> some View {
        Button { router.open(item) } label: {
            HStack(spacing: 14) {
                Text(verbatim: "\(rank)").font(.system(size: 40, weight: .heavy)).foregroundStyle(rank <= 3 ? Theme.accent : Color(hex: 0x52525B))
                    .frame(width: 54).minimumScaleFactor(0.6).lineLimit(1)
                RemoteImage(url: TmdbImage.poster(item.posterPath), maxPixel: 342, placeholder: Ink.waiting)
                    .frame(width: 70, height: 105).clipShape(RoundedRectangle(cornerRadius: 8))
                VStack(alignment: .leading, spacing: 5) {
                    Text(verbatim: item.title).font(.subheadline.weight(.semibold)).lineLimit(2).multilineTextAlignment(.leading)
                    Text(verbatim: [item.year, item.rating.map { "★ " + Format.rating($0, locale: model.language.locale) }].compactMap(\.self).joined(separator: " · "))
                        .font(.caption).foregroundStyle(Ink.muted)
                }
                Spacer(minLength: 0)
            }
            .foregroundStyle(.white)
            .contentShape(.rect)
        }
        .buttonStyle(PressStyle())
        .titleMenu(item)
    }

    private func load() async {
        (failed, items) = (false, nil)
        do {
            // Restriction illisible : une panne à dire, pas un classement vide.
            try await model.catalog.limitNow()
            let found = try await model.movix.topTen(kind, period: period, ranking: ranking)
            let allowed = await model.catalog.allowedOnly(found) { TitleRef(type: $0.type, id: $0.id) }
            if !Task.isCancelled { items = allowed }
        } catch {
            if !Task.isCancelled { failed = true }
        }
    }
}

/// « Au hasard » : un titre tiré ; glisser la carte ou secouer le bouton pour relancer.
struct SurpriseScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    /// `nil` : films et séries.
    @State private var kind: SurpriseKind?
    @State private var filter = DiscoverFilter(minRating: 6)
    @State private var providers: [StreamingProvider] = []
    @State private var choosing = false
    /// Titres tirés à chaque lancer.
    @State private var throwCount = 1
    @State private var pool: [MediaItem] = []
    @State private var results: [MediaItem] = []
    /// Choix du tirage à l'écran.
    @State private var shown: DrawKey?
    @State private var failure: Lucky.Failure?
    @State private var drag: CGFloat = 0

    var body: some View {
        Page(title: "Roulette") {
            Picker("Type", selection: $kind) {
                Text("Tout").tag(SurpriseKind?.none)
                ForEach(SurpriseKind.allCases, id: \.self) { Text($0.label).tag(Optional($0)) }
            }
            .pickerStyle(.segmented).padding(.horizontal, Ink.side)
            HStack(spacing: 10) {
                Chip(label: filter.count == 0 ? Text("Filtres") : Text("Filtres (\(filter.count))"), icon: "slider.horizontal.3") { choosing = true }
                Menu {
                    Picker("Lancers", selection: $throwCount) { ForEach([1, 3, 5, 10], id: \.self) { Self.count($0).tag($0) } }
                } label: { MenuLabel(Self.count(throwCount)) }
            }
            .padding(.horizontal, Ink.side)
            if failure == .nothing {
                StateView(icon: "film.stack", title: "Aucun titre", detail: "Essaie avec d'autres filtres.")
            } else if failure == .down {
                StateView(icon: "wifi.slash", title: "Tirage impossible", action: "Réessayer") { Task { await draw() } }
            } else if let first = results.first {
                card(first)
                if results.count > 1 {
                    VStack(alignment: .leading, spacing: 12) {
                        BlockTitle("Tous les résultats").padding(.horizontal, Ink.side)
                        PosterGrid(items: results) {}
                    }
                }
            } else {
                ProgressView().frame(maxWidth: .infinity).padding(100)
            }
        }
        .sensoryFeedback(.impact, trigger: results.map(\.key))
        .onChange(of: kind) { filter = filter.with(type: kind == .series ? .tv : .movie) }
        .filterSheet($choosing, $filter, $providers, done: "Relancer")
        // Autre choix ou autre limite d'âge : les titres tirés avant ne restent pas à l'écran.
        .task(id: key) {
            // Retour depuis une fiche : le tirage reste.
            guard key != shown || results.isEmpty else { return }
            (pool, results, shown) = ([], [], key)
            await draw()
        }
        .onChange(of: throwCount) { Task { await draw() } }
    }

    private static func count(_ throwCount: Int) -> Text { throwCount == 1 ? Text("1 lancer") : Text("\(throwCount) lancers") }

    private var key: DrawKey { DrawKey(kind: kind, filter: filter, revision: model.catalogRevision) }

    private struct DrawKey: Equatable { var kind: SurpriseKind?; var filter: DiscoverFilter; var revision: Int }

    private func card(_ item: MediaItem) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Button { router.open(item) } label: { PosterCard(item: item, width: nil) }
                .buttonStyle(PressStyle())
                .titleMenu(item)
                // « Relancer » reste visible sous l'affiche sans faire défiler.
                .frame(maxWidth: 215)
                .frame(maxWidth: .infinity)
                .offset(x: drag)
                .rotationEffect(.degrees(Double(drag) / 24))
                .simultaneousGesture(DragGesture(minimumDistance: 24).onChanged { value in
                    if abs(value.translation.width) > abs(value.translation.height) { drag = value.translation.width }
                }.onEnded { value in
                    let thrown = abs(value.predictedEndTranslation.width) > 180 && drag != 0
                    withAnimation(.spring(response: 0.35)) { drag = 0 }
                    if thrown { Task { await draw() } }
                })
                .id(item.key)
                .transition(.scale(scale: 0.9).combined(with: .opacity))
            Text(verbatim: item.overview).font(.subheadline).foregroundStyle(Ink.soft).lineLimit(4)
            HStack(spacing: 10) {
                Button { Task { await draw() } } label: { Label("Relancer", systemImage: "dice") }.buttonStyle(WideButtonStyle())
                let listed = model.isInWatchlist(item)
                Button { model.toggleWatchlist(item) } label: { Label("À voir", systemImage: listed ? "checkmark" : "plus") }
                    .buttonStyle(WideButtonStyle(primary: false))
                    .accessibilityAddTraits(listed ? .isSelected : [])
            }
        }
        .padding(.horizontal, Ink.side)
    }

    private func draw() async {
        let asked = key
        failure = nil
        if pool.count < throwCount {
            let drawn = await SurpriseKind.draw(model.catalog, SurpriseKind.filters(filter, for: kind))
            guard !Task.isCancelled, asked == key else { return }
            pool = drawn.titles.shuffled()
            if let failure = drawn.failure { return self.failure = failure }
        }
        let next = Array(pool.suffix(throwCount))
        pool.removeLast(next.count)
        withAnimation(.easeOut(duration: 0.25)) { results = next }
    }
}

/// Calendrier d'un mois : un jour à la fois, ou tout le mois d'un coup d'œil. La cloche pose l'alerte.
struct CalendarScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @State private var scope = CalendarScope.all
    @State private var feed = CalendarFeed()
    @State private var month = Calendar.current.startOfMonth(.now)
    @State private var day = RowSpec.isoDay(.now)
    @State private var grid = false
    @State private var query = ""
    @State private var editing: CalendarEntry?

    private struct LoadKey: Equatable {
        var month: Date
        var revision: Int
    }

    private var today: String { RowSpec.isoDay(.now) }

    private var monthDays: [Date] {
        let calendar = Calendar.current
        return (calendar.range(of: .day, in: .month, for: month) ?? 1..<2).compactMap { calendar.date(byAdding: .day, value: $0 - 1, to: month) }
    }

    private var monthName: String { month.formatted(.dateTime.month(.wide).year().locale(model.language.locale)).capitalizedFirst }

    var body: some View {
        let days = feed.days(scope)
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        // Une recherche regarde tout le mois ; sinon, le jour choisi.
        let entries = scope == .all || scope == .mine ? model.calendarEntries : []
        let events = Dictionary(uniqueKeysWithValues: days.map { ($0.day, $0.events) })
        let all = monthDays.map { date in
            let id = RowSpec.isoDay(date)
            return AgendaDay(day: id, entries: entries.filter { $0.falls(on: id) }.sorted { ($0.time ?? "") < ($1.time ?? "") }, events: events[id] ?? [])
        }.filter { !$0.isEmpty }
        let shown = text.isEmpty ? all.filter { $0.day == day } : all.map { $0.matching(text) }.filter { !$0.isEmpty }
        Page(title: "Calendrier") {
            HStack(spacing: 10) {
                RoundButton(title: "Mois précédent", icon: "chevron.left") { move(-1) }
                Text(verbatim: monthName).font(.headline).frame(maxWidth: .infinity)
                RoundButton(title: "Mois suivant", icon: "chevron.right") { move(1) }
                Menu {
                    Picker("Filtres", selection: $scope) { ForEach(CalendarScope.allCases, id: \.self) { Text($0.label).tag($0) } }
                } label: {
                    Label("Filtres", systemImage: "slider.horizontal.3").font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                        .padding(.horizontal, 14).frame(minHeight: 44)
                        .background(scope == .all ? Ink.card : Theme.accent, in: Capsule())
                }
            }
            .padding(.horizontal, Ink.side)
            Picker("Affichage", selection: $grid) {
                Text("Agenda").tag(false)
                Text("Mois").tag(true)
            }
            .pickerStyle(.segmented).padding(.horizontal, Ink.side)
            if grid { monthGrid(Set(all.map(\.day))) } else { strip }
            if feed.partial {
                Text("Certaines sorties n'ont pas pu être chargées.").font(.footnote).foregroundStyle(Ink.muted).padding(.horizontal, Ink.side)
            }
            if shown.isEmpty {
                switch feed.state {
                case .loading: ProgressView().frame(maxWidth: .infinity).padding(60)
                case .failed: StateView(icon: "wifi.slash", title: "Calendrier injoignable", action: "Réessayer") { Task { await feed.load(model) } }
                case .done: StateView(icon: "calendar", title: !text.isEmpty ? "Rien ne correspond à « \(text) » ce mois-ci." : scope == .all ? "Rien de prévu ce jour-là" : "Rien ce jour-là avec ces filtres.")
                }
            }
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(shown, id: \.day) { one in
                    if !text.isEmpty {
                        Text(verbatim: ReleaseCalendar.label(one.day, locale: model.language.locale)).font(.headline).foregroundStyle(.white)
                            .padding(.top, 16).accessibilityAddTraits(.isHeader)
                    }
                    ForEach(one.entries) { entry in
                        entryRow(entry)
                        Ink.line.frame(height: 0.5)
                    }
                    ForEach(one.events) { event in
                        row(event)
                        Ink.line.frame(height: 0.5)
                    }
                }
            }
            .padding(.horizontal, Ink.side)
        }
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: Text("Rechercher dans le calendrier"))
        .toolbar {
            Button("Nouvelle entrée", systemImage: "plus") { editing = CalendarEntry(date: day) }
        }
        .sheet(item: $editing) { entry in CalendarEntrySheet(entry: entry, isNew: !model.calendarEntries.contains { $0.id == entry.id }) }
        .sensoryFeedback(.selection, trigger: day)
        .refreshable { await feed.load(model) }
        .task(id: LoadKey(month: month, revision: model.catalogRevision)) {
            feed.month = month
            await feed.load(model)
        }
    }

    private func move(_ step: Int) {
        guard let next = Calendar.current.date(byAdding: .month, value: step, to: month) else { return }
        month = next
        day = Calendar.current.isDate(next, equalTo: .now, toGranularity: .month) ? today : RowSpec.isoDay(next)
    }

    private var strip: some View {
        ScrollViewReader { scroll in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(monthDays, id: \.self) { date in
                        let id = RowSpec.isoDay(date)
                        Button { day = id } label: {
                            VStack(spacing: 4) {
                                Text(verbatim: date.formatted(.dateTime.weekday(.abbreviated).locale(model.language.locale))).font(.caption)
                                Text(verbatim: date.formatted(.dateTime.day().locale(model.language.locale))).font(.headline)
                            }
                            .foregroundStyle(.white)
                            .frame(width: 54, height: 64)
                            .background(id == day ? Theme.accent : Ink.card, in: RoundedRectangle(cornerRadius: 10))
                            .overlay { if id == today, id != day { RoundedRectangle(cornerRadius: 10).stroke(Theme.accent) } }
                        }
                        .buttonStyle(PressStyle())
                        .accessibilityAddTraits(id == day ? .isSelected : [])
                        .id(id)
                    }
                }
            }
            .contentMargins(.horizontal, Ink.side, for: .scrollContent)
            .onAppear { scroll.scrollTo(day, anchor: .leading) }
            .onChange(of: month) { scroll.scrollTo(day, anchor: .leading) }
        }
    }

    /// Le mois entier ; un point sous les jours qui ont une sortie.
    private func monthGrid(_ busy: Set<String>) -> some View {
        let calendar = Calendar.current
        let first = (calendar.component(.weekday, from: month) - calendar.firstWeekday + 7) % 7
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 4) {
            ForEach(0..<7, id: \.self) { index in
                if monthDays.count >= 14 {
                    Text(verbatim: monthDays[(index - first + 7) % 7].formatted(.dateTime.weekday(.narrow).locale(model.language.locale)))
                        .font(.caption).foregroundStyle(Ink.muted)
                }
            }
            ForEach(0..<first, id: \.self) { Color.clear.frame(height: 44).id("vide-\($0)") }
            ForEach(monthDays, id: \.self) { date in
                let id = RowSpec.isoDay(date)
                Button { day = id } label: {
                    VStack(spacing: 3) {
                        Text(verbatim: date.formatted(.dateTime.day().locale(model.language.locale))).font(.subheadline.weight(id == today ? .bold : .regular))
                        Circle().fill(id == day ? .white : Theme.accent).frame(width: 5, height: 5).opacity(busy.contains(id) ? 1 : 0)
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(id == day ? Theme.accent : Ink.card, in: RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(PressStyle())
                .accessibilityAddTraits(id == day ? .isSelected : [])
            }
        }
        .padding(.horizontal, Ink.side)
    }

    /// Une date personnelle : toucher la modifie.
    private func entryRow(_ entry: CalendarEntry) -> some View {
        Button { editing = entry } label: {
            HStack(spacing: 14) {
                Group {
                    if let poster = entry.link?.posterPath {
                        RemoteImage(url: TmdbImage.poster(poster), maxPixel: 342, placeholder: Ink.waiting)
                    } else {
                        Image(systemName: "calendar").font(.title3).foregroundStyle(Theme.accent).frame(maxWidth: .infinity, maxHeight: .infinity).background(Ink.card)
                    }
                }
                .frame(width: 56, height: entry.link?.posterPath == nil ? 56 : 84).clipShape(RoundedRectangle(cornerRadius: 8))
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: entry.title).font(.subheadline.weight(.semibold)).lineLimit(2)
                    HStack(spacing: 6) {
                        if let time = entry.time { Text(verbatim: time) }
                        if let name = entry.customCategory, entry.kind == .other { Text(verbatim: name) } else { Text(entry.kind.label) }
                    }
                    .font(.footnote).foregroundStyle(Ink.muted)
                    if let note = entry.note { Text(verbatim: note).font(.footnote).foregroundStyle(Ink.soft).lineLimit(2) }
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .foregroundStyle(.white).contentShape(.rect)
        }
        .buttonStyle(PressStyle())
        .padding(.vertical, 10)
        .contextMenu {
            if let link = entry.link, let type = MediaType(rawValue: link.mediaType) {
                Button("Voir la fiche", systemImage: "info.circle") {
                    router.open(MediaItem(id: link.tmdbId, type: type, title: entry.title, posterPath: link.posterPath, backdropPath: nil, overview: "", rating: nil, year: nil))
                }
            }
            Button("Supprimer", systemImage: "trash", role: .destructive) { model.remove(entry) }
        }
    }

    private func row(_ event: CalendarEvent) -> some View {
        HStack(spacing: 14) {
            Button { router.open(event.item) } label: {
                HStack(spacing: 14) {
                    RemoteImage(url: TmdbImage.poster(event.item.posterPath), maxPixel: 342, placeholder: Ink.waiting)
                        .frame(width: 56, height: 84).clipShape(RoundedRectangle(cornerRadius: 8))
                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: event.item.title).font(.subheadline.weight(.semibold)).lineLimit(2).multilineTextAlignment(.leading)
                        event.detail.font(.footnote).foregroundStyle(Ink.muted)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(.rect)
            }
            bell(event)
        }
        .foregroundStyle(.white)
        .buttonStyle(PressStyle())
        .padding(.vertical, 10)
        .titleMenu(event.item)
    }

    /// Une alerte pour ce qui n'est pas encore sorti : un épisode, ou la sortie d'un film.
    @ViewBuilder
    private func bell(_ event: CalendarEvent) -> some View {
        if event.day > today {
            switch event.kind {
            case .episode(let season, let number, let name, _):
                bellButton(model.hasAlert(event.item, season: season, episode: number)) {
                    model.toggleAlert(event.item, season: season, episode: Episode(number: number, title: name, overview: "", airDate: event.day))
                }
            case .cinema, .digital:
                let raw = model.store[ReleaseAlerts.moviesKey], on = ReleaseAlerts.has(raw, event.item.id)
                bellButton(on) {
                    model.store.set(ReleaseAlerts.moviesKey, on ? ReleaseAlerts.remove(raw, event.item.id)
                        : ReleaseAlerts.add(raw, movie: event.item, release: event.kind == .cinema ? .cinema : .home, airDate: event.day, daysBefore: 1))
                }
            case .series, .anime: EmptyView()
            }
        }
    }

    private func bellButton(_ on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: on ? "bell.fill" : "bell").font(.system(size: 19)).foregroundStyle(on ? Theme.accent : Ink.soft)
                .frame(width: 44, height: 44).contentShape(.rect)
        }
        .accessibilityLabel(Text(on ? "Alerte activée" : "M'alerter"))
        .sensoryFeedback(.success, trigger: on) { _, new in new }
    }
}

/// Un jour du calendrier : tes dates, puis les sorties.
private struct AgendaDay {
    var day: String
    var entries: [CalendarEntry]
    var events: [CalendarEvent]

    var isEmpty: Bool { entries.isEmpty && events.isEmpty }

    func matching(_ text: String) -> AgendaDay {
        AgendaDay(day: day, entries: entries.filter { $0.title.localizedStandardContains(text) },
                  events: events.filter { $0.item.title.localizedStandardContains(text) })
    }
}

private extension Calendar {
    func startOfMonth(_ date: Date) -> Date { dateInterval(of: .month, for: date)?.start ?? date }
}
