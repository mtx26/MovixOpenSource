import SwiftUI

/// Connexion : le compte reste sur le site. L'appli montre un code, la page du site l'accepte.
/// Même échange que sur les télés ; ici la page s'ouvre sur le même appareil.
struct LinkScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var start: LinkStart?
    @State private var page: URL?
    @State private var expiresAt: Date?
    @State private var failed = false
    /// Chaque nouvelle valeur demande un nouveau code (expiration, échec).
    @State private var generation = 0
    /// Code parental donné, ou pas demandé : vaut pour toute la feuille.
    @State private var unlocked = false
    @State private var parentalRequest: ParentalRequest?

    /// Profil limité : relier un autre compte lèverait sa limite. Contrôlé ici, quel que soit le bouton qui ouvre la feuille.
    private var closed: Bool { !unlocked && model.accounts.parental.locks(limit: model.accounts.ageLimit) }

    var body: some View {
        Group {
            if closed {
                VStack {
                    HStack { Spacer(); RoundButton(title: "Fermer", icon: "xmark") { dismiss() } }.padding(Ink.side)
                    Spacer()
                    StateView(icon: "lock", title: "Code parental", detail: "Entre le code parental pour continuer.", action: "Continuer", perform: askCode)
                    Spacer()
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .background(Ink.background)
                .onAppear(perform: askCode)
            } else {
                linking.onAppear { unlocked = true }
            }
        }
        .parentalGate($parentalRequest)
    }

    private func askCode() { parentalRequest = ParentalRequest(kind: .verify) { _ in unlocked = true } }

    private var linking: some View {
        ScrollView {
            VStack(spacing: 24) {
                HStack { Spacer(); RoundButton(title: "Fermer", icon: "xmark") { dismiss() } }
                Image("MovixWordmark").resizable().scaledToFit().frame(height: 34).accessibilityLabel(Text(verbatim: "Movix"))
                VStack(spacing: 10) {
                    Text("Relie ton compte").font(.title.bold())
                    Text("Ouvre la page Movix, connecte-toi, puis accepte ce code. Reviens ensuite ici : l'appli se connecte toute seule.")
                        .font(.subheadline).foregroundStyle(Ink.muted)
                }
                Text(verbatim: start?.userCode ?? "·····")
                    .font(.system(size: 44, weight: .heavy, design: .monospaced)).tracking(8)
                    .frame(maxWidth: .infinity, minHeight: 92)
                    .background(Ink.card, in: RoundedRectangle(cornerRadius: 16))
                    .textSelection(.enabled)
                    .accessibilityLabel(Text(verbatim: start?.userCode.map(String.init).joined(separator: " ") ?? ""))
                Button { if let page { openURL(page) } } label: { Label("Ouvrir la page Movix", systemImage: "safari") }
                    .buttonStyle(WideButtonStyle())
                    .disabled(page == nil)
                status.font(.footnote).foregroundStyle(failed ? Theme.error : Ink.muted)
                if let page, let host = page.host() {
                    Text("Sur un autre appareil : \(host + page.path())").font(.footnote).foregroundStyle(Ink.muted)
                }
            }
            .multilineTextAlignment(.center)
            .foregroundStyle(.white)
            .padding(Ink.side)
        }
        .background(Ink.background)
        .task(id: generation) { await requestAndPoll() }
    }

    @ViewBuilder
    private var status: some View {
        if failed {
            Text("Le serveur Movix ne répond pas. Nouvel essai dans quelques secondes.")
        } else if let expiresAt, start != nil {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let remaining = max(0, Int(expiresAt.timeIntervalSince(context.date).rounded(.up)))
                Text("Nouveau code dans \(remaining / 60) min \(String(format: "%02d", remaining % 60))").monospacedDigit()
            }
        } else {
            Text("Préparation du code…")
        }
    }

    private func requestAndPoll() async {
        (start, page, expiresAt) = (nil, nil, nil)
        let accounts = model.accounts, api = accounts.api
        let linkStart: LinkStart
        do {
            linkStart = try await api.start(deviceName: accounts.deviceName, clientId: accounts.clientId())
        } catch {
            guard !Task.isCancelled else { return }
            failed = true
            do { try await Task.sleep(for: .seconds(10)) } catch { return }
            return generation += 1
        }
        failed = false
        let apiHost = await api.hosts.current()
        guard !Task.isCancelled else { return }
        page = ApiHostResolver.verificationURL(linkStart, apiHost: apiHost).flatMap { URL(string: $0) }
        let deadline = Date.now.addingTimeInterval(TimeInterval(linkStart.expiresIn))
        (expiresAt, start) = (deadline, linkStart)

        var interval = max(linkStart.interval, 3)
        polling: while Date.now < deadline {
            do { try await Task.sleep(for: .seconds(interval)) } catch { return }
            // Échec réseau d'un appel, ou appli en arrière-plan : le suivant réessaie.
            guard let poll = try? await api.poll(deviceCode: linkStart.deviceCode) else { continue }
            guard !Task.isCancelled else { return }
            switch poll.status {
            case "approved":
                // Réponse incomplète (remise une seule fois) : un nouveau code.
                guard accounts.onLinked(poll) != nil else { break polling }
                model.sync.onLinked()
                return dismiss()
            case "slow_down": interval += 5
            case "expired": break polling
            default: continue
            }
        }
        if !Task.isCancelled { generation += 1 }
    }
}
