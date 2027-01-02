import AVFAudio
import SwiftUI

/// « 1:02:07 », « 4:09 ».
func clock(_ seconds: Double) -> String {
    let total = Int(max(0, seconds.isFinite ? seconds : 0))
    let (h, m, s) = (total / 3600, total / 60 % 60, total % 60)
    return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
}

/// Commandes et gestes sur l'image.
///
/// Toucher : montrer ou cacher. Deux touchers à gauche ou à droite : 10 s. Maintenir : ×2.
/// Glisser en travers : avancer. Vers le bas : réduire. Couché, bord gauche : luminosité, bord droit : volume.
/// Pincer : remplir l'écran.
struct PlayerControls: View {
    let deck: PlayerDeck
    let lying: Bool
    let insets: EdgeInsets
    @Binding var chat: PartyChatPlace
    @Binding var pull: CGFloat
    let onMinimize: () -> Void
    let onClose: () -> Void

    @Environment(AppModel.self) private var model
    @State private var origin = 0.0
    /// Côté du dernier double toucher, le temps de le montrer.
    @State private var jumped: Double?
    @GestureState private var holding = false

    private var controller: PlayerController { deck.controller }

    var body: some View {
        GeometryReader { area in
            ZStack {
                Color.black.opacity(deck.controls && !deck.locked && controller.phase == .playing ? 0.45 : 0.001)
                    .contentShape(.rect)
                    .gesture(taps(area.size))
                    .simultaneousGesture(hold)
                    .modifier(VideoSlides(deck: deck, lying: lying, size: area.size, active: !holding && (controller.phase == .playing || controller.phase == .loading),
                                          pull: $pull, onMinimize: onMinimize, seek: seeking))
                    // Après un échec, les boutons sont dessous (`PlayerStatus`) : ce voile prendrait leurs touchers.
                    .allowsHitTesting(controller.phase == .playing || controller.phase == .loading)
                    .accessibilityHidden(true)
                if deck.locked { UnlockButton(deck: deck) } else if controller.phase == .playing {
                    if deck.controls { bars.transition(.opacity) }
                    hints
                    messages
                } else {
                    topBar.frame(maxHeight: .infinity, alignment: .top).padding(edges)
                }
            }
        }
        .foregroundStyle(.white)
        .animation(.easeOut(duration: 0.18), value: deck.controls)
        .animation(.easeOut(duration: 0.18), value: controller.prompt)
        .sensoryFeedback(.impact(weight: .light), trigger: deck.fast)
        .sensoryFeedback(.impact(weight: .medium), trigger: deck.locked)
        .sensoryFeedback(.selection, trigger: deck.fills)
        .onChange(of: holding) { deck.speedUp(holding) }
        .sheet(item: Binding(get: { deck.panel }, set: { deck.panel = $0 })) { panel in
            PlayerSheet(deck: deck, panel: panel)
                .environment(\.locale, model.language.locale)
                .preferredColorScheme(.dark)
        }
    }

    private var edges: EdgeInsets {
        lying ? EdgeInsets(top: 8, leading: max(insets.leading, 20), bottom: max(insets.bottom, 12), trailing: max(insets.trailing, 20))
            : EdgeInsets(top: 2, leading: 6, bottom: 4, trailing: 6)
    }

    // MARK: Gestes

    private func taps(_ size: CGSize) -> some Gesture {
        SpatialTapGesture(count: 2).onEnded { tap in
            guard !deck.locked, controller.phase == .playing else { return }
            let side = tap.location.x / size.width
            guard side < 0.4 || side > 0.6 else { return deck.toggle() }
            jump(side < 0.5 ? -10 : 10)
        }
        .exclusively(before: SpatialTapGesture().onEnded { _ in deck.controls.toggle() })
    }

    private func jump(_ seconds: Double) {
        deck.jump(seconds)
        jumped = seconds
        Task {
            try? await Task.sleep(for: .milliseconds(600))
            jumped = nil
        }
    }

    private var hold: some Gesture {
        LongPressGesture(minimumDuration: 0.45, maximumDistance: 10)
            .sequenced(before: DragGesture(minimumDistance: 0))
            .updating($holding) { value, state, _ in
                if case .second(true, _) = value, !deck.locked { state = true }
            }
    }

    private var seeking: VideoSlides.Seek {
        VideoSlides.Seek(start: {
            origin = controller.position
            return controller.duration > 0
        }, move: {
            // Toute la largeur : 3 minutes, pour viser juste.
            deck.scrub = min(max(origin + $0 * 180, 0), controller.duration)
        }, end: {
            if let at = deck.scrub { deck.seek(to: at) }
            deck.scrub = nil
        })
    }

    // MARK: Barres

    private var bars: some View {
        ZStack {
            HStack(spacing: lying ? 72 : 44) {
                button("Reculer de 10 secondes", "gobackward.10", size: 30) { jump(-10) }
                Button(action: deck.toggle) {
                    ZStack {
                        if deck.waiting { ProgressView().controlSize(.large) } else {
                            Image(systemName: deck.playing ? "pause.fill" : "play.fill").font(.system(size: 40)).contentTransition(.symbolEffect(.replace))
                        }
                    }
                    .frame(width: 64, height: 64)
                }
                .accessibilityLabel(Text(deck.playing ? "Pause" : "Lecture"))
                button("Avancer de 10 secondes", "goforward.10", size: 30) { jump(10) }
            }
            // L'image et l'heure prennent leur place pendant qu'on avance.
            .opacity(deck.scrub == nil ? 1 : 0)
            VStack(spacing: 0) {
                topBar
                Spacer(minLength: 0)
                scrubber
                if lying { bottomBar }
            }
            .padding(edges)
        }
    }

    private var topBar: some View {
        HStack(spacing: 2) {
            button("Réduire", "chevron.down", size: 20, action: onMinimize)
            if lying {
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: controller.target.title).font(.headline)
                    if let detail = controller.target.detail(controller.libraryValues) { Text(verbatim: detail).font(.caption).foregroundStyle(Ink.soft) }
                }
                .lineLimit(1)
                .padding(.leading, 6)
            }
            Spacer(minLength: 0)
            if controller.phase == .playing {
                // Debout, le bouton est sous la vidéo.
                if lying, model.party != nil || model.accounts.ageLimit == 0 {
                    button("WatchParty", model.party == nil ? "person.2" : "person.2.fill") { deck.panel = .party }
                        .foregroundStyle(model.party == nil ? .white : Theme.accent)
                }
                if lying, model.party != nil { button(chat.label, chat.icon) { chat = chat.next } }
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

    private var scrubber: some View {
        HStack(spacing: 10) {
            Text(verbatim: clock(deck.scrub ?? controller.position))
            SeekBar(position: controller.position, duration: controller.duration, loaded: deck.loaded,
                    marks: SegmentMark.marks(controller.segments, duration: controller.duration, stored: controller.libraryValues[SkipSettings.key]),
                    scrub: Binding(get: { deck.scrub }, set: { deck.scrub = $0 }),
                    seek: { deck.seek(to: $0) }, jump: { deck.jump($0) })
            Text(verbatim: "-" + clock(controller.duration - (deck.scrub ?? controller.position)))
            button(lying ? "Quitter le plein écran" : "Plein écran",
                   lying ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right", size: 16) {
                PhoneDelegate.turn(lying ? .portrait : .landscape)
            }
        }
        .font(.caption.weight(.medium).monospacedDigit())
        .padding(.leading, lying ? 0 : 8)
    }

    private var bottomBar: some View {
        HStack(spacing: 18) {
            link("Sources", "server.rack") { deck.panel = .sources }
            link("Audio", "waveform") { deck.panel = .audio }
            link("Sous-titres", "captions.bubble") { deck.panel = .subtitles }
            SpeedMenu(deck: deck) { Label("Vitesse", systemImage: "gauge.with.needle") }
            link("Paramètres", "gearshape") { deck.panel = .settings }
            Spacer(minLength: 0)
            if controller.target.request.isTv, !controller.guided { link("Épisodes", "list.bullet") { deck.panel = .episodes } }
        }
        .font(.subheadline.weight(.medium))
        .lineLimit(1)
    }

    private func link(_ title: LocalizedStringKey, _ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Label(title, systemImage: icon).frame(minHeight: 44).contentShape(.rect) }
    }

    private func button(_ title: LocalizedStringKey, _ icon: String, size: CGFloat = 18, action: @escaping () -> Void) -> some View {
        Button { action(); deck.touch() } label: {
            Image(systemName: icon).font(.system(size: size, weight: .medium)).frame(width: 44, height: 44).contentShape(.rect)
        }
        .accessibilityLabel(Text(title))
    }

    // MARK: Retours et propositions

    @ViewBuilder
    private var hints: some View {
        if let at = deck.scrub, let image = deck.preview.image {
            GeometryReader { area in
                let half = SeekBubble.width / 2 + 4
                SeekBubble(image: image, time: at)
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .position(x: min(max(area.size.width * at / max(controller.duration, 1), half), area.size.width - half), y: area.size.height / 2)
            }
            .padding(.bottom, lying ? 92 : 46)
            .allowsHitTesting(false)
        } else if let at = deck.scrub {
            VStack(spacing: 2) {
                Text(verbatim: clock(at)).font(.title.bold().monospacedDigit())
                Text(verbatim: (at >= controller.position ? "+" : "-") + clock(abs(at - controller.position))).font(.subheadline)
            }
            .padding(.horizontal, 18).padding(.vertical, 10)
            .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: Ink.corner))
        } else if let gauge = deck.gauge {
            GaugeHint(icon: gauge.icon, value: gauge.value)
        } else if deck.fast {
            Label { Text(verbatim: "×2") } icon: { Image(systemName: "forward.fill") }
                .font(.subheadline.bold()).padding(.horizontal, 14).frame(minHeight: 34).background(.black.opacity(0.6), in: Capsule())
                .frame(maxHeight: .infinity, alignment: .top).padding(.top, 20)
        } else if let jumped, !deck.controls {
            Image(systemName: jumped < 0 ? "gobackward.10" : "goforward.10").font(.system(size: 38))
                .frame(maxWidth: .infinity, alignment: jumped < 0 ? .leading : .trailing).padding(.horizontal, 60)
                .transition(.opacity)
        }
    }

    private var messages: some View {
        ZStack {
            VStack(alignment: .leading, spacing: 8) {
                if let notice = controller.notice { PlayerNote(text: Text(verbatim: notice)) }
                if let party = model.party {
                    ForEach(Array(party.news(in: model.language.resolved).enumerated()), id: \.offset) { PlayerNote(text: $1) }
                    if lying, chat == .over { PartyBubbles(party: party, open: deck.controls) }
                }
            }
            .frame(maxWidth: 300, alignment: .leading)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(.top, lying ? 62 : 48)
            PromptButtons(deck: deck, lying: lying)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                .padding(.bottom, deck.controls ? (lying ? 92 : 46) : 8)
        }
        .padding(edges)
    }
}

/// Écran verrouillé : un toucher montre le seul bouton qui le rouvre.
struct UnlockButton: View {
    let deck: VideoDeck

    var body: some View {
        if deck.controls {
            Button {
                deck.locked = false
                deck.controls = true
            } label: {
                Label("Déverrouiller", systemImage: "lock.fill").font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 18).frame(minHeight: 46).background(.black.opacity(0.6), in: Capsule())
            }
        }
    }
}

/// Luminosité ou volume, pendant le geste.
struct GaugeHint: View {
    let icon: String
    let value: Double

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
            WatchBar(ratio: value, color: .white).frame(width: 120)
        }
        .padding(14)
        .background(.black.opacity(0.6), in: Capsule())
        .frame(maxHeight: .infinity, alignment: .top).padding(.top, 24)
    }
}

/// Glissés et pincement communs aux films et au direct : avancer (`seek`), réduire, luminosité, volume, remplir l'écran.
struct VideoSlides: ViewModifier {
    struct Seek {
        /// Faux : la vidéo ne s'avance pas.
        var start: () -> Bool
        /// Part de la largeur parcourue.
        var move: (Double) -> Void
        var end: () -> Void
    }

    private enum Mode { case seek, down, brightness, volume, none }

    let deck: VideoDeck
    let lying: Bool
    let size: CGSize
    let active: Bool
    @Binding var pull: CGFloat
    let onMinimize: () -> Void
    var seek: Seek?
    @State private var mode: Mode?
    @State private var origin = 0.0

    func body(content: Content) -> some View {
        content
            .simultaneousGesture(drags, including: deck.locked ? .none : .all)
            .simultaneousGesture(MagnifyGesture().onEnded { if !deck.locked { deck.fills = $0.magnification > 1 } })
    }

    private var drags: some Gesture {
        DragGesture(minimumDistance: 14, coordinateSpace: .global)
            .onChanged { value in
                guard active else { return }
                let move = value.translation
                if mode == nil {
                    // Les bords appartiennent à l'iPhone : centre de contrôle et retour à l'accueil.
                    let edge = lying && (value.startLocation.y < 24 || value.startLocation.y > size.height - 24)
                    if edge { mode = Mode.none } else if abs(move.width) > abs(move.height) {
                        mode = seek?.start() == true ? .seek : Mode.none
                    } else if lying, value.startLocation.x < size.width * 0.3 {
                        mode = .brightness
                        origin = UIScreen.main.brightness
                    } else if lying, value.startLocation.x > size.width * 0.7 {
                        mode = .volume
                        origin = Double(AVAudioSession.sharedInstance().outputVolume)
                    } else { mode = move.height > 0 ? .down : Mode.none }
                }
                let level: Double = min(max(origin - Double(move.height / size.height) / 0.7, 0), 1)
                switch mode {
                case .seek: seek?.move(Double(move.width / size.width))
                case .down: pull = max(0, move.height)
                case .brightness: deck.setBrightness(level)
                case .volume: deck.setVolume(level)
                default: break
                }
            }
            .onEnded { value in
                if mode == .seek { seek?.end() }
                if mode == .down {
                    if value.predictedEndTranslation.height > 160 { onMinimize() } else { withAnimation(.spring(response: 0.3)) { pull = 0 } }
                }
                deck.gauge = nil
                mode = nil
            }
    }
}

/// Barre de position : se glisse, et se règle de 10 s en 10 s avec VoiceOver.
struct SeekBar: View {
    let position: Double
    let duration: Double
    /// Fin de ce qui est déjà chargé, en secondes.
    var loaded = 0.0
    var marks: [SegmentMark] = []
    @Binding var scrub: Double?
    let seek: (Double) -> Void
    let jump: (Double) -> Void

    var body: some View {
        GeometryReader { area in
            let total = max(duration, 1)
            let ratio = min(max((scrub ?? position) / total, 0), 1)
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.2)).frame(height: 6)
                Capsule().fill(.white.opacity(0.3)).frame(width: area.size.width * min(max(loaded / total, 0), 1), height: 6)
                Capsule().fill(Theme.accent).frame(width: area.size.width * ratio, height: 6)
                // Par-dessus la partie lue : un passage dépassé reste visible.
                ForEach(Array(marks.enumerated()), id: \.offset) { _, mark in
                    Color(hex: mark.color).frame(width: area.size.width * mark.width, height: 6).offset(x: area.size.width * mark.start)
                }
                Circle().fill(Theme.accent).frame(width: scrub == nil ? 14 : 20).position(x: area.size.width * ratio, y: area.size.height / 2)
            }
            .contentShape(.rect)
            .highPriorityGesture(DragGesture(minimumDistance: 0)
                .onChanged { scrub = min(max($0.location.x / area.size.width, 0), 1) * duration }
                .onEnded { _ in
                    if let at = scrub { seek(at) }
                    scrub = nil
                })
        }
        .frame(height: 44)
        .accessibilityElement()
        .accessibilityLabel(Text("Position"))
        .accessibilityValue(Text(verbatim: clock(position)))
        .accessibilityAdjustableAction { jump($0 == .increment ? 10 : -10) }
    }
}

struct PlayerNote: View {
    let text: Text

    var body: some View {
        text.font(.footnote.weight(.medium)).lineLimit(3)
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(.black.opacity(0.85), in: RoundedRectangle(cornerRadius: Ink.corner))
    }
}

/// « Passer l'intro », vote du salon : ce que le lecteur propose maintenant.
private struct PromptButtons: View {
    let deck: PlayerDeck
    let lying: Bool
    private var controller: PlayerController { deck.controller }

    var body: some View {
        let party = controller.model.party
        HStack(spacing: 10) {
            switch controller.prompt {
            case .vote:
                chip("Non") { party?.castVote(false) }
                chip("Oui", true) { party?.castVote(true) }
            case .cancelPause: chip("Annuler la pause") { party?.cancelPause() }
            case .rejoin: chip("Rejoindre", true) { party?.rejoin() }
            case .stopWaiting(let member): chip("Ne plus attendre \(member.nickname)") { party?.stopWaiting(for: member) }
            case .skip(let segment): skip(segment)
            // Le décompte a son écran (`NextScreen`).
            case .next(let counting, let credits) where !counting && (!controller.nextOffered || controller.nextUp.creditsKept):
                if let credits { skip(credits) }
                chip("Épisode suivant", true, action: controller.continueToNext)
            case .retryParty: chip("Réessayer", true) { controller.model.retryParty(controller) }
            // Debout, la carte cacherait presque toute la vidéo.
            case nil: if lying, let asked = deck.votes.asked { SegmentVoteCard(votes: deck.votes, proposal: asked, controller: controller) }
            case .next: EmptyView()
            }
        }
        .animation(.easeOut(duration: 0.18), value: deck.votes.asked)
        .onChange(of: controller.position) { old, _ in deck.votes.follow(controller, from: old, shown: lying && controller.prompt == nil) }
    }

    private func skip(_ segment: MediaSegment) -> some View {
        Button(action: controller.skipSegment) {
            Label { Text(verbatim: segment.kind.skipLabel) } icon: { Image(systemName: "forward.end.fill") }
                .font(.subheadline.weight(.semibold)).foregroundStyle(.black).lineLimit(1)
                .padding(.horizontal, 16).frame(minHeight: 44)
                .background(.white, in: RoundedRectangle(cornerRadius: Ink.button))
        }
        .buttonStyle(PressStyle())
    }

    private func chip(_ title: LocalizedStringKey, _ main: Bool = false, action: @escaping () -> Void) -> some View {
        Chip(label: Text(title), selected: main, action: action)
    }
}

/// Fin d'un épisode : le suivant prend tout l'écran, avec le décompte dans le bouton.
/// Même place pour « Tu regardes toujours ? ».
struct NextScreen: View {
    let deck: PlayerDeck
    let lying: Bool
    let onClose: () -> Void

    private var controller: PlayerController { deck.controller }

    private var shown: Bool {
        guard !deck.loops, controller.phase == .playing, controller.next != nil else { return false }
        return controller.nextUp.stillWatching || controller.nextUp.countdown != nil || controller.nextOffered && !controller.nextUp.creditsKept
    }

    var body: some View {
        ZStack {
            if shown, let next = controller.next {
                Color.black.onAppear { deck.panel = nil }
                let layout = lying ? AnyLayout(HStackLayout(spacing: 32)) : AnyLayout(VStackLayout(spacing: 24))
                layout {
                    picture
                    details(next)
                }
                .padding(.horizontal, lying ? 64 : 20)
                .frame(maxWidth: 820)
            }
        }
        .foregroundStyle(.white)
        .animation(.easeInOut(duration: 0.25), value: shown)
    }

    private var picture: some View {
        let episode = controller.nextEpisode
        return Color.clear.aspectRatio(16 / 9, contentMode: .fit)
            .overlay { RemoteImage(url: episode?.stillPath.flatMap(TmdbImage.still) ?? TmdbImage.backdrop(controller.target.backdropPath), maxPixel: 780, placeholder: Ink.waiting) }
            .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    private func details(_ next: (season: Int, episode: Int)) -> some View {
        let episode = controller.nextEpisode, left = controller.nextUp.countdown
        return VStack(alignment: .leading, spacing: 10) {
            Group {
                if controller.nextUp.stillWatching { Text("Tu regardes toujours ?") } else if let left { Text("Épisode suivant dans \(left) s") } else { Text("À suivre") }
            }
            .font(.subheadline.weight(.semibold)).foregroundStyle(Ink.muted)
            Text(verbatim: episode?.title.isEmpty == false ? episode!.title : String(localized: "Épisode \(next.episode)", bundle: L10n.bundle)).font(.title2.bold()).lineLimit(2)
            Text(verbatim: [controller.target.title, controller.target.seasonNames[next.season] ?? String(localized: "S\(next.season) É\(next.episode)", bundle: L10n.bundle),
                            episode?.runtime.map(Format.duration(minutes:))].compactMap(\.self).joined(separator: " · "))
                .font(.subheadline).foregroundStyle(Ink.muted).lineLimit(1)
            Button(action: controller.continueToNext) { Label(controller.nextUp.stillWatching ? "Continuer" : "Regarder", systemImage: "play.fill") }
                .buttonStyle(WideButtonStyle())
                .overlay(alignment: .bottom) {
                    if let left {
                        WatchBar(ratio: 1 - Double(left) / Double(max(controller.nextContent.autoplaySeconds, 1)), color: .white).animation(.linear(duration: 1), value: left)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: Ink.button))
                .padding(.top, 8)
            if !controller.nextUp.stillWatching {
                Button("Regarder le générique", action: controller.keepCredits).buttonStyle(WideButtonStyle(primary: false))
            }
            Button("Fermer le lecteur", action: onClose).font(.subheadline.weight(.semibold)).frame(minHeight: 44)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct SpeedMenu<Content: View>: View {
    let deck: PlayerDeck
    @ViewBuilder let label: Content
    @State private var speed = PlayerController.savedSpeed
    @Environment(AppModel.self) private var model

    var body: some View {
        Menu {
            Picker("Vitesse", selection: Binding(get: { speed }, set: { speed = $0; deck.setSpeed($0) })) {
                ForEach(PlayerMenuRules.speeds.reversed(), id: \.self) { Text(verbatim: PlayerMenuRules.speedLabel($0, locale: model.language.locale)).tag($0) }
            }
        } label: { label.frame(minHeight: 44).contentShape(.rect) }
        // Un salon impose sa vitesse.
        .disabled(deck.controller.inParty)
    }
}

extension PlayTarget {
    /// « S2 É4 · Le vallon de l'Affliction » ; rien pour un film.
    func detail(_ values: [String: String]) -> String? {
        guard request.isTv, let season = request.season, let episode = request.episode else { return nil }
        let place = seasonNames[season] ?? String(localized: "S\(season) É\(episode)", bundle: L10n.bundle)
        return [place, shownEpisodeTitle(values)].compactMap(\.self).joined(separator: " · ")
    }
}
