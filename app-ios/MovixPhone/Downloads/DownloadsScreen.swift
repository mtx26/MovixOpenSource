import AVFAudio
import AVKit
import SwiftUI

/// Titres gardés sur l'iPhone par le profil en cours.
struct DownloadsScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @State private var playing: Download?

    private var items: [Download] {
        DownloadStore.shared.items.filter { $0.isOpen(profile: model.downloadProfile, limit: model.accounts.ageLimit) }
    }

    var body: some View {
        List {
            ForEach(items) { item in
                HStack(spacing: 4) {
                    Button { if item.state == .ready { playing = item } else { router.push(.download(item.target)) } } label: { DownloadRow(item: item) }
                        .buttonStyle(PressStyle())
                        .allowsHitTesting(item.state != .loading)
                    if item.state != .ready {
                        Button { DownloadStore.shared.remove(item.id) } label: {
                            Image(systemName: "xmark.circle.fill").font(.title2).foregroundStyle(Ink.muted).frame(width: 44, height: 44).contentShape(.rect)
                        }
                        .buttonStyle(PressStyle())
                        .accessibilityLabel(item.state == .loading ? Text("Annuler le téléchargement") : Text("Supprimer"))
                        .accessibilityIdentifier("cancel-download")
                    }
                }
                    .listRowBackground(Color.clear)
                    .swipeActions { Button("Supprimer", systemImage: "trash", role: .destructive) { DownloadStore.shared.remove(item.id) }.tint(Theme.accent) }
            }
        }
        .listStyle(.plain)
        .background(Ink.background)
        .overlay {
            if items.isEmpty {
                StateView(icon: "arrow.down.circle", title: "Rien sur l'iPhone", detail: "Touche « Télécharger » sur une fiche : le titre se regarde ensuite sans connexion.")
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
            RemoteImage(url: TmdbImage.backdrop(item.backdropPath), maxPixel: 400, placeholder: Ink.waiting)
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
                    case .failed: Text("Le téléchargement a échoué. Touche pour réessayer.").foregroundStyle(Theme.error)
                    }
                }
                .font(.footnote).foregroundStyle(Ink.muted).lineLimit(3)
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(.white)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

/// « Télécharger » sous la vidéo : la source en cours, telle quelle.
struct KeepChip: View {
    let controller: PlayerController
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router

    var body: some View {
        // Limite inconnue : rien ne se garde, comme rien ne s'affiche.
        if model.accounts.ageLimit != nil, controller.current != nil {
            let item = DownloadStore.shared.item(controller.target, profile: model.downloadProfile)
            switch item?.state {
            case .ready: Chip(label: Text("Sur l'iPhone"), icon: "checkmark.circle.fill") { router.openDownloads() }
            case .loading: Chip(label: Text("\(Int((item?.ratio ?? 0) * 100)) %"), icon: "arrow.down.circle") { router.openDownloads() }
            case .failed, nil:
                Chip(label: item == nil ? Text("Télécharger") : Text("Réessayer"), icon: "arrow.down.circle") {
                    Task {
                        let target = controller.target
                        await DownloadStore.shared.keep(controller)
                        // Film réduit, fermé ou changé entre-temps : on reste où on est.
                        if router.playing != nil, !router.minimized, controller.target == target,
                           DownloadStore.shared.item(target, profile: model.downloadProfile) != nil { router.openDownloads() }
                    }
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
