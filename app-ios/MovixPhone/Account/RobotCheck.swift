import SwiftUI

/// Vérification anti-robot du site, juste avant un envoi. Cloudflare ne la fait que dans une page web :
/// celle du site (`/app-check`) rend un jeton, que le serveur vérifie.
struct RobotCheck: View {
    let detail: LocalizedStringKey
    /// La page du site n'a pas répondu : faire la même chose sur le site.
    let onSite: () -> Void
    let onToken: (String) -> Void
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var ready = false
    @State private var failed = false
    @State private var done = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Vérification").font(.title3.bold()).accessibilityAddTraits(.isHeader)
                Spacer()
                RoundButton(title: "Fermer", icon: "xmark") { dismiss() }
            }
            Text(failed ? "La vérification ne répond pas. Tu peux continuer sur le site." : detail)
                .font(.subheadline).foregroundStyle(Ink.soft).fixedSize(horizontal: false, vertical: true)
            if failed {
                Button("Continuer sur le site") { dismiss(); onSite() }.buttonStyle(WideButtonStyle())
            } else {
                SitePage(url: SiteLink.page("app-check", host: model.accounts.siteHost), key: nil, onFail: { failed = true }, onMessage: receive)
                    .frame(height: 80)
                    .opacity(ready ? 1 : 0)
                    .overlay { if !ready { ProgressView() } }
            }
            Button("Annuler") { dismiss() }.buttonStyle(WideButtonStyle(primary: false))
        }
        .foregroundStyle(.white)
        .padding(16)
        .frame(maxHeight: .infinity, alignment: .top)
        .presentationDetents([.height(330)])
        .presentationDragIndicator(.visible)
        .presentationBackground(Ink.card)
        .task {
            // Un site sans cette page affiche autre chose, sans erreur : seul son silence le dit.
            try? await Task.sleep(for: .seconds(10))
            if !Task.isCancelled, !ready { failed = true }
        }
    }

    private func receive(_ message: [String: String]) {
        ready = true
        guard !done, message["type"] == "token", let token = message["token"], !token.isEmpty else { return }
        done = true
        dismiss()
        onToken(token)
    }
}
