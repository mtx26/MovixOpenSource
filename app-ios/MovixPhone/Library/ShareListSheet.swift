import SwiftUI

/// Partage d'une liste : par code, ou publiée au catalogue du site.
nonisolated struct ListShare: Decodable, Sendable {
    var shareCode: String
    var isPublicInCatalog: Bool
}

nonisolated extension AccountApi {
    /// Partages du profil, par identifiant de liste.
    func listShares(account: Account) async throws -> [String: ListShare] {
        struct Answer: Decodable { var shared: [String: ListShare] }
        return try decode(Answer.self, await send("GET", "api/shared-lists/share/status?" + String(Self.profile(account).dropFirst()), body: nil, token: account.token)).shared
    }

    func share(list: String, inCatalog: Bool, token: String, origin: String, account: Account) async throws -> ListShare {
        let body: [String: Any] = ["profileId": account.profileId, "listId": list, "publishToCatalog": inCatalog, "turnstileToken": token]
        return try decode(ListShare.self, await send("POST", "api/shared-lists/share", body: body, token: account.token, headers: ["Origin": origin]))
    }

    func unshare(list: String, account: Account) async throws {
        _ = try await send("DELETE", "api/shared-lists/share", body: ["profileId": account.profileId, "listId": list], token: account.token)
    }
}

struct ShareListSheet: View {
    let list: CustomList
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var share: ListShare?
    @State private var loaded = false
    @State private var busy = false
    @State private var problem: LocalizedStringKey?
    @State private var copied = false
    /// Publier ou non au catalogue, une fois la vérification passée.
    @State private var wanted: Wanted?

    private struct Wanted: Identifiable {
        let inCatalog: Bool
        var id: Bool { inCatalog }
    }

    private var key: String { "\(list.id)" }

    var body: some View {
        NavigationStack {
            List {
                if let share {
                    let link = SiteLink.page("list/\(share.shareCode)", host: model.accounts.siteHost)
                    SwiftUI.Section {
                        LabeledContent("Code") { Text(verbatim: share.shareCode).monospaced().textSelection(.enabled) }
                        Button(copied ? "Copié" : "Copier le lien") {
                            UIPasteboard.general.string = link.absoluteString
                            copied = true
                        }
                        ShareLink(item: link) { Text("Partager") }
                    } footer: { Text(share.isPublicInCatalog ? "Tout le monde voit cette liste dans le catalogue." : "Seules les personnes qui ont le lien ou le code voient cette liste.") }
                    SwiftUI.Section {
                        Button(share.isPublicInCatalog ? "Passer en code privé" : "Publier au catalogue") { wanted = Wanted(inCatalog: !share.isPublicInCatalog) }
                        Button("Retirer le partage", role: .destructive) { Task { await remove() } }
                    }
                } else if loaded {
                    SwiftUI.Section {
                        Button("Partager par code") { wanted = Wanted(inCatalog: false) }
                    } footer: { Text("Seules les personnes qui ont le lien ou le code voient cette liste.") }
                    SwiftUI.Section {
                        Button("Publier au catalogue") { wanted = Wanted(inCatalog: true) }
                    } footer: { Text("Tout le monde voit cette liste dans le catalogue.") }
                } else if problem == nil {
                    ProgressView().frame(maxWidth: .infinity)
                }
                if let problem {
                    Text(problem).foregroundStyle(Theme.error)
                    if !loaded { Button("Réessayer") { Task { await load() } } }
                }
            }
            .disabled(busy)
            .tint(Theme.accent)
            .navigationTitle(Text(verbatim: list.name))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Terminé") { dismiss() } } }
        }
        .preferredColorScheme(.dark)
        .presentationDetents([.medium, .large])
        .task { await load() }
        .sheet(item: $wanted) { wanted in
            RobotCheck(detail: "On vérifie que tu n'es pas un robot. Ta liste est partagée juste après.") {
                openURL(SiteLink.page("profile", host: model.accounts.siteHost))
            } onToken: { token in
                Task { await send(inCatalog: wanted.inCatalog, token) }
            }
            .environment(\.locale, model.language.locale)
        }
    }

    private func load() async {
        await act { api, account in
            share = try await api.listShares(account: account)[key]
            loaded = true
        }
    }

    private func send(inCatalog: Bool, _ token: String) async {
        let origin = SiteLink.origin(host: model.accounts.siteHost)
        await act { api, account in
            share = try await api.share(list: key, inCatalog: inCatalog, token: token, origin: origin, account: account)
            copied = false
        }
    }

    private func remove() async {
        await act { api, account in
            try await api.unshare(list: key, account: account)
            share = nil
        }
    }

    private func act(_ action: (AccountApi, Account) async throws -> Void) async {
        guard !busy, let account = model.accounts.account else { return }
        (busy, problem) = (true, nil)
        defer { busy = false }
        do { try await action(model.accounts.api, account) } catch {
            guard !Task.isCancelled else { return }
            model.accounts.leaveIfRevoked(error, token: account.token)
            // Une liste toute neuve n'est pas encore arrivée au serveur.
            problem = error as? AccountError == .http(404) ? "Ta liste n'est pas encore enregistrée. Réessaie dans un instant." : "Ça n'est pas passé. Réessaie."
        }
    }
}
