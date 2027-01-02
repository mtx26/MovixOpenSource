import SwiftUI

extension View {
    /// Appui long sur l'affiche d'un titre : lire tout de suite, listes, vu. `started` : titre « En cours », avec « Retirer ».
    /// `list` : liste perso ouverte, dont le titre peut être retiré.
    /// `preview` : ce que le menu soulève, quand la ligne seule n'a pas de fond.
    /// `remove` : retrait d'« En cours », du rangement ouvert `shelf` ou de la liste `list`, fait par l'écran, qui sait l'annuler. `erase` : ajoute « Supprimer de l'historique ».
    @ViewBuilder
    func titleMenu(_ item: MediaItem, started: ContinueEntry? = nil, list: String? = nil, shelf: Shelf? = nil, preview: AnyView? = nil,
                   remove: (() -> Void)? = nil, erase: (() -> Void)? = nil) -> some View {
        if let started {
            modifier(ContinueMenu(entry: started, item: item, label: erase == nil ? "Retirer" : "Retirer de « En cours »", preview: preview, remove: remove, erase: erase))
        } else {
            modifier(TitleMenu(item: item, list: list, shelf: shelf, preview: preview, remove: remove))
        }
    }

    @ViewBuilder
    fileprivate func menu<Items: View>(preview: AnyView?, @ViewBuilder _ items: () -> Items) -> some View {
        if let preview { contextMenu(menuItems: items) { preview } } else { contextMenu(menuItems: items) }
    }

    /// Appui long sur une carte « Reprendre » : fiche, Ma liste, retrait.
    func continueMenu(_ entry: ContinueEntry, item: MediaItem) -> some View {
        modifier(ContinueMenu(entry: entry, item: item))
    }
}

private struct TitleMenu: ViewModifier {
    let item: MediaItem
    var list: String?
    var shelf: Shelf?
    var preview: AnyView?
    var remove: (() -> Void)?
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router

    func body(content: Content) -> some View {
        content.menu(preview: preview) {
            Button { play() } label: {
                Label(started ? "Reprendre" : "Regarder", systemImage: "play.fill")
            }
            ShelfButtons(item: item, open: shelf, remove: remove)
            if let list { RemoveFromList(item: item.listItem, list: list, remove: remove) }
        }
    }

    /// D'après l'historique, comme la fiche : un titre retiré de « Reprendre » reste commencé.
    private var started: Bool {
        if item.type == .tv { return Library.resumeEpisode(model.store.values, tvId: item.id) != nil }
        guard let p = Library.progress(model.store.values, Library.movieProgressKey(item.id)) else { return false }
        return p.position > 0 && !Library.isFinished(p)
    }

    private func play() {
        Task {
            router.launch(PlayTarget(request: await model.requestToPlay(item), title: item.title, backdropPath: item.backdropPath), model: model)
        }
    }
}

private struct ContinueMenu: ViewModifier {
    let entry: ContinueEntry
    let item: MediaItem
    var label: LocalizedStringKey = "Retirer de « Reprendre »"
    var preview: AnyView?
    var remove: (() -> Void)?
    var erase: (() -> Void)?
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router

    func body(content: Content) -> some View {
        content.menu(preview: preview) {
            Button { router.open(item) } label: {
                Label("Voir la fiche", systemImage: "info.circle")
            }
            ShelfButtons(item: item, started: true)
            Button(role: erase == nil ? .destructive : nil) { if let remove { remove() } else { model.hideFromContinue(entry) } } label: {
                Label(label, systemImage: "minus.circle")
            }
            if let erase { Button(role: .destructive, action: erase) { Label("Supprimer de l'historique", systemImage: "trash") } }
        }
    }
}

struct RemoveFromList: View {
    let item: CustomList.Item
    let list: String
    var remove: (() -> Void)?
    @Environment(AppModel.self) private var model

    var body: some View {
        Button(role: .destructive) { if let remove { remove() } else { model.toggle(item, inList: list) } } label: { Label("Retirer de la liste", systemImage: "minus.circle") }
    }
}

/// Ma liste, favoris, vu et listes perso.
private struct ShelfButtons: View {
    let item: MediaItem
    /// Titre en cours : il ne va plus dans « À voir ».
    var started = false
    /// Rangement ouvert à l'écran, qui retire lui-même avec `remove`.
    var open: Shelf?
    var remove: (() -> Void)?
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router

    var body: some View {
        let listed = model.isIn(.watchlist, item), favorite = model.isIn(.favorites, item), watched = model.isIn(.watched, item)
        if listed || (!started && model.canWatchlist(item)) {
            Button { toggle(.watchlist) } label: {
                Label(listed ? "Retirer de « À voir »" : "Ajouter à « À voir »", systemImage: listed ? "bookmark.fill" : "bookmark")
            }
        }
        Button { toggle(.favorites) } label: {
            Label(favorite ? "Retirer des favoris" : "Ajouter aux favoris", systemImage: favorite ? "heart.fill" : "heart")
        }
        Button { toggle(.watched) } label: {
            Label(watched ? "Retirer de « Vu »" : "Marquer comme vu", systemImage: "checkmark")
        }
        Button { router.overlay = .lists(item.listItem) } label: { Label("Ajouter à une liste", systemImage: "text.badge.plus") }
    }

    /// Sans affiche connue, la fiche est lue d'abord : le titre a son image dans la liste.
    private func toggle(_ shelf: Shelf) {
        if shelf == open, let remove, model.isIn(shelf, item) { return remove() }
        Task {
            var target = item
            if target.posterPath == nil || target.title.isEmpty,
               let details = try? await model.catalog.details(type: item.type, id: item.id) {
                target = details.item
            }
            model.toggle(shelf, target)
        }
    }
}

extension View {
    /// Appui long sur un épisode : le marquer vu, ou toute sa saison.
    func episodeMenu(show: MediaItem, season: Int, episode: Episode, watched: Bool, episodes: [Episode], ended: Bool) -> some View {
        modifier(EpisodeMenu(show: show, season: season, episode: episode, watched: watched, episodes: episodes, ended: ended))
    }
}

private struct EpisodeMenu: ViewModifier {
    let show: MediaItem
    let season: Int
    let episode: Episode
    let watched: Bool
    let episodes: [Episode]
    /// Série terminée : un épisode sans date y est sorti, comme pour `Catalog.airedEpisodes`.
    let ended: Bool
    @Environment(AppModel.self) private var model
    @State private var unreadable = false

    func body(content: Content) -> some View {
        content.contextMenu {
            let isAired = aired.contains(episode)
            // Sans date, rien à annoncer : ni alerte, ni « vu ».
            if !isAired, episode.airDate != nil {
                let alerted = model.hasAlert(show, season: season, episode: episode.number)
                let toggle = Button { model.toggleAlert(show, season: season, episode: episode) } label: {
                    Label(alerted ? "Alerte activée" : "M'alerter", systemImage: alerted ? "bell.fill" : "bell")
                }
                #if os(iOS)
                if alerted { toggle } else {
                    Menu { alertDelays { model.toggleAlert(show, season: season, episode: episode, daysBefore: $0) } } label: { Label("M'alerter", systemImage: "bell") }
                }
                #else
                toggle
                #endif
            }
            if isAired || watched {
                Button { set(!watched, [episode]) } label: {
                    Label(watched ? "Retirer de « Vu »" : "Marquer comme vu", systemImage: "checkmark")
                }
            }
            if isAired, season > 0, season > 1 || aired.contains(where: { $0.number < episode.number }) {
                Button { Task { unreadable = await !model.watchUpTo(show, season: season, episode: episode.number) } } label: {
                    Label("Marquer vu jusqu'ici", systemImage: "checkmark.circle")
                }
            }
            Button { set(true, aired) } label: { Label("Marquer la saison comme vue", systemImage: "checkmark.circle.fill") }
            Button { set(false, episodes) } label: { Label("Marquer la saison comme non vue", systemImage: "circle") }
        }
        .alert("Une saison n'a pas pu être chargée.", isPresented: $unreadable) {} message: { Text("Rien n'a été marqué.") }
    }

    /// Un épisode à venir ne peut pas être vu.
    private var aired: [Episode] {
        let today = RowSpec.isoDay(Date())
        return episodes.filter { $0.airDate.map { $0 <= today } ?? ended }
    }

    private func set(_ watched: Bool, _ list: [Episode]) {
        model.setWatched(watched, show: show, season: season, episodes: list.map(\.number))
    }
}
