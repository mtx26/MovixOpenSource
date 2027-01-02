import Foundation

nonisolated extension Library {
    /// Clés à effacer après « Supprimer de l'historique » : même règle que `titleCleanup` du site (`watchMarks.ts`).
    static func eraseTitle(_ values: [String: String], _ type: MediaType, _ id: Int) -> [String: String?] {
        var changes: [String: String?] = [:]
        let progress = type == .movie ? [movieProgressKey(id)] : values.keys.filter { $0.hasPrefix("progress_tv_\(id)_s") } + [watchedEpisodesKey(id)]
        for key in progress where values[key] != nil { changes.updateValue(nil, forKey: key) }
        for key in [Shelf.watched.key(type)] + (type == .tv ? ["watched_tv_episodes"] : []) {
            guard let list = json(values[key]) as? [Any] else { continue }
            let kept = list.filter { idOf($0) != id }
            if kept.count != list.count { changes[key] = text(kept) }
        }
        let field = type == .movie ? "movies" : "tv"
        if var root = json(values[continueKey]) as? [String: Any], let list = root[field] as? [Any] {
            let kept = list.filter { idOf($0) != id }
            if kept.count != list.count {
                root[field] = kept
                changes[continueKey] = text(root)
            }
        }
        return changes
    }
}

extension AppModel {
    /// Progression, épisodes vus et « Vu » d'un titre, effacés partout. Lève une erreur si le serveur refuse : rien n'est alors effacé ici.
    func eraseHistory(_ entry: ContinueEntry) async throws {
        if let account = accounts.account {
            // Ce qui attend d'être envoyé reviendrait après l'effacement.
            await sync.flush()
            do {
                _ = try await accounts.api.send("DELETE", "api/history/title/\(entry.type.path)/\(entry.id)?profileId=\(AccountApi.segment(account.profileId))", body: nil, token: account.token)
            } catch {
                accounts.leaveIfRevoked(error, token: account.token)
                throw error
            }
            // Autre profil pendant l'attente : ces titres ne sont pas les siens.
            guard accounts.account?.profileId == account.profileId else { return }
        }
        store.setAll(Library.eraseTitle(store.values, entry.type, entry.id))
        hideFromContinue(entry)
    }
}
