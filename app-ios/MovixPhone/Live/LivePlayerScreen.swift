import AVFAudio
import AVKit
import SwiftUI

/// Chaîne ouverte : le lecteur du système, qui sait déjà revenir au direct et passer en petite fenêtre.
/// Debout, les chaînes et les serveurs sont dessous ; couché, l'image prend l'écran.
struct LivePlayerScreen: View {
    let target: LiveTarget

    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @Environment(\.scenePhase) private var scenePhase
    @State private var controller: LiveController?
    @State private var floats = LiveWindow()
    @State private var wasInBackground = false

    var body: some View {
        GeometryReader { area in
            let lying = area.size.width > area.size.height
            VStack(spacing: 0) {
                if !lying { header }
                ZStack {
                    Color.black
                    if let controller {
                        if controller.phase != .failed { LiveVideo(controller: controller, window: floats) }
                        if controller.phase != .playing { waiting(controller) }
                    }
                }
                .frame(height: lying ? area.size.height : area.size.width * 9 / 16)
                if !lying, let controller { LiveChoices(controller: controller) }
            }
            .frame(maxHeight: .infinity, alignment: .top)
            .statusBarHidden(lying)
        }
        .background { Color.black.ignoresSafeArea() }
        .foregroundStyle(.white)
        .task { start() }
        .onDisappear(perform: end)
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .background where !floats.open:
                wasInBackground = true
                controller?.player.pause()
                controller?.watched?.setVisible(false)
            case .active where wasInBackground:
                wasInBackground = false
                controller?.watched?.setVisible(true)
                controller?.resume()
            default: break
            }
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            RoundButton(title: "Fermer", icon: "chevron.down") { router.live = nil }
            Text(verbatim: (controller?.channel ?? target.channel).name).font(.headline).lineLimit(1)
            Spacer()
        }
        .padding(.horizontal, Ink.side)
        .padding(.vertical, 8)
    }

    private func waiting(_ controller: LiveController) -> some View {
        VStack(spacing: 12) {
            if controller.phase == .failed {
                Text(controller.unreadable ? "Cette chaîne n'envoie pas d'image lisible ici." : "Aucun serveur ne répond pour cette chaîne.")
                HStack {
                    Chip(label: Text("Réessayer"), selected: true) { controller.start() }
                    Chip(label: Text("Fermer")) { router.live = nil }
                }
            } else {
                ProgressView()
                Text("Ouverture de la chaîne…")
            }
        }
        .font(.subheadline)
        .multilineTextAlignment(.center)
        .padding(24)
    }

    private func start() {
        guard controller == nil else { return }
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
        PhoneDelegate.allowTurning(true)
        let made = LiveController(target: target, movix: model.movix, vipKey: model.vip.activeKey)
        made.watched = WatchedTime(player: made.player, store: model.store, accounts: model.accounts)
        controller = made
        made.start()
    }

    private func end() {
        controller?.stop()
        // Un film ou une autre chaîne a pris la place : l'écran et le son sont à lui.
        guard router.live == nil, router.playing == nil else { return }
        PhoneDelegate.allowTurning(false)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}

/// Petite fenêtre du système : ouverte, la chaîne continue hors de l'appli.
@Observable
final class LiveWindow: NSObject {
    private(set) var open = false
}

extension LiveWindow: @preconcurrency AVPlayerViewControllerDelegate {
    func playerViewControllerWillStartPictureInPicture(_ controller: AVPlayerViewController) { open = true }
    func playerViewControllerDidStopPictureInPicture(_ controller: AVPlayerViewController) { open = false }
    func playerViewController(_ controller: AVPlayerViewController, failedToStartPictureInPictureWithError error: any Error) { open = false }
}

private struct LiveVideo: UIViewControllerRepresentable {
    let controller: LiveController
    let window: LiveWindow

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let view = AVPlayerViewController()
        view.player = controller.player
        view.delegate = window
        view.canStartPictureInPictureAutomaticallyFromInline = true
        controller.showsImage = { [weak view] in view?.isReadyForDisplay ?? false }
        return view
    }

    func updateUIViewController(_ view: AVPlayerViewController, context: Context) {}
}

/// Sous l'image : revenir au direct, le serveur, le son, puis les chaînes de la liste.
private struct LiveChoices: View {
    let controller: LiveController
    @Environment(AppModel.self) private var model

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 20) {
                ChipRow {
                    if controller.isLate { Chip(label: Text("Revenir au direct"), icon: "forward.end.fill", selected: true) { controller.backToLive() } }
                    if controller.channel.event == nil { LiveFavoriteButton(channel: controller.channel).modifier(MenuChip()) }
                    if controller.servers.count > 1 { servers }
                    if controller.server != nil { sound }
                }
                if controller.channels.count > 1 {
                    BlockTitle("Chaînes").padding(.horizontal, Ink.side)
                    LazyVStack(spacing: 0) { ForEach(controller.channels, content: row) }
                }
            }
            .padding(.vertical, 16)
        }
    }

    private func row(_ channel: LiveChannel) -> some View {
        let on = channel.id == controller.channel.id
        return Button { controller.open(channel) } label: {
            HStack(spacing: 12) {
                Ink.card.frame(width: 84, height: 48).overlay { LiveLogo(channel: channel).padding(-8) }.clipShape(RoundedRectangle(cornerRadius: 8))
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
