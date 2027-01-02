import SwiftUI

/// Affiche avec titre, note et année posés dessus, comme les cartes du site.
struct PosterCard: View {
    let item: MediaItem
    var width: CGFloat? = 144
    var badge: Text?
    var ratio: Double?
    var footnote: String?
    @Environment(AppModel.self) private var model

    var body: some View {
        Color.clear
            .aspectRatio(2 / 3, contentMode: .fit)
            .overlay { RemoteImage(url: TmdbImage.poster(item.posterPath), maxPixel: 513, placeholder: Ink.waiting) }
            .overlay {
                LinearGradient(stops: [.init(color: .clear, location: 0.45), .init(color: .black.opacity(0.92), location: 1)],
                               startPoint: .top, endPoint: .bottom)
            }
            .overlay(alignment: .bottomLeading) { caption }
            .overlay(alignment: .topLeading) {
                VStack(alignment: .leading, spacing: 4) {
                    Tag(text: Text(item.type == .tv ? "Série" : "Film"))
                    if let badge {
                        badge.font(.system(size: 10, weight: .bold)).padding(.horizontal, 8).frame(minHeight: 20)
                            .background(Theme.accent, in: Capsule())
                    }
                }
                .padding(8)
            }
            .overlay(alignment: .bottom) { if let ratio, ratio > 0 { WatchBar(ratio: ratio) } }
            .foregroundStyle(.white)
            .frame(width: width)
            .clipShape(RoundedRectangle(cornerRadius: Ink.corner))
            .overlay(RoundedRectangle(cornerRadius: Ink.corner).stroke(.white.opacity(0.1)))
            .contentShape(.rect(cornerRadius: Ink.corner))
            .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: Ink.corner))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: [item.title, item.year, footnote].compactMap(\.self).joined(separator: ", ")))
    }

    private var caption: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(verbatim: item.title).font(.footnote.weight(.semibold)).lineLimit(1)
            HStack(spacing: 8) {
                if let rating = item.rating, rating > 0 {
                    Label { Text(verbatim: Format.rating(rating, locale: model.language.locale)) } icon: {
                        Image(systemName: "star.fill").foregroundStyle(Ink.star)
                    }
                }
                if let year = item.year { Text(verbatim: year) }
            }
            .labelStyle(TightLabel())
            .font(.caption2)
            .foregroundStyle(Ink.soft)
            if let footnote { Text(verbatim: footnote).font(.caption2).foregroundStyle(Ink.soft).lineLimit(1) }
        }
        .padding(10)
    }
}

struct TightLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 3) { configuration.icon; configuration.title }
    }
}

/// Affiche qui ouvre la fiche ; appui long : le menu du titre.
struct PosterButton: View {
    let item: MediaItem
    var width: CGFloat? = 144
    @Environment(Router.self) private var router

    var body: some View {
        Button { router.open(item) } label: { PosterCard(item: item, width: width) }
            .buttonStyle(PressStyle())
            .accessibilityIdentifier("poster")
            .titleMenu(item)
    }
}

/// Titre d'une rangée, comme sur le site : icône et trait rouges, majuscules.
struct RowHeader: View {
    let title: Text
    let icon: String
    var more: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: icon).foregroundStyle(Theme.accent).accessibilityHidden(true)
                title.textCase(.uppercase).tracking(0.4)
                Spacer(minLength: 8)
                if let more {
                    Button(action: more) {
                        HStack(spacing: 4) {
                            Text("Voir tout")
                            Image(systemName: "chevron.right").font(.caption2.bold())
                        }
                        .font(.caption.weight(.medium)).foregroundStyle(Ink.soft)
                        .padding(.horizontal, 12).frame(minHeight: 28)
                        .background(.white.opacity(0.05), in: Capsule())
                        .overlay(Capsule().stroke(Ink.line))
                        // Plus grand au doigt qu'à l'œil, sans écarter la rangée.
                        .contentShape(Rectangle().inset(by: -8))
                    }
                    .buttonStyle(PressStyle())
                    .fixedSize()
                }
            }
            .font(.title3.bold())
            Capsule()
                .fill(LinearGradient(colors: [Theme.accent, Theme.accent.opacity(0.4)], startPoint: .leading, endPoint: .trailing))
                .frame(width: 40, height: 3)
                .accessibilityHidden(true)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, Ink.side)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isHeader)
    }
}

/// Rangée qui défile sous son titre.
struct Strip<Content: View>: View {
    let title: Text
    var icon = "film"
    var more: (() -> Void)?
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            RowHeader(title: title, icon: icon, more: more)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 16) { content }
                    .scrollTargetLayout()
                    .padding(.horizontal, Ink.side)
            }
            .scrollTargetBehavior(.viewAligned(limitBehavior: .never))
        }
    }
}

/// Grille d'affiches.
struct PosterGrid: View {
    let items: [MediaItem]
    /// Dernière affiche à l'écran : la page suivante se charge.
    var onEnd: () -> Void = {}

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 16)], spacing: 16) {
            ForEach(items, id: \.key) { item in
                PosterButton(item: item, width: nil)
                    .onAppear { if item.key == items.last?.key { onEnd() } }
            }
        }
        .padding(.horizontal, Ink.side)
    }
}

/// Grille d'une rangée de TMDB, page après page.
struct PagedPosters: View {
    let spec: RowSpec
    @Environment(AppModel.self) private var model
    @State private var items: [MediaItem] = []
    @State private var page = 0
    @State private var hasMore = true
    @State private var failed = false
    @State private var loading = false

    var body: some View {
        VStack(spacing: 20) {
            PosterGrid(items: items) { Task { await next() } }
            if failed {
                StateView(icon: "wifi.slash", title: items.isEmpty ? "Catalogue injoignable" : "La suite n'a pas pu être chargée.",
                          detail: "Vérifie ta connexion, puis réessaie.", action: "Réessayer") { Task { await next() } }
            } else if loading || (items.isEmpty && hasMore) {
                ProgressView().frame(maxWidth: .infinity).padding(40)
            } else if items.isEmpty {
                StateView(icon: "film.stack", title: "Aucun titre", detail: "Essaie avec d'autres filtres.")
            }
        }
        .task(id: PageKey(spec: spec, revision: model.catalogRevision)) {
            (items, page, hasMore, failed, loading) = ([], 0, true, false, false)
            await next()
        }
    }

    private struct PageKey: Equatable { var spec: RowSpec; var revision: Int }

    private func next() async {
        guard hasMore, !loading else { return }
        let asked = spec
        loading = true
        failed = false
        // Un profil limité peut vider une page : on lit la suivante, quelques fois au plus.
        for _ in 0..<5 {
            do {
                let found = try await model.catalog.page(asked, page: page + 1)
                guard !Task.isCancelled, asked == spec else { return }
                page += 1
                hasMore = found.hasMore
                let known = Set(items.map(\.key))
                let new = found.items.filter { !known.contains($0.key) }
                items += new
                if !new.isEmpty || !hasMore { break }
            } catch {
                guard !Task.isCancelled, asked == spec else { return }
                failed = true
                break
            }
        }
        loading = false
    }
}
