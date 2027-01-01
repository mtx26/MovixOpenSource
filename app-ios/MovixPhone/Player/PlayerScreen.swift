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
    /// Coin de la fenêtre flottante, et son glissé.
    @State private var corner = UnitPoint.bottomTrailing
    @State private var drag = CGSize.zero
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
    }

    @ViewBuilder
    private func content(_ full: CGSize, _ safe: EdgeInsets) -> some View {
        let lying = full.width > full.height && !router.minimized
        let side = lying && chat == .side && model.party != nil
        let chatWidth: CGFloat = 300
        let frame = videoFrame(full, safe, lying: lying, width: side ? full.width - chatWidth - safe.trailing : full.width)
        ZStack(alignment: .topLeading) {
            if !router.minimized {
                Color.black.opacity(1 - min(pull / 500, 0.6))
                if let deck, !lying {
                    PlayerPage(deck: deck, bottom: safe.bottom)
                        .frame(width: full.width, height: max(0, full.height - frame.maxY))
                        .offset(y: frame.maxY + pull)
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
                .frame(width: frame.width, height: frame.height)
                .clipShape(RoundedRectangle(cornerRadius: router.minimized ? Ink.corner : 0))
                .shadow(color: .black.opacity(router.minimized ? 0.6 : 0), radius: 14, y: 6)
                .offset(x: frame.minX + drag.width, y: frame.minY + pull + drag.height)
                .gesture(floating(full), including: router.minimized ? .all : .subviews)
            if let deck, !router.minimized { NextScreen(deck: deck, lying: lying, onClose: close) }
        }
        .frame(width: full.width, height: full.height, alignment: .topLeading)
        .animation(.spring(response: 0.35, dampingFraction: 0.86), value: router.minimized)
        .animation(.spring(response: 0.35, dampingFraction: 0.86), value: side)
        .statusBarHidden(lying)
        .persistentSystemOverlays(lying && deck?.controls == false ? .hidden : .automatic)
    }

    private func videoFrame(_ full: CGSize, _ safe: EdgeInsets, lying: Bool, width: CGFloat) -> CGRect {
        if router.minimized {
            let size = CGSize(width: 208, height: 117)
            return CGRect(x: corner.x == 0 ? 12 : full.width - size.width - 12,
                          y: corner.y == 0 ? safe.top + 56 : full.height - safe.bottom - Ink.tabBar - size.height,
                          width: size.width, height: size.height)
        }
        if lying { return CGRect(x: 0, y: 0, width: width, height: full.height) }
        return CGRect(x: 0, y: safe.top, width: full.width, height: full.width * 9 / 16)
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
                    FloatingControls(deck: deck, onOpen: { router.minimized = false }, onClose: close)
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

    /// La fenêtre suit le doigt, puis rejoint le coin le plus proche de là où il l'envoie.
    private func floating(_ full: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 8, coordinateSpace: .global)
            .onChanged { drag = $0.translation }
            .onEnded { value in
                withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                    corner = UnitPoint(x: value.predictedEndLocation.x < full.width / 2 ? 0 : 1, y: value.predictedEndLocation.y < full.height / 2 ? 0 : 1)
                    drag = .zero
                }
            }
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
                RemoteImage(url: TmdbImage.backdrop(path), maxPixel: 1280, placeholder: .clear).opacity(0.25)
            }
            switch deck.controller.phase {
            case .loading:
                VStack(spacing: 12) {
                    ProgressView()
                    if !router.minimized {
                        Text(deck.controller.extracting ? "Extraction du lecteur sur l'iPhone…" : "Recherche des sources…").font(.subheadline)
                    }
                }
            case .noSource(let why): message("Aucune source lisible pour ce titre.", reason(why), site: true)
            case .blocked(let age, let limit): message("Contenu restreint", .blocked(age: age, limit: limit))
            case .unchecked: message("Catalogue injoignable", "Vérifie la connexion de l'iPhone, puis réessaie.", retry: true)
            case .failed: message("Aucune source lisible pour ce titre.", "Toutes les sources ont échoué sur l'iPhone.", retry: true, site: true)
            case .playing: EmptyView()
            }
        }
        .foregroundStyle(.white)
    }

    private func message(_ title: LocalizedStringKey, _ detail: LocalizedStringKey, retry: Bool = false, site: Bool = false) -> some View {
        VStack(spacing: 8) {
            Text(title).font(.headline)
            if !router.minimized {
                Text(detail).font(.footnote).foregroundStyle(Ink.soft).lineLimit(4).minimumScaleFactor(0.85)
                HStack(spacing: 10) {
                    if retry { Chip(label: Text("Réessayer"), selected: true) { Task { await deck.controller.start() } } }
                    if site, let url = siteURL { Chip(label: Text("Regarder sur le site"), icon: "safari") { openURL(url) } }
                    Chip(label: Text("Fermer"), action: onClose)
                }
                .padding(.top, 4)
            }
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 24)
        // Au-dessus des commandes, qui se taisent hors de la lecture.
        .zIndex(1)
    }

    private func reason(_ why: PlayerController.NoSource) -> LocalizedStringKey {
        switch why {
        case .upcoming(let day): !request.isTv ? "Ce film n'est pas encore sorti. \(day)." : "Cet épisode n'est pas encore sorti. \(day)."
        case .season: "Saison \(request.season ?? 1) introuvable."
        case .episode: "Épisode \(request.episode ?? 1) introuvable dans la saison \(request.season ?? 1)."
        case .embeds where request.isAnimeMode, .none where request.isAnimeMode: "Les lecteurs de cet épisode ne répondent pas pour le moment. Réessaie dans une minute."
        case .embeds: "Aucun des lecteurs trouvés pour ce titre n'a pu être extrait sur l'iPhone. Réessaie plus tard, ou regarde-le sur le site."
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

/// Fenêtre flottante : toucher la rouvre, la croix ferme le film.
private struct FloatingControls: View {
    let deck: PlayerDeck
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
            if deck.controller.duration > 0 {
                WatchBar(ratio: deck.controller.position / deck.controller.duration).frame(maxHeight: .infinity, alignment: .bottom)
            }
        }
        .foregroundStyle(.white)
    }
}
