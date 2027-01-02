import AVKit
import SwiftUI

/// Vignette YouTube, nom de la vidéo et son genre.
struct ClipButton: View {
    let clip: VideoClip
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                Color.clear.aspectRatio(16 / 9, contentMode: .fit)
                    .overlay { RemoteImage(url: clip.thumbnail, maxPixel: 1100, placeholder: Ink.waiting) }
                    .overlay { Image(systemName: "play.fill").font(.system(size: 22)).padding(16).background(.black.opacity(0.55), in: Circle()) }
                    .clipShape(RoundedRectangle(cornerRadius: Ink.corner))
                Text(verbatim: clip.name).font(.subheadline.weight(.semibold)).lineLimit(2).multilineTextAlignment(.leading)
                Text(kind).font(.caption).foregroundStyle(Ink.muted)
            }
            .foregroundStyle(.white)
        }
        .buttonStyle(PressStyle())
        .accessibilityElement(children: .combine)
    }

    private var kind: LocalizedStringKey {
        switch clip.type {
        case "Trailer": "Bande-annonce"
        case "Teaser": "Teaser"
        case "Clip": "Extrait"
        case "Featurette": "Bonus"
        case "Behind the Scenes", "Bloopers": "Coulisses"
        default: "Vidéo"
        }
    }
}

/// Bande-annonce en plein écran, dans le lecteur du système ; la fin ramène à la fiche.
struct TrailerScreen: View {
    let clip: VideoClip
    let title: String
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var player: AVPlayer?
    @State private var failed = false

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.black.ignoresSafeArea()
            if failed {
                VStack(spacing: 12) {
                    StateView(icon: "play.slash", title: "Cette vidéo ne peut pas être lue ici.", action: "Ouvrir dans YouTube") {
                        if let url = URL(string: "https://www.youtube.com/watch?v=\(clip.key)") { openURL(url) }
                        dismiss()
                    }
                }
                .frame(maxHeight: .infinity)
            } else if let player {
                SystemPlayer(player: player).ignoresSafeArea()
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity).accessibilityLabel(Text("Chargement de la vidéo…"))
            }
            if player == nil || failed { RoundButton(title: "Fermer", icon: "xmark") { dismiss() }.padding(Ink.side) }
        }
        .task { await play() }
        .onDisappear { player?.pause() }
    }

    private func play() async {
        guard let streams = await YouTubeClient.shared.streams(videoId: clip.key) else {
            if !Task.isCancelled { failed = true }
            return
        }
        guard !Task.isCancelled else { return }
        // Le son passe même avec l'iPhone en silencieux, comme pour un film.
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        let item = streams.playerItem()
        let made = AVPlayer(playerItem: item)
        player = made
        made.play()
        let limit = ContinuousClock.now + .seconds(20)
        while !Task.isCancelled {
            let time = item.currentTime().seconds
            // Ni image ni erreur au bout de 20 s : le dire.
            if item.status == .failed || (time <= 0 && made.rate > 0 && ContinuousClock.now > limit) {
                made.pause()
                return failed = true
            }
            if item.duration.isNumeric, time >= item.duration.seconds - 0.3 { return dismiss() }
            try? await Task.sleep(for: .milliseconds(300))
        }
    }
}

private struct SystemPlayer: UIViewControllerRepresentable {
    let player: AVPlayer

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
        controller.player = player
        return controller
    }

    func updateUIViewController(_ controller: AVPlayerViewController, context: Context) {}
}
