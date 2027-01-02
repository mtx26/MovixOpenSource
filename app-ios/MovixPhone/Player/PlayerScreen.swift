import AVFAudio
import SwiftUI
import UIKit

/// Lecteur : le contrôleur commun avec l'Apple TV, sous des commandes faites pour le doigt.
/// Debout, la vidéo est en haut et la page dessous ; couché, elle prend l'écran ; réduite, elle flotte.
struct PlayerScreen: View {
    let target: PlayTarget

    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @Environment(\.scenePhase) private var scenePhase
    @State private var deck: PlayerDeck?
    /// Glissé vers le bas qui réduit le lecteur.
    @State private var pull: CGFloat = 0
    @AppStorage("movix_party_chat") private var chat = PartyChatPlace.over

    var body: some View {
        // Le clavier réduit `size` et grandit `safeAreaInsets` d'autant : l'écran entier ne bouge pas.
        GeometryReader { area in
            let safe = area.safeAreaInsets
            let full = CGSize(width: area.size.width + safe.leading + safe.trailing, height: area.size.height + safe.top + safe.bottom)
            content(full, safe).ignoresSafeArea()
        }
        .task { await start() }
        .onDisappear(perform: end)
        .onChange(of: router.minimized, initial: true) { PhoneDelegate.allowTurning(!router.minimized) }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in deck?.controller.resignActive() }
        .onChange(of: scenePhase) { _, phase in
            guard let deck else { return }
            switch phase {
            case .background: if !deck.playsElsewhere { deck.controller.enterBackground() }
            case .active: deck.controller.enterForeground()
            default: break
            }
        }
        .onChange(of: model.accounts.ageLimit) { Task { await recheckAccess() } }
        .onChange(of: deck?.controller.position) { deck?.loopIfNeeded() }
        .onChange(of: deck?.controller.phase) { openPlannedParty() }
    }

    @ViewBuilder
    private func content(_ full: CGSize, _ safe: EdgeInsets) -> some View {
        let lying = full.width > full.height && !router.minimized
        let side = lying && chat == .side && model.party != nil
        let chatWidth: CGFloat = 300
        let width = side ? full.width - chatWidth - safe.trailing : full.width
        let bottom = VideoPlace.bottom(full, safe)
        ZStack(alignment: .topLeading) {
            if !router.minimized {
                Color.black.opacity(1 - min(pull / 500, 0.6))
                if let deck, !lying {
                    PlayerPage(deck: deck, bottom: safe.bottom)
                        .frame(width: full.width, height: max(0, full.height - bottom))
                        .offset(y: bottom + pull)
                }
                if let party = model.party, side {
                    PartyChat(party: party)
                        .padding(.vertical, 12)
                        .padding(.bottom, max(0, safe.bottom - 8))
                        .frame(width: chatWidth, height: full.height)
                        .offset(x: full.width - chatWidth - safe.trailing)
                }
            }
            stage(lying: lying, safe: safe)
                .modifier(VideoPlace(full: full, safe: safe, lying: lying, width: width, pull: pull))
            if let deck, !router.minimized, !lying, deck.controller.phase == .loading { LaunchScreen(deck: deck, top: safe.top, bottom: safe.bottom, onMinimize: minimize) }
            if let deck, !router.minimized { NextScreen(deck: deck, lying: lying, onClose: close) }
            if let deck, !router.minimized { FilmEnd(deck: deck, lying: lying, onClose: close) }
        }
        .frame(width: full.width, height: full.height, alignment: .topLeading)
        .animation(.spring(response: 0.35, dampingFraction: 0.86), value: router.minimized)
        .animation(.spring(response: 0.35, dampingFraction: 0.86), value: side)
        .statusBarHidden(lying)
        .persistentSystemOverlays(lying && deck?.controls == false ? .hidden : .automatic)
    }

    @ViewBuilder
    private func stage(lying: Bool, safe: EdgeInsets) -> some View {
        if let deck {
            ZStack {
                VideoSurface(deck: deck)
                    .accessibilityElement()
                    .accessibilityLabel(Text("Vidéo"))
                    .accessibilityIdentifier(deck.controller.phase == .playing && deck.controller.started ? "playing" : "starting")
                    .accessibilityAction { deck.controls.toggle() }
                if deck.controller.phase == .playing {
                    if !router.minimized { ScaledSubtitles(controller: deck.controller.subtitles) }
                } else {
                    PlayerStatus(deck: deck, onClose: close)
                }
                if router.minimized {
                    FloatingControls(deck: deck, ratio: deck.controller.duration > 0 ? deck.controller.position / deck.controller.duration : nil, onOpen: { router.minimized = false }, onClose: close)
                } else {
                    PlayerControls(deck: deck, lying: lying, insets: lying ? safe : EdgeInsets(), chat: $chat, pull: $pull, onMinimize: minimize, onClose: close)
                }
            }
            .background(.black)
            .modifier(PartyFollow(controller: deck.controller))
        } else {
            ZStack { Color.black; ProgressView() }
        }
    }

    // MARK: Ouvrir et fermer

    private func start() async {
        // Sans cette catégorie, l'interrupteur silencieux de l'iPhone coupe le son du film.
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
        let controller = PlayerController(target: target, model: model, onFinish: close)
        let made = PlayerDeck(controller)
        made.onRestore = { router.minimized = false }
        deck = made
        if router.joining, let party = model.party {
            party.attach(controller)
            party.start()
        } else {
            // Un titre choisi ailleurs : le salon de l'ancien lecteur ne le suit pas.
            model.leaveParty()
        }
        await controller.start()
    }

    /// Salon demandé depuis la fiche : il s'ouvre quand le titre se lit, avec ses sources.
    private func openPlannedParty() {
        guard let controller = deck?.controller, controller.phase == .playing, router.playing == target, let plan = router.partyPlan else { return }
        router.partyPlan = nil
        Task { do { try await model.createParty(controller, plan) } catch { controller.show(PartyProblem.text(error)) } }
    }

    private func end() {
        deck?.close()
        // Remplacé par un autre lecteur : l'écran et le salon sont à lui.
        guard router.playing == nil else { return }
        model.leaveParty()
        guard router.live == nil else { return }
        PhoneDelegate.allowTurning(false)
        // La musique d'une autre appli peut reprendre.
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func close() {
        // Un autre titre a pu être lancé depuis : lui reste ouvert.
        guard router.playing == target else { return }
        router.playing = nil
        router.minimized = false
    }

    private func minimize() {
        pull = 0
        deck?.panel = nil
        router.minimized = true
    }

    /// Limite d'âge changée pendant la lecture : la vidéo laisse place à l'explication si le profil n'y a plus droit.
    private func recheckAccess() async {
        guard let controller = deck?.controller else { return }
        var request: PlayRequest
        var access: Access?
        // Un salon peut changer de titre pendant l'attente : seul celui à l'écran compte.
        repeat {
            request = controller.target.request
            access = try? await model.catalog.access(type: request.type, id: request.tmdbId)
        } while request != controller.target.request
        guard access != .allowed else { return }
        model.leaveParty()
        controller.refuse(access)
    }
}

/// Attente, refus ou panne, à la place de l'image.
private struct PlayerStatus: View {
    let deck: PlayerDeck
    let onClose: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @Environment(\.openURL) private var openURL

    private var request: PlayRequest { deck.controller.target.request }

    var body: some View {
        ZStack {
            if let path = deck.controller.target.backdropPath {
                // En surcouche : plus haute que l'écran couché, l'image pousserait les boutons dehors.
                Color.clear.overlay { RemoteImage(url: TmdbImage.backdrop(path), maxPixel: 1280, placeholder: .clear) }.clipped().opacity(0.25)
            }
            switch deck.controller.phase {
            case .loading:
                VStack(spacing: 12) {
                    ProgressView()
                    if !router.minimized {
                        Text(deck.controller.extracting ? "Extraction du lecteur sur l'iPhone…" : "Recherche des sources…").font(.subheadline)
                    }
                }
            case .noSource(let why): message("Aucune source lisible pour ce titre.", reason(why), sources: why == .off, site: true)
            case .blocked(let age, let limit): message("Contenu restreint", .blocked(age: age, limit: limit), icon: "lock")
            case .unchecked: message("Catalogue injoignable", "Vérifie ta connexion, puis réessaie.", retry: true)
            case .failed: message("Aucune source lisible pour ce titre.", "Toutes les sources ont échoué sur l'iPhone.", retry: true, site: true)
            case .playing: EmptyView()
            }
        }
        .foregroundStyle(.white)
    }

    private func message(_ title: LocalizedStringKey, _ detail: LocalizedStringKey, icon: String? = nil, retry: Bool = false, sources: Bool = false, site: Bool = false) -> some View {
        VStack(spacing: 8) {
            if let icon, !router.minimized { Image(systemName: icon).font(.system(size: 24)).foregroundStyle(Ink.soft).accessibilityHidden(true) }
            Text(title).font(.headline)
            if !router.minimized {
                Text(detail).font(.footnote).foregroundStyle(Ink.soft).lineLimit(4).minimumScaleFactor(0.85)
                HStack(spacing: 8) {
                    if retry { Chip(label: Text("Réessayer"), selected: true) { Task { await deck.controller.start() } } }
                    if sources { Chip(label: Text("Sources"), icon: "server.rack", selected: true) { deck.panel = .sources } }
                    if site, let url = siteURL { Chip(label: Text("Regarder sur le site"), icon: "safari") { openURL(url) } }
                    Chip(label: Text("Fermer"), action: onClose).accessibilityIdentifier("failed-close")
                }
                .padding(.top, 4)
            }
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 12)
    }

    private func reason(_ why: PlayerController.NoSource) -> LocalizedStringKey {
        switch why {
        case .upcoming(let day): !request.isTv ? "Ce film n'est pas encore sorti. \(day)." : "Cet épisode n'est pas encore sorti. \(day)."
        case .season: "Saison \(request.season ?? 1) introuvable."
        case .episode: "Épisode \(request.episode ?? 1) introuvable dans la saison \(request.season ?? 1)."
        case .embeds where request.isAnimeMode, .none where request.isAnimeMode: "Les lecteurs de cet épisode ne répondent pas pour le moment. Réessaie dans une minute."
        case .embeds: "Aucun des lecteurs trouvés pour ce titre n'a pu être extrait sur l'iPhone. Réessaie plus tard, ou regarde-le sur le site."
        case .off: "Les sources trouvées sont éteintes dans « Ordre des sources ». Choisis-en une ici, ou rallume-la dans Paramètres, Lecture."
        case .none: "Aucune source n'est disponible pour ce titre pour l'instant. Réessaie plus tard, ou regarde-le sur le site."
        }
    }

    private var siteURL: URL? {
        SiteLink.page(request.isTv ? "watch/tv/\(request.tmdbId)/s/\(request.season ?? 1)/e/\(request.episode ?? 1)" : "watch/movie/\(request.tmdbId)",
                      host: model.accounts.siteHost)
    }
}

/// Sous-titres de la télé, dessinés en 1920 × 1080 puis réduits à l'image ; un peu plus gros, l'écran est petit.
private struct ScaledSubtitles: View {
    let controller: SubtitleController

    var body: some View {
        GeometryReader { area in
            let scale = min(area.size.width / 1920, area.size.height / 1080) * 1.35
            SubtitleOverlay(controller: controller)
                .frame(width: area.size.width / scale, height: area.size.height / scale)
                .scaleEffect(scale)
                .frame(width: area.size.width, height: area.size.height)
        }
        .allowsHitTesting(false)
    }
}

/// Place de la vidéo : en haut de la page, plein écran couchée, ou petite fenêtre qui va d'un coin à l'autre.
struct VideoPlace: ViewModifier {
    let full: CGSize
    let safe: EdgeInsets
    let lying: Bool
    let width: CGFloat
    let pull: CGFloat
    @Environment(Router.self) private var router
    @State private var corner = UnitPoint.bottomTrailing
    @State private var drag = CGSize.zero

    /// Bas de la vidéo, debout.
    static func bottom(_ full: CGSize, _ safe: EdgeInsets) -> CGFloat { safe.top + full.width * 9 / 16 }

    private var frame: CGRect {
        if router.minimized {
            let size = CGSize(width: 208, height: 117)
            return CGRect(x: corner.x == 0 ? 12 : full.width - size.width - 12,
                          y: corner.y == 0 ? safe.top + 56 : full.height - safe.bottom - Ink.tabBar - size.height,
                          width: size.width, height: size.height)
        }
        if lying { return CGRect(x: 0, y: 0, width: width, height: full.height) }
        return CGRect(x: 0, y: safe.top, width: full.width, height: full.width * 9 / 16)
    }

    func body(content: Content) -> some View {
        content
            .frame(width: frame.width, height: frame.height)
            .clipShape(RoundedRectangle(cornerRadius: router.minimized ? Ink.corner : 0))
            .shadow(color: .black.opacity(router.minimized ? 0.6 : 0), radius: 14, y: 6)
            .offset(x: frame.minX + drag.width, y: frame.minY + pull + drag.height)
            .gesture(floating, including: router.minimized ? .all : .subviews)
    }

    /// La fenêtre suit le doigt, puis rejoint le coin le plus proche de là où il l'envoie.
    private var floating: some Gesture {
        DragGesture(minimumDistance: 8, coordinateSpace: .global)
            .onChanged { drag = $0.translation }
            .onEnded { value in
                withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                    corner = UnitPoint(x: value.predictedEndLocation.x < full.width / 2 ? 0 : 1, y: value.predictedEndLocation.y < full.height / 2 ? 0 : 1)
                    drag = .zero
                }
            }
    }
}

/// Lancement d'un titre : les sites qui répondent, un par un, et « Lancer maintenant ».
private struct LaunchScreen: View {
    let deck: PlayerDeck
    let top: CGFloat
    let bottom: CGFloat
    let onMinimize: () -> Void
    @Environment(AppModel.self) private var model
    @State private var rating: Double?
    @State private var asked = false

    private var controller: PlayerController { deck.controller }

    private var facts: String {
        let request = controller.target.request
        let place = request.isTv ? [String(localized: "Saison \(request.season ?? 1)", bundle: L10n.bundle), String(localized: "Épisode \(request.episode ?? 1)", bundle: L10n.bundle)] : []
        return (place + [rating.map { "★ " + Format.rating($0, locale: model.language.locale) }].compactMap(\.self)).joined(separator: " · ")
    }

    /// « 12 trouvés · 3 sites en recherche ».
    private var progress: Text {
        let found = controller.answers.reduce(0) { $0 + ($1.found ?? 0) }, searching = controller.answers.count { $0.found == nil }
        let left = switch searching {
        case 0: Text("Recherche terminée")
        case 1: Text("1 site en recherche")
        default: Text("\(searching) sites en recherche")
        }
        return (found < 2 ? Text("\(found) trouvé") : Text("\(found) trouvés")) + Text(verbatim: " · ") + left
    }

    var body: some View {
        let answers = controller.answers
        let ready = answers.reduce(0) { $0 + $1.ready }
        VStack(spacing: 16) {
            RoundButton(title: "Réduire", icon: "chevron.down", action: onMinimize).frame(maxWidth: .infinity, alignment: .leading)
            Color.clear.aspectRatio(16 / 9, contentMode: .fit)
                .overlay { RemoteImage(url: TmdbImage.backdrop(controller.target.backdropPath), maxPixel: 1280, placeholder: Ink.waiting) }
                .overlay { Color.black.opacity(0.35) }
                .overlay { Text(verbatim: controller.target.title).font(.largeTitle.bold()).multilineTextAlignment(.center).lineLimit(3).minimumScaleFactor(0.6).padding(20) }
                .clipShape(RoundedRectangle(cornerRadius: 14))
            if !facts.isEmpty { Text(verbatim: facts).font(.subheadline).foregroundStyle(Ink.soft) }
            VStack(spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(ready, format: .number).font(.system(size: 44, weight: .bold)).foregroundStyle(Theme.accent).contentTransition(.numericText())
                    (ready < 2 ? Text("lecteur prêt") : Text("lecteurs prêts")).font(.headline)
                }
                Group {
                    if controller.extracting { Text("Extraction du lecteur sur l'iPhone…") } else { progress }
                }
                .font(.footnote).foregroundStyle(Ink.muted)
            }
            .accessibilityElement(children: .combine)
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(answers) { answer in
                        HStack {
                            Text(verbatim: answer.provider.label)
                            Spacer()
                            if let count = answer.found { Text(count, format: .number) } else { Text(verbatim: "…").accessibilityLabel(Text("Recherche des sources…")) }
                        }
                        .font(.subheadline).foregroundStyle(answer.found == nil ? Ink.muted : .white)
                        .frame(minHeight: 40)
                        Ink.line.frame(height: 0.5)
                    }
                }
            }
            Button {
                asked = true
                controller.launchesNow = true
            } label: { if asked { ProgressView() } else { Text("Lancer maintenant") } }
                .buttonStyle(WideButtonStyle())
                .disabled(ready == 0 || asked)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 20)
        .padding(.top, top + 8)
        .padding(.bottom, bottom + 12)
        .background(.black)
        .animation(.easeOut(duration: 0.2), value: answers)
        .onChange(of: controller.target.request) { asked = false }
        .task(id: controller.target.request.tmdbId) {
            let request = controller.target.request
            rating = (try? await model.catalog.details(type: request.type, id: request.tmdbId))?.item.rating
        }
    }
}

/// Fenêtre flottante : toucher la rouvre, la croix ferme la vidéo.
struct FloatingControls: View {
    let deck: VideoDeck
    /// Avancée du film ; absente pour une chaîne.
    var ratio: Double?
    let onOpen: () -> Void
    let onClose: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.2).contentShape(.rect).onTapGesture(perform: onOpen)
                .accessibilityLabel(Text("Agrandir le lecteur")).accessibilityAddTraits(.isButton)
            Button(action: deck.toggle) {
                Image(systemName: deck.playing ? "pause.fill" : "play.fill").font(.title2).frame(width: 52, height: 52).background(.black.opacity(0.45), in: Circle())
            }
            .accessibilityLabel(Text(deck.playing ? "Pause" : "Lecture"))
            Button(action: onClose) {
                Image(systemName: "xmark").font(.footnote.bold()).frame(width: 32, height: 32).background(.black.opacity(0.6), in: Circle()).frame(width: 44, height: 44)
            }
            .accessibilityLabel(Text("Fermer"))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
            if let ratio { WatchBar(ratio: ratio).frame(maxHeight: .infinity, alignment: .bottom) }
        }
        .foregroundStyle(.white)
    }
}
