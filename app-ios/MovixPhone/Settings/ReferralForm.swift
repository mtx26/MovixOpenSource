import SwiftUI

/// Parrainage du compte (`/api/referral/me`) ; fermé par le serveur : seulement `enabled`.
nonisolated struct Referral: Decodable, Sendable {
    struct Stats: Decodable { var invited: Int, rewarded: Int, daysEarned: Int }
    struct Progress: Decodable { var status: String, watchMinutes: Int, watchDays: Int, requiredMinutes: Int, requiredDays: Int }
    struct Reward: Decodable { var id: Int }

    var enabled: Bool
    var code: String?
    /// Compte trop récent pour parrainer : jour où son code marchera.
    var codeActiveAt: String?
    var rewardDays: Int?
    var requiredMinutes: Int?
    var requiredDays: Int?
    var stats: Stats?
    var referee: Progress?
    var canEnterCode: Bool?
    var claimDeadline: String?
    /// Jours gagnés, pas encore ajoutés à une clé VIP.
    var rewards: [Reward]?

    /// Même règle que le site : minuscules, espaces et tirets acceptés, ou lien collé.
    static func code(_ typed: String) -> String? {
        var value = typed
        if let link = typed.firstMatch(of: /[?&#]ref=([^&#\s]+)/.ignoresCase()) { value = String(link.1).removingPercentEncoding ?? "" }
        let clean = value.uppercased().filter { !$0.isWhitespace && $0 != "-" }
        return clean.wholeMatch(of: /[ABCDEFGHJKMNPQRSTUVWXYZ23456789]{8}/) == nil ? nil : clean
    }

    static func problem(_ reason: String) -> LocalizedStringKey {
        switch reason {
        case "INVALID_CODE": "Ce code de parrainage n'est pas valide."
        case "CODE_NOT_FOUND": "Ce code de parrainage n'existe pas."
        case "OWN_CODE": "Tu ne peux pas utiliser ton propre code."
        case "ALREADY_REFERRED": "Ton compte a déjà un parrain."
        case "ACCOUNT_TOO_OLD": "Un code de parrainage se rentre seulement dans les jours qui suivent l'inscription."
        case "SAME_PLACE": "Ton parrain et toi devez utiliser des appareils et des connexions différents."
        case "CIRCULAR": "Tu as déjà un filleul : tu ne peux plus entrer de code."
        case "REFERRER_TOO_NEW": "Ce code ne marche pas encore : le compte de ton parrain est trop récent. Réessaie dans quelques jours."
        case "DEVICE_ALREADY_USED": "Un code de parrainage a déjà été utilisé sur cet appareil."
        case "IP_LIMIT": "Trop de parrainages depuis cette connexion."
        case "REFERRAL_DISABLED": "Le parrainage est fermé pour le moment."
        case "RATE_LIMITED": "Trop d'essais. Réessaie dans quelques minutes."
        default: "Le parrainage n'a pas marché. Réessaie plus tard."
        }
    }
}

struct ReferralForm: View {
    @Environment(AppModel.self) private var model
    @State private var found: Referral?
    /// Lecture impossible.
    @State private var failure: LocalizedStringKey?
    @State private var input = ""
    @State private var busy = false
    @State private var problem: LocalizedStringKey?
    @State private var copied = false
    /// Des jours gagnés viennent d'être ajoutés.
    @State private var rewarded = false

    var body: some View {
        List {
            if let found {
                if found.enabled, let code = found.code { content(found, code) } else { Text("Le parrainage est fermé pour le moment.") }
            } else if let failure {
                Text(failure)
                Button("Réessayer") { Task { await load() } }
            } else if model.accounts.account != nil {
                ProgressView().frame(maxWidth: .infinity)
            }
        }
        .overlay { if model.accounts.account == nil { StateView(icon: "person.crop.circle", title: "Connecte-toi pour parrainer un ami.") } }
        .task(id: model.accounts.account?.userId) { await load() }
        .refreshable { await load() }
    }

    @ViewBuilder
    private func content(_ referral: Referral, _ code: String) -> some View {
        let reward = Self.days(referral.rewardDays ?? 0)
        let link = SiteLink.page("?ref=\(code)", host: model.accounts.siteHost)
        if rewarded { Label("Tes jours de VIP ont été ajoutés.", systemImage: "crown.fill").foregroundStyle(.white) }
        SwiftUI.Section {
            Text(verbatim: code).font(.title2.monospaced().bold()).frame(maxWidth: .infinity).textSelection(.enabled)
            Button(copied ? "Copié" : "Copier le lien") {
                UIPasteboard.general.string = link.absoluteString
                copied = true
            }
            ShareLink(item: link, message: Text("Rejoins-moi sur Movix avec mon lien : on gagne chacun \(reward) de VIP.")) { Text("Partager") }
        } header: { Text("Ton code") } footer: {
            VStack(alignment: .leading, spacing: 8) {
                Text("Invite un ami sur Movix. Quand il a regardé \(Format.duration(minutes: referral.requiredMinutes ?? 0)) de vidéo, sur \(Self.days(referral.requiredDays ?? 0)) au moins, vous gagnez chacun \(reward) de VIP.")
                if let day = day(referral.codeActiveAt) { Text("Ton code marchera à partir du \(day) : il faut un compte de quelques jours pour parrainer.") }
            }
        }
        if let stats = referral.stats {
            SwiftUI.Section {
                LabeledContent("Amis invités", value: "\(stats.invited)")
                LabeledContent("Validés", value: "\(stats.rewarded)")
                LabeledContent("Jours gagnés", value: "\(stats.daysEarned)")
            } footer: { Text("Les jours gagnés s'ajoutent au VIP du profil ouvert.") }
        }
        if let mine = referral.referee {
            SwiftUI.Section("Ton parrainage") {
                switch mine.status {
                case "rewarded": Text("Parrainage validé : tes jours de VIP ont été ajoutés.")
                case "cancelled": Text("Ce parrainage a été annulé.")
                default:
                    LabeledContent("Temps de visionnage", value: "\(Format.duration(minutes: mine.watchMinutes)) / \(Format.duration(minutes: mine.requiredMinutes))")
                    LabeledContent("Jours", value: "\(mine.watchDays) / \(mine.requiredDays)")
                }
            }
        } else if referral.canEnterCode == true {
            SwiftUI.Section {
                TextField("Code ou lien", text: $input).textInputAutocapitalization(.characters).autocorrectionDisabled().submitLabel(.done).onSubmit { Task { await claim() } }
                Button("Valider le code") { Task { await claim() } }.disabled(busy || input.isEmpty)
            } header: { Text("Un ami t'a invité ? Entre son code") } footer: {
                if let problem { Text(problem).foregroundStyle(Theme.error) } else if let day = day(referral.claimDeadline) { Text("Possible jusqu'au \(day).") }
            }
        }
    }

    private static func days(_ count: Int) -> String {
        count == 1 ? String(localized: "1 jour", bundle: L10n.bundle) : String(localized: "\(count) jours", bundle: L10n.bundle)
    }

    private func day(_ raw: String?) -> String? {
        AccountSession.date(raw).map { $0.formatted(.dateTime.day().month(.wide).locale(model.language.locale)) }
    }

    private func load() async {
        (found, failure) = (nil, nil)
        guard let account = model.accounts.account else { return }
        do {
            let answer = try await read(account)
            guard !Task.isCancelled else { return }
            found = answer
            var added = false
            // Comme sur le site : les jours gagnés rejoignent la clé VIP dès qu'on les voit.
            for reward in answer.rewards ?? [] where await redeem(reward, account) { added = true }
            guard added, !Task.isCancelled else { return }
            rewarded = true
            if let after = try? await read(account), !Task.isCancelled { found = after }
        } catch {
            guard !Task.isCancelled else { return }
            model.accounts.leaveIfRevoked(error, token: account.token)
            failure = Self.reason(error)
        }
    }

    private func read(_ account: Account) async throws -> Referral {
        try JSONDecoder().decode(Referral.self, from: await send("GET", "me", account: account))
    }

    /// L'appareil accompagne chaque appel, lecture comprise : le serveur s'en sert pour refuser de se parrainer soi-même.
    private func send(_ method: String, _ path: String, body: [String: Any]? = nil, account: Account, headers: [String: String] = [:]) async throws -> Data {
        try await model.accounts.api.send(method, "api/referral/\(path)", body: body, token: account.token,
                                          headers: headers.merging(["X-Movix-Client-Id": model.accounts.clientId()]) { $1 })
    }

    private func redeem(_ reward: Referral.Reward, _ account: Account) async -> Bool {
        struct Answer: Decodable { var accessKey: String }
        let headers = model.vip.activeKey.map { ["x-access-key": $0] } ?? [:]
        guard let data = try? await send("POST", "rewards/\(reward.id)/redeem", body: [:], account: account, headers: headers),
              let key = try? JSONDecoder().decode(Answer.self, from: data).accessKey, model.accounts.account?.profileId == account.profileId else { return false }
        return await model.submitVip(key) == .ok
    }

    private func claim() async {
        guard !busy, let account = model.accounts.account else { return }
        guard let code = Referral.code(input) else { return problem = Referral.problem("INVALID_CODE") }
        (busy, problem) = (true, nil)
        defer { busy = false }
        do {
            _ = try await send("POST", "claim", body: ["code": code], account: account)
            input = ""
            await load()
        } catch {
            model.accounts.leaveIfRevoked(error, token: account.token)
            problem = Self.reason(error)
        }
    }

    private static func reason(_ error: any Error) -> LocalizedStringKey {
        if case .refused(let code) = error as? AccountError { Referral.problem(code) } else { "Le serveur Movix ne répond pas. Vérifie ta connexion, puis réessaie." }
    }
}
