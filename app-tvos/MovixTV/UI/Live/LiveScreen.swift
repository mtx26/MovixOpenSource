import SwiftUI

/// TV en direct : une liste par pays (et par sport avec une clé VIP), genres, recherche et chaînes favorites.
struct LiveScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @Environment(\.rootFocus) private var rootFocus
    @State private var opened: LiveGuide?

    private let columns = Array(repeating: GridItem(.fixed(LiveCard.size.width), spacing: 44, alignment: .top), count: 5)

    var body: some View {
        if model.accounts.ageLimit == nil {
            MessageView(title: "Restriction d'âge inconnue",
                        message: "Le serveur Movix ne répond pas : la restriction d'âge de ce profil ne peut pas être vérifiée, rien n'est affiché.",
                        action: "Réessayer") { Task { _ = await model.accounts.resolveAgeLimit() } }
        } else if model.accounts.ageLimit != 0 {
            MessageView(title: "Pas pour ce profil", message: "La TV en direct n'a pas de restriction d'âge : elle est masquée pour les profils limités.",
                        action: "Retour") { router.show(.home) }
        } else if let opened {
            layout(opened)
        } else {
            Color.clear.onAppear { opened = LiveGuide(model) }
        }
    }

    private func layout(_ guide: LiveGuide) -> some View {
        @Bindable var guide = guide
        let all = guide.channels ?? [], genres = guide.genres, shown = guide.shown, favorites = guide.favorites(in: shown)
        let tabs = guide.tabs, catalog = guide.catalog
        let apart = Set(favorites.map(\.id)), others = shown.filter { !apart.contains($0.id) }
        return ScrollView(.vertical) {
            LazyVStack(alignment: .leading, spacing: 32) {
                HStack(alignment: .center) {
                    ScreenTitle(text: Text("TV en direct"))
                    Spacer()
                    if !all.isEmpty {
                        InputField(label: String(localized: "Rechercher une chaîne…", bundle: L10n.bundle), text: $guide.query)
                            .frame(width: 520, height: 92)
                    }
                }
                .focusSection()
                pills(tabs.map { entry in (AnyHashable(entry), Text(verbatim: entry.label(model.language.locale)), entry == catalog) }, main: true) { index in
                    guide.open(tabs[index])
                }
                .padding(.top, -16)
                if genres.count > 1 {
                    pills([(AnyHashable(""), Text("Tout"), guide.genre == nil)] + genres.map { (AnyHashable($0), LiveGenre.label($0), guide.genre == $0) }) { index in
                        guide.genre = index == 0 ? nil : genres[index - 1]
                    }
                    .padding(.top, -32)
                }
                if guide.failed {
                    LoadFailure("Chaînes injoignables", movix: true) { guide.retry() }
                        // Sans onglet, « Réessayer » est le seul élément de la page : il prend la sélection comme tel.
                        .transformEnvironment(\.openingTab) { if guide.catalogs.isEmpty { $0 = nil } }
                } else if guide.channels == nil {
                    Waiting()
                } else if shown.isEmpty {
                    Text(guide.emptyMessage)
                        .font(Theme.body(27))
                        .foregroundStyle(Theme.textSoft)
                }
                if guide.showsFavoriteHint {
                    Label("Appui long sur une chaîne pour l'ajouter aux favoris.", systemImage: "star")
                        .font(Theme.body(24))
                        .foregroundStyle(Theme.textMuted)
                }
                if !favorites.isEmpty {
                    title("Favoris", favorites.count)
                    grid(favorites, in: shown)
                    if !others.isEmpty { title("Autres chaînes", others.count) }
                }
                if !others.isEmpty { grid(others, in: shown) }
            }
            .padding(.leading, Theme.Layout.contentLeading)
            .padding(.trailing, Theme.Layout.pageTrailing)
            .padding(.top, 72)
            .padding(.bottom, 120)
        }
        .scrollClipDisabled()
        .claimRootFocus(on: guide.catalogs.isEmpty && !guide.failed)
        .retriesOnTab(rootFocus, failed: guide.failed && !guide.catalogs.isEmpty, loaded: guide.channels != nil)
        .task(id: "\(guide.attempt)|\(model.vip.activeKey != nil)") { await guide.loadCatalogs() }
        .task(id: guide.loadKey) { await guide.followChannels() }
    }

    private func title(_ name: LocalizedStringKey, _ count: Int) -> some View {
        RowTitle(text: Text(name) + Text(verbatim: "  \(count)").foregroundStyle(Theme.textMuted)).padding(.leading, -Theme.Layout.contentLeading)
    }

    private func grid(_ channels: [LiveChannel], in list: [LiveChannel]) -> some View {
        LazyVGrid(columns: columns, alignment: .leading, spacing: 44) {
            ForEach(channels) { channel in LiveCardButton(channel: channel, list: list) }
        }
        .focusSection()
    }

    private func pills(_ entries: [(id: AnyHashable, label: Text, selected: Bool)], main: Bool = false, choose: @escaping (Int) -> Void) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: Theme.Layout.choiceSpacing) {
                ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                    Button { choose(index) } label: { entry.label }
                        .buttonStyle(PillButtonStyle(selected: entry.selected, compact: true))
                        .tabRootFocus(main && entry.selected, in: rootFocus)
                }
            }
            .padding(.vertical, 12)
        }
        .scrollClipDisabled()
        .focusSection()
    }
}

/// Carte d'une chaîne ; appui long : favori.
private struct LiveCardButton: View {
    let channel: LiveChannel
    let list: [LiveChannel]
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router

    var body: some View {
        let favorite = Library.isLiveFavorite(model.store.values, channel)
        Button {
            guard channel.playable else { return }
            router.overlay = .live(LiveTarget(channels: list.filter(\.playable), channel: channel))
        } label: {
            LiveCard(channel: channel, favorite: favorite)
        }
        .buttonStyle(CardButtonStyle())
        .contextMenu {
            if channel.event == nil, !channel.webOnly {
                Button {
                    model.store.setAll(Library.toggleLiveFavorite(model.store.values, channel))
                } label: {
                    Label(favorite ? "Retirer des favoris" : "Favori", systemImage: favorite ? "star.slash" : "star")
                }
            }
        }
    }
}

struct LiveCard: View {
    static let size = CGSize(width: 296, height: 166)

    let channel: LiveChannel
    var favorite = false
    @Environment(\.cardState) private var state

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ZStack {
                Theme.surface
                LiveLogo(channel: channel, size: 34, inset: 26)
            }
            .frame(width: Self.size.width, height: Self.size.height)
            .overlay(alignment: .topTrailing) {
                if favorite {
                    Image(systemName: "star.fill").font(.system(size: 26)).foregroundStyle(Theme.star).padding(12)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: Theme.Layout.cornerRadius))
            .opacity(channel.playable ? 1 : 0.45)
            .cardFocusEffect(state)
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: channel.name)
                    .font(Theme.body(24, weight: .semibold))
                    .foregroundStyle(state.focused ? Theme.text : Theme.textMuted)
                    .lineLimit(channel.event == nil ? 1 : 2)
                if let event = channel.event { EventLine(event: event) }
                if channel.webOnly { Text("Seulement sur le site").font(Theme.body(20)).foregroundStyle(Theme.textMuted) }
            }
            .frame(width: Self.size.width, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(favorite ? Text("\(channel.name), favori") : Text(verbatim: channel.name))
        .accessibilityValue(channel.webOnly ? Text("Seulement sur le site") : Text(verbatim: ""))
    }
}

/// Logo d'une chaîne ; sans logo, ou s'il est introuvable, son nom.
struct LiveLogo: View {
    let channel: LiveChannel
    /// Corps du nom.
    let size: CGFloat
    let inset: CGFloat
    /// Logo introuvable.
    @State private var missing: URL?

    var body: some View {
        let logo = channel.logo.flatMap(URL.init(string:))
        if let logo, logo != missing {
            RemoteImage(url: logo, maxPixel: 400, placeholder: .clear, fit: true) { missing = logo }.padding(inset)
        } else if channel.event != nil {
            VStack(spacing: 10) {
                Image(systemName: LiveGenre.sportIcon(channel.catalog)).font(.system(size: size * 1.4)).foregroundStyle(Theme.textMuted)
                name.lineLimit(2)
            }
            .padding(inset * 0.4)
        } else {
            name.lineLimit(3).padding(inset * 0.6)
        }
    }

    private var name: some View {
        Text(verbatim: channel.name)
            .font(Theme.display(size))
            .foregroundStyle(Theme.text.opacity(0.85))
            .multilineTextAlignment(.center)
            .minimumScaleFactor(0.6)
    }
}

/// « En direct », ou l'heure du coup d'envoi, puis la compétition.
private struct EventLine: View {
    let event: LiveChannel.Event
    @Environment(\.locale) private var locale

    var body: some View {
        HStack(spacing: 10) {
            if event.live {
                Text("En direct").foregroundStyle(Theme.accent)
                if let score = event.score { Text(verbatim: score).foregroundStyle(Theme.accent) }
            } else if let start = event.start {
                Text(verbatim: start.formatted((Calendar.current.isDateInToday(start) ? Date.FormatStyle.dateTime : .dateTime.day().month())
                    .hour().minute().locale(locale)))
                    .foregroundStyle(Theme.text)
            }
            if let competition = event.competition { Text(verbatim: competition).foregroundStyle(Theme.textMuted) }
        }
        .font(Theme.body(20))
        .lineLimit(1)
    }
}
