import AVKit
import Combine
import MediaPlayer
import Observation
import SwiftUI

/// Feuilles ouvertes par-dessus la vidéo.
enum PlayerPanel: String, Identifiable {
    case sources, audio, subtitles, settings, episodes, party
    var id: String { rawValue }
}

/// État des commandes d'une vidéo, film ou chaîne : ce que les doigts changent.
@Observable
class VideoDeck: NSObject {
    let player: AVPlayer
    private(set) var playing = false
    private(set) var waiting = false
    var controls = true { didSet { if controls { touch() }; controlsChanged() } }
    var locked = false
    /// Image agrandie jusqu'aux bords, quitte à en couper.
    var fills = false { didSet { layer?.videoGravity = fills ? .resizeAspectFill : .resizeAspect } }
    private(set) var pip = false
    private(set) var canPip = false
    /// Jauge du geste en cours.
    var gauge: (icon: String, value: Double)?

    @ObservationIgnored weak var layer: AVPlayerLayer?
    @ObservationIgnored private var pictures: AVPictureInPictureController?
    @ObservationIgnored fileprivate var observers: Set<AnyCancellable> = []
    @ObservationIgnored private var hiding: Task<Void, Never>?
    @ObservationIgnored private var nowPlaying: MPNowPlayingSession?
    /// Retour depuis l'image dans l'image : la page du lecteur revient.
    @ObservationIgnored var onRestore: () -> Void = {}
    /// Image dans l'image fermée hors de l'appli : même règle qu'une sortie ordinaire.
    @ObservationIgnored var onLeave: () -> Void = {}
    @ObservationIgnored let volume = MPVolumeView(frame: CGRect(x: -200, y: -200, width: 100, height: 40))

    init(_ player: AVPlayer) {
        self.player = player
        super.init()
        player.publisher(for: \.timeControlStatus).receive(on: DispatchQueue.main).sink { [weak self] status in
            guard let self else { return }
            playing = status != .paused
            waiting = status == .waitingToPlayAtSpecifiedRate
            if playing { hideSoon() } else { hiding?.cancel() }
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
        addCommands(center)
        session.becomeActiveIfPossible()
        nowPlaying = session
    }

    func addCommands(_ center: MPRemoteCommandCenter) {}

    // MARK: Commandes

    /// Les commandes peuvent se cacher.
    var canHide: Bool { playing && !UIAccessibility.isVoiceOverRunning }

    func controlsChanged() {}

    func touch() { hideSoon() }

    private func hideSoon() {
        hiding?.cancel()
        hiding = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3.5))
            guard !Task.isCancelled, let self, canHide else { return }
            controls = false
        }
    }

    func toggle() {
        if playing { player.pause() } else { player.play() }
        touch()
    }

    func setVolume(_ value: Double) {
        volume.subviews.compactMap { $0 as? UISlider }.first?.value = Float(value)
        gauge = ("speaker.wave.2.fill", value)
    }

    func setBrightness(_ value: Double) {
        UIScreen.main.brightness = value
        gauge = ("sun.max.fill", value)
    }

    // MARK: Image dans l'image

    func attach(_ layer: AVPlayerLayer) {
        guard self.layer !== layer else { return }
        self.layer = layer
        layer.videoGravity = fills ? .resizeAspectFill : .resizeAspect
        guard AVPictureInPictureController.isPictureInPictureSupported() else { return }
        pictures = AVPictureInPictureController(playerLayer: layer)
        pictures?.delegate = self
        // Quitter l'appli pendant la lecture : elle continue en petit.
        pictures?.canStartPictureInPictureAutomaticallyFromInline = true
        pictures?.publisher(for: \.isPictureInPicturePossible).receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.canPip = $0 }.store(in: &observers)
    }

    func togglePip() {
        if pip { pictures?.stopPictureInPicture() } else { pictures?.startPictureInPicture() }
    }

    /// La vidéo se voit encore, hors de l'appli.
    /// Fin de la partie chargée autour de la position, en secondes.
    var loaded: Double {
        let now = player.currentTime()
        return player.currentItem?.loadedTimeRanges.map(\.timeRangeValue).first { $0.containsTime(now) }?.end.seconds ?? 0
    }

    var playsElsewhere: Bool { pip || pictures?.isPictureInPictureActive == true || player.isExternalPlaybackActive }

    func close() {
        hiding?.cancel()
        pictures?.stopPictureInPicture()
        pictures = nil
        nowPlaying = nil
    }
}

extension VideoDeck: @preconcurrency AVPictureInPictureControllerDelegate {
    func pictureInPictureControllerWillStartPictureInPicture(_ controller: AVPictureInPictureController) { pip = true }

    func pictureInPictureControllerDidStopPictureInPicture(_ controller: AVPictureInPictureController) {
        pip = false
        if UIApplication.shared.applicationState == .background { onLeave() }
    }

    func pictureInPictureController(_ controller: AVPictureInPictureController, failedToStartPictureInPictureWithError error: any Error) { pip = false }

    func pictureInPictureController(_ controller: AVPictureInPictureController,
                                    restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void) {
        onRestore()
        completionHandler(true)
    }
}

/// Commandes d'un film ou d'un épisode, autour du contrôleur commun.
@Observable
final class PlayerDeck: VideoDeck {
    let controller: PlayerController
    let votes = SegmentVotes()
    var loops = false
    var panel: PlayerPanel? { didSet { controller.barVisible = panel != nil } }
    /// Position montrée pendant qu'on glisse.
    var scrub: Double? { didSet { preview.show(scrub) } }
    let preview = SeekPreview()
    private(set) var fast = false

    init(_ controller: PlayerController) {
        self.controller = controller
        super.init(controller.player)
        onLeave = { [weak controller] in controller?.enterBackground() }
        controller.subtitles.controlsShown = true
        player.publisher(for: \.currentItem).receive(on: DispatchQueue.main).sink { [weak self] item in
            // Une adresse du relais local n'existe que sur l'iPhone : l'Apple TV ne saurait pas l'ouvrir.
            let host = (item?.asset as? AVURLAsset)?.url.host()
            self?.player.allowsExternalPlayback = host != nil && host != "127.0.0.1"
            self?.preview.open(self?.controller.current)
        }.store(in: &observers)
    }

    override func addCommands(_ center: MPRemoteCommandCenter) {
        center.skipForwardCommand.preferredIntervals = [10]
        center.skipBackwardCommand.preferredIntervals = [10]
        center.skipForwardCommand.addTarget { [weak self] _ in self?.jump(10); return .success }
        center.skipBackwardCommand.addTarget { [weak self] _ in self?.jump(-10); return .success }
    }

    override var canHide: Bool { super.canHide && panel == nil && scrub == nil }

    override func controlsChanged() { controller.subtitles.controlsShown = controls }

    override func touch() {
        controller.userActivity()
        super.touch()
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

    /// Lecture en boucle : repart juste avant la fin, qui fermerait le lecteur.
    func loopIfNeeded() {
        let left = controller.duration - controller.position
        if loops, !controller.inParty, controller.duration > 0, left <= 1.5 * Double(max(player.rate, 1)) { player.seek(to: .zero) }
    }

    override func close() {
        speedUp(false)
        super.close()
        controller.stop()
    }
}

/// L'image seule ; les commandes et les sous-titres sont dessinés par-dessus.
struct VideoSurface: UIViewRepresentable {
    let deck: VideoDeck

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
