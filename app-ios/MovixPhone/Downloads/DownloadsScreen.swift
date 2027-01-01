import AVFAudio
import AVKit
import SwiftUI

/// Titres gardés sur l'iPhone par le profil en cours.
struct DownloadsScreen: View {
    @Environment(AppModel.self) private var model
    @State private var playing: Download?

    private var items: [Download] {
        DownloadStore.shared.items.filter { $0.isOpen(profile: model.downloadProfile, limit: model.accounts.ageLimit) }
    }

    var body: some View {
        List {
            ForEach(items) { item in
                Button { playing = item } label: { DownloadRow(item: item) }
                    .disabled(item.state != .ready)
                    .listRowBackground(Color.clear)
                    .swipeActions { Button("Supprimer", role: .destructive) { DownloadStore.shared.remove(item.id) } }
            }
        }
        .listStyle(.plain)
        .contentMargins(.bottom, Ink.tabBar, for: .scrollContent)
        .background(Ink.background)
        .overlay {
            if items.isEmpty {
                StateView(icon: "arrow.down.circle", title: "Rien sur l'iPhone", detail: "Pendant la lecture, touche « Garder » sous la vidéo : le titre se regarde ensuite sans connexion.")
            }
        }
        .navigationTitle(Text("Téléchargements"))
        .fullScreenCover(item: $playing) { OfflinePlayerScreen(item: $0).environment(model) }
    }
}

extension AppModel {
    /// Profil à qui appartient un téléchargement ; sans compte, celui de l'appareil.
    var downloadProfile: String { accounts.account?.profileId ?? "local" }
}

private struct DownloadRow: View {
    let item: Download
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: 12) {
            RemoteImage(url: TmdbImage.backdrop(item.backdropPath), maxPixel: 400, placeholder: Ink.card)
                .frame(width: 124, height: 70)
                .overlay(alignment: .bottom) { if item.state == .loading { WatchBar(ratio: item.ratio) } }
                .clipShape(RoundedRectangle(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: item.title).font(.headline).lineLimit(2)
                if let detail = item.target.detail(model.store.values) { Text(verbatim: detail).font(.subheadline).foregroundStyle(Ink.soft).lineLimit(1) }
                Group {
                    switch item.state {
                    case .ready: Text(verbatim: item.source)
                    case .loading: item.needsApp ? Text("\(Int(item.ratio * 100)) % · garde Movix ouvert") : Text("\(Int(item.ratio * 100)) %")
                    case .failed: Text("Le téléchargement a échoué.").foregroundStyle(Theme.error)
                    }
                }
                .font(.footnote).foregroundStyle(Ink.muted).lineLimit(2)
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(.white)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

/// « Garder » sous la vidéo : la source en cours, telle quelle.
struct KeepChip: View {
    let controller: PlayerController
    @Environment(AppModel.self) private var model

    var body: some View {
        // Limite inconnue : rien ne se garde, comme rien ne s'affiche.
        if let limit = model.accounts.ageLimit, controller.current != nil {
            let item = DownloadStore.shared.item(controller.target, profile: model.downloadProfile)
            switch item?.state {
            case .ready: Chip(label: Text("Sur l'iPhone"), icon: "checkmark.circle.fill") {}.disabled(true)
            case .loading: Chip(label: Text("\(Int((item?.ratio ?? 0) * 100)) %"), icon: "arrow.down.circle") {}.disabled(true)
            case .failed, nil:
                Chip(label: item == nil ? Text("Garder") : Text("Réessayer"), icon: "arrow.down.circle") {
                    Task { await DownloadStore.shared.keep(controller, profile: model.downloadProfile, limit: limit) }
                }
            }
        }
    }
}

/// Lecture d'un titre gardé, sans réseau : le lecteur du système, et la même progression que les autres lectures.
private struct OfflinePlayerScreen: View {
    let item: Download
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var player = AVPlayer()
    @State private var saver: PlaybackSaver?

    var body: some View {
        OfflineVideo(player: player)
            .ignoresSafeArea()
            .background(.black)
            .task { await start() }
            .task {
                while (try? await Task.sleep(for: .seconds(10))) != nil { save(ended: false) }
            }
            .onReceive(NotificationCenter.default.publisher(for: AVPlayerItem.didPlayToEndTimeNotification).receive(on: DispatchQueue.main)) { note in
                guard note.object as? AVPlayerItem === player.currentItem else { return }
                save(ended: true)
                dismiss()
            }
            .onChange(of: model.accounts.ageLimit) { if !item.isOpen(profile: model.downloadProfile, limit: model.accounts.ageLimit) { dismiss() } }
            .onDisappear {
                save(ended: false)
                player.pause()
                player.replaceCurrentItem(with: nil)
                PhoneDelegate.allowTurning(false)
                try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            }
    }

    private func start() async {
        guard saver == nil, let file = DownloadStore.file(item) else { return }
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
        PhoneDelegate.allowTurning(true)
        let made = PlaybackSaver(store: model.store)
        made.titleStarted()
        saver = made
        let video = AVPlayerItem(url: file)
        video.externalMetadata = item.target.metadata(model.store.values)
        player.replaceCurrentItem(with: video)
        let from = made.resumePosition(item.target)
        if from > 0 { await player.seek(to: CMTime(seconds: from, preferredTimescale: 600)) }
        made.writeMetaOnce(item.target)
        player.play()
    }

    private func save(ended: Bool) {
        guard let video = player.currentItem, video.duration.seconds.isFinite else { return }
        saver?.save(item.target, position: video.currentTime().seconds, duration: video.duration.seconds, ended: ended)
    }
}

private struct OfflineVideo: UIViewControllerRepresentable {
    let player: AVPlayer

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let view = AVPlayerViewController()
        view.player = player
        return view
    }

    func updateUIViewController(_ view: AVPlayerViewController, context: Context) {}
}
