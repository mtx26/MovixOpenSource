import Foundation
import Observation

/// Liste ouverte de la TV en direct : ses chaînes, le genre choisi et la recherche.
@Observable
final class LiveGuide {
    private(set) var catalogs: [LiveCatalog] = []
    private(set) var catalog: LiveCatalog?
    private(set) var channels: [LiveChannel]?
    private(set) var failed = false
    private(set) var attempt = 0
    var genre: String?
    var query = ""

    @ObservationIgnored private let model: AppModel
    /// Dernière liste ouverte sur cet appareil.
    private static let lastKey = "movix_tv_live_catalog"

    init(_ model: AppModel) { self.model = model }

    struct LoadKey: Hashable {
        var catalog: LiveCatalog?
        var attempt: Int
    }

    /// Change quand les chaînes sont à relire.
    var loadKey: LoadKey { LoadKey(catalog: catalog, attempt: attempt) }

    /// Listes proposées : les favoris d'abord, s'il y en a.
    var tabs: [LiveCatalog] {
        let favorites = catalog == .favorites || !Library.liveFavorites(model.store.values).isEmpty
        return catalogs.isEmpty || !favorites ? catalogs : [.favorites] + catalogs
    }

    /// L'appui long ne se devine pas : dit tant qu'aucune chaîne n'est en favori.
    var showsFavoriteHint: Bool {
        channels?.isEmpty == false && catalog?.isEvents == false && catalog?.isWebOnly == false && Library.liveFavorites(model.store.values).isEmpty
    }

    /// Genres de la liste ouverte, les plus fournis d'abord.
    var genres: [String] { LiveTv.genres(channels ?? []) }

    /// Chaînes du genre choisi qui répondent à la recherche.
    var shown: [LiveChannel] {
        var list = channels ?? []
        // Retirée des favoris, une chaîne quitte leur liste aussitôt.
        if catalog == .favorites { list = list.filter { Library.isLiveFavorite(model.store.values, $0) } }
        return LiveTv.search(genre == nil ? list : list.filter { $0.genre == genre }, query)
    }

    /// Favoris à part, tant que rien ne filtre la liste.
    func favorites(in shown: [LiveChannel]) -> [LiveChannel] {
        genre == nil && query.isEmpty && catalog != .favorites ? shown.filter { Library.isLiveFavorite(model.store.values, $0) } : []
    }

    func retry() { attempt += 1 }

    func open(_ next: LiveCatalog) {
        guard next != catalog else { return }
        channels = nil
        genre = nil
        query = ""
        catalog = next
        UserDefaults.standard.set(next.id, forKey: Self.lastKey)
    }

    func loadCatalogs() async {
        failed = false
        do {
            let found = try await model.movix.liveCatalogs(vip: model.vip.activeKey != nil)
            guard !Task.isCancelled else { return }
            catalogs = found
            if catalog.map(tabs.contains) != true {
                let home = model.language.locale.language.languageCode?.identifier == "en" ? "vavoo_united-kingdom" : "vavoo_france"
                let last = UserDefaults.standard.string(forKey: Self.lastKey)
                channels = nil
                catalog = tabs.first { $0.id == last } ?? found.first { $0.id == home } ?? found.first
            }
            if found.isEmpty { failed = true }
        } catch {
            if !Task.isCancelled { failed = true }
        }
    }

    /// Relit les chaînes de la liste ouverte, jusqu'à l'annulation.
    func followChannels() async {
        repeat {
            await loadChannels()
            try? await Task.sleep(for: LiveTv.refresh)
        } while !Task.isCancelled
    }

    /// Favoris avec leurs serveurs ; une liste injoignable n'empêche pas de montrer les siens.
    private func favoriteChannels() async -> [LiveChannel] {
        let movix = model.movix
        let lists = Set(Library.liveFavorites(model.store.values).compactMap(\.catalog))
        let found = await withTaskGroup(of: [LiveChannel].self) { group in
            for id in lists { group.addTask { (try? await movix.liveChannels(LiveCatalog(id: id, name: id))) ?? [] } }
            var all: [LiveChannel] = []
            for await list in group { all += list }
            return all
        }
        return Library.liveFavorites(model.store.values, in: found)
    }

    private func loadChannels() async {
        guard let catalog else { return }
        do {
            let found = catalog == .favorites ? await favoriteChannels() : try await model.movix.liveChannels(catalog)
            guard !Task.isCancelled else { return }
            channels = found
            failed = false
        } catch {
            if !Task.isCancelled, channels == nil { failed = true }
        }
    }
}
