import AVFAudio
import AVKit
import SwiftUI
import UIKit

/// Lecteur : le contrôleur commun avec l'Apple TV, dans le lecteur du système.
struct PlayerScreen: View {
    let target: PlayTarget

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.verticalSizeClass) private var height
    @State private var controller: PlayerController?

    var body: some View {
        // Couché, la croix passe à gauche : la vidéo garde toute la hauteur. `AnyLayout` tourne
        // l'écran sans recréer le lecteur.
        let lying = height == .compact
        let layout = lying ? AnyLayout(HStackLayout(alignment: .top, spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
        layout {
            HStack(spacing: 8) {
                Button { dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 17, weight: .semibold))
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel(Text("Fermer"))
                if !lying {
                    Text(verbatim: controller?.target.title ?? target.title)
                        .font(Theme.body(17, weight: .semibold))
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }
            }
            .padding(.horizontal, 8)
            .padding(.top, lying ? 12 : 0)
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .ignoresSafeArea(edges: lying ? .vertical : [])
        .foregroundStyle(Theme.text)
        .background(Color.black.ignoresSafeArea())
        .overlay(alignment: .bottom) { notice }
        .alert(Text("Tu regardes toujours ?"), isPresented: .constant(controller?.nextUp.stillWatching == true)) {
            Button { controller?.continueToNext() } label: { Text("Continuer") }
            Button(role: .cancel) { dismiss() } label: { Text("Arrêter") }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in
            controller?.resignActive()
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .background: controller?.enterBackground()
            case .active: controller?.enterForeground()
            default: break
            }
        }
        .task {
            // Sans cette catégorie, l'interrupteur silencieux de l'iPhone coupe le son du film.
            try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
            try? AVAudioSession.sharedInstance().setActive(true)
            let made = PlayerController(target: target, model: model, onFinish: { dismiss() })
            controller = made
            await made.start()
        }
        .onDisappear {
            controller?.stop()
            // La musique d'une autre appli peut reprendre.
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }

    @ViewBuilder
    private var content: some View {
        switch controller?.phase {
        case nil, .loading: waiting
        case .playing:
            if let controller {
                SystemPlayer(controller: controller)
                    .aspectRatio(16 / 9, contentMode: .fit)
                    .accessibilityIdentifier(controller.started ? "playing" : "starting")
                    .overlay { if !controller.started { ProgressView() } }
            }
        case .blocked: message("Contenu restreint")
        case .unchecked: message("Catalogue injoignable", retry: true)
        case .noSource, .failed: message("Aucune source lisible pour ce titre.", retry: true)
        }
    }

    private var waiting: some View {
        VStack(spacing: 16) {
            ProgressView()
            Text("Recherche des sources…")
                .font(Theme.body(16))
                .foregroundStyle(Theme.textSoft)
        }
    }

    @ViewBuilder
    private var notice: some View {
        if let text = controller?.notice {
            Text(verbatim: text)
                .font(Theme.body(15, weight: .medium))
                .foregroundStyle(Theme.text)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 12))
                .padding(16)
        }
    }

    private func message(_ title: LocalizedStringKey, retry: Bool = false) -> some View {
        VStack(spacing: 16) {
            Text(title)
                .font(Theme.body(17, weight: .semibold))
                .multilineTextAlignment(.center)
            if retry {
                Button { Task { await controller?.start() } } label: { Text("Réessayer") }
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(24)
    }
}

private struct SystemPlayer: UIViewControllerRepresentable {
    let controller: PlayerController

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let vc = AVPlayerViewController()
        vc.player = controller.player
        let overlay = UIHostingController(rootView: ScaledSubtitles(controller: controller.subtitles))
        overlay.view.backgroundColor = .clear
        overlay.view.isUserInteractionEnabled = false
        overlay.view.frame = vc.contentOverlayView?.bounds ?? .zero
        overlay.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        vc.addChild(overlay)
        vc.contentOverlayView?.addSubview(overlay.view)
        overlay.didMove(toParent: vc)
        controller.attach(vc)
        return vc
    }

    func updateUIViewController(_ vc: AVPlayerViewController, context: Context) {}
}

/// Sous-titres de la télé, dessinés en 1920 × 1080 puis réduits à la taille de la vidéo.
private struct ScaledSubtitles: View {
    let controller: SubtitleController

    var body: some View {
        GeometryReader { area in
            SubtitleOverlay(controller: controller)
                .frame(width: 1920, height: 1080)
                .scaleEffect(area.size.width / 1920)
                .frame(width: area.size.width, height: area.size.height)
        }
    }
}
