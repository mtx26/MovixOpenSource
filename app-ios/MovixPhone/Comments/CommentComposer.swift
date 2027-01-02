import SwiftUI

/// Champ d'écriture, en bas de la fiche tant que ses commentaires sont ouverts.
struct CommentComposer: View {
    @Bindable var thread: CommentThread
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @Environment(\.openURL) private var openURL
    @State private var checking = false
    @FocusState private var typing: Bool

    /// Longueur comptée comme le serveur.
    private var length: Int { thread.text.utf16.count }
    private var limited: Bool { thread.answering == nil && thread.limits?.reached == true }

    var body: some View {
        Group {
            if model.accounts.account == nil {
                Button("Connecte-toi pour commenter") { router.overlay = .link }.buttonStyle(WideButtonStyle())
            } else {
                field
            }
        }
        .padding(.horizontal, Ink.side)
        .padding(.bottom, 8)
        .onChange(of: thread.answering) { if thread.answering != nil { typing = true } }
        .sheet(isPresented: $checking) {
            RobotCheck(detail: "On vérifie que tu n'es pas un robot. Ton commentaire part juste après.") {
                // Le texte n'est pas perdu : il se colle sur le site.
                UIPasteboard.general.string = thread.text
                openURL(SiteLink.title(thread.item, host: model.accounts.siteHost))
            } onToken: { token in
                Task { await thread.send(token) }
            }
            .environment(\.locale, model.language.locale)
        }
    }

    private var field: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let target = thread.answering {
                HStack {
                    Text("Réponse à @\(target.username)").font(.subheadline.weight(.semibold)).lineLimit(1)
                    Spacer()
                    Button { thread.answering = nil } label: { Image(systemName: "xmark").frame(width: 44, height: 32) }
                        .accessibilityLabel(Text("Annuler la réponse"))
                }
                .foregroundStyle(Ink.soft)
            }
            HStack {
                Chip(label: Text("Spoiler"), icon: thread.spoiler ? "eye.slash.fill" : "eye.slash", selected: thread.spoiler) { thread.spoiler.toggle() }
                Spacer()
                note.font(.caption).foregroundStyle(limited || length > CommentThread.maxLength ? Theme.error : Ink.muted).multilineTextAlignment(.trailing)
            }
            HStack(alignment: .bottom, spacing: 10) {
                TextField(text: $thread.draft, axis: .vertical) {
                    Text(thread.answering != nil ? "Écrire une réponse" : thread.item.type == .tv ? "Qu'as-tu pensé de cette série ?" : "Qu'as-tu pensé de ce film ?")
                }
                .lineLimit(1...4)
                .focused($typing)
                .accessibilityIdentifier("comment-field")
                .padding(.horizontal, 6).padding(.vertical, 10)
                Button {
                    typing = false
                    checking = true
                } label: {
                    Group { if thread.sending { ProgressView() } else { Image(systemName: "paperplane.fill").font(.system(size: 17, weight: .medium)) } }
                        .foregroundStyle(.white).frame(width: 44, height: 44).background(Theme.accent, in: Circle())
                }
                .buttonStyle(PressStyle())
                .accessibilityLabel(Text("Envoyer"))
                .disabled(blocked).opacity(blocked ? 0.45 : 1)
            }
        }
        .foregroundStyle(.white)
        .padding(10)
        .background(Ink.card, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Ink.line))
    }

    private var blocked: Bool { length == 0 || length > CommentThread.maxLength || limited || thread.sending }

    private var note: Text {
        if length > CommentThread.maxLength - 100 { return Text(verbatim: "\(length)/\(CommentThread.maxLength)") }
        guard thread.answering == nil, let limits = thread.limits, let title = limits.movieLimit, let hour = limits.hourLimit else { return Text(verbatim: "") }
        return Text("Limite : \(limits.movieCount)/\(title) ici, \(limits.hourCount)/\(hour) cette heure")
    }
}
