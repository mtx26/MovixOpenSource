import SwiftUI

/// Dernière rangée de la fiche, en lecture seule ; rien si personne n'a écrit. Ouvrir un spoiler le montre.
struct CommentsRow: View {
    let item: MediaItem
    @Environment(AppModel.self) private var model
    @State private var found: (all: [MovixComment], total: Int)?
    @State private var open: MovixComment?

    private var shown: Bool { MovixComment.shown(model.store.values, ageLimit: model.accounts.ageLimit) }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Layout.rowTitleSpacing) {
            if shown, let found, !found.all.isEmpty {
                HStack(alignment: .firstTextBaseline, spacing: 20) {
                    RowTitle(text: Text("Commentaires"))
                        .padding(.leading, -Theme.Layout.contentLeading)
                    Text(found.total, format: .number).font(Theme.body(25, weight: .medium)).foregroundStyle(Theme.textMuted)
                }
                ScrollView(.horizontal) {
                    LazyHStack(spacing: Theme.Layout.rowSpacing) {
                        ForEach(found.all) { comment in
                            Button { open = comment } label: { CommentCard(comment: comment) }
                                .buttonStyle(CardButtonStyle())
                        }
                    }
                    .padding(.vertical, 20)
                }
                .scrollClipDisabled()
            }
        }
        .focusSection()
        .task(id: shown) {
            if shown, found == nil { found = try? await model.accounts.api.comments(type: item.type, id: item.id) }
        }
        .fullScreenCover(item: $open) { comment in
            CommentThread(comment: comment)
                .dialogBox()
                .followsReducedMotion()
        }
    }
}

private struct CommentCard: View {
    let comment: MovixComment
    @Environment(\.cardState) private var state

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            CommentAuthor(comment: comment)
            Spacer(minLength: 0)
            if comment.spoiler {
                HiddenSpoiler()
            } else {
                Text(verbatim: comment.text).font(Theme.body(25)).lineLimit(3)
            }
            Spacer(minLength: 0)
            CommentCounts(comment: comment)
        }
        .multilineTextAlignment(.leading)
        .foregroundStyle(Theme.text, Theme.textMuted)
        .padding(28)
        .frame(width: 620, height: 300, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Theme.Layout.cornerRadius).fill(Theme.surface))
        .cardFocusEffect(state)
        .accessibilityElement(children: .combine)
    }
}

/// Le commentaire en entier et ses réponses ; Menu ferme.
private struct CommentThread: View {
    let comment: MovixComment
    @Environment(AppModel.self) private var model
    @State private var replies: [MovixComment]?
    @State private var failed = false
    @State private var revealed: Set<Int> = []
    @State private var height: CGFloat = 200

    var body: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 8) {
                message(comment, hidden: false) {}
                if failed {
                    Text("Les réponses n'ont pas pu être chargées.").font(Theme.body(27)).foregroundStyle(Theme.textSoft).padding(24)
                } else if replies == nil {
                    ProgressView().frame(maxWidth: .infinity).padding(24)
                }
                if let replies, !replies.isEmpty {
                    Text("^[\(comment.replies) réponse](inflect: true)")
                        .font(Theme.body(25, weight: .semibold)).foregroundStyle(Theme.textMuted)
                        .padding(.leading, 24).padding(.vertical, 12)
                    ForEach(replies) { reply in
                        message(reply, hidden: reply.spoiler && !revealed.contains(reply.id)) { revealed.insert(reply.id) }
                    }
                }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        }
        // La boîte suit son contenu, sans dépasser l'écran.
        .frame(height: min(height, 820))
        .task {
            guard comment.replies > 0 else { return replies = [] }
            do { replies = try await model.accounts.api.replies(to: comment.id) } catch { failed = !Task.isCancelled }
        }
    }

    private func message(_ comment: MovixComment, hidden: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 12) {
                CommentAuthor(comment: comment)
                if hidden {
                    HiddenSpoiler()
                } else {
                    // Un long texte passe en petit : il tient en entier à l'écran.
                    Text(verbatim: comment.text).font(Theme.body(comment.text.count > 600 ? 22 : 27))
                }
                if comment.likes > 0 || comment.replies > 0 { CommentCounts(comment: comment) }
            }
            .multilineTextAlignment(.leading)
        }
        .buttonStyle(MessageButtonStyle())
    }
}

/// Une ligne de la boîte : blanche et texte noir au focus.
struct MessageButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Line(label: configuration.label) }

    private struct Line: View {
        let label: ButtonStyleConfiguration.Label
        @Environment(\.isFocused) private var focused

        var body: some View {
            label
                .foregroundStyle(focused ? Theme.background : Theme.text, focused ? Theme.background.opacity(0.75) : Theme.textMuted)
                .padding(.horizontal, 24)
                .padding(.vertical, 18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 20).fill(focused ? Theme.text : .clear))
        }
    }
}

private struct CommentAuthor: View {
    let comment: MovixComment
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: 16) {
            ProfileAvatar(profile: LinkedProfile(id: comment.author, name: comment.author, avatar: comment.avatar), siteHost: model.accounts.siteHost, size: 36)
            Text(verbatim: comment.author).fontWeight(.semibold)
            if comment.admin || comment.vip {
                // Pas `Badge` : son texte blanc se perdrait sur la ligne blanche du focus.
                Text(comment.admin ? "Admin" : "VIP").font(Theme.body(20, weight: .bold))
                    .padding(.horizontal, 12).padding(.vertical, 5)
                    .background(RoundedRectangle(cornerRadius: 8).fill(.primary.opacity(0.12)))
            }
            age.foregroundStyle(.secondary).layoutPriority(1)
        }
        .font(Theme.body(24))
        .lineLimit(1)
    }

    private var age: Text {
        switch TimeAgo.of(comment.at) {
        case .now: Text("à l'instant")
        case .minutes(let n): Text("il y a \(n) min")
        case .hours(let n): Text("il y a \(n) h")
        case .days(let n): Text("il y a \(n) j")
        case .date: Text(Date(timeIntervalSince1970: comment.at / 1000), format: .dateTime.day().month(.abbreviated).year().locale(L10n.locale))
        }
    }
}

private struct CommentCounts: View {
    let comment: MovixComment

    var body: some View {
        HStack(spacing: 20) {
            if comment.likes > 0 { HStack(spacing: 8) { Image(systemName: "heart"); Text(comment.likes, format: .number) } }
            if comment.replies > 0 { Text("^[\(comment.replies) réponse](inflect: true)") }
        }
        .font(Theme.body(24))
        .foregroundStyle(.secondary)
    }
}

private struct HiddenSpoiler: View {
    var body: some View {
        HStack(spacing: 18) {
            Image(systemName: "eye.slash").font(.system(size: 32))
            VStack(alignment: .leading, spacing: 4) { Text("Contenu spoiler"); Text("OK pour le révéler") }
        }
        .font(Theme.body(25))
        .foregroundStyle(.secondary)
    }
}
