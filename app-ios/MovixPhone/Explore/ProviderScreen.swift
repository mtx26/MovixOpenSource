import SwiftUI

/// Page d'une plateforme : titres à la une, tout le catalogue de films ou de séries, puis les rangées du site.
struct ProviderScreen: View {
    let provider: StreamingProvider
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @State private var found: ProviderPage?
    @State private var failed = false

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 34) {
                if let found, !found.rows.isEmpty {
                    if !found.hero.isEmpty { HeroCarousel(items: found.hero) }
                    HStack(spacing: 12) {
                        Button { open(.movie) } label: { Label("Films", systemImage: "film") }
                        Button { open(.tv) } label: { Label("Séries", systemImage: "tv") }
                    }
                    .buttonStyle(WideButtonStyle(primary: false))
                    .padding(.horizontal, Ink.side)
                    ForEach(found.rows) { row in
                        Strip(title: title(row.kind), icon: icon(row.kind), more: more(row)) { ForEach(row.items, id: \.key) { PosterButton(item: $0) } }
                    }
                } else if found != nil {
                    StateView(icon: "lock", title: "Rien pour ce profil ici")
                } else if failed {
                    StateView(icon: "wifi.slash", title: "Catalogue injoignable", detail: "Vérifie ta connexion, puis réessaie.", action: "Réessayer") { Task { await load() } }
                } else {
                    ProgressView().frame(maxWidth: .infinity).padding(60)
                }
            }
            .padding(.bottom, 24)
        }
        .background(Ink.background)
        .navigationTitle(Text(verbatim: provider.name))
        .toolbarTitleDisplayMode(.large)
        .task(id: model.catalogRevision) { await load() }
    }

    private func title(_ kind: ProviderPage.Kind) -> Text {
        switch kind {
        case .trending: Text("Tendances du jour")
        case .recent(let type): type == .tv ? Text("Séries récentes") : Text("Films récents")
        case .genre(let id): Text(verbatim: GenreNames.name(id))
        case .best: Text("Les mieux notés")
        }
    }

    private func icon(_ kind: ProviderPage.Kind) -> String {
        switch kind {
        case .trending: "flame"
        case .recent(.tv): "tv"
        case .recent, .genre: "film"
        case .best: "star"
        }
    }

    /// « Voir tout » : le catalogue du premier titre de la rangée, comme sur le site.
    private func more(_ row: ProviderPage.Row) -> (() -> Void)? {
        guard row.kind != .trending, let type = row.items.first?.type else { return nil }
        if case .genre(let id) = row.kind { return { open(type, genre: id) } }
        return { open(type) }
    }

    private func open(_ type: MediaType, genre: Int? = nil) {
        var filter = DiscoverFilter(provider: provider.id)
        filter.type = type
        if let genre { filter.genres = [genre] }
        router.push(.explore(.discover(filter)))
    }

    private func load() async {
        failed = false
        do { found = try await model.catalog.providerPage(provider.id) } catch { failed = found == nil && !Task.isCancelled }
    }
}
