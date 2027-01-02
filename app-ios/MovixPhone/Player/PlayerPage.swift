import SwiftUI

/// Sous la vidéo, iPhone debout : titre, réglages, puis la suite et les épisodes, ou le chat du salon.
struct PlayerPage: View {
    let deck: PlayerDeck
    let bottom: CGFloat
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router

    private var controller: PlayerController { deck.controller }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: controller.target.title).font(.title2.bold()).lineLimit(2)
                    if let detail = controller.target.detail(controller.libraryValues) {
                        Text(verbatim: detail).font(.subheadline).foregroundStyle(Ink.muted).lineLimit(1)
                    }
                }
                .padding(.horizontal, Ink.side)
                if controller.phase == .playing { chips }
            }
            .padding(.vertical, 14)
            if let party = model.party {
                Divider()
                PartyInvite(party: party).padding(.top, 12)
                PartyChat(party: party).padding(.bottom, max(bottom, 12))
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        if controller.next != nil, !controller.guided { upNext }
                        if controller.target.request.isTv, !controller.guided {
                            VStack(alignment: .leading, spacing: 12) {
                                BlockTitle("Épisodes")
                                EpisodeList(controller: controller)
                            }
                            .padding(.horizontal, Ink.side)
                        } else {
                            Button("Voir la fiche") {
                                router.open(MediaItem(id: controller.target.request.tmdbId, type: controller.target.request.type, title: controller.target.title,
                                                      posterPath: nil, backdropPath: controller.target.backdropPath, overview: "", rating: nil, year: nil))
                                router.minimized = true
                            }
                            .buttonStyle(WideButtonStyle(primary: false))
                            .padding(.horizontal, Ink.side)
                        }
                    }
                    .padding(.top, 6)
                    .padding(.bottom, bottom + 16)
                }
            }
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.black)
    }

    private var chips: some View {
        // La version lue et les pistes ne s'annoncent que par les menus.
        let revision = controller.menus.revision
        return ChipRow {
            if let party = model.party {
                Chip(label: Text(verbatim: "WatchParty · \(max(1, party.members.count))"), icon: "person.2.fill", selected: true) { deck.panel = .party }
            }
            Chip(label: Text("Sources"), icon: "server.rack") { deck.panel = .sources }
            Chip(label: controller.subtitles.version.label.map { Text(verbatim: $0) } ?? Text("Audio"), icon: "waveform") { deck.panel = .audio }
            Chip(label: Text("Sous-titres"), icon: "captions.bubble") { deck.panel = .subtitles }
            SpeedMenu(deck: deck) { MenuLabel(Text("Vitesse")) }
            Chip(label: Text("Paramètres"), icon: "gearshape") { deck.panel = .settings }
            KeepChip(controller: controller).id(revision)
            if model.party == nil, model.accounts.ageLimit == 0 {
                Chip(label: Text(verbatim: "WatchParty"), icon: "person.2") { deck.panel = .party }
            }
        }
        // Salon ouvert ou quitté : la rangée revient au début, où est sa puce.
        .id(model.party != nil)
    }

    private var upNext: some View {
        let episode = controller.nextEpisode
        return VStack(alignment: .leading, spacing: 12) {
            BlockTitle("À suivre")
            Button(action: controller.continueToNext) {
                Color.clear.aspectRatio(2.1, contentMode: .fit)
                    .overlay { RemoteImage(url: episode?.stillPath.flatMap(TmdbImage.still) ?? TmdbImage.backdrop(controller.target.backdropPath), maxPixel: 780, placeholder: Ink.waiting) }
                    .overlay { LinearGradient(colors: [.clear, .black.opacity(0.88)], startPoint: .center, endPoint: .bottom) }
                    .overlay(alignment: .bottom) {
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                if let episode, !episode.title.isEmpty { Text(verbatim: episode.title).font(.headline) }
                                if let next = controller.next {
                                    Text(verbatim: [controller.target.seasonNames[next.season] ?? String(localized: "S\(next.season) É\(next.episode)", bundle: L10n.bundle),
                                                    episode?.runtime.map(Format.duration(minutes:))].compactMap(\.self).joined(separator: " · ")).font(.footnote).foregroundStyle(Ink.soft)
                                }
                            }
                            .lineLimit(1)
                            Spacer()
                            Image(systemName: "forward.end.fill").frame(width: 44, height: 44).background(Theme.accent, in: Circle())
                        }
                        .padding(14)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: Ink.corner))
            }
            .buttonStyle(PressStyle())
        }
        .padding(.horizontal, Ink.side)
    }
}

/// Épisodes d'une saison, avec le choix de la saison : sous la vidéo et dans la feuille du lecteur couché.
struct EpisodeList: View {
    let controller: PlayerController
    var onPick: () -> Void = {}
    @State private var picked: Int?

    var body: some View {
        let request = controller.target.request
        let season = picked ?? request.season ?? 1
        let seasons = ([request.season ?? 1] + controller.target.seasons).reduce(into: [Int]()) { if !$0.contains($1) { $0.append($1) } }.sorted { ($0 == 0 ? .max : $0) < ($1 == 0 ? .max : $1) }
            .filter { controller.seasonEpisodes[$0]?.isEmpty == false }
        let watched = Library.watchedEpisodes(controller.libraryValues, request.tmdbId)
        let spoiler = AntiSpoiler.read(controller.libraryValues)
        VStack(alignment: .leading, spacing: 12) {
            if seasons.count > 1 {
                Menu {
                    Picker("Saison", selection: Binding(get: { season }, set: { picked = $0 })) { ForEach(seasons, id: \.self) { Text(verbatim: name($0)).tag($0) } }
                } label: { Label(name(season), systemImage: "chevron.up.chevron.down").font(.subheadline.weight(.semibold)).frame(minHeight: 44) }
            }
            LazyVStack(spacing: 12) {
                ForEach(controller.seasonEpisodes[season] ?? []) { raw in
                    let seen = watched.contains("S\(season)E\(raw.number)")
                    let episode = request.isAnimeMode ? raw : spoiler.masked(raw, watched: seen)
                    let current = season == request.season && raw.number == request.episode
                    Button {
                        controller.userActivity()
                        controller.playEpisode(season: season, episode: raw.number)
                        onPick()
                    } label: { row(episode, seen: seen, current: current) }
                        .buttonStyle(PressStyle())
                        .accessibilityAddTraits(current ? .isSelected : [])
                }
            }
        }
        .foregroundStyle(.white)
    }

    private func name(_ season: Int) -> String {
        controller.target.seasonNames[season]
            ?? (season == 0 ? String(localized: "Épisodes spéciaux", bundle: L10n.bundle) : String(localized: "Saison \(season)", bundle: L10n.bundle))
    }

    private func row(_ episode: Episode, seen: Bool, current: Bool) -> some View {
        HStack(spacing: 12) {
            RemoteImage(url: TmdbImage.still(episode.stillPath), maxPixel: 400, placeholder: Ink.waiting)
                .frame(width: 124, height: 70)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(current ? Theme.accent : Ink.line, lineWidth: current ? 2 : 1))
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: controller.target.request.isAnimeMode ? episode.title : PlayerMenuRules.episodeTitle(episode)).font(.subheadline.weight(.semibold)).lineLimit(2)
                HStack(spacing: 6) {
                    if let date = ReleaseCalendar.scheduled(episode.airDate) { Text(verbatim: date) } else if let runtime = episode.runtime { Text(verbatim: Format.duration(minutes: runtime)) }
                    if seen { Label("Vu", systemImage: "checkmark").labelStyle(TightLabel()) }
                }
                .font(.caption).foregroundStyle(Ink.muted)
            }
            Spacer(minLength: 0)
        }
        .contentShape(.rect)
    }
}
