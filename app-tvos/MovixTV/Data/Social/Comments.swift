import Foundation

/// Commentaire d'un membre, ou réponse (`commentsRoutes.js`) ; écrire demande la vérification du site, absente ici.
nonisolated struct MovixComment: Sendable, Hashable, Identifiable {
    let id: Int
    let author: String
    let avatar: String?
    let vip: Bool
    let admin: Bool
    let spoiler: Bool
    let text: String
    let likes: Int
    let replies: Int
    /// En millisecondes.
    let at: Double

    static let hiddenKey = "settings_hide_comments_section"

    /// Ni pour un profil limité en âge (`nil` : limite inconnue), ni quand ils sont masqués dans les réglages du site.
    static func shown(_ values: [String: String], ageLimit: Int?) -> Bool { ageLimit == 0 && values[hiddenKey] != "true" }
}

nonisolated extension MovixComment: Decodable {
    private enum CodingKeys: String, CodingKey {
        case id, username, avatar, content, reactions, repliesCount
        case vip = "is_vip", admin = "is_admin", spoiler = "is_spoiler", at = "created_at"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func number(_ key: CodingKeys) -> Int { (try? c.decode(Int.self, forKey: key)) ?? 0 }
        func words(_ key: CodingKeys) -> String { ((try? c.decode(String.self, forKey: key)) ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
        id = try c.decode(Int.self, forKey: .id)
        text = words(.content)
        guard !text.isEmpty else { throw DecodingError.dataCorruptedError(forKey: .content, in: c, debugDescription: "commentaire vide") }
        author = words(.username)
        avatar = SharedList.avatar(words(.avatar))
        vip = number(.vip) == 1
        admin = number(.admin) == 1
        spoiler = number(.spoiler) == 1
        likes = number(.reactions)
        replies = number(.repliesCount)
        at = (try? c.decode(Double.self, forKey: .at)) ?? 0
    }
}

/// Âge d'un message, comme sur le site (`timeAgo.ts`) ; plus de sept jours : la date elle-même se lit mieux.
nonisolated enum TimeAgo: Equatable {
    case now, minutes(Int), hours(Int), days(Int), date

    static func of(_ at: Double, now: Date = .now) -> TimeAgo {
        let minutes = Int(((now.timeIntervalSince1970 * 1000 - at) / 60_000).rounded(.down))
        let hours = minutes / 60, days = hours / 24
        if days > 7 { return .date }
        if days > 0 { return .days(days) }
        if hours > 0 { return .hours(hours) }
        return minutes > 0 ? .minutes(minutes) : .now
    }
}

extension AccountApi {
    /// Les plus aimés d'abord, et leur nombre total.
    /// shortcut: les 50 premiers, le plus par page ; lire la page suivante si des titres en ont souvent plus.
    func comments(type: MediaType, id: Int) async throws -> (all: [MovixComment], total: Int) {
        struct Answer: Decodable { let comments: [Lenient<MovixComment>]; let total: Int? }
        let answer = try decode(Answer.self, SharedList.repaired(await send("GET", "api/comments/\(type.rawValue)/\(id)?limit=50", body: nil, token: nil)))
        let all = answer.comments.compactMap(\.value)
        return (all, answer.total ?? all.count)
    }

    func replies(to id: Int) async throws -> [MovixComment] {
        struct Answer: Decodable { let replies: [Lenient<MovixComment>] }
        return try decode(Answer.self, SharedList.repaired(await send("GET", "api/comments/\(id)/replies?limit=50", body: nil, token: nil))).replies.compactMap(\.value)
    }
}
