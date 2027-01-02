import SwiftUI

/// Passage proposé par un membre, pas encore validé. Mêmes règles que `segmentConsensus.ts` du site.
nonisolated struct SegmentProposal: Identifiable, Equatable, Sendable {
    let id: String
    let kind: SegmentKind
    let start: Double
    let end: Double

    /// Temps laissé pour répondre après la fin du passage.
    private static let grace = 10.0

    /// Propositions de la réponse `api/segments` sur lesquelles la personne peut encore donner son avis.
    static func open(_ answer: String?, stored: String?) -> [SegmentProposal] {
        guard let root = Library.json(answer) as? [String: Any], root["canContribute"] as? Bool == true,
              (Library.json(stored) as? [String: Any])?["showCommunityProposals"] as? Bool != false else { return [] }
        return (root["community"] as? [[String: Any]] ?? []).compactMap { raw in
            guard raw["adopted"] as? Bool != true, raw["isMine"] as? Bool != true, raw["myVote"] as? Double ?? 0 == 0,
                  let id = raw["id"] as? String, let kind = (raw["type"] as? String).flatMap(SegmentKind.init),
                  let start = raw["startMs"] as? Double, let end = raw["endMs"] as? Double else { return nil }
            return SegmentProposal(id: id, kind: kind, start: start / 1000, end: end / 1000)
        }
    }

    /// Celle dont on parle à `t` : le passage en cours, sinon celui qui vient de finir s'il a été `seen` jusqu'au bout.
    static func asked(_ list: [SegmentProposal], at t: Double, seen: String?) -> SegmentProposal? {
        list.first { t >= $0.start && t < $0.end } ?? list.last { $0.id == seen && t >= $0.end && t < $0.end + grace }
    }
}

extension SegmentKind {
    var label: LocalizedStringKey {
        switch self {
        case .intro: "Intro"
        case .recap: "Résumé"
        case .outro: "Générique de fin"
        case .credits: "Crédits"
        case .preview: "Aperçu du prochain épisode"
        }
    }
}

/// Question posée pendant la lecture sur un passage proposé.
@Observable
final class SegmentVotes {
    private var answer: String?
    private var open: [SegmentProposal] = []
    private var seen: String?
    private(set) var asked: SegmentProposal?
    private(set) var busy = false
    private(set) var problem: LocalizedStringKey?
    var reporting = false { didSet { problem = nil } }

    /// `shown` : la question est à l'écran.
    func follow(_ controller: PlayerController, from old: Double, shown: Bool) {
        let t = controller.position
        if controller.segmentsAnswer != answer {
            answer = controller.segmentsAnswer
            open = SegmentProposal.open(answer, stored: controller.libraryValues[SkipSettings.key])
        }
        // Un saut : la fin du passage n'a pas été vue.
        if abs(t - old) > 5 { seen = nil }
        let next = SegmentProposal.asked(open, at: t, seen: seen)
        if next != asked { (asked, reporting) = (next, false) }
        if shown, let next, t < next.end { seen = next.id }
    }

    func close(_ proposal: SegmentProposal) {
        open.removeAll { $0.id == proposal.id }
        if asked == proposal { (asked, reporting) = (nil, false) }
    }

    func vote(_ right: Bool, _ proposal: SegmentProposal, _ controller: PlayerController) async {
        await send(proposal, controller, thanks: String(localized: "Merci pour ton avis.", bundle: L10n.bundle),
                   refused: { $0 == .http(404) ? "Cette proposition n'existe plus." : "Le vote n'a pas pu être enregistré." }) { api, account in
            _ = try await api.send("POST", "api/segments/community/\(proposal.id)/vote", body: ["value": right ? 1 : -1], token: account.token)
        }
    }

    func report(_ reason: String, _ proposal: SegmentProposal, _ controller: PlayerController) async {
        await send(proposal, controller, thanks: String(localized: "Signalement transmis à la modération.", bundle: L10n.bundle),
                   refused: { _ in "Signalement impossible. Réessaie." }) { api, account in
            _ = try await api.send("POST", "api/comments/report", body: [
                "targetType": "segment", "targetId": proposal.id, "reason": reason, "profileId": account.profileId,
            ], token: account.token)
        }
    }

    private func send(_ proposal: SegmentProposal, _ controller: PlayerController, thanks: String, refused: (AccountError?) -> LocalizedStringKey,
                      _ action: (AccountApi, Account) async throws -> Void) async {
        let accounts = controller.model.accounts
        guard !busy, let account = accounts.account else { return }
        (busy, problem) = (true, nil)
        defer { busy = false }
        do {
            try await action(accounts.api, account)
        } catch AccountError.http(409) {
            // Déjà signalé par ce compte : c'est fait.
        } catch {
            accounts.leaveIfRevoked(error, token: account.token)
            if asked == proposal { problem = error as? AccountError == .sessionRevoked ? "Connecte-toi pour voter." : refused(error as? AccountError) }
            return
        }
        close(proposal)
        controller.show(thanks)
    }
}

/// « Le passage en cours est-il bien « Intro » ? »
struct SegmentVoteCard: View {
    let votes: SegmentVotes
    let proposal: SegmentProposal
    let controller: PlayerController

    private static let reasons: [(id: String, label: LocalizedStringKey)] = [("wrong_timestamp", "Horodatage faux"), ("spam", "Spam"), ("other", "Autre")]

    var body: some View {
        let name = Text(proposal.kind.label)
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 0) {
                VStack(alignment: .leading, spacing: 4) {
                    Group {
                        if votes.reporting { Text("Pourquoi signaler cette proposition ?") }
                        else if controller.position < proposal.end { Text("Le passage en cours est-il bien « \(name) » ?") }
                        else { Text("Le passage qui vient de finir était-il bien « \(name) » ?") }
                    }
                    .font(.subheadline.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
                    Text(verbatim: "\(clock(proposal.start)) → \(clock(proposal.end))").font(.caption.monospacedDigit()).foregroundStyle(Ink.muted)
                }
                .padding(.top, 12)
                Spacer(minLength: 4)
                if !votes.reporting { icon("Signaler cette proposition", "flag") { votes.reporting = true } }
                icon(votes.reporting ? "Annuler" : "Fermer", "xmark") { if votes.reporting { votes.reporting = false } else { votes.close(proposal) } }
            }
            HStack(spacing: 8) {
                if votes.reporting {
                    ForEach(Self.reasons, id: \.id) { reason in
                        Chip(label: Text(reason.label)) { Task { await votes.report(reason.id, proposal, controller) } }
                    }
                } else {
                    answer("Oui", "hand.thumbsup", true)
                    answer("Non", "hand.thumbsdown", false)
                }
            }
            .disabled(votes.busy)
            .padding(.trailing, 12)
            if let problem = votes.problem { Text(problem).font(.caption).foregroundStyle(Theme.error) }
        }
        .padding(.leading, 16).padding(.bottom, 12)
        .frame(width: 330)
        .background(Ink.card.opacity(0.95))
        .overlay(alignment: .leading) { Color(hex: SegmentMark.color(proposal.kind, stored: controller.libraryValues[SkipSettings.key])).frame(width: 4) }
        .clipShape(RoundedRectangle(cornerRadius: Ink.corner))
        .contentShape(.rect)
        // Un toucher à côté des boutons ne doit pas montrer ou cacher les commandes.
        .onTapGesture {}
        .accessibilityElement(children: .contain)
    }

    private func answer(_ title: LocalizedStringKey, _ icon: String, _ right: Bool) -> some View {
        Button { Task { await votes.vote(right, proposal, controller) } } label: { Label(title, systemImage: icon) }
            .buttonStyle(WideButtonStyle(primary: right))
    }

    private func icon(_ title: LocalizedStringKey, _ name: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: name).font(.subheadline).foregroundStyle(Ink.muted).frame(width: 44, height: 44).contentShape(.rect) }
            .accessibilityLabel(Text(title))
    }
}
