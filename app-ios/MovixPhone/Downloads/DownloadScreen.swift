import SwiftUI

/// « Télécharger » : l'épisode, la langue et la qualité, parmi les sources qui répondent pour ce titre.
struct DownloadScreen: View {
    @State var target: PlayTarget
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @State private var found: [PlaybackSource] = []
    @State private var searching = true
    @State private var episodes: [Episode] = []
    @State private var language: String?
    @State private var chosen: String?
    @State private var showsLinks = false
    @State private var starting = false
    @State private var refused = false
    /// Catalogue ou serveur injoignable : ce n'est pas « rien à télécharger ».
    @State private var offline = false
    /// Durée en minutes, pour estimer la taille.
    @State private var runtime: Int?

    private var languages: [String] { unique(found.map(Self.language)) }
    private var inLanguage: [PlaybackSource] { found.filter { Self.language($0) == language ?? languages.first } }
    /// La première source de chaque qualité : l'ordre est celui des essais du lecteur.
    private var qualities: [PlaybackSource] {
        var seen = Set<String>()
        return inLanguage.filter { seen.insert(Self.quality($0)).inserted }
    }
    private var source: PlaybackSource? { inLanguage.first { $0.id == chosen } ?? inLanguage.first }

    private static func language(_ source: PlaybackSource) -> String { source.langLabel ?? "VF" }
    /// Taille approchée en octets, d'après la durée et un débit courant : les sources ne la donnent pas.
    nonisolated static func estimatedSize(quality: String?, minutes: Int?) -> Int64? {
        guard let minutes, minutes > 0, let quality = quality?.lowercased() else { return nil }
        let megabits: Double
        if quality.contains("2160") || quality.contains("4k") { megabits = 12 }
        else if quality.contains("1080") { megabits = 3.5 }
        else if quality.contains("720") { megabits = 2 }
        else if quality.contains("480") || quality.contains("360") { megabits = 1 }
        else { return nil }
        return Int64(megabits * 1_000_000 / 8 * Double(minutes * 60))
    }

    private func size(_ source: PlaybackSource) -> Text? {
        let minutes = target.request.isTv ? episodes.first { $0.number == target.request.episode ?? 1 }?.runtime ?? runtime : runtime
        return Self.estimatedSize(quality: source.quality, minutes: minutes).map {
            Text("environ \($0.formatted(.byteCount(style: .file).locale(model.language.locale)))")
        }
    }

    private static func quality(_ source: PlaybackSource) -> String { source.quality ?? String(localized: "Qualité d'origine", bundle: L10n.bundle) }

    private func unique(_ values: [String]) -> [String] {
        var seen = Set<String>()
        return values.filter { seen.insert($0).inserted }
    }

    var body: some View {
        Page(title: "Télécharger", subtitle: Text(verbatim: target.title)) {
            if target.request.isTv, !refused { episodePickers }
            if refused {
                StateView(icon: "lock", title: "Ce titre n'est pas disponible pour ce profil")
            } else if found.isEmpty {
                if searching {
                    VStack(spacing: 14) { ProgressView(); Text("Recherche des sources…").font(.subheadline).foregroundStyle(Ink.muted) }
                        .frame(maxWidth: .infinity).padding(50)
                } else if offline {
                    StateView(icon: "wifi.slash", title: "Le serveur Movix ne répond pas", detail: "Vérifie ta connexion, puis réessaie.",
                              action: "Réessayer") { Task { await search() } }
                } else {
                    StateView(icon: "arrow.down.circle", title: "Rien à télécharger pour ce titre", action: "Réessayer") { Task { await search() } }
                }
            } else {
                block("Qualité") { list(qualities, detail: size) { Text(verbatim: Self.quality($0)) } }
                VStack(alignment: .leading, spacing: 12) {
                    BlockTitle("Langue").padding(.horizontal, Ink.side)
                    ChipRow {
                        ForEach(languages, id: \.self) { value in
                            Chip(label: Text(verbatim: value), selected: value == language ?? languages.first) { (language, chosen) = (value, nil) }
                        }
                    }
                }
                VStack(spacing: 12) {
                    keepButton
                    if inLanguage.count > 1 {
                        Button { withAnimation { showsLinks.toggle() } } label: { Text("Voir les \(inLanguage.count) liens") }
                            .buttonStyle(WideButtonStyle(primary: false))
                    }
                    if showsLinks {
                        list(inLanguage) { Text(verbatim: [$0.provider.label, $0.label, $0.quality].compactMap(\.self).filter { !$0.isEmpty }.joined(separator: " · ")) }
                    }
                }
                .padding(.horizontal, Ink.side)
                if let free { Text("Il reste \(free) sur ton iPhone.").font(.footnote).foregroundStyle(Ink.muted).padding(.horizontal, Ink.side) }
            }
        }
        .task(id: [AnyHashable(target.request), model.catalogRevision]) { await search() }
        .task(id: target.request.season) { await loadEpisodes() }
    }

    private func block<Content: View>(_ title: LocalizedStringKey, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) { BlockTitle(title); content() }.padding(.horizontal, Ink.side)
    }

    private func list(_ sources: [PlaybackSource], detail: @escaping (PlaybackSource) -> Text? = { _ in nil }, label: @escaping (PlaybackSource) -> Text) -> some View {
        VStack(spacing: 0) {
            ForEach(sources) { one in
                let on = one.id == source?.id
                Button { chosen = one.id } label: {
                    HStack {
                        label(one).font(.headline).lineLimit(1)
                        Spacer()
                        if let detail = detail(one) { detail.font(.subheadline).foregroundStyle(Ink.muted) }
                        Image(systemName: on ? "largecircle.fill.circle" : "circle").font(.title3).foregroundStyle(on ? Theme.accent : Ink.muted)
                    }
                    .padding(.horizontal, 16).frame(minHeight: 56).contentShape(.rect)
                }
                .buttonStyle(PressStyle())
                .accessibilityAddTraits(on ? .isSelected : [])
                if one.id != sources.last?.id { Ink.line.frame(height: 1) }
            }
        }
        .foregroundStyle(.white)
        .background(Ink.card, in: RoundedRectangle(cornerRadius: Ink.corner))
        .overlay(RoundedRectangle(cornerRadius: Ink.corner).stroke(Ink.line))
    }

    private var episodePickers: some View {
        ChipRow {
            if !target.seasons.isEmpty {
                picker(seasonName(target.request.season ?? 1), target.seasons, seasonName) { season in
                    (target.request.season, target.request.episode, target.episodeTitle) = (season, 1, nil)
                }
            }
            if !episodes.isEmpty {
                picker(Text("Épisode \(target.request.episode ?? 1)"), episodes.map(\.number), { Text("Épisode \($0)") }) { number in
                    (target.request.episode, target.episodeTitle) = (number, episodes.first { $0.number == number }?.title)
                }
            }
        }
    }

    private func seasonName(_ season: Int) -> Text { season == 0 ? Text("Épisodes spéciaux") : Text("Saison \(season)") }

    private func picker(_ label: Text, _ values: [Int], _ name: @escaping (Int) -> Text, pick: @escaping (Int) -> Void) -> some View {
        Menu { ForEach(values, id: \.self) { value in Button { pick(value) } label: { name(value) } } } label: {
            HStack(spacing: 7) { label; Image(systemName: "chevron.down").font(.caption.bold()) }
                .font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                .padding(.horizontal, 14).frame(minHeight: 40)
                .background(Ink.card, in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Ink.line))
        }
    }

    @ViewBuilder
    private var keepButton: some View {
        let item = DownloadStore.shared.item(target, profile: model.downloadProfile)
        let kept = item?.state == .ready || item?.state == .loading
        Button { if kept { router.openDownloads() } else { Task { await keep() } } } label: {
            if starting { ProgressView().tint(.white) } else {
                switch item?.state {
                case .ready: Label("Voir les téléchargements", systemImage: "checkmark")
                case .loading: Text("\(Int((item?.ratio ?? 0) * 100)) % · Voir les téléchargements")
                case .failed: Label("Réessayer", systemImage: "arrow.down.to.line")
                case nil: Label("Télécharger sur l'iPhone", systemImage: "arrow.down.to.line")
                }
            }
        }
        .buttonStyle(WideButtonStyle())
        .disabled(starting || source == nil && !kept)
    }

    private var free: String? {
        let values = try? URL.applicationSupportDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return values?.volumeAvailableCapacityForImportantUsage.map { $0.formatted(.byteCount(style: .file).locale(model.language.locale)) }
    }

    private func loadEpisodes() async {
        let request = target.request
        guard request.isTv else { return }
        let season = request.season ?? 1
        episodes = []
        var list: [Episode]?
        if request.isAnimeMode {
            list = await model.anime.series(request.tmdbId).map { AnimeMode.episodes($0, season: season) }
        } else {
            list = try? await model.catalog.listedEpisodes(tvId: request.tmdbId, season: season)
        }
        if !Task.isCancelled { episodes = list ?? [] }
    }

    /// Mêmes sources que le lecteur, sans rien lire ; celles à extraire demandent une lecture.
    private func search() async {
        let request = target.request
        (found, chosen, searching, refused, offline) = ([], nil, true, false, false)
        let access = try? await model.catalog.access(type: request.type, id: request.tmdbId)
        guard access == .allowed else {
            if !Task.isCancelled { (searching, refused, offline) = (false, access != nil, access == nil) }
            return
        }
        var lookup = request
        let details = try? await model.catalog.details(type: request.type, id: request.tmdbId)
        runtime = details?.runtime
        if !request.isTv { lookup.imdbId = details?.imdbId }
        let prefer = PlaybackSettings.prefs(scope: PlaybackSettings.scope(model.accounts.account)).preferredVersion
        let order = FollowedSettings.SourceOrder(model.store.values[FollowedSettings.sourcesKey])
        let season = request.isTv ? request.season ?? 1 : nil, episode = request.isTv ? request.episode ?? 1 : nil
        let parts = model.sources.parts(lookup, vipKey: model.vip.activeKey) { [client = model.swiftflux] index in
            await client.resolve(tmdbId: request.tmdbId, season: season, episode: episode, index: index).map { (url: $0.url, quality: $0.quality) }
        }
        var arrived: [SourceRepository.Part] = []
        for await part in parts {
            guard !Task.isCancelled else { return }
            arrived.append(part)
            // Le choix déjà fait ne change pas quand d'autres sources arrivent.
            found = SourceSelector.playable(SourceRepository.joined(arrived), prefer: prefer, order: order)
        }
        if !Task.isCancelled { searching = false }
    }

    private func keep() async {
        guard let source else { return }
        starting = true
        let controller = PlayerController(target: target, model: model, onFinish: {})
        await DownloadStore.shared.keep(controller, source: source)
        controller.stop()
        starting = false
        // Page quittée entre-temps, ou titre refusé : on reste où on est.
        if case .download = router.path.last, DownloadStore.shared.item(target, profile: model.downloadProfile) != nil { router.openDownloads() }
    }
}
