import SwiftUI

extension LocalizedStringKey {
    /// Titre bloqué par la limite d'âge : même phrase sur la fiche et dans le lecteur, et que sur le site.
    static func blocked(age: Int?, limit: Int) -> LocalizedStringKey {
        if let age {
            "Ce contenu est classé \(age)+ et n'est pas disponible pour le profil actuel (\(limit)+)."
        } else {
            "Ce contenu n'a pas de classification d'âge et n'est pas disponible pour le profil actuel (\(limit)+)."
        }
    }
}
