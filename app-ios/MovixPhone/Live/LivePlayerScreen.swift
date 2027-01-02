import AVFAudio
import AVFoundation
import SwiftUI

/// Chaîne ouverte : même lecteur que les films. Debout, les chaînes et les serveurs sont dessous ;
/// couché, l'image prend l'écran ; réduite, elle flotte sur les pages.
struct LivePlayerScreen: View {
    let target: LiveTarget

    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @Environment(\.scenePhase) private var scenePhase
    @State private var controller: LiveController?
    @State private var deck: VideoDeck?
    @State private var pull: CGFloat = 0
    @State private var wasInBackground = false

    var body: some View {
        GeometryReader { area in
            let safe = area.safeAreaInsets
            let full = CGSize(width: area.size.width + safe.leading + safe.trailing, height: area.size.height + safe.top + safe.bottom)
            content(full, safe).ignoresSafeArea()
        }
        .foregroundStyle(.white)
        .task { start() }
        .onDisappear(perform: end)
        .onChange(of: router.minimized, initial: true) { PhoneDelegate.allowTurning(!router.minimized) }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .background where deck?.playsElsewhere != true: leave()
            case .active where wasInBackground:
                wasInBackground = false
                controller?.watched?.setVisible(true)
                controller?.resume()
            default: break
            }
        }
    }

    @ViewBuilder
    private func content(_ full: CGSize, _ safe: EdgeInsets) -> some View {
        let lying = full.width > full.height && !router.minimized
        ZStack(alignment: .topLeading) {
            if !router.minimized {
                Color.black.opacity(1 - min(pull / 500, 0.6))
                if let controller, !lying {
                    let bottom = VideoPlace.bottom(full, safe)
                    LiveChoices(controller: controller, bottom: safe.bottom)
                        .frame(width: full.width, height: max(0, full.height - bottom))
                        .offset(y: bottom + pull)
                }
            }
            stage(lying: lying, safe: safe).modifier(VideoPlace(full: full, safe: safe, lying: lying, width: full.width, pull: pull))
        }
        .frame(width: full.width, height: full.height, alignment: .topLeading)
        .animation(.spring(response: 0.35, dampingFraction: 0.86), value: router.minimized)
        .statusBarHidden(lying)
        .persistentSystemOverlays(lying && deck?.controls == false ? .hidden : .automatic)
    }

    @ViewBuilder
    private func stage(lying: Bool, safe: EdgeInsets) -> some View {
        if let controller, let deck {
            ZStack {
                VideoSurface(deck: deck)
                    .accessibilityElement()
                    .accessibilityLabel(Text("Vidéo"))
                    .accessibilityIdentifier(controller.phase == .playing ? "live-playing" : "live-starting")
                    .accessibilityAction { deck.controls.toggle() }
                    .opacity(controller.phase == .failed ? 0 : 1)
                if router.minimized {
                    if controller.phase == .loading { ProgressView() }
                    FloatingControls(deck: deck, onOpen: { router.minimized = false }, onClose: close)
                } else {
                    LiveControls(controller: controller, deck: deck, lying: lying, insets: lying ? safe : EdgeInsets(), pull: $pull, onMinimize: minimize, onClose: close)
                }
            }
            .background(.black)
        } else {
            ZStack { Color.black; ProgressView() }
        }
    }

    private func start() {
        guard controller == nil else { return }
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
        let made = LiveController(target: target, movix: model.movix, vipKey: model.vip.activeKey)
        made.watched = WatchedTime(player: made.player, store: model.store, accounts: model.accounts)
        let deck = VideoDeck(made.player)
        deck.onRestore = { router.minimized = false }
        deck.onLeave = leave
        made.showsImage = { [weak deck] in deck?.layer?.isReadyForDisplay ?? false }
        (controller, self.deck) = (made, deck)
        made.start()
    }

    private func leave() {
        wasInBackground = true
        controller?.player.pause()
        controller?.watched?.setVisible(false)
    }

    private func minimize() {
        pull = 0
        router.minimized = true
    }

    private func close() {
        guard router.live == target else { return }
        router.live = nil
        router.minimized = false
    }

    private func end() {
        deck?.close()
        controller?.stop()
        // Un film ou une autre chaîne a pris la place : l'écran et le son sont à lui.
        guard router.live == nil, router.playing == nil else { return }
        PhoneDelegate.allowTurning(false)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}

/// Commandes et gestes sur une chaîne : toucher montre ou cache, glisser vers le bas réduit, pincer remplit l'écran.
/// Couché, bord gauche : luminosité, bord droit : volume.
private struct LiveControls: View {
    let controller: LiveController
    let deck: VideoDeck
    let lying: Bool
    let insets: EdgeInsets
    @Binding var pull: CGFloat
    let onMinimize: () -> Void
    let onClose: () -> Void
    @Environment(\.locale) private var locale

    var body: some View {
        GeometryReader { area in
            ZStack {
                Color.black.opacity(deck.controls && !deck.locked ? 0.45 : 0.001)
                    .contentShape(.rect)
                    .onTapGesture { deck.controls.toggle() }
                    .modifier(VideoSlides(deck: deck, lying: lying, size: area.size, active: true, pull: $pull, onMinimize: onMinimize))
                    .accessibilityHidden(true)
                if deck.locked { UnlockButton(deck: deck) } else if controller.phase != .playing {
                    status
                    topBar.frame(maxHeight: .infinity, alignment: .top).padding(edges)
                } else if deck.controls {
                    bars.transition(.opacity)
                }
                if let gauge = deck.gauge { GaugeHint(icon: gauge.icon, value: gauge.value) }
            }
        }
        .animation(.easeOut(duration: 0.18), value: deck.controls)
        .sensoryFeedback(.impact(weight: .medium), trigger: deck.locked)
        .sensoryFeedback(.selection, trigger: deck.fills)
        .sensoryFeedback(.selection, trigger: controller.channel.id)
    }

    private var edges: EdgeInsets {
        lying ? EdgeInsets(top: 8, leading: max(insets.leading, 20), bottom: max(insets.bottom, 12), trailing: max(insets.trailing, 20))
            : EdgeInsets(top: 2, leading: 6, bottom: 4, trailing: 6)
    }

    private var status: some View {
        VStack(spacing: 12) {
            if controller.phase == .failed {
                Text(controller.unreadable ? "Cette chaîne n'envoie pas d'image lisible ici." : "Aucun serveur ne répond pour cette chaîne.")
                Chip(label: Text("Réessayer"), selected: true) { controller.start() }
            } else {
                ProgressView()
                Text("Ouverture de la chaîne…")
            }
        }
        .font(.subheadline)
        .multilineTextAlignment(.center)
        .padding(.horizontal, 24)
    }

    private var bars: some View {
        ZStack {
            HStack(spacing: lying ? 72 : 44) {
                zap("Chaîne précédente", "backward.end.fill", -1)
                Button(action: deck.toggle) {
                    ZStack {
                        if deck.waiting { ProgressView().controlSize(.large) } else {
                            Image(systemName: deck.playing ? "pause.fill" : "play.fill").font(.system(size: 40)).contentTransition(.symbolEffect(.replace))
                        }
                    }
                    .frame(width: 64, height: 64)
                }
                .accessibilityLabel(Text(deck.playing ? "Pause" : "Lecture"))
                zap("Chaîne suivante", "forward.end.fill", 1)
            }
            VStack(spacing: 0) {
                topBar
                Spacer(minLength: 0)
                bottomBar
            }
            .padding(edges)
        }
    }

    private var topBar: some View {
        HStack(spacing: 2) {
            button("Réduire", "chevron.down", size: 20, action: onMinimize)
            VStack(alignment: .leading, spacing: 0) {
                origin?.font(.caption.weight(.semibold)).foregroundStyle(Ink.soft)
                Text(verbatim: controller.channel.name).font(.headline)
            }
            .lineLimit(1).padding(.leading, 6).accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            if controller.phase == .playing {
                button("Verrouiller l'écran", "lock.open") {
                    deck.locked = true
                    deck.controls = false
                }
                if deck.canPip { button("Image dans l'image", "pip.enter", action: deck.togglePip) }
                RouteButton().frame(width: 44, height: 44).accessibilityLabel(Text(verbatim: "AirPlay"))
            }
            button("Fermer", "xmark", action: onClose)
        }
    }

    /// « France · Généralistes » ; une rencontre donne sa compétition. Même règle que sur le site.
    private var origin: Text? {
        let channel = controller.channel
        if let event = channel.event { return event.competition.map { Text(verbatim: $0) } }
        let country = channel.catalog.map { LiveCatalog(id: $0, name: "").label(locale) } ?? "", genre = channel.genre.flatMap { $0.isEmpty ? nil : LiveGenre.label($0) }
        guard let genre else { return country.isEmpty ? nil : Text(verbatim: country) }
        return country.isEmpty ? genre : Text(verbatim: country + " · ") + genre
    }

    private var bottomBar: some View {
        HStack(spacing: 12) {
            Button { controller.backToLive() } label: {
                HStack(spacing: 6) {
                    Circle().fill(controller.isLate ? Ink.muted : .white).frame(width: 7, height: 7)
                    Text(controller.isLate ? "Revenir au direct" : "En direct").textCase(controller.isLate ? nil : .uppercase)
                }
                .font(.caption.weight(.bold)).padding(.horizontal, 11).frame(minHeight: 28)
                .background(controller.isLate ? AnyShapeStyle(.black.opacity(0.6)) : AnyShapeStyle(Theme.accent), in: Capsule())
                .frame(minHeight: 44).contentShape(.rect)
            }
            .disabled(!controller.isLate)
            .padding(.leading, lying ? 0 : 8)
            if let quality = controller.quality {
                Text(verbatim: quality).font(.caption.weight(.semibold)).padding(.horizontal, 8).frame(minHeight: 22)
                    .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 6)).overlay(RoundedRectangle(cornerRadius: 6).stroke(Ink.line))
            }
            Spacer(minLength: 0)
            if lying { LiveMenus(controller: controller) }
            button(lying ? "Quitter le plein écran" : "Plein écran",
                   lying ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right", size: 16) {
                PhoneDelegate.turn(lying ? .portrait : .landscape)
            }
        }
    }

    private func zap(_ title: LocalizedStringKey, _ icon: String, _ step: Int) -> some View {
        button(title, icon, size: 24) { if let next = controller.neighbor(step) { controller.open(next) } }.opacity(controller.channels.count > 1 ? 1 : 0)
    }

    private func button(_ title: LocalizedStringKey, _ icon: String, size: CGFloat = 18, action: @escaping () -> Void) -> some View {
        Button { action(); deck.touch() } label: {
            Image(systemName: icon).font(.system(size: size, weight: .medium)).frame(width: 44, height: 44).contentShape(.rect)
        }
        .accessibilityLabel(Text(title))
    }
}

/// Sous l'image : favori, serveur, son, puis les chaînes de la liste.
private struct LiveChoices: View {
    let controller: LiveController
    let bottom: CGFloat
    @Environment(AppModel.self) private var model

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 20) {
                ChipRow {
                    if controller.channel.event == nil { LiveFavoriteButton(channel: controller.channel).modifier(MenuChip()) }
                    LiveMenus(controller: controller)
                }
                if controller.channels.count > 1 {
                    BlockTitle("Chaînes").padding(.horizontal, Ink.side)
                    LazyVStack(spacing: 0) { ForEach(controller.channels, content: row) }
                }
            }
            .padding(.top, 16)
            .padding(.bottom, bottom + 16)
        }
        .background(.black)
    }

    private func row(_ channel: LiveChannel) -> some View {
        let on = channel.id == controller.channel.id
        return Button { controller.open(channel) } label: {
            HStack(spacing: 12) {
                Ink.card.frame(width: 84, height: 48).overlay { LiveLogo(channel: channel, small: true) }.clipShape(RoundedRectangle(cornerRadius: 8))
                Text(verbatim: channel.name).font(.subheadline.weight(on ? .bold : .regular)).lineLimit(2)
                Spacer()
                if Library.isLiveFavorite(model.store.values, channel) { Image(systemName: "star.fill").font(.caption).foregroundStyle(Ink.star).accessibilityLabel(Text("Favori")) }
                if on { Image(systemName: "waveform").foregroundStyle(Theme.accent).accessibilityHidden(true) }
            }
            .padding(.horizontal, Ink.side)
            .padding(.vertical, 6)
            .contentShape(.rect)
        }
        .buttonStyle(PressStyle())
        .accessibilityAddTraits(on ? .isSelected : [])
    }

}

/// Serveur de la chaîne et décalage du son.
private struct LiveMenus: View {
    let controller: LiveController

    var body: some View {
        if controller.servers.count > 1 { servers }
        if controller.server != nil { sound }
    }

    private var servers: some View {
        Menu {
            ForEach(Array(controller.servers.enumerated()), id: \.element.id) { index, server in
                Button { controller.choose(server) } label: {
                    let name = server.label.isEmpty ? Text("Serveur \(index + 1)") : Text(verbatim: server.label)
                    if server.id == controller.server?.id { Label { name } icon: { Image(systemName: "checkmark") } } else { name }
                }
            }
        } label: { Label("Serveur", systemImage: "server.rack") }
            .modifier(MenuChip())
    }

    /// Certaines chaînes envoient un son en avance ou en retard sur l'image.
    private var sound: some View {
        Menu {
            if controller.soundDelay != 0 { Button("Annuler le décalage") { controller.setSoundDelay(0) } }
            Menu("Retarder le son") { steps(1) }
            Menu("Avancer le son") { steps(-1) }
        } label: { Label(controller.soundDelay == 0 ? "Son" : "Son \(delay(controller.soundDelay))", systemImage: "speaker.wave.2") }
            .modifier(MenuChip())
    }

    private func steps(_ sign: Double) -> some View {
        ForEach(LiveController.soundSteps, id: \.self) { step in
            Button(delay(step * sign)) { controller.setSoundDelay(controller.soundDelay + step * sign) }
        }
    }

    private func delay(_ seconds: Double) -> String { SubtitleController.delayLabel(seconds, locale: L10n.locale) }
}

/// Menu habillé comme un `Chip`.
private struct MenuChip: ViewModifier {
    func body(content: Content) -> some View {
        content
            .font(.subheadline.weight(.semibold))
            .lineLimit(1)
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .frame(minHeight: 40)
            .background(Ink.card, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Ink.line))
    }
}
