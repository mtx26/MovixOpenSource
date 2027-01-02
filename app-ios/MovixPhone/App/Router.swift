import Observation
import SwiftUI

enum AppTab: String, CaseIterable {
    case home, explore, library, profile, search

    var title: LocalizedStringKey {
        switch self {
        case .home: "Accueil"
        case .explore: "Explorer"
        case .library: "Bibliothèque"
        case .profile: "Profil"
        case .search: "Recherche"
        }
    }

    var icon: String {
        switch self {
        case .home: "house"
        case .explore: "safari"
        case .library: "bookmark"
        case .profile: "person"
        case .search: "magnifyingglass"
        }
    }
}

/// Pages poussées dans un onglet ; le glissé depuis le bord gauche revient en arrière.
enum Route: Hashable {
    case details(MediaItem)
    case person(CastMember)
    case collection(RowSpec)
    case browse(BrowsePage)
    case explore(ExplorePage)
    case provider(StreamingProvider)
    case settings(SettingsPage?)
    case parties
    case live
    case alerts, notices, downloads
    case download(PlayTarget)
    case tool(ToolPage)
}

/// Feuilles par-dessus la page.
enum Overlay: Identifiable, Hashable {
    case link, profiles
    case lists(CustomList.Item)
    /// Réglages d'un salon pour ce titre, avant de le lancer.
    case party(PlayTarget)

    var id: String {
        switch self {
        case .link: "link"
        case .profiles: "profiles"
        case .lists(let item): "lists:\(item.key)"
        case .party: "party"
        }
    }
}

/// Navigation : une pile de pages par onglet. Mêmes noms que celui de la télé (`open`, `launch`,
/// `overlay`), dont se servent les menus partagés.
@Observable
final class Router {
    var tab: AppTab = .home
    var paths: [AppTab: [Route]] = [:]
    var overlay: Overlay?
    /// À faire une fois la feuille refermée : une question posée avant ne s'ouvrirait pas.
    @ObservationIgnored var afterOverlay: (() -> Void)?
    var playing: PlayTarget?
    /// Chaîne ouverte en direct.
    var live: LiveTarget?
    /// Lecteur réduit en fenêtre flottante, par-dessus les pages.
    var minimized = false
    /// Hausse à chaque lancement : le lecteur d'avant s'arrête.
    private(set) var launches = 0
    /// Lancé en entrant dans un salon.
    private(set) var joining = false
    /// Salon à ouvrir dès que le titre lancé se lit.
    var partyPlan: PartyPlan?
    /// Hausse quand on retouche l'onglet ouvert, déjà à sa première page : elle remonte en haut.
    private(set) var scrollsToTop = 0
    /// Partie de la bibliothèque à ouvrir, depuis le profil.
    var libraryPart: LibraryPart = .shelf(.watchlist)

    var path: [Route] {
        get { paths[tab] ?? [] }
        set { paths[tab] = newValue }
    }

    func binding(_ tab: AppTab) -> Binding<[Route]> {
        Binding(get: { self.paths[tab] ?? [] }, set: { self.paths[tab] = $0 })
    }

    func select(_ tab: AppTab) {
        guard tab == self.tab else { return self.tab = tab }
        if path.isEmpty { scrollsToTop += 1 } else { path = [] }
    }

    func push(_ route: Route) { path.append(route) }

    func open(_ item: MediaItem) { push(.details(item)) }

    func open(_ person: CastMember) { push(.person(person)) }

    func openLibrary(_ part: LibraryPart) {
        libraryPart = part
        paths[.library] = []
        tab = .library
    }

    /// Après un lancement, à la place de la page « Télécharger » ; le film en cours continue en petit.
    func openDownloads() {
        var pages = path
        if case .download = pages.last { pages.removeLast() }
        if pages.last != .downloads { pages.append(.downloads) }
        path = pages
        if playing != nil { minimized = true }
    }

    /// Titre pas encore sorti, le temps de la question.
    struct Upcoming { var day: String; var target: PlayTarget; var party: PartyPlan? }
    private(set) var upcoming: Upcoming?
    var askingUpcoming = false

    /// Lit le titre ; pas encore sorti, on demande d'abord, comme sur le site.
    func launch(_ target: PlayTarget, model: AppModel, party: PartyPlan? = nil) {
        Task {
            guard let day = await model.unreleased(target.request) else { return play(target, party: party) }
            upcoming = Upcoming(day: day, target: target, party: party)
            askingUpcoming = true
        }
    }

    func play(_ target: PlayTarget, joining: Bool = false, party: PartyPlan? = nil) {
        launches += 1
        self.joining = joining
        partyPlan = party
        minimized = false
        live = nil
        playing = target
    }

    /// Le film en cours se ferme : un seul son à la fois.
    func watch(_ channel: LiveTarget) {
        playing = nil
        minimized = false
        live = channel
    }

    /// Film, ou épisode à reprendre d'une série.
    func launch(_ item: MediaItem, model: AppModel, wantsUHD: Bool = false) {
        Task {
            launch(PlayTarget(request: await model.requestToPlay(item), title: item.title, backdropPath: item.backdropPath, wantsUHD: wantsUHD), model: model)
        }
    }

    func launch(_ entry: ContinueEntry, model: AppModel) {
        let request = PlayRequest(type: entry.type, tmdbId: entry.id, season: entry.season, episode: entry.episode, anime: entry.animeMode)
        play(PlayTarget(request: request, title: entry.meta?.title ?? "", backdropPath: entry.meta?.backdropPath, episodeTitle: entry.meta?.episodeName))
    }

    /// Autre profil : rien des pages de l'ancien ne reste ouvert.
    func restart() {
        paths = [:]
        tab = .home
    }

    /// Profil devenu limité : quitte la première page qui lui est fermée, et celles ouvertes depuis elle.
    func leaveClosedPages() {
        if live != nil { (live, minimized) = (nil, false) }
        for (tab, path) in paths {
            let closed = path.firstIndex { route in
                if route == .parties || route == .live { return true }
                if case .tool(let page) = route { return page.closedUnderLimit }
                guard case .explore(let page) = route else { return false }
                return page.closedUnderLimit
            }
            if let closed { paths[tab] = Array(path[..<closed]) }
        }
    }
}
