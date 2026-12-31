import SwiftUI

/// Titre de rangée de la maquette.
struct RowTitle: View {
    let text: Text

    var body: some View {
        text
            .font(Theme.display(30))
            .foregroundStyle(Theme.text)
            .padding(.leading, Theme.Layout.contentLeading)
    }
}

/// Rangée de titres : affiches (ou classement), et « Voir tout » au bout quand il y a une suite.
struct MediaRow: View {
    let row: CatalogRow
    var focus: FocusState<String?>.Binding
    var firstFocus = false

    @Environment(Router.self) private var router
    @Environment(\.rootFocus) private var rootFocus

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Layout.rowTitleSpacing) {
            RowTitle(text: row.spec.name)
            ScrollView(.horizontal) {
                LazyHStack(alignment: .bottom, spacing: row.spec.layout == .rank ? 40 : Theme.Layout.rowSpacing) {
                    ForEach(Array(row.items.enumerated()), id: \.element.key) { index, item in
                        Button { router.open(item) } label: {
                            if row.spec.layout == .rank {
                                RankCard(item: item, rank: index + 1)
                            } else {
                                PosterCard(item: item)
                            }
                        }
                        .buttonStyle(CardButtonStyle())
                        .titleMenu(item)
                        .focused(focus, equals: "\(row.id)|\(item.key)")
                        .prefersRootFocus(firstFocus && index == 0, in: rootFocus)
                    }
                    if row.spec.layout != .rank, !row.spec.path.isEmpty {
                        Button { router.path.append(.collection(row.spec)) } label: { SeeAllCard() }
                            .buttonStyle(CardButtonStyle())
                    }
                }
                .padding(.horizontal, Theme.Layout.contentLeading)
                .padding(.vertical, 20)
            }
            .scrollClipDisabled()
        }
        .focusSection()
    }
}

/// Plateformes de l'accueil : nom et logo de TMDB ; chacune ouvre les filtres, déjà réglés sur elle.
struct ProviderRow: View {
    let row: CatalogRow
    var focus: FocusState<String?>.Binding
    var firstFocus = false

    @Environment(Router.self) private var router
    @Environment(\.rootFocus) private var rootFocus

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Layout.rowTitleSpacing) {
            RowTitle(text: row.spec.name)
            ScrollView(.horizontal) {
                LazyHStack(spacing: Theme.Layout.rowSpacing) {
                    ForEach(Array(row.providers.enumerated()), id: \.element.id) { index, provider in
                        Button { router.path.append(.explore(.discover(DiscoverFilter(provider: provider.id)))) } label: {
                            ProviderCard(provider: provider)
                        }
                        .buttonStyle(CardButtonStyle())
                        .focused(focus, equals: "\(row.id)|\(provider.id)")
                        .prefersRootFocus(firstFocus && index == 0, in: rootFocus)
                    }
                }
                .padding(.horizontal, Theme.Layout.contentLeading)
                .padding(.vertical, 20)
            }
            .scrollClipDisabled()
        }
        .focusSection()
    }
}

/// Sagas de l'accueil, demandées seulement quand la rangée approche ; absente si le profil n'en a aucune.
struct HomeSagaRow: View {
    let spec: RowSpec
    var focus: FocusState<String?>.Binding

    @Environment(AppModel.self) private var model
    @State private var sagas: [Saga]?

    var body: some View {
        Group {
            if sagas?.isEmpty == true {
                Color.clear.frame(height: 1)
            } else {
                VStack(alignment: .leading, spacing: Theme.Layout.rowTitleSpacing) {
                    RowTitle(text: spec.name)
                    ScrollView(.horizontal) {
                        LazyHStack(alignment: .top, spacing: Theme.Layout.rowSpacing) {
                            ForEach(sagas ?? []) { saga in
                                SagaButton(saga: saga).focused(focus, equals: "\(spec.id)|\(saga.id)")
                            }
                        }
                        .padding(.horizontal, Theme.Layout.contentLeading)
                        .padding(.vertical, 20)
                    }
                    .scrollClipDisabled()
                    .frame(minHeight: Theme.Layout.poster.height + 40, alignment: .top)
                }
                .focusSection()
            }
        }
        .task(id: model.catalogRevision) {
            guard let found = try? await model.catalog.sagas(Array(Catalog.popularSagas.prefix(Catalog.homeSagas))) else {
                if sagas == nil, !Task.isCancelled { sagas = [] }
                return
            }
            sagas = found
        }
    }
}

/// Rangée « Reprendre » de l'accueil : cartes paysage avec barre rouge.
struct ContinueRow: View {
    static let rowID = "continue"

    let entries: [ContinueEntry]
    var focus: FocusState<String?>.Binding
    var firstFocus = false

    @Environment(Router.self) private var router
    @Environment(\.rootFocus) private var rootFocus

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Layout.rowTitleSpacing) {
            RowTitle(text: Text("Reprendre (rangée)"))
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 48) {
                    ForEach(Array(entries.enumerated()), id: \.element.mediaKey) { index, entry in
                        ContinueItem(entry: entry)
                            .focused(focus, equals: "\(Self.rowID)|\(entry.mediaKey)")
                            .prefersRootFocus(firstFocus && index == 0, in: rootFocus)
                    }
                }
                .padding(.horizontal, Theme.Layout.contentLeading)
                .padding(.vertical, 20)
            }
            .scrollClipDisabled()
        }
        .focusSection()
    }
}

/// Une carte « Reprendre ». Sans infos gardées (entrée venue du site), titre
/// et image viennent de la fiche TMDB.
private struct ContinueItem: View {
    let entry: ContinueEntry
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @State private var details: Details?

    var body: some View {
        Button {
            // Reprise directe dans le lecteur, comme sur Android TV.
            let request = PlayRequest(type: entry.type, tmdbId: entry.id, season: entry.season, episode: entry.episode)
            router.launch(PlayTarget(request: request,
                                   title: entry.meta?.title ?? details?.item.title ?? "",
                                   backdropPath: entry.meta?.backdropPath ?? details?.item.backdropPath,
                                   episodeTitle: entry.meta?.episodeName,
                                   seasons: details?.seasonNumbers ?? []), model: model)
        } label: {
            ContinueCard(entry: entry,
                         title: entry.meta?.title ?? details?.item.title ?? "",
                         backdropPath: entry.meta?.backdropPath ?? details?.item.backdropPath)
        }
        .buttonStyle(CardButtonStyle())
        .continueMenu(entry, item: details?.item ?? MediaItem(
            id: entry.id, type: entry.type, title: entry.meta?.title ?? "", posterPath: nil,
            backdropPath: entry.meta?.backdropPath, overview: "", rating: nil, year: nil))
        // L'épisode suivant prend la même carte : sans infos gardées, la fiche est à demander à ce moment-là.
        .task(id: entry.key) {
            guard entry.meta?.title == nil || entry.meta?.backdropPath == nil else { return }
            details = try? await model.catalog.details(type: entry.type, id: entry.id)
        }
    }
}
