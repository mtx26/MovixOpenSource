import SwiftUI

enum SettingsPage: Hashable, CaseIterable {
    case playback, sources, skips, subtitles, appearance, home, performance, spoiler, kids, vip, referral, privacy, sessions, links, data, language, tmdb, about

    var title: String {
        switch self {
        case .playback: String(localized: "Lecture", bundle: L10n.bundle)
        case .sources: String(localized: "Ordre des sources", bundle: L10n.bundle)
        case .skips: String(localized: "Passer les séquences", bundle: L10n.bundle)
        case .subtitles: String(localized: "Sous-titres", bundle: L10n.bundle)
        case .appearance: String(localized: "Apparence", bundle: L10n.bundle)
        case .home: String(localized: "Accueil", bundle: L10n.bundle)
        case .performance: String(localized: "Performance", bundle: L10n.bundle)
        case .spoiler: String(localized: "Anti-spoil", bundle: L10n.bundle)
        case .kids: String(localized: "Mode enfant", bundle: L10n.bundle)
        case .vip: String(localized: "Clé VIP", bundle: L10n.bundle)
        case .referral: String(localized: "Parrainage", bundle: L10n.bundle)
        case .privacy: String(localized: "Confidentialité", bundle: L10n.bundle)
        case .sessions: String(localized: "Sessions actives", bundle: L10n.bundle)
        case .links: String(localized: "Comptes liés", bundle: L10n.bundle)
        case .data: String(localized: "Données", bundle: L10n.bundle)
        case .language: String(localized: "Langue", bundle: L10n.bundle)
        case .tmdb: String(localized: "Clé TMDB", bundle: L10n.bundle)
        case .about: String(localized: "À propos", bundle: L10n.bundle)
        }
    }

    var icon: String {
        switch self {
        case .playback: "play.rectangle"
        case .sources: "server.rack"
        case .skips: "forward.end"
        case .subtitles: "captions.bubble"
        case .appearance: "paintpalette"
        case .home: "rectangle.grid.1x2"
        case .performance: "gauge.with.dots.needle.50percent"
        case .spoiler: "eye.slash"
        case .kids: "figure.and.child.holdinghands"
        case .vip: "crown"
        case .referral: "gift"
        case .privacy: "lock"
        case .sessions: "iphone"
        case .links: "link"
        case .data: "externaldrive"
        case .language: "globe"
        case .tmdb: "key"
        case .about: "info.circle"
        }
    }

    /// Réglages de la page, pour la recherche.
    private var contents: [String] {
        switch self {
        case .playback: [String(localized: "Enchaîner l'épisode suivant", bundle: L10n.bundle), String(localized: "Langue audio", bundle: L10n.bundle),
                         String(localized: "Version préférée", bundle: L10n.bundle), String(localized: "Source au lancement", bundle: L10n.bundle),
                         String(localized: "Qualité maximale", bundle: L10n.bundle), String(localized: "Liste d'épisodes", bundle: L10n.bundle),
                         String(localized: "Retenir mes derniers choix", bundle: L10n.bundle)]
        case .subtitles: [String(localized: "Taille", bundle: L10n.bundle), String(localized: "Police", bundle: L10n.bundle),
                          String(localized: "Position", bundle: L10n.bundle), String(localized: "Contour", bundle: L10n.bundle)]
        case .appearance: [String(localized: "Masquer la section commentaires", bundle: L10n.bundle)]
        case .performance: [String(localized: "Qualité des images", bundle: L10n.bundle), String(localized: "Carrousels automatiques", bundle: L10n.bundle),
                            String(localized: "Masquer le bandeau d'accueil", bundle: L10n.bundle)]
        case .kids: [String(localized: "Restriction d'âge", bundle: L10n.bundle), String(localized: "Code parental", bundle: L10n.bundle)]
        case .privacy: [String(localized: "Collecte de données analytiques", bundle: L10n.bundle), String(localized: "Désactiver l'historique de visionnage", bundle: L10n.bundle),
                        String(localized: "Faire revenir les séries terminées", bundle: L10n.bundle), String(localized: "Désactiver la boîte de réception", bundle: L10n.bundle),
                        String(localized: "Recommandations personnalisées", bundle: L10n.bundle)]
        case .data: [String(localized: "Mon identifiant", bundle: L10n.bundle), String(localized: "Exporter mes données", bundle: L10n.bundle),
                     String(localized: "Réinitialiser tous les réglages", bundle: L10n.bundle)]
        case .skips: [String(localized: "Intro", bundle: L10n.bundle), String(localized: "Générique de fin", bundle: L10n.bundle)]
        case .sources, .home, .spoiler, .vip, .referral, .sessions, .links, .language, .tmdb, .about: []
        }
    }

    /// Ce que la recherche a trouvé dans la page ; `nil` : rien, vide : son titre.
    func match(_ query: String) -> String? {
        if title.localizedStandardContains(query) { return "" }
        return contents.first { $0.localizedStandardContains(query) }
    }
}

/// Liste des réglages ; ceux qui n'existent que sur le site s'ouvrent dans Safari.
struct SettingsScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @Environment(\.openURL) private var openURL
    @State private var query = ""

    private static let sitePages: [(title: LocalizedStringKey, icon: String, path: String)] = [
        ("Tous les réglages du site", "slider.horizontal.3", "/settings"),
        ("Relier une télé", "tv", "/tv"),
        ("Devenir VIP", "crown", "/vip"),
        ("Extension et autres applis", "puzzlepiece.extension", "/app"),
        ("Conditions d'utilisation", "doc.text", "/terms-of-service"),
    ]

    var body: some View {
        let wanted = query.trimmingCharacters(in: .whitespaces)
        let found = SettingsPage.allCases.compactMap { page in
            // « Ordre des sources » s'ouvre depuis « Lecture ».
            wanted.isEmpty ? (page == .sources ? nil : (page, "")) : page.match(wanted).map { (page, $0) }
        }
        List {
            SwiftUI.Section {
                ForEach(found, id: \.0) { page, detail in
                    Button { router.push(.settings(page)) } label: { row(Text(verbatim: page.title), detail, page.icon, "chevron.right") }
                }
            }
            if wanted.isEmpty, let host = model.accounts.siteHost {
                SwiftUI.Section("Sur le site") {
                    ForEach(Self.sitePages, id: \.path) { page in
                        Button { if let url = URL(string: "https://\(host)\(page.path)") { openURL(url) } } label: { row(Text(page.title), "", page.icon, "arrow.up.right") }
                            .accessibilityHint(Text("Ouvre Safari"))
                    }
                }
            }
        }
        .overlay { if found.isEmpty { StateView(icon: "magnifyingglass", title: "Aucun paramètre ne correspond à ta recherche.") } }
        .settingsStyle(Text("Paramètres"))
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: Text("Rechercher dans les paramètres"))
    }

    private func row(_ title: Text, _ detail: String, _ icon: String, _ end: String) -> some View {
        HStack {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    title.foregroundStyle(.white)
                    if !detail.isEmpty { Text(verbatim: detail).font(.footnote).foregroundStyle(Ink.muted) }
                }
            } icon: { Image(systemName: icon).foregroundStyle(.white) }
            Spacer()
            Image(systemName: end).font(.footnote.weight(.semibold)).foregroundStyle(Ink.muted)
        }
        .frame(minHeight: 32)
        .contentShape(.rect)
    }
}

struct SettingsDestination: View {
    let page: SettingsPage

    var body: some View {
        Group {
            switch page {
            case .playback: PlaybackForm()
            case .sources: SourceOrderForm()
            case .skips: SkipForm()
            case .subtitles: SubtitleForm()
            case .appearance: AppearanceForm()
            case .home: HomeRowsForm()
            case .performance: PerformanceForm()
            case .spoiler: SpoilerForm()
            case .kids: KidsForm()
            case .vip: VipForm()
            case .referral: ReferralForm()
            case .privacy: PrivacyForm()
            case .sessions: SessionsForm()
            case .links: LinksForm()
            case .data: DataForm()
            case .language: LanguageForm()
            case .tmdb: TmdbForm()
            case .about: AboutForm()
            }
        }
        .settingsStyle(Text(verbatim: page.title))
    }
}

private extension View {
    func settingsStyle(_ title: Text) -> some View {
        scrollContentBackground(.hidden)
            .background(Ink.background)
            .contentMargins(.top, 8, for: .scrollContent)
            .contentMargins(.bottom, 24, for: .scrollContent)
            .navigationTitle(title)
            .toolbarTitleDisplayMode(.large)
            .tint(Theme.accent)
    }
}

// MARK: Lecture

private struct PlaybackForm: View {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @State private var choices = ProfileChoices()
    @State private var autoplay = PlaybackSettings.autoplayNext()
    @State private var prefs = PlaybackPrefs()
    @State private var maxQuality = PlaybackSettings.maxQuality()
    @State private var resetting = false

    private var scope: String? { PlaybackSettings.scope(model.accounts.account) }

    var body: some View {
        Form {
            SwiftUI.Section {
                Toggle("Enchaîner l'épisode suivant", isOn: Binding(get: { autoplay }, set: {
                    autoplay = $0
                    PlaybackSettings.setAutoplayNext($0)
                    model.settings.save(FollowedSettings(autoplay: $0))
                }))
                nextEpisode
            } footer: { Text("Ces choix suivent ton profil, comme sur le site et sur les télés.") }
            SwiftUI.Section {
                Picker("Langue audio", selection: bind(\.audio) { $0.with(audio: $1) }) { languages(including: prefs.audio) }
                Picker("Version préférée", selection: bind(\.preferredVersion) { $0.with(version: $1) }) {
                    ForEach([Lang.vf, .vostfr, .vo], id: \.self) { Text(verbatim: $0.rawValue).tag($0) }
                }
                Picker("Source au lancement", selection: bind(\.quality) { $0.with(quality: $1) }) {
                    Text("Auto").tag(prefs.with(quality: .auto).quality)
                    Text("Meilleure qualité").tag(prefs.with(quality: .best).quality)
                    Text("Plus basse qualité").tag(prefs.with(quality: .lowest).quality)
                }
                Picker("Qualité maximale", selection: Binding(get: { maxQuality }, set: { maxQuality = $0; PlaybackSettings.setMaxQuality($0) })) {
                    ForEach(PlaybackSettings.maxQualities, id: \.self) { $0 == 0 ? Text("Sans limite").tag($0) : Text(verbatim: "\($0)p").tag($0) }
                }
                Button { router.push(.settings(.sources)) } label: {
                    HStack {
                        Text("Ordre des sources").foregroundStyle(.white)
                        Spacer()
                        Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Ink.muted)
                    }
                    .contentShape(.rect)
                }
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Ta version préférée d'abord. Auto prend ensuite la plus haute qualité jusqu'à 1080p ; la 4K ne se lance seule que s'il n'y a rien d'autre.")
                    Text("« Qualité maximale » vaut pour cet iPhone. Les autres choix suivent le profil.")
                }
            }
            episodeList
            SwiftUI.Section {
                subtitles(.vo, "En VO")
                subtitles(.vostfr, "En VOSTFR")
                subtitles(.vf, "En VF")
            } header: { Text("Sous-titres") } footer: { Text("Auto ouvre le français pour une VOSTFR ou une VO.") }
            Toggle("Retenir mes derniers choix", isOn: Binding(get: { prefs.remember }, set: { var next = prefs; next.remember = $0; save(next) }))
            Button("Rétablir les préférences par défaut") { resetting = true }
        }
        .alert("Rétablir les préférences de lecture ?", isPresented: $resetting) {
            Button("Annuler", role: .cancel) {}
            Button("Rétablir", role: .destructive) { save(PlaybackPrefs()) }
        }
        .onChange(of: scope, initial: true) { prefs = PlaybackSettings.prefs(scope: scope) }
        .task(id: model.accounts.account?.profileId) { await choices.load(model) }
    }

    /// Découpage de départ de toutes les séries ; la fiche d'une série peut en choisir un autre.
    private var episodeList: some View {
        let known = (choices.values ?? model.store.values)[EpisodeLists.key]
        let source = known == "tvmaze_all" || known == "tmdb" ? known! : "tvmaze"
        return SwiftUI.Section {
            Picker("Liste d'épisodes", selection: Binding(get: { source }, set: { value in Task { await choices.save([EpisodeLists.key: value], model) } })) {
                Text("TVmaze avec filtre").tag("tvmaze")
                Text("TVmaze sans filtre").tag("tvmaze_all")
                Text(verbatim: "TMDB").tag("tmdb")
            }
            .disabled(choices.busy || choices.values == nil)
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                Text("TVmaze suit souvent le découpage des plateformes (21 chapitres au lieu de 10 épisodes). Chaque série peut aussi être changée depuis sa fiche.")
                if source == "tvmaze_all" { Text("Sans filtre, certains épisodes peuvent ne pas se lancer.") }
                if let problem = choices.problem { Text(problem).foregroundStyle(Theme.error) }
            }
        }
    }

    /// Quand proposer l'épisode suivant, et quand le lancer : le réglage du site.
    @ViewBuilder
    private var nextEpisode: some View {
        let next = NextContent(model.store.values[NextContent.key])
        Picker("Le proposer", selection: Binding(get: { next.onCredits }, set: { change(["trigger": $0 ? "segment" : "threshold"]) })) {
            Text("Au générique").tag(true)
            Text("Avant la fin").tag(false)
        }
        let moment: LocalizedStringKey = next.onCredits ? "Sans générique connu" : "Moment"
        // `nil` : un pourcentage, qui se choisit sur le site seulement.
        Picker(moment, selection: Binding(get: { next.byPercentage ? nil : next.timeBeforeEnd }, set: {
            if let seconds = $0 { change(["thresholdMode": "timeBeforeEnd", "timeBeforeEnd": seconds]) }
        })) {
            if next.byPercentage { Text("À \(next.percentage) % de la vidéo").tag(Int?.none) }
            ForEach(Self.choices([25, 30, 60, 120, 300], current: next.byPercentage ? nil : next.timeBeforeEnd), id: \.self) { seconds in
                Text("\(Self.span(seconds)) avant la fin").tag(Optional(seconds))
            }
        }
        if autoplay {
            Picker("Le lancer après", selection: Binding(get: { next.autoplaySeconds }, set: { change(["autoplaySeconds": $0]) })) {
                ForEach(Self.choices([0, 5, 10, 15, 20, 30], current: next.autoplaySeconds), id: \.self) { seconds in
                    (seconds == 0 ? Text("Jamais") : Text(verbatim: Self.span(seconds))).tag(seconds)
                }
            }
        }
    }

    private func change(_ fields: [String: Any]) {
        model.store.set(NextContent.key, NextContent.changing(model.store.values[NextContent.key], fields))
    }

    /// Valeur réglée sur le site et absente de la liste : ajoutée à sa place.
    private static func choices(_ list: [Int], current: Int?) -> [Int] {
        Set(list + [current].compactMap(\.self)).sorted()
    }

    /// « 25 s », « 2 min ».
    private static func span(_ seconds: Int) -> String { seconds % 60 == 0 ? "\(seconds / 60) min" : "\(seconds) s" }

    private func save(_ next: PlaybackPrefs) {
        prefs = next
        model.settings.save(next)
    }

    private func bind<Value>(_ value: KeyPath<PlaybackPrefs, Value>, _ change: @escaping (PlaybackPrefs, Value) -> PlaybackPrefs) -> Binding<Value> {
        Binding(get: { prefs[keyPath: value] }, set: { save(change(prefs, $0)) })
    }

    private func languages(including current: String?) -> some View {
        ForEach(PlaybackPrefs.languages(including: current), id: \.self) { Text(verbatim: PlaybackPrefs.languageName($0)).tag($0) }
    }

    private func subtitles(_ version: Lang, _ label: LocalizedStringKey) -> some View {
        let current = prefs.subtitles(for: version)
        return Picker(label, selection: Binding(get: { current }, set: { save(prefs.withSubtitles(version, $0)) })) {
            Text("Auto").tag(String?.none)
            Text("Désactivés").tag(Optional(PlaybackPrefs.off))
            ForEach(PlaybackPrefs.languages(including: current), id: \.self) { Text(verbatim: PlaybackPrefs.languageName($0)).tag(Optional($0)) }
        }
    }
}

// MARK: Sous-titres

private struct SubtitleForm: View {
    @Environment(AppModel.self) private var model
    @AppStorage(SubtitleStyle.key) private var stored: String?

    private var style: SubtitleStyle { SubtitleStyle.decode(stored) }

    var body: some View {
        Form {
            ZStack(alignment: style.high ? .top : .bottom) {
                LinearGradient(colors: [Color(hex: 0x3A4A5C), Color(hex: 0x1C232B), Color(hex: 0x2B2118)], startPoint: .top, endPoint: .bottom)
                SubtitleLine(text: String(localized: "On se retrouve demain à l'aube.\nEt cette fois, ne sois pas en retard.", bundle: L10n.bundle), style: style, baseSize: 15)
                    .padding(.horizontal, 12).padding(style.high ? .top : .bottom, style.raised ? 54 : 14)
            }
            .frame(height: 190)
            .listRowInsets(EdgeInsets())
            .animation(.easeOut(duration: 0.15), value: style)
            SwiftUI.Section("Styles tout faits") {
                ForEach(SubtitleStyle.presets.indices, id: \.self) { index in
                    let preset = SubtitleStyle.presets[index]
                    let chosen = (style.color, style.background, style.edge) == (preset.color, preset.background, preset.edge)
                    Button { save(style.wearing(preset)) } label: {
                        LabeledContent { if chosen { Image(systemName: "checkmark").foregroundStyle(Theme.accent) } } label: { Text(preset.name).foregroundStyle(.white) }
                    }
                    .accessibilityAddTraits(chosen ? .isSelected : [])
                }
            }
            picker("Taille", \.size, SubtitleStyle.sizes) { Text(verbatim: SubtitleStyle.percent($0)) }
            picker("Couleur", \.color, SubtitleStyle.colors + SubtitleStyle.siteColors.map(\.hex)) { color in
                Text(SubtitleStyle.siteColors.first { $0.hex == color }?.name ?? SubtitleStyle.colorName(color))
            }
            ColorPicker("Autre couleur", selection: customColor, supportsOpacity: false)
            picker("Police", \.font, SubtitleStyle.fonts) { Text(SubtitleStyle.fontName($0)) }
            // Les polices de lisibilité ne sont dans l'appli qu'en gras.
            if SubtitleStyle.embeddedFontName(style.font) == nil {
                picker("Épaisseur du texte", \.boldness, [400, 700, 900]) { $0 < 550 ? Text("Texte normal") : $0 < 800 ? Text("Gras") : Text("Très gras") }
            }
            picker("Fond", \.background, SubtitleStyle.backgrounds) { $0 == 0 ? Text("Aucun") : Text(verbatim: SubtitleStyle.percent($0)) }
            picker("Position", \.position, SubtitleStyle.positions + ["high"]) { $0 == "high" ? Text("Très haut") : $0 == "raised" ? Text("Plus haut") : Text("En bas") }
            picker("Contour du texte", \.edge, ["none", "shadow", "outline"]) { $0 == "outline" ? Text("Contour") : $0 == "shadow" ? Text("Ombre") : Text("Aucun") }
            if style.edge != "none" {
                picker(style.edge == "shadow" ? "Épaisseur de l'ombre" : "Épaisseur du contour", \.edgeSize, [1, 2, 4]) { $0 < 2 ? Text("Fin") : $0 < 3 ? Text("Moyen") : Text("Épais") }
            }
            Button("Rétablir le style par défaut") { save(.original) }
        }
    }

    private var customColor: Binding<Color> {
        Binding(get: { Color(hex: style.colorHex) }, set: { var next = style; next.color = SubtitleStyle.hex(of: $0); save(next) })
    }

    private func bind<Value>(_ path: WritableKeyPath<SubtitleStyle, Value>) -> Binding<Value> {
        Binding(get: { style[keyPath: path] }, set: { var next = style; next[keyPath: path] = $0; save(next) })
    }

    /// Valeur choisie sur le site et absente de la liste : ajoutée au bout.
    private func picker<Value: Hashable>(_ title: LocalizedStringKey, _ path: WritableKeyPath<SubtitleStyle, Value>, _ values: [Value], label: @escaping (Value) -> Text) -> some View {
        let current = style[keyPath: path]
        return Picker(title, selection: bind(path)) { ForEach(values.contains(current) ? values : values + [current], id: \.self) { label($0).tag($0) } }
    }

    private func save(_ next: SubtitleStyle) {
        stored = SubtitleStyle.encode(next)
        model.settings.save(FollowedSettings(subtitles: next))
    }
}

extension SubtitleStyle {
    /// Couleurs et styles du site (`SubtitleStyleControls.tsx`, `SUBTITLE_STYLE_PRESETS`).
    static let siteColors: [(hex: String, name: LocalizedStringKey)] = [
        ("#3b82f6", "Bleu"), ("#ef4444", "Rouge"), ("#d946ef", "Magenta"), ("#000000", "Noir"),
    ]

    typealias Preset = (name: LocalizedStringKey, color: String, background: Int, edge: String)
    static let presets: [Preset] = [
        ("Classique", "white", 40, "none"), ("Contour", "white", 0, "outline"), ("Ombre", "white", 0, "shadow"), ("Jaune", "#fcd34d", 0, "outline"),
    ]

    /// Taille, police et position restent celles de la personne.
    func wearing(_ preset: Preset) -> SubtitleStyle {
        var next = self
        (next.color, next.background, next.edge) = (preset.color, preset.background, preset.edge)
        return next
    }

    var boldness: Int { get { weight ?? 700 } set { weight = newValue } }
    var edgeSize: Int { get { edgeWidth ?? 2 } set { edgeWidth = newValue } }

    /// Style d'origine écrit en entier : un `nil` laisserait les choix du compte en place.
    static var original: SubtitleStyle {
        var style = SubtitleStyle()
        (style.edge, style.boldness, style.edgeSize) = ("none", 700, 2)
        return style
    }

    /// Une couleur large (P3) est ramenée dans les limites de « #rrggbb ».
    static func hex(of color: Color) -> String {
        var (red, green, blue): (CGFloat, CGFloat, CGFloat) = (0, 0, 0)
        UIColor(color).getRed(&red, green: &green, blue: &blue, alpha: nil)
        return "#" + [red, green, blue].map { String(format: "%02x", Int((min(max($0, 0), 1) * 255).rounded())) }.joined()
    }
}

// MARK: Apparence, accueil, anti-spoil, langue

private struct AppearanceForm: View {
    @Environment(AppModel.self) private var model
    @State private var choices = ProfileChoices()

    var body: some View {
        Form {
            if let values = choices.values {
                SwiftUI.Section {
                    Toggle("Masquer la section commentaires", isOn: Binding(get: { values[MovixComment.hiddenKey] == "true" }, set: { hidden in
                        Task { await choices.save([MovixComment.hiddenKey: "\(hidden)"], model) }
                    }))
                } footer: { ChoicesFooter(choices: choices) }
            } else {
                ChoicesWaiting(choices: choices) { await choices.load(model) }
            }
        }
        .disabled(choices.busy)
        .task(id: model.accounts.account?.profileId) { await choices.load(model) }
    }
}

/// Toucher affiche ou cache une rangée, la poignée change sa place.
private struct HomeRowsForm: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let registry = model.registry
        let order = registry.homeOrder(model.homeRows)
        // Une rangée de Noël reste cochée le reste de l'année.
        let visible = Set(registry.homeRows(model.homeRows, month: nil).map(\.id))
        let titles = Dictionary(registry.homeChoices.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        List {
            SwiftUI.Section {
                ForEach(order, id: \.self) { id in
                    let shown = visible.contains(id)
                    Button {
                        let next = visible.symmetricDifference([id])
                        // Un accueil vide n'existe pas : la dernière rangée reste.
                        if !next.isEmpty { save(order, next) }
                    } label: {
                        HStack {
                            Image(systemName: shown ? "checkmark.circle.fill" : "circle").foregroundStyle(shown ? Theme.accent : Ink.muted)
                            (titles[id] ?? Text(verbatim: id)).foregroundStyle(shown ? .white : Ink.muted)
                        }
                    }
                    .accessibilityAddTraits(shown ? .isSelected : [])
                }
                .onMove { from, to in
                    var next = order
                    next.move(fromOffsets: from, toOffset: to)
                    save(next, visible)
                }
            } footer: { Text("Touche une rangée pour l'afficher ou la cacher, glisse la poignée pour la déplacer.") }
            Button("Rétablir l'ordre par défaut") { model.setHomeRows(nil) }
        }
        .environment(\.editMode, .constant(.active))
    }

    private func save(_ order: [String], _ visible: Set<String>) { model.setHomeRows(RowRegistry.customRows(order: order, visible: visible)) }
}

private struct SpoilerForm: View {
    @Environment(AppModel.self) private var model

    private static let parts: [(path: WritableKeyPath<AntiSpoiler, Bool>, label: LocalizedStringKey)] = [
        (\.episodeNames, "Noms des épisodes"), (\.episodeImages, "Images des épisodes"), (\.episodeOverviews, "Résumés des épisodes"),
        (\.nextEpisodeInfo, "Infos prochain épisode"),
    ]

    var body: some View {
        let current = AntiSpoiler.read(model.store.values)
        Form {
            SwiftUI.Section {
                Toggle("Anti-spoil", isOn: Binding(get: { current.enabled }, set: { if $0 != current.enabled { save(current.toggled()) } }))
            } footer: { Text("Masque les épisodes pas encore vus. Réglage suivi sur le site.") }
            if current.enabled {
                SwiftUI.Section("Ce qui est masqué") {
                    ForEach(Array(Self.parts.enumerated()), id: \.offset) { _, part in
                        Toggle(part.label, isOn: Binding(get: { current[keyPath: part.path] }, set: { var next = current; next[keyPath: part.path] = $0; save(next) }))
                    }
                }
            }
        }
    }

    private func save(_ value: AntiSpoiler) { model.store.set(AntiSpoiler.key, value.encoded) }
}

private struct LanguageForm: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Form {
            SwiftUI.Section {
                Picker("Langue", selection: Binding(get: { model.language }, set: { model.setLanguage($0) })) {
                    Text("Langue de l'iPhone").tag(AppLanguage.system)
                    Text(verbatim: "Français").tag(AppLanguage.fr)
                    Text(verbatim: "English").tag(AppLanguage.en)
                }
                .pickerStyle(.inline).labelsHidden()
            } footer: { Text("La langue de l'appli et celle des titres et résumés.") }
        }
    }
}

// MARK: Mode enfant

private struct KidsForm: View {
    @Environment(AppModel.self) private var model
    @State private var busy = false
    @State private var result: AccountManager.ProfileChange?
    @State private var request: ParentalRequest?
    /// Pourquoi le code n'a pas été retiré.
    @State private var codeProblem: LocalizedStringKey?

    var body: some View {
        let limit = model.accounts.ageLimit, parental = model.accounts.parental
        Form {
            SwiftUI.Section {
                ForEach(AgeRules.choicesFor(limit), id: \.self) { value in
                    Button { choose(value) } label: {
                        HStack {
                            (value == 0 ? Text("Aucune restriction") : Text(verbatim: "\(value)+")).foregroundStyle(.white)
                            Spacer()
                            if value == limit { Image(systemName: "checkmark").foregroundStyle(Theme.accent) }
                        }
                        .contentShape(.rect)
                    }
                    .accessibilityAddTraits(value == limit ? .isSelected : [])
                }
                .disabled(busy)
            } header: { Text("Restriction d'âge") } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    if busy { Text("Enregistrement…") } else if let problem { Text(problem).foregroundStyle(Theme.error) }
                    if limit == nil { Text("Restriction d'âge du profil pas encore connue : rien n'est affiché en attendant.") }
                    if let account = model.accounts.account {
                        Text("Ce réglage est celui du profil \(account.profileName). Il vaut aussi sur le site et sur tes autres appareils.")
                    } else {
                        Text("Ce réglage reste sur cet iPhone.")
                    }
                }
            }
            SwiftUI.Section {
                Button(parental.hasCode ? "Changer le code" : "Créer un code") { if parental.hasCode { withCode(create) } else { create(nil) } }
                if parental.hasCode { Button("Retirer le code", role: .destructive) { withCode(remove) } }
            } header: { Text("Code parental") } footer: {
                if let codeProblem { Text(codeProblem).foregroundStyle(Theme.error) } else if parental.hasCode {
                    Text("Le code est demandé pour lever une limite d'âge, passer sur un profil moins limité, gérer les profils ou se déconnecter.")
                } else {
                    if model.accounts.account == nil {
                        Text("Sans code, un enfant peut lever la limite ou changer de profil.")
                    } else {
                        Text("Sans code, un enfant peut lever la limite ou changer de profil. Le code vaut pour tous les appareils du compte.")
                    }
                }
            }
        }
        .parentalGate($request)
    }

    private var problem: LocalizedStringKey? {
        switch result {
        case .refused: "Le serveur a refusé ce réglage. Rien n'a changé."
        case .network: "Le serveur Movix ne répond pas. Le réglage n'a pas changé."
        case .signedOut: "Cet iPhone n'est plus relié au compte."
        case .ok, .code, nil: nil
        }
    }

    private func withCode(_ action: @escaping (String) -> Void) { request = ParentalRequest(kind: .verify, action: action) }

    private func create(_ current: String?) {
        codeProblem = nil
        request = ParentalRequest(kind: .create, current: current) { _ in }
    }

    private func remove(_ code: String) { Task { codeProblem = await model.accounts.parental.remove(code).problem } }

    private func choose(_ value: Int) {
        guard !busy, value != model.accounts.ageLimit else { return }
        if model.accounts.parental.guards(from: model.accounts.ageLimit, to: value) { withCode { apply(value, code: $0) } } else { apply(value) }
    }

    private func apply(_ value: Int, code: String? = nil) {
        guard !busy else { return }
        (busy, result) = (true, nil)
        // Tâche libre : menée au bout même si on quitte la page, sinon le serveur aurait le réglage et l'iPhone l'ancien.
        let accounts = model.accounts
        Task {
            let change = await accounts.setAgeLimit(value, parentalCode: code)
            busy = false
            if change == .code { withCode { apply(value, code: $0) } } else { result = change }
        }
    }
}

// MARK: Clés

private struct VipForm: View {
    @Environment(AppModel.self) private var model
    @State private var input = ""
    @State private var busy = false
    @State private var problem: LocalizedStringKey?
    @State private var removing = false

    var body: some View {
        let state = model.vip.state
        Form {
            SwiftUI.Section {
                SecureField("Clé VIP", text: $input)
                    .textInputAutocapitalization(.characters).autocorrectionDisabled()
                    .onChange(of: input) { _, now in
                        let clean = VipProfileRule.typed(now)
                        if clean != now { input = clean }
                    }
                    // Clé du compte arrivée, changée ou retirée.
                    .onChange(of: state.key, initial: true) { input = state.key ?? "" }
                Button("Vérifier et enregistrer") { Task { await save() } }.disabled(input.isEmpty || busy)
                if state.key != nil { Button("Supprimer la clé", role: .destructive) { removing = true } }
            } header: { Text("Ta clé VIP Movix (VIP-…)") } footer: {
                if busy { Text("Vérification…") } else if let problem { Text(problem).foregroundStyle(Theme.error) } else if state.vip, let end = state.expiry {
                    Text("VIP actif jusqu'au \(end.formatted(.dateTime.day().month(.abbreviated).year().locale(model.language.locale))).")
                } else if state.vip { Text("VIP actif, sans date de fin.") } else if model.vip.refused {
                    Text("Cette clé n'est pas VIP, ou elle a expiré.").foregroundStyle(Theme.error)
                } else { Text("Aucune clé VIP.") }
            }
        }
        .alert("Supprimer la clé VIP ?", isPresented: $removing) {
            Button("Annuler", role: .cancel) {}
            Button("Supprimer la clé", role: .destructive) { Task { await model.removeVip() } }
        } message: { Text("Elle est retirée de cet iPhone et de ton profil. Garde-la si tu veux la saisir de nouveau.") }
    }

    private func save() async {
        guard !busy, !input.isEmpty else { return }
        (busy, problem) = (true, nil)
        problem = switch await model.submitVip(input) {
        case .invalid: "Le serveur ne reconnaît pas cette clé."
        case .expired: "Cette clé a expiré."
        case .inactive: "Cette clé n'est plus active."
        case .unavailable: "Service temporairement indisponible."
        case .network: "Le serveur Movix ne répond pas. Vérifie ta connexion, puis réessaie."
        case .ok: nil
        }
        busy = false
    }
}

private struct TmdbForm: View {
    @Environment(AppModel.self) private var model
    @State private var key = ""
    @State private var checking = false
    @State private var message: LocalizedStringKey?
    @State private var wrong = false

    var body: some View {
        Form {
            SwiftUI.Section {
                SecureField("Clé API v3", text: $key).textInputAutocapitalization(.never).autocorrectionDisabled()
                Button("Tester et enregistrer") { Task { await save() } }.disabled(key.trimmingCharacters(in: .whitespaces).isEmpty || checking)
                if model.tmdbKeySource == .user {
                    Button(Settings.embeddedTmdbKey == nil ? "Supprimer la clé" : "Revenir à la clé de Movix", role: .destructive) {
                        model.saveTmdbKey("")
                        message = nil
                    }
                }
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    if let message { Text(message).foregroundStyle(wrong ? Theme.error : .white) }
                    Text(Settings.embeddedTmdbKey == nil ? "Crée une clé gratuite (API v3) sur themoviedb.org, dans les paramètres de ton compte, rubrique API."
                         : "Facultatif : l'appli a déjà la clé du site. Mets ta propre clé v3 de themoviedb.org seulement si le catalogue ne charge plus.")
                }
            }
        }
    }

    private func save() async {
        (checking, wrong) = (true, true)
        defer { checking = false }
        let candidate = key.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            guard try await model.api.validate(key: candidate) else { return message = "TMDB refuse cette clé. Vérifie-la puis réessaie." }
            model.saveTmdbKey(candidate)
            key = ""
            (message, wrong) = ("Clé acceptée.", false)
        } catch { message = "TMDB ne répond pas. Vérifie ta connexion, puis réessaie." }
    }
}

private struct AboutForm: View {
    var body: some View {
        Form {
            Text("Version \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")")
            Text("Ce produit utilise l'API de TMDB sans être approuvé ni certifié par TMDB.")
            Text("Code ouvert sous licence CC BY-NC 4.0.")
        }
        .foregroundStyle(Ink.soft)
    }
}
