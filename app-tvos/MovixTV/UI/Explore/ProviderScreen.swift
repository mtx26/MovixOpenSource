import SwiftUI

/// Page d'une plateforme : tout le catalogue de films ou de séries, puis les rangées du site.
struct ProviderScreen: View {
    let provider: StreamingProvider
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @State private var found: ProviderPage?
    @State private var failed = false
    @FocusState private var type: MediaType?

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            ScrollView(.vertical) {
                LazyVStack(alignment: .leading, spacing: Theme.Layout.rowGap) {
                    VStack(alignment: .leading, spacing: Theme.Layout.titleGap) {
                        ScreenTitle(text: Text(verbatim: provider.name))
                        HStack(spacing: Theme.Layout.buttonSpacing) {
                            Button { open(.movie) } label: { Label("Films", systemImage: "film") }.focused($type, equals: .movie)
                            Button { open(.tv) } label: { Label("Séries", systemImage: "tv") }.focused($type, equals: .tv)
                        }
                        .buttonStyle(PillButtonStyle())
                        // Sur toute la largeur : sinon Haut, depuis une affiche plus à droite, ne trouve rien.
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .focusSection()
                    }
                    .padding(.bottom, 20)
                    if let found, !found.rows.isEmpty {
                        ForEach(found.rows) { row($0) }
                    } else if found != nil {
                        Text("Rien pour ce profil ici").font(Theme.body(28)).foregroundStyle(Theme.textMuted)
                    } else if failed {
                        LoadFailure("Catalogue injoignable") { Task { await load() } }
                    } else {
                        Waiting()
                    }
                }
                .padding(.leading, Theme.Layout.pageLeading)
                .padding(.vertical, 72)
            }
            .scrollClipDisabled()
        }
        .ignoresSafeArea()
        .toolbar(.hidden, for: .navigationBar)
        .opensOnTab(MediaType.movie, $type, failed: failed, loaded: found != nil)
        .task(id: model.catalogRevision) { await load() }
    }

    private func row(_ row: ProviderPage.Row) -> some View {
        VStack(alignment: .leading, spacing: Theme.Layout.rowTitleSpacing) {
            RowTitle(text: title(row.kind)).padding(.leading, -Theme.Layout.contentLeading)
            ScrollView(.horizontal) {
                LazyHStack(alignment: .bottom, spacing: Theme.Layout.rowSpacing) {
                    ForEach(row.items, id: \.key) { item in
                        Button { router.open(item) } label: { PosterCard(item: item) }
                            .buttonStyle(CardButtonStyle())
                            .titleMenu(item)
                    }
                    // La suite d'une rangée est un filtre ; les tendances n'en ont pas.
                    if row.kind != .trending, let type = row.items.first?.type {
                        Button { open(type, row.kind) } label: { SeeAllCard() }.buttonStyle(CardButtonStyle())
                    }
                }
                .padding(.vertical, 20)
                .padding(.trailing, Theme.Layout.pageTrailing)
            }
            .scrollClipDisabled()
        }
        .focusSection()
    }

    private func title(_ kind: ProviderPage.Kind) -> Text {
        switch kind {
        case .trending: Text("Tendances du jour")
        case .recent(let type): type == .tv ? Text("Séries récentes") : Text("Films récents")
        case .genre(let id): Text(verbatim: GenreNames.name(id))
        case .best: Text("Les mieux notés")
        }
    }

    private func open(_ type: MediaType, _ kind: ProviderPage.Kind? = nil) {
        var filter = DiscoverFilter(provider: provider.id)
        filter.type = type
        if case .genre(let id)? = kind { filter.genres = [id] }
        router.path.append(.explore(.discover(filter)))
    }

    private func load() async {
        failed = false
        do { found = try await model.catalog.providerPage(provider.id) } catch { failed = found == nil && !Task.isCancelled }
    }
}
