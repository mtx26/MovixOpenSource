import SwiftUI

/// Où vont les messages quand l'iPhone est couché : sur l'image, à côté, nulle part.
enum PartyChatPlace: String {
    case over, side, hidden

    var next: Self {
        switch self {
        case .over: .side
        case .side: .hidden
        case .hidden: .over
        }
    }

    var label: LocalizedStringKey {
        switch self {
        case .over: "Messages sur la vidéo"
        case .side: "Messages à côté"
        case .hidden: "Messages masqués"
        }
    }

    var icon: String {
        switch self {
        case .over: "bubble.left.fill"
        case .side: "sidebar.right"
        case .hidden: "bubble.left"
        }
    }
}

/// Chat du salon, avec le champ pour écrire et les réactions.
struct PartyChat: View {
    let party: WatchParty

    var body: some View {
        VStack(spacing: 10) {
            ScrollView {
                if party.heard.isEmpty { Text("Aucun message. Écris le premier !").font(.subheadline).foregroundStyle(Ink.muted).padding(.top, 30) }
                LazyVStack(spacing: 8) { ForEach(party.heard) { PartyBubble(party: party, message: $0) } }.padding(.top, 10)
            }
            .defaultScrollAnchor(.bottom)
            .scrollDismissesKeyboard(.interactively)
            PartyField(party: party)
        }
        .padding(.horizontal, 12)
        .foregroundStyle(.white)
    }
}

private struct PartyBubble: View {
    let party: WatchParty
    let message: PartyMessage
    var solid = true
    @Environment(AppModel.self) private var model

    var body: some View {
        let text = PartyMessage.plain(model.language.resolved == .en ? message.textEn ?? message.text : message.text)
        if message.isSystem {
            Text(verbatim: text).font(.caption).foregroundStyle(Ink.muted).multilineTextAlignment(.center).frame(maxWidth: .infinity)
        } else {
            let mine = party.isMine(message)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: mine ? String(localized: "Toi", bundle: L10n.bundle) : message.senderNickname).font(.caption.weight(.semibold)).foregroundStyle(mine ? .white : Ink.muted)
                Text(verbatim: text).font(.subheadline)
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(mine ? AnyShapeStyle(Theme.accent) : solid ? AnyShapeStyle(Ink.card) : AnyShapeStyle(.black.opacity(0.65)), in: RoundedRectangle(cornerRadius: 14))
            .contextMenu {
                if !mine { Button { party.muted.insert(message.senderId) } label: { Label("Masquer les messages de \(message.senderNickname)", systemImage: "eye.slash") } }
                if party.isHost { Button(role: .destructive) { party.delete(message) } label: { Label("Supprimer ce message", systemImage: "trash") } }
            }
            .frame(maxWidth: .infinity, alignment: mine ? .trailing : .leading)
            .accessibilityElement(children: .combine)
        }
    }
}

private struct PartyField: View {
    let party: WatchParty
    @State private var text = ""

    var body: some View {
        if party.canChat {
            HStack(spacing: 4) {
                TextField("Message", text: $text)
                    .submitLabel(.send)
                    .onSubmit(send)
                    .onChange(of: text) { if text.count > WatchParty.longestMessage { text = String(text.prefix(WatchParty.longestMessage)) } }
                Menu { ForEach(WatchParty.emojis, id: \.self) { emoji in Button(emoji) { party.react(emoji) } } } label: {
                    Image(systemName: "heart").frame(width: 44, height: 44)
                }
                .accessibilityLabel(Text("Réagir"))
                Button(action: send) { Image(systemName: "paperplane.fill").frame(width: 40, height: 40).background(Theme.accent, in: Circle()) }
                    .disabled(text.trimmingCharacters(in: .whitespaces).isEmpty)
                    .accessibilityLabel(Text("Envoyer"))
            }
            .padding(.leading, 14).padding(.trailing, 4)
            .frame(minHeight: 50)
            .background(.black.opacity(0.5), in: RoundedRectangle(cornerRadius: 16))
            .background(Ink.card, in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(Ink.line))
            // Gardé si le chat se ferme ou change de place.
            .onAppear { text = party.draft }
            .onChange(of: text) { party.draft = text }
        } else {
            Text("Le chat est désactivé").font(.footnote).foregroundStyle(Ink.muted).frame(minHeight: 44)
        }
    }

    private func send() {
        party.say(text)
        text = ""
    }
}

/// Couché : un message reçu reste 8 secondes sur l'image ; commandes ouvertes, les derniers et le champ.
struct PartyBubbles: View {
    let party: WatchParty
    let open: Bool
    @State private var recent: [PartyMessage] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(open ? Array(party.heard.suffix(3)) : recent) { PartyBubble(party: party, message: $0, solid: false).transition(.opacity) }
            if open { PartyField(party: party) }
        }
        .animation(.easeOut(duration: 0.25), value: recent)
        .onChange(of: party.heard) { old, new in
            let known = Set(old.map(\.id))
            // L'historique du salon arrive d'un coup : seul ce qui vient d'être dit s'affiche.
            let fresh = new.filter { !known.contains($0.id) && !party.isMine($0) && party.serverNow - $0.timestamp < 20_000 }
            guard !fresh.isEmpty else { return }
            recent = Array((recent + fresh).suffix(4))
            Task {
                try? await Task.sleep(for: .seconds(8))
                recent.removeAll { message in fresh.contains { $0.id == message.id } }
            }
        }
    }
}
