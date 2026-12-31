import SwiftUI

/// Sections des réglages, dans l'ordre de la colonne de gauche : celui d'Android TV et LG,
/// plus Langue et Mise à jour, propres à l'Apple TV.
private enum SettingsPane: CaseIterable {
    case account, kids, appearance, subtitles, home, rail, playback, vip, tmdb, language, update, about

    var title: LocalizedStringKey {
        switch self {
        case .account: "Compte"
        case .kids: "Mode enfant"
        case .appearance: "Apparence"
        case .subtitles: "Sous-titres"
        case .home: "Accueil"
        case .rail: "Menu de gauche"
        case .playback: "Lecture"
        case .vip: "Clé VIP"
        case .tmdb: "Clé TMDB"
        case .language: "Langue"
        case .update: "Mise à jour"
        case .about: "À propos"
        }
    }

    /// Phrase sous le titre de la page ouverte à droite.
    var detail: LocalizedStringKey? {
        switch self {
        case .appearance: "Crochets du focus, progression de lecture et repères du menu."
        case .rail: "Cache les entrées dont tu ne te sers pas. Paramètres reste toujours là."
        default: nil
        }
    }
}

/// Réglages de l'appli : les sections à gauche, le contenu de celle qui a le focus à droite.
struct SettingsScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @Environment(\.rootFocus) private var rootFocus
    @State private var pane = SettingsPane.account
    @FocusState private var focusedPane: SettingsPane?
    @State private var editingKey = false
    @State private var keyAccepted = false
    @State private var confirmingLogout = false
    @State private var confirmingVipRemoval = false
    @State private var editingVip = false
    @State private var kidBusy = false
    @State private var kidResult: AccountManager.ProfileChange?
    @State private var parentalRequest: ParentalRequest?
    @FocusState private var codeButtonFocused: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 4) {
                    ScreenTitle(text: Text("Paramètres"))
                        // La colonne est étroite : le mot rétrécit un peu au lieu d'être coupé.
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .padding(.bottom, 36)
                    ForEach(SettingsPane.allCases, id: \.self, content: paneButton)
                }
                .padding(.leading, Theme.Layout.contentLeading)
                .padding(.trailing, 48)
                .padding(.top, 72)
                .padding(.bottom, 60)
            }
            .frame(width: SettingsLayout.contentX - Theme.Layout.railWidth - 24)
            .focusSection()

            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 24) {
                    SettingsHeading(title: pane.title, detail: pane.detail)
                    content
                }
                .padding(.horizontal, 24)
                // À la hauteur du premier onglet.
                .padding(.top, 208)
                .padding(.bottom, 120)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            // Autre section : la lecture reprend en haut.
            .id(pane)
            .focusSection()
        }
        .onChange(of: focusedPane) { if let focusedPane { pane = focusedPane } }
        .claimRootFocus(on: 0)
        .sheet(isPresented: $editingKey) {
            TmdbKeySheet { keyAccepted = true }
        }
        .sheet(isPresented: $editingVip) {
            VipKeySheet()
        }
        .parentalGate($parentalRequest)
        .dialog("Supprimer la clé VIP ?",
                message: "Elle est retirée de cette télé et de ton profil. Garde-la si tu veux la saisir de nouveau.",
                isPresented: $confirmingVipRemoval,
                actions: [
                    DialogAction(label: "Annuler"),
                    DialogAction(label: "Supprimer la clé") { Task { await model.removeVip() } },
                ])
        .dialog("Se déconnecter ?",
                message: "L'historique et les listes seront effacés de cette télé, pas de ton compte. La clé VIP est retirée de la télé.",
                isPresented: $confirmingLogout,
                actions: [
                    DialogAction(label: "Annuler"),
                    DialogAction(label: "Se déconnecter") { Task { await model.sync.signOut() } },
                ])
    }

    private func paneButton(_ entry: SettingsPane) -> some View {
        Button {} label: {
            Text(entry.title)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(SettingsTabStyle(selected: entry == pane))
        .focused($focusedPane, equals: entry)
        // Focus à droite : ← ne peut revenir que sur la section ouverte.
        .disabled(focusedPane == nil && entry != pane)
        .prefersRootFocus(entry == .account, in: rootFocus)
    }

    @ViewBuilder
    private var content: some View {
        switch pane {
        case .account: accountSection
        case .kids: kidsSection
        case .appearance: AccentSettingsView()
        case .subtitles: SubtitleStyleSettingsView()
        case .home:
            BannerTrailerToggle()
            HomeRowsSettingsView()
        case .rail: RailSettingsView()
        case .playback: PlaybackSettingsView()
        case .vip: vipSection
        case .tmdb:
            Text(keyAccepted ? "Clé acceptée." : keyStatus)
                .font(Theme.body(28))
                .foregroundStyle(Theme.textMuted)
            Button {
                keyAccepted = false
                editingKey = true
            } label: {
                Text(keyAction)
            }
            .buttonStyle(PillButtonStyle())
        case .language:
            SettingsChoiceRow {
                ForEach(AppLanguage.allCases, id: \.self) { language in
                    SettingsChoice(label: Text(language.label), selected: model.language == language) { model.setLanguage(language) }
                }
            }
            Text("La langue de l'appli et celle des titres et résumés.")
                .font(Theme.body(24))
                .foregroundStyle(Theme.textMuted)
        case .update:
            UpdateSettingsRow(checker: model.updates) { manifest in
                model.updateShown = manifest
                router.overlay = .update
            }
        case .about:
            Group {
                Text("Version \(UpdateSettingsRow.installedVersion)")
                Text("Ce produit utilise l'API de TMDB sans être approuvé ni certifié par TMDB.")
                Text("Code ouvert sous licence CC BY-NC 4.0.")
            }
            .font(Theme.body(26))
            .foregroundStyle(Theme.textMuted)
        }
    }

    @ViewBuilder
    private var vipSection: some View {
        let state = model.vip.state
        if state.vip {
            if let end = state.expiry {
                Text("VIP actif jusqu'au \(end.formatted(.dateTime.day().month(.abbreviated).year().locale(model.language.locale))).")
                    .font(Theme.body(28))
                    .foregroundStyle(Theme.textMuted)
            } else {
                Text("VIP actif, sans date de fin.")
                    .font(Theme.body(28))
                    .foregroundStyle(Theme.textMuted)
            }
            HStack(spacing: 16) {
                Button { editingVip = true } label: { Text("Changer de clé") }
                    .buttonStyle(PillButtonStyle())
                Button { confirmingVipRemoval = true } label: { Text("Supprimer la clé") }
                    .buttonStyle(PillButtonStyle())
            }
        } else {
            Text("Ta clé VIP Movix (VIP-…). La télé lit toutes les sources, avec ou sans clé.")
                .font(Theme.body(28))
                .foregroundStyle(Theme.textMuted)
                .frame(maxWidth: 1100, alignment: .leading)
            if model.vip.refused {
                Text("Cette clé n'est pas VIP, ou elle a expiré.")
                    .font(Theme.body(26))
                    .foregroundStyle(Theme.accent)
            }
            Button { editingVip = true } label: { Text("Saisir une clé VIP") }
                .buttonStyle(PillButtonStyle())
        }
    }

    @ViewBuilder
    private var accountSection: some View {
        if let account = model.accounts.account {
            Text("Profil \(account.profileName)")
                .font(Theme.body(27))
                .foregroundStyle(Theme.text)
            if let limit = model.accounts.ageLimit {
                if limit > 0 {
                    HStack(spacing: 16) {
                        ProfileAgeBadge(limit: limit)
                        Text("Profil limité aux \(limit) ans : les autres titres sont masqués.")
                            .font(Theme.body(27))
                            .foregroundStyle(Theme.textMuted)
                    }
                }
            } else {
                Text("Restriction d'âge du profil pas encore connue : rien n'est affiché en attendant.")
                    .font(Theme.body(27))
                    .foregroundStyle(Theme.accent)
            }
            Text("Reprise, historique et « À voir » synchronisés avec le site.")
                .font(Theme.body(27))
                .foregroundStyle(Theme.textMuted)
            HStack(spacing: 20) {
                // Le choix du profil demande le code lui-même, selon le profil choisi.
                Button { router.overlay = .profiles } label: { Text("Changer de profil") }
                .buttonStyle(PillButtonStyle())
                Button { ifUnlocked { router.overlay = .manageProfiles } } label: { Text("Gérer les profils") }
                    .buttonStyle(PillButtonStyle())
                Button { ifUnlocked { confirmingLogout = true } } label: { Text("Se déconnecter") }
                    .buttonStyle(PillButtonStyle())
            }
            .focusSection()
            SettingsToggle(title: Text("Demander « Qui regarde ? » au lancement"),
                           detail: "Seulement si le compte a plusieurs profils.",
                           isOn: model.profilePrompt) { model.setProfilePrompt(!model.profilePrompt) }
                .padding(.top, 12)
        } else {
            Text("Relie la télé à ton compte : reprise, historique et « À voir » suivent sur le site.")
                .font(Theme.body(28))
                .foregroundStyle(Theme.textMuted)
                .frame(maxWidth: 1100, alignment: .leading)
            Button { ifUnlocked { router.overlay = .link } } label: {
                Text("Connecter mon compte")
            }
            .buttonStyle(PillButtonStyle())
        }
    }

    /// Limite d'âge de ce que la télé propose : celle du profil relié (gardée
    /// par le serveur), sinon un réglage de la télé. Comme `KidsPane.kt`.
    @ViewBuilder
    private var kidsSection: some View {
        let limit = model.accounts.ageLimit
        SettingsChoiceRow {
            ForEach(AgeRules.choicesFor(limit), id: \.self) { value in
                // Pas désactivée pendant l'envoi (`chooseLimit` l'ignore) : le focus partirait dans le rail.
                SettingsChoice(label: value == 0 ? Text("Désactivé") : Text(verbatim: "\(value)+"),
                               selected: value == limit) { chooseLimit(value) }
            }
        }
        Group {
            if kidBusy {
                Text("Enregistrement…")
            } else if kidResult == .refused {
                Text("Le serveur a refusé ce réglage.")
            } else if kidResult == .network {
                Text("Le serveur Movix ne répond pas. Réessaie dans un instant.")
            } else if kidResult == .signedOut {
                Text("La télé n'est plus reliée au compte : la session a été supprimée sur le site.")
            } else if let limit {
                if limit <= 0 {
                    Text("Tous les titres sont proposés.")
                } else {
                    Text("Seuls les titres jusqu'à \(limit) ans sont proposés.")
                }
            } else {
                Text("Restriction d'âge du profil pas encore connue : rien n'est affiché en attendant.")
            }
        }
        .font(Theme.body(28))
        .foregroundStyle(kidResult.map { $0 != .ok } == true && !kidBusy ? Theme.accent : Theme.text)
        if let account = model.accounts.account {
            Text("Restriction du profil \(account.profileName), la même que sur le site.")
                .font(Theme.body(26))
                .foregroundStyle(Theme.textMuted)
        } else {
            Text("Réglage gardé sur cette télé.")
                .font(Theme.body(26))
                .foregroundStyle(Theme.textMuted)
        }
        parentalSection
    }

    @ViewBuilder
    private var parentalSection: some View {
        let parental = model.accounts.parental
        Text("Code parental")
            .font(Theme.body(30).weight(.semibold))
            .foregroundStyle(Theme.text)
            .padding(.top, 24)
        HStack(spacing: 16) {
            // Un seul bouton pour créer et changer : remplacé, il perdrait le focus au profit du rail.
            Button { parental.hasCode ? withCode(createCode) : createCode() } label: {
                Text(parental.hasCode ? "Changer le code" : "Créer un code")
            }
            .buttonStyle(PillButtonStyle())
            .focused($codeButtonFocused)
            if parental.hasCode {
                Button { withCode(removeCode) } label: { Text("Retirer le code") }
                    .buttonStyle(PillButtonStyle())
            }
        }
        Group {
            if parental.hasCode {
                Text("Sous une limite d'âge, le code est demandé pour la lever, passer sur un profil moins limité, gérer les profils, relier un compte ou se déconnecter. Code oublié : réinstalle l'appli.")
            } else {
                Text("Sans code, un enfant peut lever la limite ou changer de profil.")
            }
        }
        .font(Theme.body(26))
        .foregroundStyle(Theme.textMuted)
        .frame(maxWidth: 1100, alignment: .leading)
    }

    // MARK: Code parental

    private func withCode(_ action: @escaping () -> Void) {
        parentalRequest = ParentalRequest(kind: .verify, action: action)
    }

    private func createCode() {
        parentalRequest = ParentalRequest(kind: .create) {}
    }

    /// « Retirer le code » disparaît avec le code : le focus passe d'abord sur le
    /// bouton voisin, une fois rendu par la feuille, sinon il part dans le rail.
    private func removeCode() {
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(400))
            codeButtonFocused = true
            try? await Task.sleep(for: .milliseconds(100))
            model.accounts.parental.remove()
        }
    }

    /// Exécute `action`, après le code si le profil en cours est limité.
    private func ifUnlocked(_ action: @escaping () -> Void) {
        if model.accounts.parental.locks(limit: model.accounts.ageLimit) { withCode(action) } else { action() }
    }

    private func chooseLimit(_ value: Int) {
        guard !kidBusy, value != model.accounts.ageLimit else { return }
        if model.accounts.parental.guards(from: model.accounts.ageLimit, to: value) {
            withCode { applyLimit(value) }
        } else {
            applyLimit(value)
        }
    }

    private func applyLimit(_ value: Int) {
        guard !kidBusy else { return }
        kidBusy = true
        kidResult = nil
        // Tâche libre : menée au bout même si on quitte la page, sinon le
        // serveur aurait le réglage et la télé l'ancien.
        let accounts = model.accounts
        Task {
            let result = await accounts.setAgeLimit(value)
            kidResult = result
            kidBusy = false
        }
    }

    private var keyStatus: LocalizedStringKey {
        switch model.tmdbKeySource {
        case .user: "Ta clé personnelle est utilisée."
        case .embedded: "La clé de Movix est intégrée à l'appli. Tu peux la remplacer par la tienne."
        case .none: "Aucune clé : le catalogue ne peut pas se charger."
        }
    }

    private var keyAction: LocalizedStringKey {
        switch model.tmdbKeySource {
        case .user: "Changer la clé"
        case .embedded: "Utiliser ma clé"
        case .none: "Saisir la clé"
        }
    }

}

extension AppLanguage {
    var label: LocalizedStringKey {
        switch self {
        case .system: "Langue de la télé"
        case .fr: "Français"
        case .en: "English"
        }
    }
}

/// Saisie de la clé TMDB, vérifiée auprès de TMDB avant d'être gardée.
private struct TmdbKeySheet: View {
    let onAccepted: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var key = ""
    @State private var checking = false
    @State private var refused = false
    @State private var unreachable = false

    var body: some View {
        VStack(alignment: .leading, spacing: 32) {
            Text("Clé TMDB")
                .font(Theme.display(56))
            Text("Crée une clé gratuite (API v3) sur themoviedb.org, dans les paramètres de ton compte, rubrique API.")
                .font(Theme.body(28))
                .foregroundStyle(Theme.textMuted)
            TextField("Clé API v3", text: $key)
                .font(Theme.body(28))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .frame(maxWidth: 1000)
            if refused || unreachable {
                Text(refused ? "TMDB refuse cette clé. Vérifie-la puis réessaie." : "TMDB ne répond pas. Vérifie la connexion.")
                    .font(Theme.body(26))
                    .foregroundStyle(Theme.accent)
            }
            HStack(spacing: 24) {
                Button {
                    Task { await save() }
                } label: {
                    if checking { ProgressView() } else { Text("Tester et enregistrer") }
                }
                .buttonStyle(PillButtonStyle())
                .disabled(key.trimmingCharacters(in: .whitespaces).isEmpty || checking)
                if model.tmdbKeySource == .user {
                    Button(removeLabel) {
                        model.saveTmdbKey("")
                        dismiss()
                    }
                    .buttonStyle(PillButtonStyle())
                }
            }
        }
        .padding(80)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.background)
    }

    private var removeLabel: LocalizedStringKey {
        if Settings.embeddedTmdbKey != nil { return "Revenir à la clé de Movix" }
        return "Supprimer la clé"
    }

    private func save() async {
        checking = true
        refused = false
        unreachable = false
        defer { checking = false }
        let candidate = key.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            if try await model.api.validate(key: candidate) {
                model.saveTmdbKey(candidate)
                onAccepted()
                dismiss()
            } else {
                refused = true
            }
        } catch {
            unreachable = true
        }
    }
}

/// Saisie de la clé VIP, vérifiée par le serveur avant d'être gardée.
struct VipKeySheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var key = ""
    @State private var checking = false
    @State private var result: VipSubmitResult?

    var body: some View {
        VStack(alignment: .leading, spacing: 32) {
            Text("Clé VIP")
                .font(Theme.display(56))
            Text("La clé VIP de ton compte Movix, telle qu'elle apparaît sur le site.")
                .font(Theme.body(28))
                .foregroundStyle(Theme.textMuted)
            TextField("Clé VIP", text: $key)
                .font(Theme.body(28))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .frame(maxWidth: 1000)
            if let refusal {
                Text(refusal)
                    .font(Theme.body(26))
                    .foregroundStyle(Theme.accent)
            }
            Button {
                Task { await submit() }
            } label: {
                if checking { ProgressView() } else { Text("Vérifier et enregistrer") }
            }
            .buttonStyle(PillButtonStyle())
            .disabled(key.trimmingCharacters(in: .whitespaces).isEmpty || checking)
        }
        .padding(80)
    }

    private var refusal: LocalizedStringKey? {
        switch result {
        case .invalid: "Le serveur ne reconnaît pas cette clé."
        case .expired: "Cette clé a expiré."
        case .inactive: "Cette clé n'est plus active."
        case .unavailable: "Service temporairement indisponible."
        case .network: "Le serveur Movix ne répond pas. Vérifie la connexion."
        case .ok, nil: nil
        }
    }

    private func submit() async {
        checking = true
        defer { checking = false }
        let outcome = await model.submitVip(key)
        result = outcome
        if outcome == .ok { dismiss() }
    }
}
