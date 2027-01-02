import Foundation

/// Réglages de la télé qui suivent le profil relié, rangés dans le compte sous les clés du site.
/// `nil` : inconnu. Fonctions pures, mêmes règles que `FollowedSettings.kt` et `followed.ts` ;
/// cas communs : `tests/fixtures/reglages.json`.
nonisolated struct FollowedSettings: Codable, Equatable, Sendable {
    var language: String?
    var autoplay: Bool?
    /// Secondes avant l'écran de veille ; 0 : coupé. Sur Apple TV, c'est le système qui l'a : lu, jamais appliqué.
    var saver: Int?
    var subtitles: SubtitleStyle?
    var quality: String?
    /// « VO » n'existe pas sur le site : elle n'y est pas écrite.
    var version: String?
    var partyName: String?

    private static let languageKey = "user_language"
    private static let autoplayKey = "playerAutoNextEpisodePref"
    private static let saverKey = "screensaver_enabled"
    private static let saverSecondsKey = "screensaver_timeout"
    private static let subtitlesKey = "subtitleStyle"
    static let sourcesKey = "settings_source_priority_prefs"
    private static let partyNameKey = "watchPartyNickname"

    /// Clés du profil concernées.
    static let keys: Set<String> = [languageKey, autoplayKey, saverKey, saverSecondsKey, subtitlesKey, sourcesKey, partyNameKey]

    static let tvDefaults = FollowedSettings(autoplay: true, saver: 300, subtitles: SubtitleStyle(), quality: "manual", version: "VF")
    private static let siteDefaults: FollowedSettings = {
        var site = tvDefaults
        site.saver = 0
        site.subtitles?.background = 40
        return site
    }()

    // MARK: Lecture

    /// Réglages que le compte connaît ; absent : la télé garde le sien.
    static func read(_ account: [String: String]) -> FollowedSettings {
        let movies = sources(account[sourcesKey]).flatMap(Self.movies)
        let first = movies.map(order)?.first { $0["enabled"] as? Bool == true && ["vf", "vostfr"].contains($0["id"] as? String) }
        return FollowedSettings(
            language: account[languageKey].flatMap { ["fr", "en"].contains($0) ? $0 : nil },
            autoplay: account[autoplayKey].flatMap(Bool.init),
            saver: account[saverKey].map { on in
                on == "true" ? account[saverSecondsKey].flatMap(Int.init).flatMap { $0 > 0 ? $0 : nil } ?? 60 : 0
            },
            subtitles: object(account[subtitlesKey]).map(readSubtitles),
            quality: (movies?["qualitySort"] as? String).flatMap(SourceQuality.init)?.rawValue,
            version: (first?["id"] as? String)?.uppercased(),
            partyName: account[partyNameKey].flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 }
        )
    }

    private static func readSubtitles(_ s: [String: Any]) -> SubtitleStyle {
        /// Bornes du site : une valeur démesurée ferait planter la conversion en entier.
        func number(_ field: String, _ range: ClosedRange<Double>) -> Double? {
            (s[field] as? Double).map { min(max($0, range.lowerBound), range.upperBound) }
        }
        let color = (s["color"] as? String)?.lowercased()
        let hex = color.flatMap(SubtitleStyle.hexValue) == nil ? "#ffffff" : color!
        var style = SubtitleStyle()
        style.size = s["fontSizeMode"] as? String == "auto" ? 100 : Int(((number("fontSizePx", 8...48) ?? 24) / 24 * 100).rounded())
        style.color = SubtitleStyle.colors.first { SubtitleStyle.hex($0) == hex } ?? hex
        style.background = s["backgroundEnabled"] as? Bool == false ? 0 : Int(((number("backgroundOpacity", 0...1) ?? 0.4) * 100).rounded())
        // À mi-chemin entre les deux hauteurs que la télé propose.
        style.position = (s["bottomOffsetPx"] as? Double) ?? 96 >= 158 ? "raised" : "bottom"
        style.outline = s["edgeStyle"] as? String == "outline"
        style.font = font(s["fontFamily"] as? String)
        #if os(iOS)
        if (s["bottomOffsetPx"] as? Double) ?? 96 >= 560 { style.position = "high" }
        // Les valeurs d'origine restent `nil` : le style d'origine se reconnaît toujours.
        style.shadow = switch s["edgeStyle"] as? String {
        case "shadow": true
        case "none" where style.background == 0: false
        default: nil
        }
        style.edgeWidth = number("edgeSizePx", 0.5...6).map { Int($0.rounded()) }.flatMap { $0 == 2 ? nil : $0 }
        style.weight = number("fontWeight", 100...900).map { Int($0.rounded()) }.flatMap { $0 == 700 ? nil : $0 }
        #endif
        return style
    }

    /// Polices du site sans équivalent ici : la plus proche.
    private static func font(_ site: String?) -> String {
        switch site {
        case "arial", "verdana", "trebuchet", "tahoma": "system"
        case let id? where id != "system" && SubtitleStyle.fonts.contains(id): id
        default: "standard"
        }
    }

    // MARK: Écriture

    /// Clés du compte à réécrire pour y porter `change`.
    static func write(_ account: [String: String], _ change: FollowedSettings) -> [String: String] {
        let now = read(account)
        var out: [String: String] = [:]
        if let language = change.language, language != now.language { out[languageKey] = language }
        if let autoplay = change.autoplay, autoplay != now.autoplay { out[autoplayKey] = "\(autoplay)" }
        if let saver = change.saver, saver != now.saver {
            out[saverKey] = "\(saver > 0)"
            if saver > 0 { out[saverSecondsKey] = "\(saver)" }
        }
        if let subtitles = change.subtitles, subtitles != now.subtitles {
            out[subtitlesKey] = text(writeSubtitles(object(account[subtitlesKey]), subtitles))
        }
        if let name = change.partyName, name != now.partyName { out[partyNameKey] = name }

        let quality = change.quality == now.quality ? nil : change.quality
        let version = change.version == now.version || change.version == "VO" ? nil : change.version?.lowercased()
        // Format plus récent que l'appli : jamais modifié.
        guard quality != nil || version != nil, sourcesVersion(object(account[sourcesKey])) <= 6 else { return out }
        var sources = sources(account[sourcesKey]) ?? noSources
        var categories = sources["categories"] as? [String: Any] ?? [:]
        var movies = Self.movies(sources) ?? [:]
        if let quality { movies["qualitySort"] = quality }
        if let version {
            movies["languageOrder"] = [["id": version, "enabled": true]] + order(movies).filter { $0["id"] as? String != version }
            // Comme sur le site quand on reclasse la liste à la main.
            movies["pinnedLanguage"] = NSNull()
        }
        categories["moviesTv"] = movies
        sources["categories"] = categories
        out[sourcesKey] = text(sources)
        return out
    }

    /// Seuls les champs qui changent ce que la télé montre sont réécrits.
    private static func writeSubtitles(_ old: [String: Any]?, _ next: SubtitleStyle) -> [String: Any] {
        let now = old.map(readSubtitles)
        var s = old ?? ["version": 3]
        if now?.size != next.size {
            s["fontSizeMode"] = "manual"
            s["fontSizePx"] = Int((Double(next.size * 24) / 100).rounded())
        }
        if now?.color != next.color { s["color"] = SubtitleStyle.hex(next.color) }
        if now?.background != next.background {
            s["backgroundEnabled"] = next.background > 0
            if next.background > 0 { s["backgroundOpacity"] = Double(next.background) / 100 }
        }
        if now?.position != next.position { s["bottomOffsetPx"] = next.high ? 900 : next.raised ? 220 : 96 }
        if now?.outline != next.outline || next.shadow != nil && next.shadow != now?.shadow {
            s["edgeStyle"] = next.outline ? "outline" : next.shadow == true ? "shadow" : "none"
        }
        if let width = next.edgeWidth, width != now?.edgeWidth ?? 2 { s["edgeSizePx"] = width }
        if let weight = next.weight, weight != now?.weight ?? 700 { s["fontWeight"] = weight }
        if now?.font != next.font { s["fontFamily"] = next.font == "system" ? "arial" : next.font }
        return s
    }

    // MARK: Première synchronisation

    /// Un vrai choix du compte gagne ; s'il n'a rien, ou la valeur d'origine du site, le vrai choix
    /// de la télé y est écrit. `pending` : clés déjà changées sur la télé.
    static func first(_ account: [String: String], tv: FollowedSettings, pending: Set<String>) -> [String: String] {
        let now = read(account)
        func kept<T: Equatable>(_ field: KeyPath<FollowedSettings, T?>, _ keys: String...) -> T? {
            guard let value = tv[keyPath: field], value != tvDefaults[keyPath: field], pending.isDisjoint(with: keys) else { return nil }
            let known = now[keyPath: field]
            return known == nil || known == siteDefaults[keyPath: field] ? value : nil
        }
        return write(account, FollowedSettings(
            language: kept(\.language, languageKey),
            autoplay: kept(\.autoplay, autoplayKey),
            saver: kept(\.saver, saverKey, saverSecondsKey),
            subtitles: kept(\.subtitles, subtitlesKey),
            quality: kept(\.quality, sourcesKey),
            version: kept(\.version, sourcesKey),
            partyName: kept(\.partyName, partyNameKey)
        ))
    }

    // MARK: Sources

    /// Sources quand le compte n'a rien : le site ignore l'objet si une liste manque, et complète celles qui sont vides.
    private static var noSources: [String: Any] {
        object("""
        {"version":5,"categories":{"moviesTv":{"qualitySort":"manual","sourceOrder":[],"hosterOrder":[],"languageOrder":[],\
        "overrides":{},"pinnedSource":null,"pinnedHoster":null,"pinnedLanguage":null},"anime":{"languageOrder":[],"hosterOrder":[],\
        "overrides":{},"pinnedLanguage":null,"pinnedHoster":null}},"customHosters":[],"patternOverrides":{},"updatedAt":0}
        """) ?? [:]
    }

    private static func sourcesVersion(_ s: [String: Any]?) -> Double { s?["version"] as? Double ?? 0 }

    private static func movies(_ s: [String: Any]) -> [String: Any]? {
        (s["categories"] as? [String: Any])?["moviesTv"] as? [String: Any]
    }

    private static func order(_ movies: [String: Any]) -> [[String: Any]] {
        (movies["languageOrder"] as? [Any] ?? []).compactMap { $0 as? [String: Any] }
    }

    /// Sources lisibles par l'appli ; `nil` : rien, ou un format plus récent.
    private static func sources(_ raw: String?) -> [String: Any]? {
        guard let s = object(raw), (1...6).contains(sourcesVersion(s)), movies(s) != nil,
              (s["categories"] as? [String: Any])?["anime"] is [String: Any] else { return nil }
        return s
    }

    private static func object(_ raw: String?) -> [String: Any]? {
        raw.flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any] }
    }

    private static func text(_ object: [String: Any]) -> String? {
        (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes])).map { String(decoding: $0, as: UTF8.self) }
    }
}

// MARK: Ordre des sources

nonisolated extension FollowedSettings {
    /// « Ordre des sources » du site, pour les films et les séries : qui essayer d'abord à langue et
    /// qualité égales, et qui ne jamais lancer tout seul. Suivi sur iPhone seulement.
    nonisolated struct SourceOrder: Equatable, Sendable {
        /// Ordre d'origine du site (`sourcePriorityPrefs.ts`).
        private static let site = ["vodix", "nexus_hls", "swiftflux", "bravo", "mp4", "darkino", "fstream", "omega", "wiflix", "j1f",
                                   "swiftflow", "viper", "coflix", "custom", "frembed", "vox", "kisskh", "vostfr"]
        /// Sources du site que l'appli sait lire.
        private static let known: [String: Provider] = [
            "vodix": .vodix, "swiftflux": .swiftflux, "bravo": .purstream, "mp4": .links, "fstream": .fstream, "omega": .omega, "wiflix": .wiflix,
            "j1f": .j1f, "swiftflow": .swiftflow, "viper": .viper, "coflix": .coflix, "vox": .vox, "kisskh": .kisskh,
        ]
        private static let original = site.compactMap { known[$0] }

        private(set) var providers = SourceOrder.original
        private(set) var off = Set<Provider>()

        init(_ stored: String?) {
            guard let sources = FollowedSettings.sources(stored), let movies = FollowedSettings.movies(sources) else { return }
            let list = Self.list(movies)
            off = Set(list.filter { $0["enabled"] as? Bool == false }.compactMap(Self.provider))
            // Plus ancien : le site replace lui-même SwiftFlux, l'ordre n'est pas encore un choix.
            guard FollowedSettings.sourcesVersion(sources) >= 4 else { return }
            var seen = Set<Provider>()
            let found = list.compactMap(Self.provider).filter { seen.insert($0).inserted }
            let missing = Self.original.filter { !seen.contains($0) }
            // Comme sur le site : Vodix, ajouté après coup, prend la tête ; les autres vont au bout.
            providers = missing.filter { $0 == .vodix } + found + missing.filter { $0 != .vodix }
        }

        mutating func move(from: IndexSet, to: Int) {
            let moved = from.map { providers[$0] }, before = providers.prefix(to).filter { !moved.contains($0) }
            providers = before + moved + providers.filter { !moved.contains($0) && !before.contains($0) }
        }

        mutating func turn(_ provider: Provider, on: Bool) {
            if on { off.remove(provider) } else { off.insert(provider) }
        }

        /// Départage deux sources ; toujours 0 tant que l'ordre n'a pas été changé, celui de l'appli reste alors.
        func rank(_ provider: Provider) -> Int {
            providers == Self.original ? 0 : providers.firstIndex(of: Self.listed(provider)) ?? 0
        }

        /// Peut se lancer toute seule.
        func launches(_ source: PlaybackSource) -> Bool { !off.contains(Self.listed(source.provider)) }

        /// Réglage du compte avec cet ordre, le reste intact ; `nil` : format plus récent que l'appli, jamais modifié.
        func written(over stored: String?) -> String? {
            guard FollowedSettings.sourcesVersion(FollowedSettings.object(stored)) <= 6 else { return nil }
            let old = Self(stored)
            var sources = FollowedSettings.sources(stored) ?? FollowedSettings.noSources
            var categories = sources["categories"] as? [String: Any] ?? [:]
            var movies = FollowedSettings.movies(sources) ?? [:]
            var list = Self.list(movies)
            let present = Set(list.compactMap { $0["id"] as? String })
            list += Self.site.filter { !present.contains($0) }.map { ["id": $0, "enabled": true] }
            let entries = Dictionary(list.compactMap { entry in Self.provider(entry).map { ($0, entry) } }, uniquingKeysWith: { first, _ in first })
            var next = providers.makeIterator()
            // Les sources que l'appli ne connaît pas gardent leur place.
            movies["sourceOrder"] = list.map { entry -> [String: Any] in
                var entry = entry
                if entry["id"] as? String == "custom", old.off.contains(.links) != off.contains(.links) {
                    // « Movix » réunit ici les fichiers et les lecteurs, deux sources sur le site.
                    entry["enabled"] = !off.contains(.links)
                } else if Self.provider(entry) != nil, let provider = next.next(), let placed = entries[provider] {
                    entry = placed
                    entry["enabled"] = !off.contains(provider)
                }
                return entry
            }
            // Comme sur le site quand on reclasse la liste à la main.
            if providers != old.providers { movies["pinnedSource"] = NSNull() }
            categories["moviesTv"] = movies
            sources["categories"] = categories
            return FollowedSettings.text(sources)
        }

        /// MiamMiam n'est pas sur le site : il suit SwiftFlux.
        private static func listed(_ provider: Provider) -> Provider { provider == .voltaflux ? .swiftflux : provider }

        private static func list(_ movies: [String: Any]) -> [[String: Any]] {
            (movies["sourceOrder"] as? [Any] ?? []).compactMap { $0 as? [String: Any] }
        }

        private static func provider(_ entry: [String: Any]) -> Provider? { (entry["id"] as? String).flatMap { known[$0] } }
    }
}
