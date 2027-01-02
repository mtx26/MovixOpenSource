import Observation
import SwiftUI

/// Commentaires chargés d'un titre, et les réponses dépliées.
@Observable
final class CommentThread {
    enum Problem { case signedOut, refused, alreadyReported, reported, limited }

    static let maxLength = 500

    private(set) var comments: [Comment]?
    private(set) var replies: [Int: [Comment]] = [:]
    private(set) var moreReplies: Set<Int> = []
    private(set) var total = 0
    private(set) var hasMore = false
    private(set) var failed = false
    var problem: Problem?
    var draft = ""
    var spoiler = false
    /// Commentaire ou réponse à qui l'on répond.
    var answering: Comment?
    private(set) var sending = false
    private(set) var limits: CommentLimits?
    /// Prévenu des nouveaux commentaires ; `nil` : pas encore su.
    private(set) var follows: Bool?
    @ObservationIgnored private var page = 0
    @ObservationIgnored private var repliesPage: [Int: Int] = [:]
    @ObservationIgnored private var loading = false
    @ObservationIgnored private var busy: Set<String> = []
    let item: MediaItem
    private let accounts: AccountManager

    init(_ item: MediaItem, _ accounts: AccountManager) {
        self.item = item
        self.accounts = accounts
    }

    func next() async {
        guard !loading, comments == nil || hasMore else { return }
        loading = true
        defer { loading = false }
        failed = false
        do {
            let found = try await accounts.api.comments(item, page: page + 1, account: accounts.account)
            page += 1
            // Un commentaire aimé entre-temps change de place : jamais deux fois le même.
            let known = Set((comments ?? []).map(\.id))
            comments = (comments ?? []) + found.items.filter { !known.contains($0.id) }
            (total, hasMore) = (found.total, found.hasMore)
        } catch {
            accounts.leaveIfRevoked(error, token: accounts.account?.token ?? "")
            if !Task.isCancelled { failed = true }
        }
    }

    func unfold(_ comment: Comment) async {
        let id = comment.number, next = (repliesPage[id] ?? 0) + 1
        guard busy.insert("replies-\(id)").inserted else { return }
        defer { busy.remove("replies-\(id)") }
        guard let found = try? await accounts.api.replies(to: comment, page: next, account: accounts.account) else { return problem = .refused }
        repliesPage[id] = next
        let known = Set((replies[id] ?? []).map(\.id))
        replies[id, default: []] += found.items.filter { !known.contains($0.id) }
        if found.hasMore { moreReplies.insert(id) } else { moreReplies.remove(id) }
    }

    var text: String { draft.trimmingCharacters(in: .whitespacesAndNewlines) }

    func loadAccount() async {
        guard let account = accounts.account else { return }
        async let limits = try? await accounts.api.commentLimits(item, account: account)
        async let follows = try? await accounts.api.followsComments(item, account: account)
        (self.limits, self.follows) = await (limits, follows)
    }

    func toggleFollow() async {
        guard let account = accounts.account, let now = follows, busy.insert("follow").inserted else { return }
        defer { busy.remove("follow") }
        do {
            try await accounts.api.followComments(item, !now, account: account)
            follows = !now
        } catch {
            accounts.leaveIfRevoked(error, token: account.token)
            problem = .refused
        }
    }

    /// Envoie le texte avec le jeton anti-robot ; il reste dans le champ si l'envoi rate.
    func send(_ token: String) async {
        let text = text, spoiler = spoiler
        guard !sending, !text.isEmpty, let account = accounts.account else { return }
        sending = true
        defer { sending = false }
        let origin = SiteLink.origin(host: accounts.siteHost)
        do {
            if let target = answering {
                guard let root = root(of: target) else { return problem = .refused }
                let made = try await accounts.api.answer(text, spoiler: spoiler, to: target, under: root.number, token: token, origin: origin, account: account)
                // Les réponses déjà là se déplient d'abord, sinon la nouvelle les cacherait.
                if replies[root.number] == nil, root.replies > 0 { await unfold(root) }
                if replies[root.number]?.contains(where: { $0.id == made.id }) != true { replies[root.number, default: []].append(made) }
                change(root) { $0.replies += 1 }
            } else {
                let made = try await accounts.api.write(text, spoiler: spoiler, on: item, token: token, origin: origin, account: account)
                comments = [made] + (comments ?? [])
                total += 1
            }
            (draft, self.spoiler, answering) = ("", false, nil)
            if let fresh = try? await accounts.api.commentLimits(item, account: account) { limits = fresh }
        } catch {
            accounts.leaveIfRevoked(error, token: account.token)
            problem = error as? AccountError == .http(429) ? .limited : .refused
        }
    }

    private func root(of comment: Comment) -> Comment? {
        comments?.first { root in root.id == comment.id || replies[root.number]?.contains { $0.id == comment.id } == true }
    }

    func like(_ comment: Comment) async {
        await act(on: comment) { api, account in
            let liked = try await api.react(comment, account: account)
            self.change(comment) { $0.likes = max(0, $0.likes + (liked == $0.liked ? 0 : liked ? 1 : -1)); $0.liked = liked }
        }
    }

    func edit(_ comment: Comment, _ content: String) async {
        let text = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text != comment.content else { return }
        await act(on: comment) { api, account in
            try await api.edit(comment, text, account: account)
            self.change(comment) { $0.content = text; $0.edited = true }
        }
    }

    func delete(_ comment: Comment) async {
        await act(on: comment) { api, account in
            try await api.delete(comment, account: account)
            if comment.kind == .comment { self.comments?.removeAll { $0.id == comment.id }; self.total = max(0, self.total - 1) }
            for key in self.replies.keys { self.replies[key]?.removeAll { $0.id == comment.id } }
        }
    }

    func report(_ comment: Comment, _ reason: CommentReport) async {
        await act(on: comment) { api, account in
            do {
                try await api.report(comment, reason, account: account)
                self.problem = .reported
            } catch AccountError.http(409) { self.problem = .alreadyReported }
        }
    }

    func isMine(_ comment: Comment) -> Bool { !comment.profileId.isEmpty && comment.profileId == accounts.account?.profileId }

    private func act(on comment: Comment, _ action: (AccountApi, Account) async throws -> Void) async {
        guard let account = accounts.account else { return problem = .signedOut }
        guard busy.insert(comment.id).inserted else { return }
        defer { busy.remove(comment.id) }
        do { try await action(accounts.api, account) } catch {
            accounts.leaveIfRevoked(error, token: account.token)
            problem = .refused
        }
    }

    private func change(_ comment: Comment, _ edit: (inout Comment) -> Void) {
        if let index = comments?.firstIndex(where: { $0.id == comment.id }) { comments?.withValue(at: index, edit) }
        for key in replies.keys { if let index = replies[key]?.firstIndex(where: { $0.id == comment.id }) { replies[key]?.withValue(at: index, edit) } }
    }
}

private extension Array {
    mutating func withValue(at index: Int, _ edit: (inout Element) -> Void) { edit(&self[index]) }
}

/// Onglet « Commentaires » de la fiche.
struct CommentList: View {
    let item: MediaItem
    @Environment(AppModel.self) private var model
    @Binding var thread: CommentThread?
    @State private var editing: Comment?
    @State private var draft = ""
    @State private var deleting: Comment?
    @State private var reporting: Comment?

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            if let follows = thread?.follows {
                Button { Task { await thread?.toggleFollow() } } label: {
                    Label(follows ? "Ne plus être prévenu" : "Me prévenir", systemImage: follows ? "bell.slash" : "bell")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Ink.soft).frame(minHeight: 44).contentShape(.rect)
                }
                .buttonStyle(PressStyle())
                .accessibilityHint(Text("Une notification à chaque nouveau commentaire sur ce titre"))
            }
            if let thread { list(thread) }
        }
        .padding(.horizontal, Ink.side)
        .task(id: model.accounts.account?.token) {
            let made = CommentThread(item, model.accounts)
            // Une connexion ne fait pas perdre le texte commencé.
            made.draft = thread?.draft ?? ""
            thread = made
            async let account: Void = made.loadAccount()
            await made.next()
            await account
        }
        .alert("Modifier le commentaire", isPresented: Binding(get: { editing != nil }, set: { if !$0 { editing = nil } }), presenting: editing) { comment in
            TextField("Commentaire", text: $draft, axis: .vertical)
            Button("Annuler", role: .cancel) {}
            Button("Enregistrer") { Task { await thread?.edit(comment, String(draft.prefix(500))) } }
        }
        .alert("Supprimer ce commentaire ?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), presenting: deleting) { comment in
            Button("Annuler", role: .cancel) {}
            Button("Supprimer", role: .destructive) { Task { await thread?.delete(comment) } }
        } message: { _ in Text("Cette action est irréversible.") }
        .alert("Pourquoi le signaler ?", isPresented: Binding(get: { reporting != nil }, set: { if !$0 { reporting = nil } }), presenting: reporting) { comment in
            Button("Annuler", role: .cancel) {}
            ForEach(CommentReport.allCases, id: \.self) { reason in Button(reason.label) { Task { await thread?.report(comment, reason) } } }
        }
        .alert(thread?.problem?.message ?? "OK", isPresented: Binding(get: { thread?.problem != nil }, set: { if !$0 { thread?.problem = nil } })) { Button("OK") {} }
    }

    @ViewBuilder
    private func list(_ thread: CommentThread) -> some View {
        if let comments = thread.comments, comments.isEmpty {
            StateView(icon: "bubble.left.and.bubble.right", title: "Aucun commentaire", detail: "Sois la première personne à en écrire un.")
        }
        LazyVStack(alignment: .leading, spacing: 22) {
            ForEach(thread.comments ?? []) { comment in
                VStack(alignment: .leading, spacing: 14) {
                    row(comment, thread)
                    VStack(alignment: .leading, spacing: 14) {
                        ForEach(thread.replies[comment.number] ?? []) { row($0, thread) }
                        if comment.replies > 0, thread.replies[comment.number] == nil || thread.moreReplies.contains(comment.number) {
                            Button { Task { await thread.unfold(comment) } } label: {
                                (thread.replies[comment.number] == nil ? Text("^[\(comment.replies) réponse](inflect: true)") : Text("Voir plus de réponses"))
                                    .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accent).frame(minHeight: 36)
                            }
                        }
                    }
                    .padding(.leading, 48)
                }
            }
            if thread.failed {
                StateView(icon: "wifi.slash", title: thread.comments?.isEmpty == false ? "La suite n'a pas pu être chargée." : "Commentaires injoignables", detail: "Vérifie ta connexion, puis réessaie.", action: "Réessayer") { Task { await thread.next() } }
            } else if thread.comments == nil || thread.hasMore {
                ProgressView().frame(maxWidth: .infinity).padding(20).onAppear { if thread.comments != nil { Task { await thread.next() } } }
                    .id(thread.comments?.count)
            }
        }
    }

    private func row(_ comment: Comment, _ thread: CommentThread) -> some View {
        CommentRow(comment: comment, mine: thread.isMine(comment), answer: { thread.answering = comment }, like: { Task { await thread.like(comment) } },
                   edit: { draft = comment.content; editing = comment }, delete: { deleting = comment }, report: { reporting = comment })
    }
}

private struct CommentRow: View {
    let comment: Comment
    let mine: Bool
    let answer: () -> Void
    let like: () -> Void
    let edit: () -> Void
    let delete: () -> Void
    let report: () -> Void
    @Environment(AppModel.self) private var model
    @State private var revealed = false

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            ProfileAvatar(profile: LinkedProfile(id: comment.profileId, name: comment.username, avatar: comment.avatar), siteHost: model.accounts.siteHost, size: 36)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text(verbatim: comment.username).font(.subheadline.weight(.semibold)).lineLimit(1)
                    if comment.admin { Tag(text: Text("Admin"), color: Theme.accent) } else if comment.vip { Tag(text: Text(verbatim: "VIP"), color: Ink.vip) }
                    Text(comment.date, format: .relative(presentation: .named)).font(.caption).foregroundStyle(Ink.muted).lineLimit(1)
                    if comment.edited { Text("modifié").font(.caption).foregroundStyle(Ink.muted) }
                }
                if comment.spoiler, !revealed {
                    Button { revealed = true } label: { Label("Contenu spoiler : touche pour le révéler", systemImage: "eye.slash").font(.subheadline).foregroundStyle(Ink.soft).frame(minHeight: 36) }
                } else {
                    let to = comment.answersTo.map { Text(verbatim: "@\($0) ").foregroundStyle(Theme.accent) } ?? Text(verbatim: "")
                    (to + Text(verbatim: comment.content)).font(.subheadline).foregroundStyle(Ink.soft).textSelection(.enabled)
                }
                HStack(spacing: 4) {
                    Button(action: like) {
                        Label { Text(verbatim: comment.likes > 0 ? "\(comment.likes)" : "") } icon: { Image(systemName: comment.liked ? "heart.fill" : "heart") }
                            .foregroundStyle(comment.liked ? Theme.accent : Ink.muted).frame(minWidth: 44, minHeight: 36, alignment: .leading)
                    }
                    .accessibilityLabel(Text("J'aime")).accessibilityValue(Text(verbatim: "\(comment.likes)")).accessibilityAddTraits(comment.liked ? .isSelected : [])
                    Button(action: answer) { Text("Répondre").fontWeight(.semibold).foregroundStyle(Ink.muted).frame(minWidth: 44, minHeight: 36).contentShape(.rect) }
                    Spacer()
                    Menu {
                        if mine {
                            Button(action: edit) { Label("Modifier", systemImage: "pencil") }
                            Button(role: .destructive, action: delete) { Label("Supprimer", systemImage: "trash") }
                        } else {
                            Button(action: report) { Label("Signaler", systemImage: "flag") }
                        }
                    } label: { Image(systemName: "ellipsis").foregroundStyle(Ink.muted).frame(width: 44, height: 36) }
                        .accessibilityLabel(Text("Plus"))
                }
                .font(.footnote)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .foregroundStyle(.white)
    }
}

extension CommentReport {
    var label: LocalizedStringKey {
        switch self {
        case .spam: "Spam"
        case .harassment: "Harcèlement"
        case .sexualContent: "Contenu sexuel"
        case .spoiler: "Spoiler non signalé"
        case .impersonation: "Usurpation d'identité"
        case .other: "Autre"
        }
    }
}

private extension CommentThread.Problem {
    var message: LocalizedStringKey {
        switch self {
        case .signedOut: "Connecte-toi pour faire cela."
        case .refused: "Ça n'est pas passé. Réessaie."
        case .alreadyReported: "Tu as déjà signalé ce commentaire."
        case .limited: "Tu as atteint la limite de commentaires. Réessaie plus tard."
        case .reported: "Merci, le signalement est envoyé."
        }
    }
}
