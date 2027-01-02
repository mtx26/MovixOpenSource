import AVKit
import UIKit

/// Ce que l'appli ajoute au lecteur du système : menus Épisodes, Sous-titres et
/// Source, et boutons « Passer » et « Épisode suivant ».
final class PlayerMenus: NSObject, AVPlayerViewControllerDelegate {
    weak var controller: PlayerController?
    private(set) weak var viewController: AVPlayerViewController?
    /// Contenu des menus en place : un menu ouvert n'est reconstruit que s'il change.
    private var menuSignature: String?
    private var shownAction: String?

    func attach(_ viewController: AVPlayerViewController) {
        self.viewController = viewController
        viewController.delegate = self
        // Sans elle, un bouton non choisi (« Générique ») prend la couleur d'accent, illisible sur l'image.
        viewController.view.tintColor = .white
        viewController.view.addGestureRecognizer(RemoteActivity { [weak self] in self?.controller?.userActivity() })
        // Vitesse : réglage du système, gardé d'une source et d'un épisode à l'autre (`defaultRate`).
        viewController.speeds = PlayerMenuRules.speeds.map {
            NamedSpeed(rate: $0, localizedName: PlayerMenuRules.speedLabel($0, locale: L10n.locale))
        }
        menuSignature = nil
        refresh()
    }

    /// Les commandes du système couvriraient les sous-titres : ils montent avec elles, comme sur Android TV et LG.
    func playerViewController(_ playerViewController: AVPlayerViewController, willTransitionToVisibilityOfTransportBar visible: Bool,
                              with coordinator: any AVPlayerViewControllerAnimationCoordinator) {
        controller?.subtitles.controlsShown = visible
        controller?.barVisible = visible
    }

    /// Menus de la barre de lecture : Épisodes, Sous-titres, Qualité, Source, Regarder ensemble.
    func refresh() {
        guard let vc = viewController, let controller else { return }
        var menus: [UIMenuElement] = []
        // Dans un salon conduit par un autre, le titre vient de lui.
        if !controller.guided, let episodes = episodesMenu(controller) { menus.append(episodes) }
        if let subtitleMenu = controller.subtitles.menu() { menus.append(subtitleMenu) }
        if let image = imageMenu(controller) { menus.append(image) }
        if let source = sourceMenu(controller) { menus.append(source) }
        if let party = partyMenu(controller) { menus.append(party) }
        if !controller.inParty { menus.append(settingsMenu(controller)) }
        // Même contenu : un menu ouvert n'est pas refait sous le focus.
        let signature = Self.signature(menus)
        if signature != menuSignature {
            menuSignature = signature
            vc.transportBarCustomMenuItems = menus
        }
        refreshContextualActions()
    }

    /// Au bout d'un épisode, la carte de la suite reste seule : sans titre ni barre de lecture, comme sur Android TV.
    func setTransportBar(_ shown: Bool) {
        guard let vc = viewController, vc.playbackControlsIncludeTransportBar != shown else { return }
        vc.playbackControlsIncludeTransportBar = shown
    }

    /// Menu Paramètres : la boucle, et la progression à remettre à zéro. Toute la série : un sous-menu dit ce qui s'efface.
    private func settingsMenu(_ controller: PlayerController) -> UIMenu {
        let loop = UIAction(title: String(localized: "Lecture en boucle", bundle: L10n.bundle), image: UIImage(systemName: "repeat"), state: controller.loops ? .on : .off) { [weak controller] _ in
            controller?.loops.toggle()
        }
        let title = String(localized: "Réinitialiser la progression", bundle: L10n.bundle), image = UIImage(systemName: "arrow.counterclockwise")
        func reset(_ title: String, _ image: UIImage? = nil) -> UIAction {
            UIAction(title: title, image: image) { [weak controller] _ in controller?.resetProgress() }
        }
        let progress: UIMenuElement = controller.target.request.isTv ? UIMenu(title: title, image: image, children: [
            reset(String(localized: "Cet épisode", bundle: L10n.bundle)),
            UIMenu(title: String(localized: "Toute la série", bundle: L10n.bundle), children: [
                UIAction(title: String(localized: "Réinitialiser", bundle: L10n.bundle), subtitle: String(localized: "La progression de tous les épisodes est effacée.", bundle: L10n.bundle),
                         attributes: .destructive) { [weak controller] _ in controller?.resetProgress(show: true) },
            ]),
        ]) : reset(title, image)
        return UIMenu(title: String(localized: "Paramètres", bundle: L10n.bundle), image: UIImage(systemName: "gearshape"), children: [loop, progress])
    }

    /// Menu Qualité : automatique, ou une définition à ne pas dépasser.
    private func imageMenu(_ controller: PlayerController) -> UIMenu? {
        guard !controller.imageLevels.isEmpty else { return nil }
        let chosen = controller.imageLevel
        let auto = UIAction(title: String(localized: "Auto", bundle: L10n.bundle), state: chosen == nil ? .on : .off) { [weak controller] _ in
            controller?.chooseImage(nil)
        }
        return UIMenu(title: String(localized: "Qualité", bundle: L10n.bundle), image: UIImage(systemName: "rectangle.badge.checkmark"),
                      children: [auto] + controller.imageLevels.map { level in
                          UIAction(title: level.label, state: level == chosen ? .on : .off) { [weak controller] _ in controller?.chooseImage(level) }
                      })
    }

    /// Menu Source : les sources rangées par fournisseur, chacune avec sa qualité mesurée. Un lecteur
    /// à extraire sur la télé qui ne répond pas reste, marqué ; le choisir refait un essai.
    private func sourceMenu(_ controller: PlayerController) -> UIMenu? {
        let device = controller.deviceRows(), extracted = Set(device.map(\.id))
        let groups = PlayerMenuRules.groups(controller.sources.filter { !$0.extracted } + device, limit: PlaybackSettings.maxQuality())
        guard !groups.isEmpty else { return nil }
        let quality = controller.quality.results
        let best = QualityCheck.best(quality)
        let bestBadge = String(localized: "Meilleure qualité", bundle: L10n.bundle)
        var children: [UIMenuElement] = []
        func row(_ s: PlaybackSource) -> UIAction {
            let device = extracted.contains(s.id)
            let extraction: ExtractionState? = controller.extractingId == s.id ? .running : device ? controller.extractions.state(s) : nil
            // Pendant une extraction, la mesure d'avant ne vaut plus.
            let result = extraction == .running && !s.playable ? nil : quality[s.id]
            let note = PlayerMenuRules.note(result: result, extraction: extraction, playable: s.playable, failed: controller.failedIds.contains(s.id))
                ?? (device ? String(localized: "extraction sur la télé", bundle: L10n.bundle) : String(localized: "serveur Movix", bundle: L10n.bundle))
            let isBest = best.contains(s.id)
            return UIAction(title: PlayerMenuRules.title(s, device: device, result: result, note: note, grouped: true),
                            subtitle: isBest ? bestBadge : nil,
                            image: isBest ? UIImage(systemName: "star.fill") : nil,
                            state: s.id == controller.current?.id ? .on : .off) { [weak controller] _ in
                controller?.select(s)
            }
        }
        for (provider, sources) in groups {
            children.append(UIMenu(title: PlayerMenuRules.groupTitle(provider, count: sources.count), options: .displayInline, children: sources.map { row($0) }))
        }
        return UIMenu(title: String(localized: "Sources", bundle: L10n.bundle), image: UIImage(systemName: "server.rack"), children: children)
    }

    /// Menu Épisodes : la saison en cours, puis les autres en sous-menus.
    private func episodesMenu(_ controller: PlayerController) -> UIMenu? {
        let r = controller.target.request
        guard r.isTv, let season = r.season, controller.seasonEpisodes[season]?.isEmpty == false else { return nil }
        let watched = Library.watchedEpisodes(controller.libraryValues, r.tmdbId)
        let seen = String(localized: "Vu", bundle: L10n.bundle)
        let spoiler = AntiSpoiler.read(controller.libraryValues)
        func actions(_ s: Int) -> [UIMenuElement] {
            (controller.seasonEpisodes[s] ?? []).map { e in
                UIAction(title: r.isAnimeMode ? e.title : PlayerMenuRules.episodeTitle(spoiler.masked(e, watched: watched.contains("S\(s)E\(e.number)"))),
                         subtitle: watched.contains("S\(s)E\(e.number)") ? seen : ReleaseCalendar.scheduled(e.airDate),
                         state: s == season && e.number == r.episode ? .on : .off) { [weak controller] _ in
                    controller?.userActivity()
                    controller?.playEpisode(season: s, episode: e.number)
                }
            }
        }
        func name(_ s: Int) -> String {
            controller.target.seasonNames[s] ?? (s == 0 ? String(localized: "Épisodes spéciaux", bundle: L10n.bundle) : !r.isAnimeMode && controller.upcomingSeasons.contains(s)
                ? String(localized: "Saison \(s) · À venir", bundle: L10n.bundle) : String(localized: "Saison \(s)", bundle: L10n.bundle))
        }
        var children: [UIMenuElement] = [
            UIMenu(title: name(season), options: .displayInline, children: actions(season)),
        ]
        let others = controller.target.seasons.filter { $0 != season && controller.seasonEpisodes[$0]?.isEmpty == false }
        if !others.isEmpty {
            children.append(UIMenu(options: .displayInline, children: others.map {
                UIMenu(title: name($0), children: actions($0))
            }))
        }
        return UIMenu(title: String(localized: "Épisodes", bundle: L10n.bundle), image: UIImage(systemName: "list.bullet.rectangle"), children: children)
    }

    /// Texte de menus déjà construits : titres, sous-titres, coches, images.
    private static func signature(_ elements: [UIMenuElement]) -> String {
        elements.map { element in
            if let menu = element as? UIMenu { return "[\(menu.title)|\(signature(menu.children))]" }
            let action = element as? UIAction
            return "\(element.title)|\(element.subtitle ?? "")|\(action?.state.rawValue ?? -1)|\(element.image == nil ? 0 : 1)"
        }.joined(separator: ";")
    }

    /// « Passer l'intro » pendant un passage, « Épisode suivant » à la fin.
    func refreshContextualActions() {
        guard let vc = viewController, let controller else { return }
        var id: String?
        var actions: [UIAction] = []
        func action(_ title: String, _ run: @escaping (PlayerController) -> Void) -> UIAction {
            UIAction(title: title) { [weak controller] _ in if let controller { run(controller) } }
        }
        let party = controller.model.party
        switch controller.prompt {
        case .vote:
            id = "vote"
            actions = [
                action(String(localized: "Non", bundle: L10n.bundle)) { [weak party] _ in party?.castVote(false) },
                action(String(localized: "Oui", bundle: L10n.bundle)) { [weak party] _ in party?.castVote(true) },
            ]
        case .cancelPause:
            id = "cancel-pause"
            actions = [action(String(localized: "Annuler la pause", bundle: L10n.bundle)) { [weak party] _ in party?.cancelPause() }]
        case .rejoin:
            id = "rejoin"
            actions = [action(String(localized: "party.rejoin", defaultValue: "Rejoindre", bundle: L10n.bundle)) { [weak party] _ in party?.rejoin() }]
        case .stopWaiting(let member):
            // tvOS limite la largeur du bouton : à plusieurs absents, `PartyOverlay` écrit le nom au-dessus.
            id = "stop-waiting-\(member.id)"
            actions = [action(String(localized: "Ne plus attendre", bundle: L10n.bundle)) { [weak party] _ in party?.stopWaiting(for: member) }]
        case .skip(let segment):
            id = "skip-\(segment.kind.rawValue)-\(segment.start)"
            actions = [action(segment.kind.skipLabel) { $0.skipSegment() }]
        case .next(let counting, let credits):
            // Titres courts et fixes : tvOS coupe les longs. Le décompte est dans la carte (`NextCard`).
            id = counting ? "next-counting" : "next"
            actions = [action(String(localized: "Épisode suivant", bundle: L10n.bundle)) { $0.continueToNext() }]
            // Carte refusée : le générique lui-même peut encore se passer.
            if let credits {
                id = "next-skip"
                actions.insert(action(credits.kind.skipLabel) { $0.skipSegment() }, at: 0)
            }
            if counting {
                // tvOS choisit d'office le dernier bouton : « Épisode suivant », comme sur les autres télés.
                actions.insert(action(String(localized: "Générique", bundle: L10n.bundle)) { $0.keepCredits() }, at: 0)
            }
        case .retryParty:
            id = "retry-party"
            actions = [action(String(localized: "Réessayer", bundle: L10n.bundle)) { $0.model.retryParty($0) }]
        case nil: break
        }
        guard id != shownAction else { return }
        shownAction = id
        vc.contextualActions = actions
    }
}

/// Voit passer chaque appui et chaque toucher de la télécommande, sans jamais les recevoir :
/// un geste qui les reçoit empêche le menu Son du lecteur de s'ouvrir.
private final class RemoteActivity: UIGestureRecognizer, UIGestureRecognizerDelegate {
    private let onActivity: () -> Void

    init(_ onActivity: @escaping () -> Void) {
        self.onActivity = onActivity
        super.init(target: nil, action: nil)
        delegate = self
    }

    func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool { seen() }
    func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldReceive press: UIPress) -> Bool { seen() }

    private func seen() -> Bool {
        onActivity()
        return false
    }
}

/// Le menu Vitesse du système écrit le nom chiffré (« 0,25× »), pas `localizedName` : les deux disent la même chose ici.
nonisolated private final class NamedSpeed: AVPlaybackSpeed {
    override var localizedNumericName: String { localizedName }
}
