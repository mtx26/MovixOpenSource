import SwiftUI

/// « Top 10 de Movix » : ce que regardent les membres, par type et par période.
struct TopTenScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @State private var kind = TopTen.Kind.movies
    @State private var period = TopTen.Period.week
    @State private var items: [MediaItem]?
    @State private var failed = false

    var body: some View {
        Page(title: "Top 10 de Movix") {
            Picker("Type", selection: $kind) { ForEach(TopTen.Kind.allCases, id: \.self) { Text($0.label).tag($0) } }
                .pickerStyle(.segmented).padding(.horizontal, Ink.side)
            ChipRow { ForEach(TopTen.Period.allCases, id: \.self) { value in Chip(label: Text(value.label), selected: value == period) { period = value } } }
            if failed {
                StateView(icon: "wifi.slash", title: "Classement injoignable", action: "Réessayer") { Task { await load() } }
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
        .task(id: "\(kind)|\(period)|\(model.catalogRevision)") { await load() }
    }

    private func row(_ rank: Int, _ item: MediaItem) -> some View {
        Button { router.open(item) } label: {
            HStack(spacing: 14) {
                Text(verbatim: "\(rank)").font(.system(size: 40, weight: .heavy)).foregroundStyle(rank <= 3 ? Theme.accent : Color(hex: 0x52525B))
                    .frame(width: 54).minimumScaleFactor(0.6).lineLimit(1)
                RemoteImage(url: TmdbImage.poster(item.posterPath), maxPixel: 342, placeholder: Ink.card)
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
            let found = try await model.movix.topTen(kind, period: period)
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
    @State private var kind = SurpriseKind.movie
    @State private var pool: [SurpriseKind: [MediaItem]] = [:]
    @State private var pick: MediaItem?
    @State private var failure: Lucky.Failure?
    @State private var drag: CGFloat = 0

    var body: some View {
        Page(title: "Au hasard") {
            Picker("Type", selection: $kind) { ForEach(SurpriseKind.allCases, id: \.self) { Text($0.label).tag($0) } }
                .pickerStyle(.segmented).padding(.horizontal, Ink.side)
            if failure == .nothing {
                StateView(icon: "lock", title: "Rien pour ce profil ici")
            } else if failure == .down {
                StateView(icon: "wifi.slash", title: "Tirage impossible", action: "Réessayer") { Task { await draw() } }
            } else if let pick {
                card(pick)
            } else {
                ProgressView().frame(maxWidth: .infinity).padding(100)
            }
        }
        .sensoryFeedback(.impact, trigger: pick?.key)
        // Autre limite d'âge : le titre tiré avant ne reste pas à l'écran.
        .onChange(of: model.catalogRevision) { (pool, pick) = ([:], nil) }
        .onChange(of: kind) { pick = nil }
        .task(id: "\(kind)|\(model.catalogRevision)") { await draw() }
    }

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
        let kind = kind
        failure = nil
        if pool[kind, default: []].isEmpty {
            let drawn = await kind.draw(model.catalog)
            guard !Task.isCancelled else { return }
            pool[kind] = drawn.titles.shuffled()
            if let failure = drawn.failure { return self.failure = failure }
        }
        guard let next = pool[kind]?.popLast() else { return }
        withAnimation(.easeOut(duration: 0.25)) { pick = next }
    }
}

/// Calendrier des trente prochains jours ; l'appui long pose une alerte ou range le titre.
struct CalendarScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @State private var scope = CalendarScope.all
    @State private var feed = CalendarFeed()

    var body: some View {
        let days = feed.days(scope)
        Page(title: "Calendrier") {
            ChipRow { ForEach(CalendarScope.allCases, id: \.self) { value in Chip(label: Text(value.label), selected: value == scope) { scope = value } } }
            if feed.partial {
                Text("Certaines sorties n'ont pas pu être chargées.").font(.footnote).foregroundStyle(Ink.muted).padding(.horizontal, Ink.side)
            }
            if days.isEmpty {
                switch feed.state {
                case .loading: ProgressView().frame(maxWidth: .infinity).padding(60)
                case .failed: StateView(icon: "wifi.slash", title: "Calendrier injoignable", action: "Réessayer") { Task { await feed.load(model) } }
                case .done: StateView(icon: "calendar", title: "Rien de prévu dans les trente prochains jours.")
                }
            }
            LazyVStack(alignment: .leading, spacing: 26) {
                ForEach(days, id: \.day) { day, events in
                    VStack(alignment: .leading, spacing: 12) {
                        (day == feed.window.from ? Text("Aujourd'hui") : Text(verbatim: ReleaseCalendar.label(day, locale: model.language.locale)))
                            .font(.headline)
                            .foregroundStyle(day == feed.window.from ? Theme.accent : .white)
                            .accessibilityAddTraits(.isHeader)
                        ForEach(events) { row($0) }
                    }
                }
            }
            .padding(.horizontal, Ink.side)
        }
        .refreshable { await feed.load(model) }
        .task(id: model.catalogRevision) { await feed.load(model) }
    }

    private func row(_ event: CalendarEvent) -> some View {
        Button { router.open(event.item) } label: {
            HStack(spacing: 14) {
                RemoteImage(url: TmdbImage.poster(event.item.posterPath), maxPixel: 342, placeholder: Ink.card)
                    .frame(width: 54, height: 81).clipShape(RoundedRectangle(cornerRadius: 8))
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: event.item.title).font(.subheadline.weight(.semibold)).lineLimit(2).multilineTextAlignment(.leading)
                    event.detail.font(.caption).foregroundStyle(Ink.muted)
                }
                Spacer(minLength: 0)
                if event.mine { Image(systemName: "bookmark.fill").foregroundStyle(Theme.accent).accessibilityLabel(Text("Mes titres")) }
            }
            .foregroundStyle(.white)
            .padding(8)
            .background(Ink.card, in: RoundedRectangle(cornerRadius: Ink.corner))
            .contentShape(.rect)
        }
        .buttonStyle(PressStyle())
        .titleMenu(event.item)
    }
}
