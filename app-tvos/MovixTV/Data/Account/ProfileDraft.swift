import SwiftUI

/// Formulaire d'un profil, gardé par « Qui regarde ? » pendant le choix de
/// l'avatar. `original` : le profil modifié, `nil` pour un nouveau profil.
struct ProfileDraft: Equatable {
    let original: LinkedProfile?
    var name: String
    var avatar: String
    var limit: Int

    /// Limites proposées : aucune, 7+, 12+, 16+, et celle du profil si elle a été posée ailleurs (18+).
    var choices: [Int] {
        AgeRules.choicesFor(original.map { AgeRules.profileLimit($0.ageRestriction) })
    }

    /// Profil montré par l'avatar de l'éditeur (couleur des initiales : celle du profil).
    var preview: LinkedProfile {
        LinkedProfile(id: original?.id ?? "new", name: name, avatar: avatar.isEmpty ? nil : avatar, ageRestriction: limit)
    }

    static func editing(_ profile: LinkedProfile) -> ProfileDraft {
        ProfileDraft(original: profile, name: profile.name, avatar: profile.avatar ?? "",
                     limit: AgeRules.profileLimit(profile.ageRestriction))
    }

    /// Nouveau profil : nom à remplir, un avatar que les autres n'ont pas, sans limite d'âge (on peut tout changer).
    static func new(others: [LinkedProfile]) -> ProfileDraft {
        ProfileDraft(original: nil, name: "", avatar: ProfileRules.newProfileAvatar(taken: others.map(\.avatar)),
                     limit: ProfileRules.newProfileLimit)
    }
}

/// Envoi au serveur en cours, dit sous le formulaire.
enum ProfileBusy {
    case creating, saving, deleting

    var text: LocalizedStringKey {
        switch self {
        case .creating: "Création du profil…"
        case .saving: "Enregistrement…"
        case .deleting: "Suppression du profil…"
        }
    }
}

/// Dernier échec d'un réglage de profil.
enum ProfileFailure {
    case createRefused, editRefused, deleteRefused, network

    var text: LocalizedStringKey {
        switch self {
        case .createRefused: "Le serveur a refusé ce profil : nom non accepté, ou cinq profils déjà."
        case .editRefused: "Le serveur a refusé ces changements : nom non accepté, ou profil supprimé entre-temps. Rien n'a changé."
        case .deleteRefused: "Le serveur a refusé la suppression. Rien n'a changé."
        case .network: "Le serveur Movix ne répond pas. Rien n'a changé : réessaie dans un instant."
        }
    }
}
