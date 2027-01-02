import Foundation

/// Vidéo d'un titre telle que TMDB la donne (`/{type}/{id}/videos`).
nonisolated struct TmdbVideoEntry: Decodable, Sendable {
    var key: String?
    var site: String?
    var type: String?
    var name: String?
    var language: String?
    var official: Bool?
    var size: Int?
    var published: String?

    enum CodingKeys: String, CodingKey {
        case key, site, type, name, official, size
        case language = "iso_639_1"
        case published = "published_at"
    }
}

/// Vidéo YouTube d'un titre : bande-annonce, teaser, extrait, bonus.
nonisolated struct VideoClip: Sendable, Hashable, Identifiable {
    var key: String
    var name: String
    var type: String
    var language: String?

    var id: String { key }
    var thumbnail: URL? { YouTubeClient.thumbnail(key) }
    var isTrailer: Bool { type == "Trailer" || type == "Teaser" }
}

nonisolated enum VideoClips {
    static let order = ["Trailer", "Teaser", "Clip", "Featurette", "Behind the Scenes", "Opening Credits", "Bloopers"]

    /// Même ordre que le site (`components/details/videos.ts`) : YouTube seulement, par genre (bande-annonce d'abord),
    /// puis les officielles, les plus nettes et les plus récentes ; sans doublon.
    static func sorted(_ entries: [TmdbVideoEntry]) -> [VideoClip] {
        func rank(_ type: String?) -> Int { type.flatMap { order.firstIndex(of: $0) } ?? order.count }
        let usable = entries.enumerated().filter { $0.element.site == "YouTube" && !($0.element.key ?? "").isEmpty }
        let ordered = usable.sorted { a, b in
            let x = a.element, y = b.element
            if rank(x.type) != rank(y.type) { return rank(x.type) < rank(y.type) }
            let xo = x.official == true, yo = y.official == true
            if xo != yo { return xo }
            if x.size ?? 0 != y.size ?? 0 { return x.size ?? 0 > y.size ?? 0 }
            if x.published ?? "" != y.published ?? "" { return x.published ?? "" > y.published ?? "" }
            return a.offset < b.offset
        }
        var seen = Set<String>()
        var clips: [VideoClip] = []
        for (_, entry) in ordered {
            guard let key = entry.key, seen.insert(key).inserted else { continue }
            clips.append(VideoClip(key: key, name: entry.name ?? "", type: entry.type ?? "", language: entry.language))
        }
        return clips
    }

    /// Vidéo du bouton « Bande-annonce » : bande-annonce dans la langue de l'appli, puis en anglais, puis un teaser ; jamais un extrait.
    static func trailer(in clips: [VideoClip], language: AppLanguage = L10n.language) -> VideoClip? {
        for type in ["Trailer", "Teaser"] {
            for spoken in [language.rawValue, "en"] {
                if let clip = clips.first(where: { $0.type == type && $0.language == spoken }) { return clip }
            }
        }
        return nil
    }
}

nonisolated extension TmdbClient {
    /// Vidéos YouTube d'un titre, triées (`VideoClips.sorted`).
    func videos(type: MediaType, id: Int) async throws -> [VideoClip] {
        let found: TmdbResults<TmdbVideoEntry> = try await get("/\(type.path)/\(id)/videos", ["include_video_language": "fr,en,null"])
        return VideoClips.sorted(found.results ?? [])
    }
}
