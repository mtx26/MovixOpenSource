import Foundation

/// Page d'une plateforme de streaming : mêmes règles et mêmes rangées que `ProviderContent.tsx` du site.
nonisolated struct ProviderPage: Sendable {
    enum Kind: Hashable, Sendable { case trending, recent(MediaType), genre(Int), best }

    struct Row: Sendable, Identifiable {
        var kind: Kind
        var items: [MediaItem]
        var id: Kind { kind }
    }

    /// Titre d'une liste TMDB, avec ce que `MediaItem` ne garde pas.
    struct Title: Sendable {
        var item: MediaItem
        var genres: [Int] = []
        var popularity = 0.0
    }

    private static let least = 4, longest = 15, mostGenres = 8, mostRows = 10

    /// Titres à la une, les mieux notés d'abord.
    var hero: [MediaItem]
    var rows: [Row]

    init(_ titles: [Title]) {
        var seen: Set<String> = []
        let all = titles.filter { title in
            title.item.posterPath != nil && !title.item.overview.isEmpty
                // Titre resté en chinois : TMDB n'a pas de traduction.
                && !title.item.title.unicodeScalars.contains { (0x4E00...0x9FFF).contains($0.value) }
                && seen.insert(title.item.key).inserted
        }.sorted { $0.popularity > $1.popularity }
        let items = all.map(\.item)
        let best = items.sorted { ($0.rating ?? 0) > ($1.rating ?? 0) }
        hero = Array(best.filter { $0.backdropPath != nil }.prefix(5))

        func recent(_ type: MediaType) -> Row {
            Row(kind: .recent(type), items: items.filter { $0.type == type && $0.releasedOn?.isEmpty == false }.sorted { $0.releasedOn ?? "" > $1.releasedOn ?? "" })
        }
        let genres = Set(all.flatMap(\.genres)).sorted().map { id in Row(kind: .genre(id), items: all.filter { $0.genres.contains(id) }.map(\.item)) }
            .filter { $0.items.count >= Self.least }
            .sorted { min($0.items.count, Self.longest) > min($1.items.count, Self.longest) }
            .prefix(Self.mostGenres)
        let wanted = [recent(.tv), recent(.movie)] + genres + [Row(kind: .best, items: best)]

        // Un titre n'est que dans une rangée, la première qui le veut.
        var used: Set<String> = []
        let exclusive = wanted.filter { $0.items.count >= Self.least }.map { row in
            Row(kind: row.kind, items: row.items.prefix(Self.longest).filter { used.insert($0.key).inserted })
        }
        let trending = Row(kind: .trending, items: Array(items.prefix(10)))
        rows = (trending.items.isEmpty ? [] : [trending]) + exclusive.filter { $0.items.count >= Self.least }.prefix(Self.mostRows)
    }
}

extension Catalog {
    /// Les trois premières pages de films et de séries de la plateforme, permises au profil qui regarde.
    func providerPage(_ id: Int) async throws -> ProviderPage {
        let client = client
        let results = await withTaskGroup(of: (Int, Result<[ProviderPage.Title], Error>).self) { group in
            for (index, type) in [MediaType.movie, .tv].enumerated() {
                var filter = DiscoverFilter(provider: id)
                filter.type = type
                let spec = filter.spec
                for page in 1...3 {
                    group.addTask {
                        do {
                            let found = try await client.list(path: spec.path, params: spec.resolvedParams(), page: page)
                            let titles = found.results.compactMap { raw in
                                raw.toMediaItem(fallback: type).map { ProviderPage.Title(item: $0, genres: raw.genreIds ?? [], popularity: raw.popularity ?? 0) }
                            }
                            return (index * 3 + page, .success(titles))
                        } catch { return (index * 3 + page, .failure(error)) }
                    }
                }
            }
            var out: [(Int, Result<[ProviderPage.Title], Error>)] = []
            for await result in group { out.append(result) }
            return out.sorted { $0.0 < $1.0 }.map(\.1)
        }
        let titles = results.flatMap { (try? $0.get()) ?? [] }
        if titles.isEmpty, case .failure(let error)? = results.first(where: { if case .failure = $0 { true } else { false } }) { throw error }
        return ProviderPage(await allowedOnly(titles) { TitleRef(type: $0.item.type, id: $0.item.id, adult: $0.item.adult) })
    }
}
