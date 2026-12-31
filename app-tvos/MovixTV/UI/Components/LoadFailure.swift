import SwiftUI

/// Page injoignable : le même petit message à gauche, partout et sur toutes les télés.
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

    /// Seul sur la page, sans titre ni boutons au-dessus.
    func alone(leading: CGFloat) -> some View {
        padding(.leading, leading)
            .padding(.top, 300)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}
