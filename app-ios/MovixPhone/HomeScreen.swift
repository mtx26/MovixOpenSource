import SwiftUI

/// Rangées de l'accueil, celles du registre commun.
struct HomeScreen: View {
    @Environment(AppModel.self) private var model
    @State private var rows: [CatalogRow] = []
    @State private var failed = false
    @State private var attempt = 0

    var body: some View {
        NavigationStack {
            ScrollView {
                Image("MovixWordmark")
                    .resizable()
                    .scaledToFit()
                    .frame(height: 24)
                    .accessibilityLabel(Text(verbatim: "Movix"))
                    .padding(.vertical, 12)
                LazyVStack(alignment: .leading, spacing: 28) {
                    ForEach(rows) { PosterRow(row: $0) }
                }
                .padding(.bottom, 24)
            }
            .background(Theme.background)
            .overlay { if rows.isEmpty { waiting } }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: MediaItem.self) { DetailsScreen(item: $0) }
        }
        .task(id: [model.catalogRevision, attempt]) { await load() }
    }

    @ViewBuilder
    private var waiting: some View {
        if failed {
            VStack(spacing: 16) {
                Text("Catalogue injoignable").font(Theme.body(17, weight: .semibold))
                Button { attempt += 1 } label: { Text("Réessayer") }
                    .buttonStyle(.borderedProminent)
            }
        } else {
            ProgressView()
        }
    }

    private func load() async {
        failed = false
        let specs = model.registry.rows(for: .home).filter { $0.source == .tmdb || $0.source == .animeCatalogue }
        let found = (try? await model.catalog.load(specs)) ?? []
        guard !Task.isCancelled else { return }
        rows = found
        failed = found.isEmpty
    }
}

private struct PosterRow: View {
    let row: CatalogRow

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            row.spec.name
                .font(Theme.body(20, weight: .bold))
                .foregroundStyle(Theme.text)
                .padding(.horizontal, 16)
                .accessibilityAddTraits(.isHeader)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 12) {
                    ForEach(row.items, id: \.key) { item in
                        NavigationLink(value: item) {
                            RemoteImage(url: TmdbImage.poster(item.posterPath), maxPixel: 513)
                                .frame(width: 114, height: 171)
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                        }
                        .accessibilityLabel(Text(verbatim: item.title))
                        .accessibilityIdentifier("poster")
                    }
                }
                .padding(.horizontal, 16)
            }
            .frame(height: 171)
        }
    }
}
