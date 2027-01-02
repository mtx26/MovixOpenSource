import SwiftUI

/// Toutes les sagas proposées.
struct SagasScreen: View {
    @Environment(AppModel.self) private var model
    @State private var sagas: [Saga]?
    @State private var failed = false
    @State private var query = ""

    var body: some View {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        Page(title: "Sagas", subtitle: Text("Les grands univers du cinéma, à regarder film après film.")) {
            if let sagas {
                let shown = sagas.filter { text.isEmpty || $0.title.localizedStandardContains(text) }
                if sagas.isEmpty {
                    StateView(icon: "lock", title: "Rien pour ce profil ici")
                } else if shown.isEmpty {
                    StateView(icon: "magnifyingglass", title: "Aucun résultat pour « \(text) »")
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 16)], spacing: 16) {
                    ForEach(shown) { SagaButton(saga: $0, width: nil) }
                }
                .padding(.horizontal, Ink.side)
            } else if failed {
                StateView(icon: "wifi.slash", title: "Liste injoignable", detail: "Vérifie ta connexion, puis réessaie.", action: "Réessayer") { Task { await load() } }
            } else {
                ProgressView().frame(maxWidth: .infinity).padding(60)
            }
        }
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: Text("Rechercher une saga"))
        .autocorrectionDisabled()
        .task(id: model.catalogRevision) { await load() }
    }

    private func load() async {
        failed = false
        do { sagas = try await model.catalog.sagas() } catch { failed = sagas == nil && !Task.isCancelled }
    }
}

/// Carte large d'une saga : image, nom, nombre de films et années.
private struct WideSaga: View {
    let saga: Saga
    @Environment(Router.self) private var router

    var body: some View {
        Button { router.push(.explore(.saga(saga))) } label: {
            RemoteImage(url: TmdbImage.backdrop(saga.backdropPath), maxPixel: 780, placeholder: Ink.waiting)
                .frame(width: 270, height: 152)
                .overlay { LinearGradient(colors: [.clear, .black.opacity(0.9)], startPoint: .center, endPoint: .bottom) }
                .overlay(alignment: .bottomLeading) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(verbatim: saga.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                        (Text("^[\(saga.films.count) film](inflect: true)") + Text(verbatim: SagaFacts(saga.films).years.map { " · " + $0 } ?? "")).font(.caption).foregroundStyle(Ink.soft)
                    }
                    .foregroundStyle(.white).padding(12)
                }
                .clipShape(RoundedRectangle(cornerRadius: Ink.corner))
        }
        .buttonStyle(PressStyle())
        .accessibilityElement(children: .combine)
    }
}

/// Une saga : avancement, prochain film à voir, listes, et ses films dans l'ordre de sortie.
struct SagaScreen: View {
    let saga: Saga
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @State private var loaded: Saga?
    @State private var runtimes: [Int: Int] = [:]
    @State private var failed = false
    /// TMDB ne la connaît plus.
    @State private var gone = false
    @State private var similar: [Saga] = []

    var body: some View {
        let shown = loaded ?? saga
        let progress = SagaProgress(shown.films, values: model.store.values)
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                RemoteImage(url: TmdbImage.backdrop(shown.backdropPath), maxPixel: 1280, placeholder: Ink.waiting)
                    .frame(height: 300)
                    .overlay { LinearGradient(colors: [.black.opacity(0.3), .clear, .black], startPoint: .top, endPoint: .bottom) }
                    .overlay(alignment: .bottomLeading) {
                        Text(verbatim: shown.title).font(.system(size: 30, weight: .bold)).padding(.horizontal, Ink.side).accessibilityAddTraits(.isHeader)
                    }
                    .accessibilityElement(children: .combine)
                VStack(alignment: .leading, spacing: 14) {
                    if !shown.films.isEmpty {
                        facts(shown).font(.subheadline).foregroundStyle(Ink.soft)
                        HStack(spacing: 12) {
                            WatchBar(ratio: Double(progress.watched.count) / Double(shown.films.count)).clipShape(Capsule())
                            Text("\(progress.watched.count) / \(shown.films.count) vus").font(.caption).foregroundStyle(Ink.muted)
                        }
                    }
                    if let next = progress.next {
                        Button { router.launch(next, model: model) } label: { Label { started(next) ? Text("Reprendre \(next.title)") : Text("Regarder \(next.title)") } icon: { Image(systemName: "play.fill") } }
                            .buttonStyle(WideButtonStyle())
                    }
                    buttons(shown)
                    if !shown.overview.isEmpty { Text(verbatim: shown.overview).font(.subheadline).foregroundStyle(Ink.soft) }
                }
                .padding(.horizontal, Ink.side)
                if !shown.films.isEmpty {
                    LazyVStack(spacing: 14) { ForEach(shown.films, id: \.key) { film($0, progress) } }.padding(.horizontal, Ink.side)
                } else if gone {
                    StateView(icon: "square.stack.3d.up.slash", title: "Saga introuvable")
                } else if failed {
                    StateView(icon: "wifi.slash", title: "Fiche injoignable", detail: "Vérifie ta connexion, puis réessaie.", action: "Réessayer") { Task { await load() } }
                } else if loaded != nil {
                    StateView(icon: "lock", title: "Rien pour ce profil ici")
                } else {
                    ProgressView().frame(maxWidth: .infinity).padding(40)
                }
                if !similar.isEmpty { Strip(title: Text("Sagas similaires"), icon: "square.stack.3d.up") { ForEach(similar) { WideSaga(saga: $0) } } }
            }
            .foregroundStyle(.white)
            .padding(.bottom, 24)
        }
        .ignoresSafeArea(edges: .top)
        .background(Ink.background)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .task(id: model.catalogRevision) { await load() }
    }

    private func film(_ film: MediaItem, _ progress: SagaProgress) -> some View {
        Button { router.open(film) } label: {
            HStack(spacing: 14) {
                RemoteImage(url: TmdbImage.poster(film.posterPath), maxPixel: 342, placeholder: Ink.waiting)
                    .frame(width: 70, height: 105).clipShape(RoundedRectangle(cornerRadius: 8))
                VStack(alignment: .leading, spacing: 5) {
                    Text(verbatim: film.title).font(.subheadline.weight(.semibold)).lineLimit(2)
                    Text(verbatim: [film.year, runtimes[film.id].map { Format.duration(minutes: $0) },
                                    film.rating.map { "★ " + Format.rating($0, locale: model.language.locale) }].compactMap(\.self).joined(separator: " · "))
                        .font(.caption).foregroundStyle(Ink.muted)
                    if film.id == progress.next?.id { Text("À suivre").font(.caption.weight(.semibold)).foregroundStyle(Theme.accent) }
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                if progress.watched.contains(film.id) {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.accent).accessibilityLabel(Text("Vu"))
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(PressStyle())
        .titleMenu(film)
    }

    private func buttons(_ saga: Saga) -> some View {
        let listed = Library.sagas(model.store.values, .watchlist).contains { $0.id == saga.id }
        let favorite = Library.sagas(model.store.values, .favorites).contains { $0.id == saga.id }
        return HStack(spacing: 10) {
            Button { model.store.setAll(Library.toggleSaga(model.store.values, .watchlist, saga)) } label: { Label("À voir", systemImage: listed ? "bookmark.fill" : "bookmark") }
                .accessibilityAddTraits(listed ? .isSelected : [])
            Button { model.store.setAll(Library.toggleSaga(model.store.values, .favorites, saga)) } label: { Label("Favoris", systemImage: favorite ? "heart.fill" : "heart") }
                .accessibilityAddTraits(favorite ? .isSelected : [])
            Button { router.overlay = .lists(saga.listItem) } label: { Label("Listes", systemImage: "text.badge.plus") }
        }
        .buttonStyle(WideButtonStyle(primary: false))
    }

    private func started(_ film: MediaItem) -> Bool {
        Library.progress(model.store.values, Library.movieProgressKey(film.id)).map { $0.position > 0 && !Library.isFinished($0) } ?? false
    }

    /// « 8 films, 2001 – 2011, 19 h 39 au total, ★ 7,8 en moyenne », comme le site.
    private func facts(_ saga: Saga) -> Text {
        let facts = SagaFacts(saga.films), runtime = runtimes.values.reduce(0, +)
        var text = Text("^[\(saga.films.count) film](inflect: true)")
        if let years = facts.years { text = text + Text(verbatim: ", \(years)") }
        if runtime > 0 { text = text + Text(verbatim: ", ") + Text("\(Format.duration(minutes: runtime)) au total") }
        if let rating = facts.rating { text = text + Text(verbatim: ", ★ ") + Text("\(Format.rating(rating, locale: model.language.locale)) en moyenne") }
        return text
    }

    private func load() async {
        failed = false
        do {
            let found = try await model.catalog.saga(saga.id)
            loaded = found
            runtimes = await model.catalog.runtimes(of: found)
            similar = await model.catalog.sagas(like: found)
        } catch TmdbError.http(404) { gone = loaded == nil } catch { failed = loaded == nil && !Task.isCancelled }
    }
}
