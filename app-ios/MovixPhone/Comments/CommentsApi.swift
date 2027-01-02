import Foundation

/// Commentaire d'un titre, ou réponse (`/api/comments`).
nonisolated struct Comment: Identifiable, Hashable, Sendable {
    enum Kind: String, Sendable { case comment, reply }

    var kind: Kind
    var number: Int
    var profileId: String
    var username: String
    var avatar: String?
    var content: String
    var spoiler: Bool
    var vip: Bool
    var admin: Bool
    var edited: Bool
    var date: Date
    var likes: Int
    var liked: Bool
    var replies: Int
    var answersTo: String?

    var id: String { "\(kind.rawValue)-\(number)" }

    init?(_ raw: [String: Any], _ kind: Kind) {
        func number(_ key: String) -> Int { (raw[key] as? NSNumber)?.intValue ?? (raw[key] as? String).flatMap { Int($0) } ?? 0 }
        guard let content = raw["content"] as? String, number("id") > 0 else { return nil }
        self.kind = kind
        self.number = number("id")
        self.content = content
        profileId = raw["profile_id"] as? String ?? ""
        username = raw["username"] as? String ?? ""
        avatar = raw["avatar"] as? String
        spoiler = number("is_spoiler") != 0
        vip = number("is_vip") != 0
        admin = number("is_admin") != 0
        edited = number("is_edited") != 0
        date = Date(timeIntervalSince1970: Double(number("created_at")) / 1000)
        likes = number("reactions")
        liked = number("userReaction") != 0
        replies = number("repliesCount")
        answersTo = raw["reply_to_username"] as? String
    }
}

nonisolated struct CommentPage: Sendable {
    var items: [Comment]
    var total: Int
    var hasMore: Bool

    init(_ data: Data, _ kind: Comment.Kind) throws {
        guard let raw = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = raw[kind == .comment ? "comments" : "replies"] as? [[String: Any]] else { throw AccountError.badResponse }
        items = list.compactMap { Comment($0, kind) }
        total = (raw["total"] as? NSNumber)?.intValue ?? items.count
        hasMore = raw["hasMore"] as? Bool ?? false
    }
}

nonisolated enum CommentReport: String, CaseIterable, Sendable {
    case spam, harassment, sexualContent = "sexual_content", spoiler = "unmarked_spoiler", impersonation, other
}

/// Commentaires déjà écrits et permis ; sans limite pour l'équipe.
nonisolated struct CommentLimits: Decodable, Sendable {
    var movieCount: Int
    var hourCount: Int
    var movieLimit: Int?
    var hourLimit: Int?

    var reached: Bool { movieLimit.map { movieCount >= $0 } == true || hourLimit.map { hourCount >= $0 } == true }
}

nonisolated extension AccountApi {
    /// `origin` : le site qui a donné le jeton, pour que le serveur le vérifie avec la bonne clé.
    func write(_ text: String, spoiler: Bool, on item: MediaItem, token: String, origin: String, account: Account) async throws -> Comment {
        let body: [String: Any] = ["contentType": item.type.path, "contentId": "\(item.id)", "content": text, "isSpoiler": spoiler,
                                   "profileId": account.profileId, "turnstileToken": token]
        return try Self.written(await send("POST", "api/comments", body: body, token: account.token, headers: ["Origin": origin]), .comment)
    }

    /// Réponse au commentaire `number`, ou à l'une de ses réponses.
    func answer(_ text: String, spoiler: Bool, to target: Comment, under number: Int, token: String, origin: String, account: Account) async throws -> Comment {
        var body: [String: Any] = ["content": text, "isSpoiler": spoiler, "profileId": account.profileId, "turnstileToken": token, "replyToUsername": target.username]
        if target.kind == .reply { body["parentReplyId"] = target.number }
        return try Self.written(await send("POST", "api/comments/\(number)/replies", body: body, token: account.token, headers: ["Origin": origin]), .reply)
    }

    private static func written(_ data: Data, _ kind: Comment.Kind) throws -> Comment {
        guard let raw = try JSONSerialization.jsonObject(with: data) as? [String: Any], let made = Comment(raw, kind) else { throw AccountError.badResponse }
        return made
    }

    func commentLimits(_ item: MediaItem, account: Account) async throws -> CommentLimits {
        try decode(CommentLimits.self, await send("GET", "api/comments/limits?contentType=\(item.type.path)&contentId=\(item.id)" + Self.profile(account), body: nil, token: account.token))
    }

    /// Être prévenu des nouveaux commentaires de ce titre.
    func followsComments(_ item: MediaItem, account: Account) async throws -> Bool {
        let data = try await send("GET", "api/comments/subscriptions/\(item.type.path)/\(item.id)?" + String(Self.profile(account).dropFirst()), body: nil, token: account.token)
        return ((try? JSONSerialization.jsonObject(with: data)) as? [String: Any])?["subscribed"] as? Bool ?? false
    }

    func followComments(_ item: MediaItem, _ on: Bool, account: Account) async throws {
        _ = try await send("PUT", "api/comments/subscriptions/\(item.type.path)/\(item.id)", body: ["profileId": account.profileId, "subscribed": on], token: account.token)
    }

    func comments(_ item: MediaItem, page: Int, account: Account?) async throws -> CommentPage {
        try CommentPage(await send("GET", "api/comments/\(item.type.path)/\(item.id)?page=\(page)&limit=20" + Self.profile(account), body: nil, token: account?.token), .comment)
    }

    func replies(to comment: Comment, page: Int, account: Account?) async throws -> CommentPage {
        try CommentPage(await send("GET", "api/comments/\(comment.number)/replies?page=\(page)&limit=20" + Self.profile(account), body: nil, token: account?.token), .reply)
    }

    /// `true` : aimé, `false` : retiré.
    func react(_ comment: Comment, account: Account) async throws -> Bool {
        let data = try await send("POST", "api/comments/react", body: ["targetType": comment.kind.rawValue, "targetId": comment.number, "profileId": account.profileId], token: account.token)
        return ((try? JSONSerialization.jsonObject(with: data)) as? [String: Any])?["reacted"] as? Bool ?? false
    }

    func report(_ comment: Comment, _ reason: CommentReport, account: Account) async throws {
        _ = try await send("POST", "api/comments/report", body: ["targetType": comment.kind.rawValue, "targetId": comment.number, "reason": reason.rawValue, "details": "", "profileId": account.profileId], token: account.token)
    }

    func edit(_ comment: Comment, _ content: String, account: Account) async throws {
        _ = try await send("PUT", Self.path(comment), body: ["content": content, "isSpoiler": comment.spoiler, "profileId": account.profileId], token: account.token)
    }

    func delete(_ comment: Comment, account: Account) async throws {
        _ = try await send("DELETE", Self.path(comment) + "?" + String(Self.profile(account).dropFirst()), body: nil, token: account.token)
    }

    private static func path(_ comment: Comment) -> String { "api/comments/" + (comment.kind == .reply ? "replies/" : "") + "\(comment.number)" }

    static func profile(_ account: Account?) -> String {
        account?.profileId.addingPercentEncoding(withAllowedCharacters: .alphanumerics).map { "&profileId=\($0)" } ?? ""
    }
}
