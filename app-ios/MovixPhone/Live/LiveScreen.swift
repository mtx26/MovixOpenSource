import SwiftUI

/// TV en direct : listes par pays, genres, recherche et chaînes favorites. Mêmes règles que sur la télé.
struct LiveScreen: View {
    @Environment(AppModel.self) private var model
    @State private var opened: LiveGuide?

    var body: some View {
        if model.accounts.ageLimit == nil {
            StateView(icon: "lock", title: "Restriction d'âge inconnue",
                      detail: "Le serveur Movix ne répond pas : la restriction d'âge de ce profil ne peut pas être vérifiée, rien n'est affiché.",
                      action: "Réessayer") { Task { _ = await model.accounts.resolveAgeLimit() } }
        } else if model.accounts.ageLimit != 0 {
            StateView(icon: "lock", title: "Pas pour ce profil", detail: "La TV en direct n'a pas de restriction d'âge : elle est masquée pour les profils limités.")
        } else if let opened {
            LiveList(guide: opened)
        } else {
            Color.clear.onAppear { opened = LiveGuide(model) }
        }
    }
}

private struct LiveList: View {
    @Bindable var guide: LiveGuide
    @Environment(AppModel.self) private var model

    var body: some View {
        let shown = guide.shown, favorites = guide.favorites(in: shown), genres = guide.genres
        let apart = Set(favorites.map(\.id)), others = shown.filter { !apart.contains($0.id) }
        Page(title: "TV en direct") {
            ChipRow {
                ForEach(guide.tabs) { tab in
                    Chip(label: Text(verbatim: tab.label(model.language.locale)), selected: tab == guide.catalog) { guide.open(tab) }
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
            if guide.showsFavoriteHint {
                Label("Appui long sur une chaîne pour l'ajouter aux favoris.", systemImage: "star")
                    .font(.footnote).foregroundStyle(Ink.muted).padding(.horizontal, Ink.side)
            }
            if !favorites.isEmpty {
                BlockTitle("Favoris").padding(.horizontal, Ink.side)
                grid(favorites, in: shown)
                if !others.isEmpty { BlockTitle("Autres chaînes").padding(.horizontal, Ink.side) }
            }
            if !others.isEmpty { grid(others, in: shown) }
        }
        .searchable(text: $guide.query, prompt: Text("Rechercher une chaîne…"))
        .refreshable { guide.retry() }
        .task(id: "\(guide.attempt)|\(model.vip.activeKey != nil)") { await guide.loadCatalogs() }
        .task(id: guide.loadKey) { await guide.followChannels() }
    }

    private func grid(_ channels: [LiveChannel], in list: [LiveChannel]) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12, alignment: .top)], spacing: 16) {
            ForEach(channels) { LiveCard(channel: $0, list: list) }
        }
        .padding(.horizontal, Ink.side)
    }
}

/// Carte d'une chaîne ; appui long : favori.
private struct LiveCard: View {
    let channel: LiveChannel
    let list: [LiveChannel]
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router

    var body: some View {
        let favorite = Library.isLiveFavorite(model.store.values, channel)
        Button { router.watch(LiveTarget(channels: list.filter(\.playable), channel: channel)) } label: {
            VStack(alignment: .leading, spacing: 8) {
                Ink.card
                    .aspectRatio(16 / 9, contentMode: .fit)
                    .overlay { LiveLogo(channel: channel) }
                    .overlay(alignment: .topTrailing) { if favorite { Image(systemName: "star.fill").font(.footnote).foregroundStyle(Ink.star).padding(9) } }
                    .clipShape(RoundedRectangle(cornerRadius: Ink.corner))
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: channel.name).font(.subheadline.weight(.semibold)).lineLimit(channel.event == nil ? 1 : 2)
                    if let event = channel.event { EventLine(event: event) }
                }
            }
            .foregroundStyle(.white)
            .opacity(channel.playable ? 1 : 0.45)
            .contentShape(.rect)
        }
        .buttonStyle(PressStyle())
        .disabled(!channel.playable)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(favorite ? Text("\(channel.name), favori") : Text(verbatim: channel.name))
        .accessibilityIdentifier("channel")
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
    @State private var missing: URL?

    var body: some View {
        let logo = channel.logo.flatMap(URL.init(string:))
        if let logo, logo != missing {
            RemoteImage(url: logo, maxPixel: 400, placeholder: .clear, fit: true) { missing = logo }.padding(16)
        } else {
            VStack(spacing: 6) {
                if channel.event != nil { Image(systemName: LiveGenre.sportIcon(channel.catalog)).font(.title2).foregroundStyle(Ink.muted) }
                Text(verbatim: channel.name).font(.headline).multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.7)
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
                Text("En direct").foregroundStyle(Theme.accent)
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
