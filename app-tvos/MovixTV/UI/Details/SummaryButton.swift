import SwiftUI

/// Résumé sur trois lignes. OK l'ouvre en entier ; caché par l'anti-spoil (`secret`), OK le montre d'abord.
struct SummaryButton: View {
    let item: MediaItem
    let secret: Bool
    @State private var shown = false
    @State private var open = false

    var body: some View {
        let hidden = secret && !shown
        Button { if hidden { shown = true } else { open = true } } label: {
            Group {
                if hidden {
                    HStack(spacing: 18) {
                        Image(systemName: "eye.slash").font(.system(size: 32))
                        VStack(alignment: .leading, spacing: 4) { Text("Résumé caché"); Text("Montrer le résumé") }
                    }
                } else {
                    Text(verbatim: item.overview).lineLimit(3)
                }
            }
            .font(Theme.body(27))
            .multilineTextAlignment(.leading)
        }
        .buttonStyle(MessageButtonStyle())
        .frame(width: 968, alignment: .leading)
        // Le texte reste aligné sur le titre : le fond blanc du focus déborde autour.
        .padding(.leading, -24)
        .padding(.vertical, -18)
        .fullScreenCover(isPresented: $open) {
            // Rien à choisir : OK ou Menu ferme.
            Button { open = false } label: {
                VStack(alignment: .leading, spacing: 28) {
                    Text(verbatim: item.title).font(Theme.display(44)).lineLimit(2).foregroundStyle(Theme.text)
                    Text(verbatim: item.overview).font(Theme.body(item.overview.count > 900 ? 22 : 27)).foregroundStyle(Theme.textSoft)
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(BareButtonStyle())
            .dialogBox()
            .followsReducedMotion()
        }
    }
}

private struct BareButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.label }
}
