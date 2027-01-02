import SwiftUI

/// « Qui regarde ? » : changer de profil, en créer un, modifier ou supprimer.
struct ProfilePickerScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss
    @State private var profiles: [LinkedProfile] = []
    @State private var loading = true
    /// Profil vers lequel l'appli bascule (attente du serveur).
    @State private var switchingTo: String?
    @State private var switchFailed = false
    @State private var managing = false
    @State private var editing: Editing?
    @State private var parentalRequest: ParentalRequest?
    /// Code parental donné pour cet écran : le serveur le redemande à chaque changement protégé.
    @State private var code: String?

    struct Editing: Identifiable {
        let id = UUID()
        let draft: ProfileDraft
    }

    private var currentId: String? { model.accounts.account?.profileId }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 26) {
                    subtitle.font(.subheadline).foregroundStyle(Ink.muted).multilineTextAlignment(.center)
                    if model.accounts.account == nil {
                        StateView(icon: "person.slash", title: "Plus de compte relié",
                                  detail: "La session de cet appareil a été supprimée depuis le site. Reconnecte-toi dans Profil.")
                    } else if profiles.isEmpty {
                        if loading { ProgressView().padding(60) } else {
                            StateView(icon: "wifi.slash", title: "Le serveur Movix ne répond pas", detail: "Vérifie ta connexion, puis réessaie.", action: "Réessayer") { Task { await load() } }
                        }
                    } else {
                        grid
                        if switchFailed { Text("Le serveur Movix ne répond pas. Réessaie dans un instant.").font(.subheadline).foregroundStyle(Theme.error) }
                        Button { managing ? (managing = false) : ifUnlocked { managing = true } } label: { Text(managing ? "Terminé" : "Gérer les profils") }
                            .buttonStyle(WideButtonStyle(primary: false))
                        Toggle("Demander au lancement", isOn: Binding(get: { model.profilePrompt }, set: { model.setProfilePrompt($0) }))
                            .tint(Theme.accent)
                    }
                }
                .foregroundStyle(.white)
                .padding(Ink.side)
            }
            .background(Ink.background)
            .navigationTitle(Text(managing ? "Gérer les profils" : "Qui regarde ?"))
            .toolbar { Button { dismiss() } label: { Label("Fermer", systemImage: "xmark") }.disabled(switchingTo != nil) }
        }
        .interactiveDismissDisabled(switchingTo != nil)
        .parentalGate($parentalRequest)
        .sheet(item: $editing) { editing in
            ProfileEditorScreen(draft: editing.draft, code: $code, deleteBlock: editing.draft.original.flatMap {
                ProfileRules.deleteBlock(profileId: $0.id, currentId: currentId, count: profiles.count)
            }) { Task { await load() } }
                .preferredColorScheme(.dark)
        }
        .task { await load() }
    }

    private var subtitle: Text {
        if managing { return Text("Choisis le profil à modifier. Les changements valent aussi sur le site.") }
        if model.accounts.currentProfileGone { return Text("Ton profil a été supprimé sur le site : choisis-en un autre.") }
        return Text("Reprise, historique et « À voir » suivent le profil choisi.")
    }

    private var grid: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: 16)], spacing: 24) {
            ForEach(profiles) { profile in
                Button { managing ? (editing = Editing(draft: .editing(profile))) : choose(profile) } label: { tile(profile) }
                    .buttonStyle(PressStyle())
            }
            // Le serveur garde cinq profils au plus.
            if profiles.count < ProfileRules.maxProfiles {
                Button { ifUnlocked { editing = Editing(draft: .new(others: profiles)) } } label: {
                    VStack(spacing: 10) {
                        Image(systemName: "plus").font(.system(size: 34, weight: .medium)).frame(width: 104, height: 104).background(Ink.card, in: Circle())
                        Text("Ajouter un profil").font(.subheadline.weight(.medium)).foregroundStyle(Ink.muted)
                    }
                }
                .buttonStyle(PressStyle())
            }
        }
        .disabled(switchingTo != nil)
    }

    private func tile(_ profile: LinkedProfile) -> some View {
        VStack(spacing: 10) {
            ProfileAvatar(profile: profile, siteHost: model.accounts.siteHost, size: 104)
                .overlay {
                    if managing || switchingTo == profile.id {
                        Circle().fill(.black.opacity(0.55))
                        if managing { Image(systemName: "pencil").font(.title) } else { ProgressView() }
                    }
                }
                .overlay { if profile.id == currentId { Circle().stroke(Theme.accent, lineWidth: 3).padding(-4) } }
                .overlay(alignment: .bottomTrailing) {
                    if let limit = profile.ageRestriction, limit > 0 {
                        Text(verbatim: "\(limit)+").font(.caption2.bold()).padding(.horizontal, 8).padding(.vertical, 3)
                            .background(Theme.accent, in: Capsule())
                            .accessibilityLabel(Text("Profil limité aux \(limit) ans"))
                    }
                }
            Text(verbatim: profile.name.isEmpty ? "—" : profile.name).font(.subheadline.weight(.semibold)).lineLimit(1)
            if profile.id == currentId { Text("Profil actuel").font(.caption).foregroundStyle(Ink.muted) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(profile.id == currentId ? .isSelected : [])
    }

    private func load() async {
        if profiles.isEmpty { profiles = model.accounts.profiles }
        loading = profiles.isEmpty
        if let fresh = try? await model.accounts.loadProfiles(), !Task.isCancelled, !fresh.isEmpty { profiles = fresh }
        loading = false
    }

    private func choose(_ profile: LinkedProfile) {
        guard switchingTo == nil else { return }
        if profile.id == currentId { return dismiss() }
        let limit = AgeRules.profileLimit(profile.ageRestriction)
        if model.accounts.parental.guards(from: model.accounts.ageLimit, to: limit) {
            parentalRequest = ParentalRequest(kind: .verify, lessLimited: true) { _ in switchTo(profile) }
        } else {
            switchTo(profile)
        }
    }

    /// Profil en cours limité : gérer les profils ou en créer un demande le code.
    private func ifUnlocked(_ action: @escaping () -> Void) {
        guard !managing, model.accounts.parental.locks(limit: model.accounts.ageLimit) else { return action() }
        parentalRequest = ParentalRequest(kind: .verify) { given in
            code = given
            action()
        }
    }

    private func switchTo(_ profile: LinkedProfile) {
        guard switchingTo == nil else { return }
        switchingTo = profile.id
        switchFailed = false
        Task {
            let done = await model.sync.switchProfile(profile)
            switchingTo = nil
            if done {
                // La page ouverte peut être interdite à ce profil : il part de l'accueil, comme sur le site.
                router.restart()
                dismiss()
            } else if model.accounts.account != nil {
                switchFailed = true
            }
        }
    }
}

/// Avatar, nom et limite d'âge d'un profil ; suppression d'un profil existant.
private struct ProfileEditorScreen: View {
    @State var draft: ProfileDraft
    @Binding var code: String?
    let deleteBlock: ProfileRules.DeleteBlock?
    let onSaved: () -> Void

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var busy: ProfileBusy?
    @State private var failure: ProfileFailure?
    @State private var deleting = false
    @State private var parentalRequest: ParentalRequest?
    @FocusState private var naming: Bool

    private var creating: Bool { draft.original == nil }

    var body: some View {
        NavigationStack {
            Form {
                SwiftUI.Section {
                    NavigationLink { AvatarPicker(current: $draft.avatar) } label: {
                        HStack(spacing: 16) {
                            ProfileAvatar(profile: draft.preview, siteHost: model.accounts.siteHost, size: 76)
                            Text("Changer l'avatar")
                        }
                    }
                }
                SwiftUI.Section("Nom") {
                    TextField("Nom du profil", text: $draft.name)
                        .focused($naming)
                        .onChange(of: draft.name) { _, now in
                            let clipped = ProfileRules.clip(now)
                            if clipped != now { draft.name = clipped }
                        }
                }
                SwiftUI.Section {
                    Picker("Restriction d'âge", selection: $draft.limit) {
                        ForEach(draft.choices, id: \.self) { value in
                            if value == 0 { Text("Aucune restriction").tag(value) } else { Text(verbatim: "\(value)+").tag(value) }
                        }
                    }
                } footer: { Text("Limite le contenu visible selon la classification d'âge.") }
                if let failure { Text(failure.text).foregroundStyle(Theme.error) }
                if let busy { HStack(spacing: 12) { ProgressView(); Text(busy.text) } }
                if !creating {
                    SwiftUI.Section {
                        Button("Supprimer le profil", role: .destructive) { deleting = true }.disabled(deleteBlock != nil)
                    } footer: {
                        switch deleteBlock {
                        case .current: Text("Le profil en cours d'utilisation ne peut pas être supprimé : passe d'abord sur un autre profil.")
                        case .last: Text("Le dernier profil du compte ne peut pas être supprimé.")
                        case nil: Text("Son historique et ses listes seront effacés partout.")
                        }
                    }
                }
            }
            .disabled(busy != nil)
            .onAppear { if creating, draft.name.isEmpty { naming = true } }
            .navigationTitle(Text(creating ? "Nouveau profil" : "Modifier le profil"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(creating ? "Créer le profil" : "Enregistrer", action: save)
                        .disabled(draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .interactiveDismissDisabled(busy != nil)
        .parentalGate($parentalRequest)
        .alert("Supprimer ce profil ?", isPresented: $deleting) {
            Button("Annuler", role: .cancel) {}
            Button("Supprimer", role: .destructive, action: delete)
        } message: { Text("« \(draft.original?.name ?? "") », son historique et ses listes seront effacés partout.") }
    }

    private func askCode(then action: @escaping () -> Void) {
        parentalRequest = ParentalRequest(kind: .verify) { given in
            code = given
            action()
        }
    }

    private func save() {
        guard busy == nil else { return }
        failure = nil
        busy = creating ? .creating : .saving
        Task {
            let result = if let original = draft.original {
                await model.accounts.updateProfile(original, name: draft.name, avatar: draft.avatar, limit: draft.limit, parentalCode: code)
            } else {
                await model.accounts.createProfile(name: draft.name, limit: draft.limit, avatar: draft.avatar, parentalCode: code)
            }
            finish(result.change, refused: creating ? .createRefused : .editRefused, retry: save)
        }
    }

    private func delete() {
        guard let target = draft.original, busy == nil else { return }
        failure = nil
        busy = .deleting
        Task {
            let change = await model.accounts.deleteProfile(target, parentalCode: code)
            finish(change, refused: .deleteRefused, retry: delete)
        }
    }

    private func finish(_ change: AccountManager.ProfileChange, refused: ProfileFailure, retry: @escaping () -> Void) {
        busy = nil
        switch change {
        case .ok:
            onSaved()
            dismiss()
        case .code: askCode(then: retry)
        case .refused: failure = refused
        case .network: failure = .network
        case .signedOut: dismiss()
        }
    }
}

/// Avatars du site, par plateforme puis par série.
private struct AvatarPicker: View {
    @Binding var current: String
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var group: Int?

    var body: some View {
        let groups = AvatarCatalog.groups
        let index = group ?? AvatarCatalog.locate(current)?.group ?? 0
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 24) {
                ChipRow {
                    ForEach(groups.indices, id: \.self) { at in
                        Chip(label: groups[at].name == AvatarCatalog.classics ? Text("Classiques") : Text(verbatim: groups[at].name), selected: at == index) { group = at }
                    }
                }
                if groups.indices.contains(index) {
                    ForEach(Array(groups[index].categories.enumerated()), id: \.offset) { _, category in
                        VStack(alignment: .leading, spacing: 12) {
                            BlockTitle(verbatim: category.name).padding(.horizontal, Ink.side)
                            ScrollView(.horizontal, showsIndicators: false) {
                                LazyHStack(spacing: 12) {
                                    ForEach(category.avatars, id: \.self) { path in
                                        Button { current = path; dismiss() } label: {
                                            RemoteImage(url: ProfileAvatar.url(path, siteHost: model.accounts.siteHost), maxPixel: 260, placeholder: Ink.waiting)
                                                .frame(width: 84, height: 84)
                                                .clipShape(Circle())
                                                .overlay { if path == current { Circle().stroke(Theme.accent, lineWidth: 3) } }
                                        }
                                        .buttonStyle(PressStyle())
                                        .accessibilityLabel(Text(verbatim: ((path as NSString).lastPathComponent as NSString).deletingPathExtension))
                                        .accessibilityAddTraits(path == current ? .isSelected : [])
                                    }
                                }
                                .padding(.horizontal, Ink.side)
                            }
                            .frame(height: 90)
                        }
                    }
                }
            }
            .padding(.vertical, 16)
        }
        .background(Ink.background)
        .navigationTitle(Text("Choisis un avatar"))
        .navigationBarTitleDisplayMode(.inline)
    }
}
