import SwiftUI
import UniformTypeIdentifiers

/// Réglages gardés sur cet iPhone.
enum PhoneSettings {
    static let steadyHero = "movix_phone_steady_hero"
    static let hideHero = "movix_phone_hide_hero"
}

// MARK: Performance

struct PerformanceForm: View {
    @AppStorage(TmdbImage.qualityKey) private var quality = ""
    @AppStorage(PhoneSettings.steadyHero) private var steady = false
    @AppStorage(PhoneSettings.hideHero) private var hideHero = false

    var body: some View {
        Form {
            SwiftUI.Section {
                Picker("Qualité des images", selection: $quality) {
                    Text("Automatique").tag("")
                    Text("Économie de données").tag("economy")
                    Text("Élevée").tag("high")
                }
            } footer: { Text("Vaut pour les images pas encore chargées.") }
            SwiftUI.Section {
                Toggle("Carrousels automatiques", isOn: Binding(get: { !steady }, set: { steady = !$0 }))
                Toggle("Masquer le bandeau d'accueil", isOn: $hideHero)
            } footer: { Text("Les autres animations suivent « Réduire les animations », dans les réglages de l'iPhone.") }
        }
    }
}

// MARK: Confidentialité

/// Choix du profil, lus et écrits sur le serveur : la synchro commune reçoit ces clés sans jamais les envoyer.
@Observable
final class ProfileChoices {
    private(set) var values: [String: String]?
    var busy = false
    var problem: LocalizedStringKey?

    func load(_ model: AppModel) async {
        problem = nil
        guard let account = model.accounts.account else { return values = model.store.values }
        values = nil
        do {
            let found = try await model.accounts.api.profileData(token: account.token, profileId: account.profileId)
            if !Task.isCancelled { values = found }
        } catch {
            if !Task.isCancelled { fail(error, account, model) }
        }
    }

    func fail(_ error: any Error, _ account: Account, _ model: AppModel) {
        model.accounts.leaveIfRevoked(error, token: account.token)
        problem = "Le serveur Movix ne répond pas. Le réglage n'a pas changé."
    }

    /// Montré tout de suite, remis comme avant si le serveur refuse.
    @discardableResult
    func save(_ changes: [String: String], _ model: AppModel) async -> Bool {
        guard !busy, let before = values else { return false }
        (busy, problem) = (true, nil)
        defer { busy = false }
        values = before.merging(changes) { $1 }
        if let account = model.accounts.account {
            do {
                try await model.accounts.api.sync(token: account.token, userType: account.userType, userId: account.userId, profileId: account.profileId,
                                                  ops: changes.sorted { $0.key < $1.key }.map { SyncOp(key: $0.key, value: $0.value) })
            } catch {
                values = before
                fail(error, account, model)
                return false
            }
            // Autre profil pendant l'envoi : ces choix ne sont pas les siens.
            guard model.accounts.account?.profileId == account.profileId else { return false }
        }
        model.store.setAll(changes.filter { SyncMerge.isSynced($0.key) }.mapValues(Optional.some), notify: false)
        return true
    }
}

/// Attente ou panne d'une page de choix, et la phrase du bas.
struct ChoicesWaiting: View {
    let choices: ProfileChoices
    let retry: () async -> Void

    var body: some View {
        if let problem = choices.problem {
            SwiftUI.Section {
                Text(problem)
                Button("Réessayer") { Task { await retry() } }
            }
        } else {
            ProgressView().frame(maxWidth: .infinity)
        }
    }
}

struct ChoicesFooter: View {
    let choices: ProfileChoices
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let problem = choices.problem { Text(problem).foregroundStyle(Theme.error) }
            if let account = model.accounts.account {
                Text("Ce réglage est celui du profil \(account.profileName). Il vaut aussi sur le site et sur tes autres appareils.")
            } else { Text("Ce réglage reste sur cet iPhone.") }
        }
    }
}

struct PrivacyForm: View {
    private enum Question { case history, collection }

    private static let finished = "settings_return_finished_series"

    @Environment(AppModel.self) private var model
    @State private var choices = ProfileChoices()
    @State private var inboxOff: Bool?
    @State private var question: Question?
    @State private var parentalRequest: ParentalRequest?
    @State private var parentalCode: String?

    var body: some View {
        Form {
            if let values = choices.values {
                let signedIn = model.accounts.account != nil
                let collects = values[Library.dataCollectionKey] != "false"
                SwiftUI.Section {
                    if signedIn {
                        toggle("Collecte de données analytiques", collects) { on in
                            if on { Task { await choices.save([Library.dataCollectionKey: "true"], model) } } else { askCollection() }
                        }
                        toggle("Recommandations personnalisées", values[Recommendations.disabledKey] != "true") { on in
                            Task { await choices.save([Recommendations.disabledKey: "\(!on)"], model) }
                        }
                    }
                    toggle("Désactiver l'historique de visionnage", values[Library.historyDisabledKey] == "true") { off in
                        if off { question = .history } else { Task { await choices.save([Library.historyDisabledKey: "false"], model) } }
                    }
                    if signedIn {
                        toggle("Faire revenir les séries terminées", values[Self.finished] != "false") { on in
                            Task { await choices.save([Self.finished: "\(on)"], model) }
                        }
                        if let inboxOff {
                            toggle("Désactiver la boîte de réception", inboxOff) { off in Task { await setInbox(off: off) } }
                        }
                    }
                } footer: {
                    ChoicesFooter(choices: choices)
                }
                .disabled(choices.busy)
            } else {
                ChoicesWaiting(choices: choices, retry: load)
            }
        }
        .task(id: model.accounts.account?.profileId) { await load() }
        .alert(question == .history ? "Désactiver l'historique ?" : "Désactiver la collecte de données ?",
                            isPresented: Binding { question != nil } set: { if !$0 { question = nil } }, presenting: question) { asked in
            Button("Annuler", role: .cancel) {}
            switch asked {
            case .history: Button("Effacer et désactiver", role: .destructive) { Task { await stopHistory() } }
            case .collection: Button("Supprimer et désactiver", role: .destructive) { Task { await stopCollection() } }
            }
        } message: { asked in
            asked == .history ? Text("Ta liste « Reprendre » est effacée, et tes prochaines lectures ne sont plus retenues.")
                : Text("Le Wrapped de tous les profils du compte est effacé, et les recommandations personnalisées de ce profil s'arrêtent.")
        }
        .parentalGate($parentalRequest)
    }

    /// Le serveur efface le Wrapped de tout le compte : si le compte a un code parental, il le demande.
    private func askCollection() {
        let parental = model.accounts.parental
        parentalCode = nil
        guard parental.ofAccount || parental.locks(limit: model.accounts.ageLimit) else { return question = .collection }
        parentalRequest = ParentalRequest(kind: .verify) { parentalCode = $0; question = .collection }
    }

    private func toggle(_ title: LocalizedStringKey, _ on: Bool, _ change: @escaping (Bool) -> Void) -> some View {
        Toggle(title, isOn: Binding(get: { on }, set: change))
    }

    private func load() async {
        inboxOff = nil
        await choices.load(model)
        guard choices.values != nil, let account = model.accounts.account, !Task.isCancelled else { return }
        struct Inbox: Decodable { var notificationsDisabled: Bool }
        // Sans réponse, seul ce réglage manque.
        guard let data = try? await model.accounts.api.send("GET", "api/comments/notifications/preferences", body: nil, token: account.token) else { return }
        inboxOff = (try? JSONDecoder().decode(Inbox.self, from: data))?.notificationsDisabled
    }

    private func stopHistory() async {
        if await choices.save([Library.historyDisabledKey: "true"], model) { model.store.set(Library.continueKey, nil) }
    }

    private func stopCollection() async {
        guard await choices.save([Library.dataCollectionKey: "false", Recommendations.disabledKey: "true"], model) else { return }
        await eraseWrapped(code: parentalCode)
    }

    private func eraseWrapped(code: String?) async {
        guard let account = model.accounts.account else { return }
        do {
            _ = try await model.accounts.api.send("DELETE", "api/wrapped/data", body: code.map { ["parentalCode": $0] }, token: account.token)
        } catch AccountError.parental(let reason) where ParentalRules.outcome(refusal: reason) == .wrong {
            // Code ajouté ou changé sur un autre appareil : on le redemande.
            parentalRequest = ParentalRequest(kind: .verify) { code in Task { await eraseWrapped(code: code) } }
        } catch {
            model.accounts.leaveIfRevoked(error, token: account.token)
            choices.problem = "La collecte est coupée, mais ton Wrapped n'a pas pu être effacé. Réactive puis coupe de nouveau pour réessayer."
        }
    }

    private func setInbox(off: Bool) async {
        guard !choices.busy, let account = model.accounts.account else { return }
        (choices.busy, choices.problem) = (true, nil)
        defer { choices.busy = false }
        inboxOff = off
        do { _ = try await model.accounts.api.send("PUT", "api/comments/notifications/preferences", body: ["notificationsDisabled": off], token: account.token) } catch {
            inboxOff = !off
            choices.fail(error, account, model)
        }
    }
}

// MARK: Passer les séquences

struct SkipForm: View {
    @Environment(AppModel.self) private var model
    @State private var choices = ProfileChoices()

    var body: some View {
        Form {
            if let values = choices.values {
                let stored = values[SkipSettings.key], settings = SkipSettings(stored)
                SwiftUI.Section {
                    Picker("Passer les séquences", selection: Binding(get: { settings.mode }, set: { save(SkipSettings.changing(stored, to: $0)) })) { modes }
                        .pickerStyle(.inline).labelsHidden()
                } footer: {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Intro, résumé, générique de fin : ce que tu préfères ne pas revoir à chaque épisode.")
                        ChoicesFooter(choices: choices)
                    }
                }
                if settings.mode != .off {
                    SwiftUI.Section {
                        ForEach(SegmentKind.allCases, id: \.self) { kind in
                            Picker(kind.label, selection: Binding(get: { settings.types[kind] }, set: { save(SkipSettings.changing(stored, kind: kind, to: $0)) })) {
                                Text("Comme au-dessus").tag(SkipMode?.none)
                                ForEach(SkipMode.allCases, id: \.self) { Self.label($0).tag(SkipMode?.some($0)) }
                            }
                        }
                    }
                    SwiftUI.Section {
                        Toggle("Colorer les séquences dans la barre", isOn: Binding(get: { SegmentMark.shown(stored) }, set: { save(SegmentMark.changing(stored, shown: $0)) }))
                    } footer: { Text("Chaque séquence détectée apparaît en couleur sur la barre de progression, ce qui permet de la repérer avant d'y arriver.") }
                }
            } else {
                ChoicesWaiting(choices: choices) { await choices.load(model) }
            }
        }
        .disabled(choices.busy)
        .task(id: model.accounts.account?.profileId) { await choices.load(model) }
    }

    private var modes: some View { ForEach(SkipMode.allCases, id: \.self) { Self.label($0).tag($0) } }

    private static func label(_ mode: SkipMode) -> Text {
        switch mode {
        case .off: Text("Ne rien faire")
        case .button: Text("Proposer un bouton")
        case .auto: Text("Passer tout seul")
        }
    }

    private func save(_ value: String) { Task { await choices.save([SkipSettings.key: value], model) } }
}

// MARK: Sessions actives

struct AccountSession: Decodable, Identifiable {
    struct Device: Decodable { var browser: String?, operatingSystem: String?, deviceType: String? }

    var id: String
    var createdAt: String?
    var accessedAt: String?
    var deviceInfo: Device?

    static func list(_ data: Data) throws -> [AccountSession] {
        struct Answer: Decodable {
            struct Items: Decodable { var items: [AccountSession] }
            var data: Items
        }
        return try JSONDecoder().decode(Answer.self, from: data).data.items
    }

    /// Dates du serveur, toujours avec les millisecondes.
    static func date(_ raw: String?) -> Date? {
        raw.flatMap { try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse($0) }
    }
}

struct SessionsForm: View {
    @Environment(AppModel.self) private var model
    @State private var sessions: [AccountSession]?
    @State private var problem: LocalizedStringKey?
    @State private var closing: AccountSession?
    @State private var parentalRequest: ParentalRequest?

    var body: some View {
        List {
            if let problem { Text(problem).foregroundStyle(Theme.error) }
            if let sessions {
                ForEach(sessions) { row($0) }
                if sessions.isEmpty { Text("Aucune session active") }
            } else if model.accounts.account != nil {
                if problem == nil { ProgressView().frame(maxWidth: .infinity) } else { Button("Réessayer") { Task { await load() } } }
            }
        }
        .overlay { if model.accounts.account == nil { StateView(icon: "person.crop.circle", title: "Connecte-toi pour voir tes sessions.") } }
        .task(id: model.accounts.account?.userId) { await load() }
        .refreshable { await load() }
        .alert("Déconnecter cette session ?", isPresented: Binding { closing != nil } set: { if !$0 { closing = nil } },
                            presenting: closing) { session in
            Button("Annuler", role: .cancel) {}
            Button("Déconnecter", role: .destructive) { Task { await close(session) } }
        } message: { Text(verbatim: name($0)) }
        .parentalGate($parentalRequest)
    }

    /// Profil limité : le code parental d'abord, comme pour se déconnecter.
    private func ask(_ session: AccountSession) {
        guard model.accounts.parental.locks(limit: model.accounts.ageLimit) else { return closing = session }
        parentalRequest = ParentalRequest(kind: .verify) { _ in closing = session }
    }

    private func row(_ session: AccountSession) -> some View {
        let current = session.id == model.accounts.account?.sessionId
        return HStack(spacing: 14) {
            Image(systemName: icon(session)).font(.title3).foregroundStyle(current ? Theme.accent : .white).frame(width: 30).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                current ? Text("Cet iPhone").font(.headline) : Text(verbatim: name(session)).font(.headline)
                if let seen = AccountSession.date(session.accessedAt) {
                    Text("Dernière activité : \(seen.formatted(.relative(presentation: .named).locale(model.language.locale)))").font(.footnote).foregroundStyle(Ink.muted)
                }
                if let made = AccountSession.date(session.createdAt) {
                    Text("Créée le \(made.formatted(.dateTime.day().month().year().locale(model.language.locale)))").font(.footnote).foregroundStyle(Ink.muted)
                }
            }
            Spacer()
            if !current { Button("Déconnecter", role: .destructive) { ask(session) }.font(.subheadline).buttonStyle(.borderless).frame(minHeight: 44) }
        }
        .foregroundStyle(.white)
    }

    private func name(_ session: AccountSession) -> String {
        let device = session.deviceInfo
        let kind = switch device?.deviceType {
        case "desktop": String(localized: "Ordinateur", bundle: L10n.bundle)
        case "mobile": String(localized: "Téléphone", bundle: L10n.bundle)
        case "tablet": String(localized: "Tablette", bundle: L10n.bundle)
        case "tv": String(localized: "Télé", bundle: L10n.bundle)
        default: String(localized: "Appareil inconnu", bundle: L10n.bundle)
        }
        return ([device?.browser, device?.operatingSystem].compactMap(\.self) + [kind]).joined(separator: " · ")
    }

    private func icon(_ session: AccountSession) -> String {
        switch session.deviceInfo?.deviceType {
        case "desktop": "desktopcomputer"
        case "mobile": "iphone"
        case "tablet": "ipad"
        case "tv": "tv"
        default: "questionmark.circle"
        }
    }

    private func load() async {
        problem = nil
        guard let account = model.accounts.account else { return sessions = nil }
        do {
            let found = try AccountSession.list(await model.accounts.api.send("GET", "api/sessions", body: nil, token: account.token))
            guard !Task.isCancelled else { return }
            // Celle de l'iPhone d'abord, puis l'ordre du serveur.
            sessions = found.filter { $0.id == account.sessionId } + found.filter { $0.id != account.sessionId }
        } catch {
            guard !Task.isCancelled else { return }
            fail(error, account)
        }
    }

    private func close(_ session: AccountSession) async {
        guard let account = model.accounts.account else { return }
        problem = nil
        do {
            _ = try await model.accounts.api.send("POST", "api/sessions/delete", body: ["sessionId": session.id], token: account.token)
            withAnimation { sessions?.removeAll { $0.id == session.id } }
        } catch { fail(error, account) }
    }

    private func fail(_ error: any Error, _ account: Account) {
        model.accounts.leaveIfRevoked(error, token: account.token)
        problem = "Le serveur Movix ne répond pas. Vérifie ta connexion, puis réessaie."
    }
}

// MARK: Comptes liés

/// Moyens de connexion du compte. Lier ou délier demande de passer par Discord ou Google : c'est sur le site.
struct AccountLinks: Decodable {
    struct Link: Decodable { var linked: Bool }
    struct Owner: Decodable { var provider: String? }

    var account: Owner?
    var links: [String: Link]
}

struct LinksForm: View {
    private static let providers = [("discord", "Discord"), ("google", "Google"), ("bip39", "")]

    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    @State private var found: AccountLinks?
    @State private var problem = false

    var body: some View {
        List {
            if let found {
                SwiftUI.Section {
                    ForEach(Self.providers, id: \.0) { id, name in
                        HStack {
                            name.isEmpty ? Text("Phrase secrète") : Text(verbatim: name)
                            Spacer()
                            Group {
                                if found.account?.provider == id { Text("Compte actuel") } else if found.links[id]?.linked == true { Text("Lié") } else { Text("Non lié") }
                            }
                            .foregroundStyle(Ink.muted)
                        }
                        .foregroundStyle(.white)
                        .accessibilityElement(children: .combine)
                    }
                } footer: { Text("Pour lier ou délier un compte, passe par le site.") }
                if let host = model.accounts.siteHost, let url = URL(string: "https://\(host)/settings#accounts") {
                    Button("Ouvrir le site") { openURL(url) }.accessibilityHint(Text("Ouvre Safari"))
                }
            } else if problem {
                Text("Le serveur Movix ne répond pas. Vérifie ta connexion, puis réessaie.")
                Button("Réessayer") { Task { await load() } }
            } else if model.accounts.account != nil {
                ProgressView().frame(maxWidth: .infinity)
            }
        }
        .overlay { if model.accounts.account == nil { StateView(icon: "person.crop.circle", title: "Connecte-toi pour voir tes comptes liés.") } }
        .task(id: model.accounts.account?.userId) { await load() }
    }

    private func load() async {
        (found, problem) = (nil, false)
        guard let account = model.accounts.account else { return }
        do {
            let answer = try JSONDecoder().decode(AccountLinks.self, from: await model.accounts.api.send("GET", "api/auth/links", body: nil, token: account.token))
            guard !Task.isCancelled else { return }
            found = answer
        } catch {
            guard !Task.isCancelled else { return }
            model.accounts.leaveIfRevoked(error, token: account.token)
            problem = true
        }
    }
}

// MARK: Données

struct DataForm: View {
    @Environment(AppModel.self) private var model
    @State private var file: URL?
    @State private var copied = false
    @State private var resetting = false
    @State private var picking = false
    @State private var incoming: [String: String]?
    @State private var importNote: LocalizedStringKey?

    var body: some View {
        Form {
            if let account = model.accounts.account {
                SwiftUI.Section {
                    Text(verbatim: account.userId).textSelection(.enabled)
                    Button(copied ? "Copié" : "Copier") {
                        UIPasteboard.general.string = account.userId
                        copied = true
                    }
                } header: { Text("Mon identifiant") } footer: { Text("Donne-le à l'équipe de Movix si elle te le demande.") }
            }
            SwiftUI.Section {
                if let file { ShareLink(item: file) { Text("Exporter mes données") } }
            } footer: { Text("Tes listes, ta progression et tes alertes, dans un fichier que le site sait importer. La clé VIP n'y est pas.") }
            SwiftUI.Section {
                Button("Importer des données") { picking = true }
            } footer: { Text(importNote ?? "Un fichier exporté depuis cette page ou depuis le site.") }
            SwiftUI.Section {
                Button("Réinitialiser tous les réglages", role: .destructive) { resetting = true }
            } footer: { Text("Tes listes, ta progression, tes clés et la limite d'âge ne changent pas.") }
        }
        .task { file = Self.export(model.store.values) }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.json, .plainText]) { read($0) }
        .alert("Importer ces données ?", isPresented: Binding(get: { incoming != nil }, set: { if !$0 { incoming = nil } }), presenting: incoming) { found in
            Button("Annuler", role: .cancel) {}
            Button("Importer") { add(found) }
        } message: { Text("\($0.count) éléments remplacent ceux de ce profil. Le reste ne change pas.") }
        .alert("Réinitialiser tous les réglages ?", isPresented: $resetting) {
            Button("Annuler", role: .cancel) {}
            Button("Réinitialiser", role: .destructive) { reset() }
        } message: { Text("Lecture, sous-titres, apparence, accueil, anti-spoil et performance reviennent comme au début.") }
    }

    /// Les clés du compte seulement : ni jeton, ni clé, ni réglage propre à l'appareil.
    static func exported(_ values: [String: String]) -> [String: String] { values.filter { SyncMerge.isSynced($0.key) } }

    private static func export(_ values: [String: String]) -> URL? {
        let url = URL.temporaryDirectory.appending(path: "movix-donnees.json")
        guard let data = try? JSONSerialization.data(withJSONObject: exported(values), options: [.sortedKeys, .prettyPrinted]),
              (try? data.write(to: url, options: [.atomic, .completeFileProtection])) != nil else { return nil }
        return url
    }

    /// Le fichier du site ou de l'appli, sans ce qui n'est pas au compte ; `nil` : illisible.
    static func imported(_ data: Data) -> [String: String]? {
        guard let all = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return exported(all.compactMapValues { value in
            if let text = value as? String { return text }
            return (try? JSONSerialization.data(withJSONObject: value, options: .fragmentsAllowed)).map { String(decoding: $0, as: UTF8.self) }
        })
    }

    private func read(_ choice: Result<URL, any Error>) {
        guard case .success(let url) = choice else { return }
        let opened = url.startAccessingSecurityScopedResource()
        defer { if opened { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url), let found = Self.imported(data), !found.isEmpty else {
            return importNote = "Ce fichier ne contient pas de données de Movix."
        }
        (importNote, incoming) = (nil, found)
    }

    private func add(_ found: [String: String]) {
        model.store.setAll(found.mapValues(Optional.some))
        // Les réglages du fichier s'appliquent tout de suite, comme ceux reçus du compte.
        model.settings.received(empty: false, pending: Set(found.keys))
        file = Self.export(model.store.values)
        importNote = "Données importées."
    }

    private func reset() {
        model.settings.save(PlaybackPrefs())
        PlaybackSettings.setAutoplayNext(true)
        PlaybackSettings.setMaxQuality(0)
        SubtitleStyle.save(SubtitleStyle())
        model.settings.save(FollowedSettings(autoplay: true, subtitles: .original))
        model.setHomeRows(nil)
        model.store.set(AntiSpoiler.key, AntiSpoiler().encoded)
        for key in [TmdbImage.qualityKey, PhoneSettings.steadyHero, PhoneSettings.hideHero] { UserDefaults.standard.removeObject(forKey: key) }
    }
}
