import SwiftUI

extension WatchParty {
    /// Ce que le salon a à dire maintenant, une phrase par ligne.
    func news(in language: AppLanguage) -> [Text] {
        var all: [Text] = []
        if status == .reconnecting { all.append(Text("Connexion au salon perdue, nouvel essai…")) }
        if skipped, room.mode == .synchro { all.append(Text("Le salon ne t'attend plus : ton lecteur se recale sur les autres.")) }
        if awaiting { all.append(Text("En attente du salon")) }
        if let gap {
            let text = PartySync.gapText(Double(gap))
            all.append(gap > 0 ? Text("Tu es à \(text) du salon (en retard)") : Text("Tu es à \(text) du salon (en avance)"))
        }
        if let vote, voteLeft > 0 {
            all.append(Text("\(vote.nickname) demande une pause de \(PartySync.gapText(Double(vote.seconds))) · encore \(voteLeft) s"))
        }
        if pauseLeft > 0 { all.append(Text("Pause : reprise dans \(PartySync.gapText(Double(pauseLeft)))")) }
        if resumeIn > 0 { all.append(Text("Reprise dans \(resumeIn) s")) }
        if waitedFor {
            all.append(Text("Le salon attend que ta vidéo charge…"))
        } else if !waitingFor.isEmpty {
            all.append(Text("Le salon attend \(L10n.names(waitingFor.map(\.nickname), in: language))"))
        }
        all += reactions.map { Text(verbatim: "\($0.emoji)  \($0.nickname)") }
        if isHost, let request = requests.first { all.append(Text("\(request.nickname) demande les commandes")) }
        return all
    }
}

/// Fin d'un salon, et salon perdu qu'on peut retrouver pendant une minute.
struct PartyFollow: ViewModifier {
    let controller: PlayerController
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        content
            .onChange(of: model.party?.status) { _, status in
                guard case .ended(let ending) = status else { return }
                controller.show(ending.text)
                let dropped = ending == .dropped ? model.party : nil
                model.leaveParty()
                model.partyLost = dropped
            }
            .task(id: model.partyLost.map { ObjectIdentifier($0) }) {
                guard model.partyLost != nil else { return }
                try? await Task.sleep(for: .seconds(60))
                if !Task.isCancelled { model.partyLost = nil }
            }
            // Le salon perdu passait un autre titre.
            .onChange(of: controller.target.request) { old, new in
                if !old.sameTitle(as: new) { model.partyLost = nil }
            }
            .onDisappear { model.partyLost = nil }
    }
}
