import AVKit
import Combine
import MediaPlayer
import Observation
import SwiftUI

/// Feuilles ouvertes par-dessus la vidéo.
enum PlayerPanel: String, Identifiable {
    case sources, subtitles, settings, episodes, party
    var id: String { rawValue }
}

/// État des commandes autour du contrôleur commun : ce que les doigts changent.
@Observable
final class PlayerDeck: NSObject {
    let controller: PlayerController
    private(set) var playing = false
    private(set) var waiting = false
    var controls = true { didSet { if controls { touch() }; controller.subtitles.controlsShown = controls } }
    var locked = false
    /// Image agrandie jusqu'aux bords, quitte à en couper.
    var fills = false { didSet { layer?.videoGravity = fills ? .resizeAspectFill : .resizeAspect } }
    var loops = false
    var panel: PlayerPanel? { didSet { controller.barVisible = panel != nil } }
    /// Position montrée pendant qu'on glisse.
    var scrub: Double?
    private(set) var pip = false
    private(set) var canPip = false
    /// Jauge du geste en cours.
    var gauge: (icon: String, value: Double)?
    private(set) var fast = false

    @ObservationIgnored weak var layer: AVPlayerLayer?
    @ObservationIgnored private var pictures: AVPictureInPictureController?
    @ObservationIgnored private var observers: Set<AnyCancellable> = []
    @ObservationIgnored private var hiding: Task<Void, Never>?
    @ObservationIgnored private var nowPlaying: MPNowPlayingSession?
    /// Retour depuis l'image dans l'image : la page du lecteur revient.
    @ObservationIgnored var onRestore: () -> Void = {}
    @ObservationIgnored let volume = MPVolumeView(frame: CGRect(x: -200, y: -200, width: 100, height: 40))

    var player: AVPlayer { controller.player }

    init(_ controller: PlayerController) {
        self.controller = controller
        super.init()
        controller.subtitles.controlsShown = true
        player.publisher(for: \.timeControlStatus).receive(on: DispatchQueue.main).sink { [weak self] status in
            guard let self else { return }
            playing = status != .paused
            waiting = status == .waitingToPlayAtSpecifiedRate
            if playing { hideSoon() } else { hiding?.cancel() }
        }.store(in: &observers)
        player.publisher(for: \.currentItem).receive(on: DispatchQueue.main).sink { [weak self] item in
            // Une adresse du relais local n'existe que sur l'iPhone : l'Apple TV ne saurait pas l'ouvrir.
            let host = (item?.asset as? AVURLAsset)?.url.host()
            self?.player.allowsExternalPlayback = host != nil && host != "127.0.0.1"
        }.store(in: &observers)
        publish()
    }

    // MARK: Écran verrouillé

    /// Titre et commandes sur l'écran verrouillé et dans le centre de contrôle.
    private func publish() {
        let session = MPNowPlayingSession(players: [player])
        session.automaticallyPublishesNowPlayingInfo = true
        let center = session.remoteCommandCenter
        center.playCommand.addTarget { [weak self] _ in self?.player.play(); return .success }
        center.pauseCommand.addTarget { [weak self] _ in self?.player.pause(); return .success }
        center.togglePlayPauseCommand.addTarget { [weak self] _ in self?.toggle(); return .success }
        center.skipForwardCommand.preferredIntervals = [10]
        center.skipBackwardCommand.preferredIntervals = [10]
        center.skipForwardCommand.addTarget { [weak self] _ in self?.jump(10); return .success }
        center.skipBackwardCommand.addTarget { [weak self] _ in self?.jump(-10); return .success }
        session.becomeActiveIfPossible()
        nowPlaying = session
    }

    // MARK: Commandes

    func touch() {
        controller.userActivity()
        hideSoon()
    }

    private func hideSoon() {
        hiding?.cancel()
        hiding = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3.5))
            guard !Task.isCancelled, let self, playing, panel == nil, scrub == nil, !UIAccessibility.isVoiceOverRunning else { return }
            controls = false
        }
    }

    func toggle() {
        if playing { player.pause() } else { player.play() }
        touch()
    }

    func jump(_ seconds: Double) { seek(to: player.currentTime().seconds + seconds) }

    func seek(to seconds: Double) {
        guard seconds.isFinite, controller.duration > 0 else { return }
        let at = min(max(0, seconds), max(0, controller.duration - 1))
        player.seek(to: CMTime(seconds: at, preferredTimescale: 600), toleranceBefore: .init(value: 1, timescale: 2), toleranceAfter: .init(value: 1, timescale: 2))
        touch()
    }

    /// Doigt maintenu : deux fois plus vite, le temps de l'appui. Un salon garde sa vitesse.
    func speedUp(_ on: Bool) {
        guard on != fast, !on || playing && !controller.inParty else { return }
        fast = on
        if playing { player.rate = on ? 2 : player.defaultRate }
    }

    func setSpeed(_ rate: Float) {
        player.defaultRate = rate
        if playing { player.rate = rate }
    }

    func setVolume(_ value: Double) {
        volume.subviews.compactMap { $0 as? UISlider }.first?.value = Float(value)
        gauge = ("speaker.wave.2.fill", value)
    }

    func setBrightness(_ value: Double) {
        UIScreen.main.brightness = value
        gauge = ("sun.max.fill", value)
    }

    /// Lecture en boucle : repart juste avant la fin, qui fermerait le lecteur.
    func loopIfNeeded() {
        let left = controller.duration - controller.position
        if loops, !controller.inParty, controller.duration > 0, left <= 1.5 * Double(max(player.rate, 1)) { player.seek(to: .zero) }
    }

    // MARK: Image dans l'image

    func attach(_ layer: AVPlayerLayer) {
        guard self.layer !== layer else { return }
        self.layer = layer
        layer.videoGravity = fills ? .resizeAspectFill : .resizeAspect
        guard AVPictureInPictureController.isPictureInPictureSupported() else { return }
        pictures = AVPictureInPictureController(playerLayer: layer)
        pictures?.delegate = self
        // Quitter l'appli pendant un film : il continue en petit.
        pictures?.canStartPictureInPictureAutomaticallyFromInline = true
        pictures?.publisher(for: \.isPictureInPicturePossible).receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.canPip = $0 }.store(in: &observers)
    }

    func togglePip() {
        if pip { pictures?.stopPictureInPicture() } else { pictures?.startPictureInPicture() }
    }

    /// Le film se voit encore, hors de l'appli.
    var playsElsewhere: Bool { pip || pictures?.isPictureInPictureActive == true || player.isExternalPlaybackActive }

    func close() {
        speedUp(false)
        hiding?.cancel()
        pictures?.stopPictureInPicture()
        pictures = nil
        nowPlaying = nil
        controller.stop()
    }
}

extension PlayerDeck: @preconcurrency AVPictureInPictureControllerDelegate {
    func pictureInPictureControllerWillStartPictureInPicture(_ controller: AVPictureInPictureController) { pip = true }

    func pictureInPictureControllerDidStopPictureInPicture(_ controller: AVPictureInPictureController) {
        pip = false
        // Fermée hors de l'appli : même règle qu'une sortie ordinaire.
        if UIApplication.shared.applicationState == .background { self.controller.enterBackground() }
    }

    func pictureInPictureController(_ controller: AVPictureInPictureController, failedToStartPictureInPictureWithError error: any Error) { pip = false }

    func pictureInPictureController(_ controller: AVPictureInPictureController,
                                    restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void) {
        onRestore()
        completionHandler(true)
    }
}

/// L'image seule ; les commandes et les sous-titres sont dessinés par-dessus.
struct VideoSurface: UIViewRepresentable {
    let deck: PlayerDeck

    final class Surface: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var video: AVPlayerLayer { layer as! AVPlayerLayer }
    }

    func makeUIView(context: Context) -> Surface {
        let view = Surface()
        view.backgroundColor = .black
        view.video.player = deck.player
        deck.attach(view.video)
        // Hors de l'écran : sans cette vue, le système couvre la vidéo de sa propre jauge de volume.
        view.addSubview(deck.volume)
        return view
    }

    func updateUIView(_ view: Surface, context: Context) {}
}

/// Choix d'un écran AirPlay, par le bouton du système.
struct RouteButton: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView()
        view.prioritizesVideoDevices = true
        view.tintColor = .white
        view.activeTintColor = UIColor(Theme.accent)
        return view
    }

    func updateUIView(_ view: AVRoutePickerView, context: Context) {}
}
