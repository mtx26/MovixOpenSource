import SwiftUI

/// Liste partagée mise en favori, au format du site (`shared_list_favorites`).
nonisolated struct SharedListFavorite: Identifiable, Hashable, Sendable {
    static let key = "shared_list_favorites"

    var id: String { code }
    let code: String
    let name: String
    let author: String
    let count: Int

    private static func entries(_ json: String?) -> [[String: Any]] {
        json.flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [[String: Any]] } ?? []
    }

    static func read(_ json: String?) -> [SharedListFavorite] {
        entries(json).compactMap { one in
            guard let code = one["shareCode"] as? String, let name = one["listName"] as? String, let author = one["username"] as? String else { return nil }
            return SharedListFavorite(code: code, name: name, author: author, count: one["itemCount"] as? Int ?? 0)
        }
    }

    /// Ajoute ou retire la liste ; les autres entrées restent telles que le site les a écrites.
    static func toggled(_ json: String?, _ list: SharedList, now: Date = Date()) -> String? {
        var all = entries(json)
        if all.contains(where: { $0["shareCode"] as? String == list.code }) {
            all.removeAll { $0["shareCode"] as? String == list.code }
        } else {
            var one: [String: Any] = ["shareCode": list.code, "listName": list.name, "username": list.author, "itemCount": list.items.count,
                                      "addedAt": now.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true))]
            one["avatar"] = list.avatar
            all.append(one)
        }
        return (try? JSONSerialization.data(withJSONObject: all, options: [.sortedKeys, .withoutEscapingSlashes])).map { String(decoding: $0, as: UTF8.self) }
    }
}

/// Carte d'une liste favorite.
struct SharedListFavoriteRow: View {
    let list: SharedListFavorite
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: list.name).font(.headline).lineLimit(1)
                    HStack(spacing: 8) {
                        Text("Par \(list.author)").lineLimit(1)
                        Text("^[\(list.count) titre](inflect: true)").layoutPriority(1)
                    }
                    .font(.caption).foregroundStyle(Ink.muted)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").foregroundStyle(Ink.muted).accessibilityHidden(true)
            }
            .foregroundStyle(.white)
            .padding(14)
            .frame(minHeight: 64)
            .background(Ink.card, in: RoundedRectangle(cornerRadius: Ink.corner))
        }
        .buttonStyle(PressStyle())
    }
}

/// Tris du catalogue du site ; à égalité, la dernière mise à jour d'abord.
nonisolated enum SharedListSort: CaseIterable, Sendable {
    case recent, updated, likes, leastLikes, name, longest, shortest

    func apply(_ lists: [SharedList]) -> [SharedList] {
        func order<Value: Comparable>(_ value: (SharedList) -> Value, ascending: Bool = false) -> [SharedList] {
            lists.sorted { a, b in
                let (x, y) = (value(a), value(b))
                return x == y ? a.updatedAt > b.updatedAt : ascending ? x < y : x > y
            }
        }
        return switch self {
        case .recent: order(\.sharedAt)
        case .updated: order(\.updatedAt)
        case .likes: order(\.likes)
        case .leastLikes: order(\.likes, ascending: true)
        case .name: lists.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        case .longest: order(\.items.count)
        case .shortest: order(\.items.count, ascending: true)
        }
    }

    var label: LocalizedStringKey {
        switch self {
        case .recent: "Plus récentes"
        case .updated: "Récemment mises à jour"
        case .likes: "Plus de likes"
        case .leastLikes: "Moins de likes"
        case .name: "Nom A-Z"
        case .longest: "Plus remplies"
        case .shortest: "Moins remplies"
        }
    }
}

nonisolated extension AccountApi {
    func report(_ list: SharedList, _ reason: CommentReport, account: Account) async throws {
        _ = try await send("POST", "api/comments/report", body: ["targetType": "shared_list", "targetId": list.code, "reason": reason.rawValue, "details": "", "profileId": account.profileId], token: account.token)
    }

    /// Votes d'une liste, visibles sans compte ; avec lui, son vote aussi.
    func votes(_ list: SharedList, account: Account?) async throws -> MovixVotes {
        let query = account.map { "?profileId=\(Self.segment($0.profileId))" } ?? ""
        return try decode(MovixVotes.self, await send("GET", "api/likes/shared-list/\(Self.segment(list.code))\(query)", body: nil, token: account?.token))
    }

    /// `nil` retire le vote ; contrairement à celui d'un titre, il demande toujours la vérification anti-robot.
    func vote(_ vote: MovixVotes.Vote?, list: SharedList, token: String, origin: String, account: Account) async throws -> MovixVotes {
        try decode(MovixVotes.self, await send("POST", "api/likes", body: [
            "contentType": "shared-list", "contentId": list.code, "voteType": vote.map { $0.rawValue as Any } ?? NSNull(),
            "profileId": account.profileId, "turnstileToken": token,
        ], token: account.token, headers: ["Origin": origin]))
    }

    /// `origin` : le site qui a donné le jeton, pour que le serveur le vérifie avec la bonne clé.
    func vote(_ on: Bool, request: Int, token: String, origin: String, account: Account) async throws {
        _ = try await send(on ? "POST" : "DELETE", "api/wishboard/\(request)/vote", body: ["turnstileToken": token], token: account.token,
                           headers: ["X-Profile-ID": account.profileId, "Origin": origin])
    }
}

/// Favori, lien et signalement d'une liste partagée, dans la barre du haut.
struct SharedListActions: ToolbarContent {
    let list: SharedList
    @Binding var reporting: Bool
    let reported: Bool
    @Environment(AppModel.self) private var model

    var body: some ToolbarContent {
        let kept = SharedListFavorite.read(model.store[SharedListFavorite.key]).contains { $0.code == list.code }
        ToolbarItemGroup(placement: .topBarTrailing) {
            Button { model.store.set(SharedListFavorite.key, SharedListFavorite.toggled(model.store[SharedListFavorite.key], list)) } label: {
                Label(kept ? "Retirer des favoris" : "Ajouter aux favoris", systemImage: kept ? "heart.fill" : "heart")
            }
            .tint(kept ? Theme.accent : .white)
            ShareLink(item: SiteLink.page("list/\(list.code)", host: model.accounts.siteHost)) { Label("Partager", systemImage: "square.and.arrow.up") }
            if model.accounts.account != nil {
                Button { reporting = true } label: { Label(reported ? "Signalée" : "Signaler", systemImage: reported ? "flag.fill" : "flag") }.disabled(reported)
            }
        }
    }
}
