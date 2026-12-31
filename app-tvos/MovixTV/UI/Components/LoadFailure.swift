import SwiftUI

/// Page injoignable, sous son titre et ses boutons : le même petit message partout et sur toutes les télés.
/// Sans rien au-dessus, c'est `MessageView`.
struct LoadFailure: View {
    let title: LocalizedStringKey
    let retry: () -> Void
    @Environment(\.rootFocus) private var rootFocus

    init(_ title: LocalizedStringKey, retry: @escaping () -> Void) {
        self.title = title
        self.retry = retry
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            Text(title)
                .font(Theme.display(34))
                .foregroundStyle(Theme.text)
            Text("Vérifie la connexion de la télé, puis réessaie.")
                .font(Theme.body(27))
                .foregroundStyle(Color(hex: 0xD2D2CE))
            Button(action: retry) { Text("Réessayer") }
                .buttonStyle(PillButtonStyle())
                .prefersRootFocus(true, in: rootFocus)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // Bas, depuis n'importe quel bouton au-dessus, atteint « Réessayer ».
        .focusSection()
    }
}

/// Page dont l'âge du profil cache tous les titres.
struct NothingForProfile: View {
    var body: some View {
        Text("Rien pour ce profil ici.").font(Theme.body(30)).foregroundStyle(Theme.textMuted)
    }
}
