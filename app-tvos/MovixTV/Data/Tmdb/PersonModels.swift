import Foundation

// Personne (acteur…) : réponse TMDB de /person/{id} et règles de la
// filmographie. Port de app-tv/.../data/tmdb/PersonModels.kt.

nonisolated struct TmdbPerson: Decodable, Sendable {
    var id: Int
    var name: String?
    var biography: String?
    var profilePath: String?
    var birthday: String?
    var deathday: String?
    var placeOfBirth: String?
    var combinedCredits: TmdbCombinedCredits?
    var translations: TmdbPersonTranslations?
    var knownFor: String?
    /// 1 femme, 2 homme, 3 non binaire, 0 inconnu.
    var gender: Int?

    enum CodingKeys: String, CodingKey {
        case id, name, biography, birthday, deathday, translations, gender
        case profilePath = "profile_path"
        case placeOfBirth = "place_of_birth"
        case combinedCredits = "combined_credits"
        case knownFor = "known_for_department"
    }
}

nonisolated struct TmdbCombinedCredits: Decodable, Sendable {
    var cast: [TmdbPersonCredit] = []
    var crew: [TmdbPersonCredit] = []

    enum CodingKeys: String, CodingKey { case cast, crew }

    init(cast: [TmdbPersonCredit], crew: [TmdbPersonCredit] = []) {
        self.cast = cast
        self.crew = crew
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // Un rôle illisible ne fait pas tomber toute la filmographie.
        cast = (try c.decodeIfPresent([Lenient<TmdbPersonCredit>].self, forKey: .cast) ?? []).compactMap(\.value)
        crew = (try c.decodeIfPresent([Lenient<TmdbPersonCredit>].self, forKey: .crew) ?? []).compactMap(\.value)
    }
}

/// Un rôle de la personne : film ou série, avec son personnage.
nonisolated struct TmdbPersonCredit: Decodable, Sendable {
    var id: Int
    var mediaType: String?
    var title: String?
    var name: String?
    var posterPath: String?
    var backdropPath: String?
    var overview: String?
    var voteAverage: Double?
    var voteCount: Int?
    var popularity: Double?
    var releaseDate: String?
    var firstAirDate: String?
    var adult: Bool?
    var genreIds: [Int]?
    var character: String?
    var episodeCount: Int?
    var order: Int?
    /// Équipe du titre : « Directing », « Writing »… et le métier exact, « Director », « Creator »…
    var department: String?
    var job: String?

    /// Titre réalisé, écrit ou créé. « Directing » compte aussi les assistants et les scriptes.
    var isMade: Bool { job == "Director" || job == "Creator" || department == "Writing" }

    enum CodingKeys: String, CodingKey {
        case id, title, name, overview, popularity, adult, character, order, department, job
        case mediaType = "media_type"
        case posterPath = "poster_path"
        case backdropPath = "backdrop_path"
        case voteAverage = "vote_average"
        case voteCount = "vote_count"
        case releaseDate = "release_date"
        case firstAirDate = "first_air_date"
        case genreIds = "genre_ids"
        case episodeCount = "episode_count"
    }
}

nonisolated struct TmdbPersonTranslations: Decodable, Sendable {
    var translations: [TmdbPersonTranslation]?
}

nonisolated struct TmdbPersonTranslation: Decodable, Sendable {
    var language: String?
    var data: Biography?

    struct Biography: Decodable, Sendable {
        var biography: String?
    }

    enum CodingKeys: String, CodingKey {
        case data
        case language = "iso_639_1"
    }
}

// MARK: - Modèle de l'appli

/// Écran d'une personne : qui elle est, les titres où elle joue et ceux qu'elle a faits.
nonisolated struct PersonPage: Sendable, Equatable {
    var id: Int
    var name: String
    var profilePath: String?
    var biography: String
    /// Absente dans la langue de l'appli : celle en anglais la remplace.
    var biographyIsEnglish = false
    var birthYear: String?
    var deathYear: String?
    var placeOfBirth: String?
    var movies: [PersonCredit]
    var series: [PersonCredit]
    /// Titres réalisés, écrits ou créés.
    var made: [PersonCredit] = []
    /// Plus connue derrière la caméra : `made` passe devant.
    var knownForMaking = false
    /// Âge aujourd'hui ; `nil` après la mort ou sans date de naissance.
    var age: Int?
    /// Jours complets (`AAAA-MM-JJ`).
    var birthday: String?
    var deathday: String?
    /// Métier principal selon TMDB (« Acting »), et son genre pour l'accorder.
    var department: String?
    var gender = 0

    var isEmpty: Bool { movies.isEmpty && series.isEmpty && made.isEmpty }
    var madeFirst: Bool { !made.isEmpty && (knownForMaking || movies.isEmpty && series.isEmpty) }
}

/// Un titre de la filmographie et le personnage joué (sans « (voice) »).
nonisolated struct PersonCredit: Sendable, Hashable {
    var item: MediaItem
    var character: String?
}

extension TmdbPerson {
    nonisolated func toPersonPage() -> PersonPage {
        let personName = name ?? ""
        // Un titre revient une fois par crédit (personnage, métier, saison…) : on le garde
        // une fois, avec son premier vrai personnage et son plus grand nombre d'épisodes.
        func roles(_ credits: [TmdbPersonCredit], crew: Bool) -> [PersonRole] {
            var order: [String] = []
            var groups: [String: [PersonRole]] = [:]
            for (index, credit) in credits.enumerated() {
                guard let role = credit.toRole(personName: personName, index: index, crew: crew) else { continue }
                if groups[role.item.key] == nil { order.append(role.item.key) }
                groups[role.item.key, default: []].append(role)
            }
            return order.compactMap { key in
                guard let same = groups[key], var first = same.first else { return nil }
                first.character = same.lazy.compactMap(\.character).first
                first.votes = same.map(\.votes).max() ?? 0
                first.episodes = same.compactMap(\.episodes).max()
                return first
            }
        }
        // Les plus connus d'abord (votes TMDB, plus stables que la popularité du moment).
        func known(_ a: PersonRole, _ b: PersonRole) -> Bool {
            if a.votes != b.votes { return a.votes > b.votes }
            if a.popularity != b.popularity { return a.popularity > b.popularity }
            return a.index < b.index
        }
        // Séries : le travail suivi avant les passages d'un épisode, même dans une série célèbre.
        func lasting(_ a: PersonRole, _ b: PersonRole) -> Bool { a.isGuest != b.isGuest ? !a.isGuest : known(a, b) }
        let played = roles(combinedCredits?.cast ?? [], crew: false).sorted(by: lasting)
        let made = roles((combinedCredits?.crew ?? []).filter(\.isMade), crew: true).sorted(by: lasting)
        let own = biography?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        // Biographie souvent absente en français : l'anglais, déjà reçu, la remplace.
        let english = translations?.translations?.first { $0.language == "en" }?.data?.biography?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let place = placeOfBirth?.trimmingCharacters(in: .whitespacesAndNewlines)
        return PersonPage(
            id: id,
            name: personName,
            profilePath: profilePath,
            biography: own.isEmpty ? english : own,
            biographyIsEnglish: own.isEmpty && !english.isEmpty,
            birthYear: TmdbItem.year(birthday),
            deathYear: TmdbItem.year(deathday),
            placeOfBirth: place?.isEmpty == false ? place : nil,
            movies: played.filter { $0.item.type == .movie }.map(\.credit),
            series: played.filter { $0.item.type == .tv }.map(\.credit),
            made: made.map(\.credit),
            knownForMaking: ["Directing", "Writing", "Creator"].contains(knownFor),
            age: deathday?.isEmpty == false ? nil : birthday.flatMap { Self.age(born: $0) },
            birthday: birthday,
            deathday: deathday,
            department: knownFor,
            gender: gender ?? 0
        )
    }
}

// Mêmes mots que le site (`personLabels.ts`, `details.person` de ses textes).
extension PersonPage {
    /// « Né le 27 décembre 1995 · 31 ans », « Née le … · Morte le … ».
    nonisolated func life(locale: Locale = L10n.locale, bundle: Bundle = L10n.bundle) -> String? {
        let born = ReleaseCalendar.longDate(birthday, locale: locale).map { day in
            switch gender {
            case 1: String(localized: "Née le \(day)", bundle: bundle)
            case 2: String(localized: "Né le \(day)", bundle: bundle)
            default: String(localized: "Naissance : \(day)", bundle: bundle)
            }
        }
        let died = ReleaseCalendar.longDate(deathday, locale: locale).map { day in
            switch gender {
            case 1: String(localized: "Morte le \(day)", bundle: bundle)
            case 2: String(localized: "Mort le \(day)", bundle: bundle)
            default: String(localized: "Décès : \(day)", bundle: bundle)
            }
        }
        let parts = [born, age.map { String(localized: "\($0) ans", bundle: bundle) }, died].compactMap(\.self)
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// « Actrice », « Réalisateur »… ; un métier inconnu garde le mot de TMDB.
    nonisolated func profession(bundle: Bundle = L10n.bundle) -> String? {
        switch (department, gender) {
        case ("Acting", 1): String(localized: "Actrice", bundle: bundle)
        case ("Acting", 3): String(localized: "Interprète", bundle: bundle)
        case ("Acting", _): String(localized: "Acteur", bundle: bundle)
        case ("Directing", 1): String(localized: "Réalisatrice", bundle: bundle)
        case ("Directing", 3): String(localized: "Réalisation", bundle: bundle)
        case ("Directing", _): String(localized: "Réalisateur", bundle: bundle)
        case ("Writing", _): String(localized: "Scénariste", bundle: bundle)
        case ("Production", 1): String(localized: "Productrice", bundle: bundle)
        case ("Production", 3): String(localized: "Production", bundle: bundle)
        case ("Production", _): String(localized: "Producteur", bundle: bundle)
        case ("Creator", 1): String(localized: "Créatrice", bundle: bundle)
        case ("Creator", 3): String(localized: "Création", bundle: bundle)
        case ("Creator", _): String(localized: "Créateur", bundle: bundle)
        case ("Sound", _): String(localized: "Musique et son", bundle: bundle)
        case ("Camera", _): String(localized: "Image", bundle: bundle)
        case ("Editing", _): String(localized: "Montage", bundle: bundle)
        case ("Art", _): String(localized: "Direction artistique", bundle: bundle)
        case ("Costume & Make-Up", _): String(localized: "Costumes et maquillage", bundle: bundle)
        case ("Visual Effects", _): String(localized: "Effets visuels", bundle: bundle)
        case ("Lighting", _): String(localized: "Lumière", bundle: bundle)
        case ("Crew", _): String(localized: "Équipe technique", bundle: bundle)
        default: department.flatMap { $0.isEmpty ? nil : $0 }
        }
    }
}

extension TmdbPerson {
    /// Âge un jour donné ; les deux jours en `AAAA-MM-JJ`.
    nonisolated static func age(born: String, today: String = RowSpec.isoDay(Date())) -> Int? {
        guard let from = Int(born.prefix(4)), let to = Int(today.prefix(4)), born.count == 10, to >= from else { return nil }
        return to - from - (today.suffix(5) < born.suffix(5) ? 1 : 0)
    }
}

private nonisolated struct PersonRole {
    var item: MediaItem
    var character: String?
    var votes: Int
    var popularity: Double
    var episodes: Int?
    /// Rang dans la réponse : départage les égalités sans changer l'ordre reçu.
    var index: Int

    /// Un seul épisode : rôle invité. Nombre inconnu : on ne suppose rien.
    var isGuest: Bool { episodes.map { $0 < 2 } ?? false }
    var credit: PersonCredit { PersonCredit(item: item, character: character) }
}

extension TmdbPersonCredit {
    fileprivate nonisolated func toRole(personName: String, index: Int, crew: Bool) -> PersonRole? {
        let type: MediaType
        switch mediaType {
        case "movie": type = .movie
        case "tv": type = .tv
        default: return nil
        }
        if adult == true || posterPath == nil { return nil }
        if let genreIds {
            // Un documentaire (99) se réalise ; on n'y joue pas.
            if genreIds.contains(where: { PersonRules.nonFictionGenres.contains($0) && !(crew && $0 == 99) }) { return nil }
            // Série sans aucun genre : cérémonie ou émission spéciale (Oscars…), où
            // l'acteur « joue » son personnage le temps d'un sketch.
            if type == .tv && genreIds.isEmpty { return nil }
        }
        let date = [releaseDate, firstAirDate].compactMap { $0 }.first { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        let votes = voteCount ?? 0
        // Projet seulement annoncé (« Untitled… ») : ni date ni vote.
        if date == nil && votes == 0 { return nil }
        if PersonRules.isNotARole(character: character, personName: personName, order: order) { return nil }
        let label = (type == .movie ? title ?? name : name ?? title)?.trimmingCharacters(in: .whitespaces) ?? ""
        guard !label.isEmpty else { return nil }
        let item = MediaItem(
            id: id,
            type: type,
            title: label,
            posterPath: posterPath,
            backdropPath: backdropPath,
            overview: overview ?? "",
            rating: voteAverage.flatMap { $0 > 0 ? $0 : nil },
            year: TmdbItem.year(date)
        )
        return PersonRole(item: item, character: PersonRules.cleanCharacter(character), votes: votes,
                          popularity: popularity ?? 0, episodes: episodeCount, index: index)
    }
}

/// Règles des rôles, les mêmes que la carte des liens du site
/// (src/services/cineGraph/build.ts) et l'appli Android TV.
nonisolated enum PersonRules {
    /// Talk-shows, journaux, télé-réalité, documentaires : on y est soi-même, on n'y joue pas.
    static let nonFictionGenres: Set<Int> = [10767, 10763, 10764, 99]

    static let selfRoles: Set<String> = [
        "self", "himself", "herself", "themselves", "themself", "myself", "yourself",
        "host", "co-host", "guest", "guest host", "presenter", "interviewee", "contestant",
        "lui-même", "elle-même", "eux-mêmes", "elles-mêmes", "soi-même",
        "présentateur", "présentatrice", "invité", "invitée",
    ]
    static let narratorRoles: Set<String> = ["narrator", "narration", "narrateur", "narratrice"]

    /// Apparitions qui ne sont pas un rôle : non créditées, images d'archives, caméos.
    private static let notARole = #"uncredited|non crédité|archive footage|archival footage|archive sound|\(archive\)|images d'archives?|\bcameo\b"#
    private static let voice = #"\b(?:voice|voix)\b"#
    private static let voiceMention = #"\s*\((?:voice|voix)\)"#
    private static let parentheses = #"\([^)]*\)"#
    private static let segments = #"\s+[-–—]\s+|\s*[/:]\s*"#

    /// Personnage sans la mention « (voice) » ; vide : aucun.
    static func cleanCharacter(_ character: String?) -> String? {
        guard let character else { return nil }
        let clean = character.replacingOccurrences(of: voiceMention, with: "", options: [.regularExpression, .caseInsensitive])
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return clean.isEmpty ? nil : clean
    }

    /// Vrai quand le « personnage » n'en est pas un : la personne joue son propre
    /// rôle (Self, Lui-même, son propre nom), présente, raconte hors champ, ou
    /// n'apparaît qu'en caméo non crédité ou en images d'archives.
    static func isNotARole(character: String?, personName: String, order: Int?) -> Bool {
        guard let character, !character.trimmingCharacters(in: .whitespaces).isEmpty else { return false }
        if matches(character, notARole) { return true }
        let name = personName.trimmingCharacters(in: .whitespaces).lowercased()
        let voiced = matches(character, voice)
        let parts = character.lowercased()
            .replacingOccurrences(of: parentheses, with: " ", options: .regularExpression)
            .replacingOccurrences(of: segments, with: "\u{1}", options: .regularExpression)
            .split(separator: "\u{1}")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        return parts.contains { segment in
            selfRoles.contains(segment) || (!name.isEmpty && segment == name) ||
                // Un narrateur hors champ ne joue pas… sauf le héros qui raconte
                // en tête d'affiche (le « Narrator » d'Edward Norton dans Fight Club).
                (narratorRoles.contains(segment) && (voiced || order == nil || order! > 2))
        }
    }

    private static func matches(_ text: String, _ pattern: String) -> Bool {
        text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }
}

/// Réponse de /find/{imdb_id} : le titre TMDB d'un identifiant IMDb.
nonisolated struct TmdbFind: Decodable, Sendable {
    var movies: [TmdbItem] = []
    var tv: [TmdbItem] = []

    enum CodingKeys: String, CodingKey {
        case movies = "movie_results"
        case tv = "tv_results"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        movies = (try c.decodeIfPresent([Lenient<TmdbItem>].self, forKey: .movies) ?? []).compactMap(\.value)
        tv = (try c.decodeIfPresent([Lenient<TmdbItem>].self, forKey: .tv) ?? []).compactMap(\.value)
    }

    /// Premier titre montrable (avec affiche, pas pour adultes), type compris.
    var firstTitle: TmdbItem? {
        let typed = movies.map { var m = $0; m.mediaType = "movie"; return m } + tv.map { var t = $0; t.mediaType = "tv"; return t }
        return typed.first { $0.adult != true && $0.posterPath != nil }
    }
}
