import SwiftUI

/// Réponse, j'aime, mention ou signalement traité (`/api/comments/notifications`).
nonisolated struct AccountNotice: Identifiable, Hashable, Sendable {
    var id: Int
    var kind: String
    var profileId: String
    var username: String
    var avatar: String?
    var preview: String
    /// Fiche dont parle la notification ; aucune pour un signalement.
    var title: TitleRef?
    var date: Date
    var read: Bool

    static let pageSize = 20

    init?(_ raw: [String: Any]) {
        func number(_ key: String) -> Int? { (raw[key] as? NSNumber)?.intValue ?? (raw[key] as? String).flatMap { Int($0) } }
        guard let id = number("id"), let kind = raw["notification_type"] as? String else { return nil }
        self.id = id
        self.kind = kind
        profileId = raw["from_profile_id"] as? String ?? ""
        username = raw["from_username"] as? String ?? ""
        avatar = raw["from_avatar"] as? String
        preview = raw["comment_preview"] as? String ?? ""
        date = Date(timeIntervalSince1970: Double(number("created_at") ?? 0) / 1000)
        read = number("is_read") == 1
        guard !kind.hasPrefix("report"), let type = (raw["content_type"] as? String).flatMap(MediaType.init), let content = number("content_id") else { return }
        title = TitleRef(type: type, id: content)
    }

    static func list(_ data: Data) throws -> [AccountNotice] {
        guard let raw = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = raw["notifications"] as? [[String: Any]] else { throw AccountError.badResponse }
        return list.compactMap(AccountNotice.init)
    }
}

nonisolated extension AccountApi {
    private static let noticesPath = "api/comments/notifications"

    func notices(page: Int, account: Account) async throws -> [AccountNotice] {
        try AccountNotice.list(await send("GET", "\(Self.noticesPath)?page=\(page)&limit=\(AccountNotice.pageSize)" + Self.profile(account), body: nil, token: account.token))
    }

    /// 100 au plus, comme sur le site.
    func unreadNotices(account: Account) async throws -> Int {
        try AccountNotice.list(await send("GET", "\(Self.noticesPath)?unreadOnly=true&limit=100" + Self.profile(account), body: nil, token: account.token)).count
    }

    /// `nil` : toutes.
    func markRead(_ notice: AccountNotice?, account: Account) async throws {
        _ = try await send("PUT", "\(Self.noticesPath)/" + (notice.map { "\($0.id)/read" } ?? "read-all"), body: ["profileId": account.profileId], token: account.token)
    }

    func delete(_ notice: AccountNotice, account: Account) async throws {
        _ = try await send("DELETE", "\(Self.noticesPath)/\(notice.id)?" + String(Self.profile(account).dropFirst()), body: nil, token: account.token)
    }
}

/// Cloche de l'accueil : un point rouge tant qu'une notification n'est pas lue.
struct NoticesButton: View {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @State private var unread = 0

    var body: some View {
        RoundButton(title: "Notifications", icon: "bell", badge: unread > 0) { router.push(.notices) }
            .accessibilityValue(unread > 0 ? Text("\(unread) non lues") : Text(verbatim: ""))
            // Relu à chaque retour sur l'accueil.
            .task(id: model.accounts.account?.profileId) {
                guard let account = model.accounts.account else { return unread = 0 }
                let found = (try? await model.accounts.api.unreadNotices(account: account)) ?? 0
                if !Task.isCancelled { unread = found }
            }
    }
}

/// Notifications du profil : les mêmes que sur le site.
struct NoticesScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @State private var notices: [AccountNotice]?
    @State private var hasMore = true
    @State private var loading = false
    @State private var failed = false
    /// Une action refusée par le serveur.
    @State private var refused = false

    var body: some View {
        List {
            ForEach(notices ?? []) { notice in
                row(notice)
                    .listRowBackground(notice.read ? Color.clear : Ink.card)
                    .listRowSeparatorTint(Ink.line)
                    .swipeActions {
                        Button("Supprimer", systemImage: "trash", role: .destructive) { Task { await delete(notice) } }
                        if !notice.read { Button("Marquer comme lu", systemImage: "checkmark") { Task { await read(notice) } } }
                    }
            }
            if let notices, !notices.isEmpty {
                Group {
                    if failed {
                        StateView(icon: "wifi.slash", title: "La suite n'a pas pu être chargée.", action: "Réessayer") { Task { await next() } }
                    } else if hasMore {
                        ProgressView().frame(maxWidth: .infinity).padding(20).id(notices.count).onAppear { Task { await next() } }
                    } else {
                        Text("Toutes les notifications ont été chargées").font(.footnote).foregroundStyle(Ink.muted).frame(maxWidth: .infinity).padding(.vertical, 12)
                    }
                }
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .contentMargins(.bottom, Ink.tabBar, for: .scrollContent)
        .background(Ink.background)
        .overlay {
            if model.accounts.account == nil {
                StateView(icon: "bell", title: "Connecte-toi pour voir tes notifications.", action: "Se connecter") { router.overlay = .link }
            } else if let notices {
                if notices.isEmpty { StateView(icon: "bell", title: "Aucune notification", detail: "Les réponses et les j'aime sur tes commentaires arrivent ici.") }
            } else if failed {
                StateView(icon: "wifi.slash", title: "Le serveur Movix ne répond pas", detail: "Vérifie ta connexion, puis réessaie.", action: "Réessayer") { Task { await next() } }
            } else {
                ProgressView()
            }
        }
        .navigationTitle(Text("Notifications"))
        .toolbar {
            if notices?.contains(where: { !$0.read }) == true {
                Button("Tout marquer comme lu") { Task { await read(nil) } }
            }
        }
        .alert("Ça n'est pas passé. Réessaie.", isPresented: $refused) { Button("OK", role: .cancel) {} }
        .refreshable { await reload() }
        .task(id: model.accounts.account?.profileId) { await reload() }
    }

    private func row(_ notice: AccountNotice) -> some View {
        Button { Task { await open(notice) } } label: {
            HStack(alignment: .top, spacing: 12) {
                ProfileAvatar(profile: LinkedProfile(id: notice.profileId, name: notice.username, avatar: notice.avatar), siteHost: model.accounts.siteHost, size: 40)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: notice.username).font(.headline).lineLimit(1)
                    Text(notice.message).font(.subheadline).foregroundStyle(Ink.soft)
                    if !notice.preview.isEmpty, notice.title != nil { Text(verbatim: "« \(notice.preview) »").font(.subheadline).foregroundStyle(Ink.muted).lineLimit(2) }
                    Text(notice.date, format: .relative(presentation: .named)).font(.caption).foregroundStyle(Ink.muted)
                }
                Spacer(minLength: 0)
                if !notice.read { Circle().fill(Theme.accent).frame(width: 9, height: 9).padding(.top, 7).accessibilityLabel(Text("Non lue")) }
            }
            .foregroundStyle(.white)
            .contentShape(.rect)
        }
    }

    private func reload() async {
        (notices, hasMore, loading, failed) = (nil, true, false, false)
        await next()
    }

    /// La page se déduit de ce qui est déjà là : une notification supprimée n'en fait sauter aucune.
    private func next() async {
        guard !loading, hasMore, let account = model.accounts.account else { return }
        (loading, failed) = (true, false)
        defer { loading = false }
        do {
            let found = try await model.accounts.api.notices(page: (notices?.count ?? 0) / AccountNotice.pageSize + 1, account: account)
            guard !Task.isCancelled, model.accounts.account?.profileId == account.profileId else { return }
            let known = Set((notices ?? []).map(\.id))
            let fresh = found.filter { !known.contains($0.id) }
            notices = (notices ?? []) + fresh
            hasMore = found.count == AccountNotice.pageSize && !fresh.isEmpty
        } catch {
            guard !Task.isCancelled else { return }
            model.accounts.leaveIfRevoked(error, token: account.token)
            failed = true
        }
    }

    private func open(_ notice: AccountNotice) async {
        if let title = notice.title {
            router.open(MediaItem(id: title.id, type: title.type, title: "", posterPath: nil, backdropPath: nil, overview: "", rating: nil, year: nil))
        }
        if !notice.read { await read(notice) }
    }

    /// `nil` : toutes.
    private func read(_ notice: AccountNotice?) async {
        await change { try await model.accounts.api.markRead(notice, account: $0) } then: {
            notices = notices?.map { var next = $0; if notice == nil || notice?.id == next.id { next.read = true }; return next }
        }
    }

    private func delete(_ notice: AccountNotice) async {
        await change { try await model.accounts.api.delete(notice, account: $0) } then: { withAnimation { notices?.removeAll { $0.id == notice.id } } }
    }

    private func change(_ send: (Account) async throws -> Void, then: () -> Void) async {
        guard let account = model.accounts.account else { return }
        do {
            try await send(account)
            then()
        } catch {
            model.accounts.leaveIfRevoked(error, token: account.token)
            refused = true
        }
    }
}

private extension AccountNotice {
    var message: LocalizedStringKey {
        switch kind {
        case "reply": "a répondu à ton commentaire"
        case "like", "reaction": "a aimé ton commentaire"
        case "mention": "t'a mentionné dans un commentaire"
        case "new_comment": "a commenté un contenu que tu suis"
        case "report_resolved_deleted": "a traité ton signalement et supprimé le contenu"
        case "report_resolved": "a traité ton signalement"
        case "report_dismissed": "a rejeté ton signalement"
        default: "Nouvelle notification"
        }
    }
}
