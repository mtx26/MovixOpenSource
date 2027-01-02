import SwiftUI

/// TV en direct : listes par pays, genres, recherche et chaînes favorites. Mêmes règles que sur la télé.
struct LiveScreen: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if model.accounts.ageLimit == nil {
            StateView(icon: "lock", title: "Restriction d'âge inconnue",
                      detail: "Le serveur Movix ne répond pas : la restriction d'âge de ce profil ne peut pas être vérifiée, rien n'est affiché.",
                      action: "Réessayer") { Task { _ = await model.accounts.resolveAgeLimit() } }
        } else if model.accounts.ageLimit != 0 {
            StateView(icon: "lock", title: "Pas pour ce profil", detail: "La TV en direct n'a pas de restriction d'âge : elle est masquée pour les profils limités.")
        } else {
            LiveList(model)
        }
    }
}

private struct LiveList: View {
    @State private var guide: LiveGuide
    @Environment(AppModel.self) private var model

    /// Prête dès l'ouverture : une liste arrivée après coup garderait un petit titre.
    init(_ model: AppModel) { _guide = State(initialValue: LiveGuide(model)) }

    var body: some View {
        let shown = guide.shown, favorites = guide.favorites(in: shown), genres = guide.genres
        let apart = Set(favorites.map(\.id)), others = shown.filter { !apart.contains($0.id) }
        Page(title: "TV en direct", subtitle: Text("Regarde tes chaînes en direct.")) {
            // Au-delà de trois, les noms ne tiennent plus dans le sélecteur.
            if (2...3).contains(guide.tabs.count) {
                Picker("Chaînes", selection: Binding(get: { guide.catalog }, set: { if let next = $0 { guide.open(next) } })) {
                    ForEach(guide.tabs) { Text(verbatim: $0.label(model.language.locale)).tag(LiveCatalog?.some($0)) }
                }
                .pickerStyle(.segmented).padding(.horizontal, Ink.side)
            } else {
                ChipRow {
                    ForEach(guide.tabs) { tab in
                        Chip(label: Text(verbatim: tab.label(model.language.locale)), selected: tab == guide.catalog) { guide.open(tab) }
                    }
                }
            }
            if genres.count > 1 {
                ChipRow {
                    Chip(label: Text("Tout"), selected: guide.genre == nil) { guide.genre = nil }
                    ForEach(genres, id: \.self) { genre in
                        Chip(label: LiveGenre.label(genre), selected: guide.genre == genre) { guide.genre = genre }
                    }
                }
            }
            if guide.failed {
                StateView(icon: "wifi.slash", title: "Chaînes injoignables", action: "Réessayer") { guide.retry() }
            } else if guide.channels == nil {
                ProgressView().frame(maxWidth: .infinity).padding(40)
            } else if shown.isEmpty {
                StateView(icon: "tv", title: guide.emptyMessage)
            }
            if !favorites.isEmpty {
                BlockTitle("Favoris").padding(.horizontal, Ink.side)
                rows(favorites, in: shown)
                if !others.isEmpty { BlockTitle("Autres chaînes").padding(.horizontal, Ink.side) }
            }
            if !others.isEmpty { rows(others, in: shown) }
        }
        .searchable(text: $guide.query, placement: .navigationBarDrawer(displayMode: .always), prompt: Text("Rechercher une chaîne…"))
        .refreshable { guide.retry() }
        .task(id: "\(guide.attempt)|\(model.vip.activeKey != nil)") { await guide.loadCatalogs() }
        .task(id: guide.loadKey) { await guide.followChannels() }
    }

    private func rows(_ channels: [LiveChannel], in list: [LiveChannel]) -> some View {
        LazyVStack(spacing: 10) { ForEach(channels) { LiveRow(channel: $0, list: list) } }.padding(.horizontal, Ink.side)
    }
}

/// Ligne d'une chaîne : toucher la lance, l'étoile en fait un favori.
private struct LiveRow: View {
    let channel: LiveChannel
    let list: [LiveChannel]
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router

    var body: some View {
        let favorite = Library.isLiveFavorite(model.store.values, channel)
        HStack(spacing: 10) {
            Button { router.watch(LiveTarget(channels: list.filter(\.playable), channel: channel)) } label: {
                HStack(spacing: 14) {
                    Color(hex: 0x2A2A2A)
                        .frame(width: 84, height: 64)
                        .overlay { LiveLogo(channel: channel, small: true) }
                        .clipShape(RoundedRectangle(cornerRadius: 9))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(verbatim: channel.name).font(.subheadline.weight(.semibold)).lineLimit(2).multilineTextAlignment(.leading)
                        if channel.webOnly { Text("Seulement sur le site").font(.footnote).foregroundStyle(Ink.muted) } else if let event = channel.event { EventLine(event: event) } else if let genre = channel.genre { LiveGenre.label(genre).font(.footnote).foregroundStyle(Ink.muted).lineLimit(1) }
                    }
                    Spacer(minLength: 0)
                    if let event = channel.event, event.live || event.start != nil {
                        Text(event.live ? "En direct" : "Imminent").textCase(.uppercase).font(.caption2.weight(.bold))
                            .padding(.horizontal, 8).frame(minHeight: 22)
                            .background(event.live ? Theme.accent : Color(hex: 0x3F3F46), in: Capsule())
                    }
                }
                .opacity(channel.playable ? 1 : 0.45)
                .contentShape(.rect)
            }
            .disabled(!channel.playable)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("channel")
            if channel.event == nil, !channel.webOnly {
                Button { model.store.setAll(Library.toggleLiveFavorite(model.store.values, channel)) } label: {
                    Image(systemName: favorite ? "star.fill" : "star").font(.system(size: 15, weight: .medium))
                        .foregroundStyle(favorite ? Ink.star : .white)
                        .frame(width: 32, height: 32).background(.black.opacity(0.5), in: Circle()).frame(width: 44, height: 44).contentShape(.rect)
                }
                .accessibilityLabel(Text(favorite ? "Retirer des favoris" : "Favori"))
                .sensoryFeedback(.impact(weight: .light), trigger: favorite)
            }
        }
        .foregroundStyle(.white)
        .buttonStyle(PressStyle())
        .padding(8)
        .background(Ink.card, in: RoundedRectangle(cornerRadius: Ink.corner))
        .overlay(RoundedRectangle(cornerRadius: Ink.corner).stroke(Ink.line))
        .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: Ink.corner))
        .contextMenu { if channel.event == nil { LiveFavoriteButton(channel: channel) } }
    }
}

struct LiveFavoriteButton: View {
    let channel: LiveChannel
    @Environment(AppModel.self) private var model

    var body: some View {
        let favorite = Library.isLiveFavorite(model.store.values, channel)
        Button { model.store.setAll(Library.toggleLiveFavorite(model.store.values, channel)) } label: {
            Label(favorite ? "Retirer des favoris" : "Favori", systemImage: favorite ? "star.slash" : "star")
        }
    }
}

/// Logo d'une chaîne ; sans logo, ou s'il est introuvable, son nom.
struct LiveLogo: View {
    let channel: LiveChannel
    var small = false
    @State private var missing: URL?

    var body: some View {
        let logo = channel.logo.flatMap(URL.init(string:))
        if let logo, logo != missing {
            RemoteImage(url: logo, maxPixel: 400, placeholder: .clear, fit: true) { missing = logo }.padding(small ? 8 : 16)
        } else {
            VStack(spacing: 6) {
                if channel.event != nil { Image(systemName: LiveGenre.sportIcon(channel.catalog)).font(.title2).foregroundStyle(Ink.muted) }
                if !small { Text(verbatim: channel.name).font(.headline).multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.7) }
                if small, channel.event == nil { Image(systemName: "tv").font(.title2) }
            }
            .foregroundStyle(Ink.soft)
            .padding(10)
        }
    }
}

/// « En direct », ou l'heure du coup d'envoi, puis la compétition.
private struct EventLine: View {
    let event: LiveChannel.Event
    @Environment(\.locale) private var locale

    var body: some View {
        HStack(spacing: 6) {
            if event.live {
                if let score = event.score { Text(verbatim: score).foregroundStyle(Theme.accent) }
            } else if let start = event.start {
                Text(verbatim: start.formatted((Calendar.current.isDateInToday(start) ? Date.FormatStyle.dateTime : .dateTime.day().month())
                    .hour().minute().locale(locale)))
            }
            if let competition = event.competition { Text(verbatim: competition).foregroundStyle(Ink.muted) }
        }
        .font(.caption)
        .lineLimit(1)
    }
}
