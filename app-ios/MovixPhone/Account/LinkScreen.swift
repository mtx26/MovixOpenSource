import SwiftUI

/// Connexion : la page du site s'ouvre dans l'appli, et accepte le code de cet iPhone.
/// Même échange que sur les télés ; le code sert aussi depuis un autre appareil.
struct LinkScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var start: LinkStart?
    @State private var page: URL?
    @State private var expiresAt: Date?
    @State private var failed = false
    @State private var login = WebLogin()
    /// La page s'ouvre seule une fois ; fermée par la personne, elle attend le bouton.
    @State private var opened = false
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
                    StateView(icon: "lock", title: "Code parental", detail: "Entre le code parental pour continuer.", action: "Entrer le code", perform: askCode)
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
                    Text("Connecte-toi avec Google, Discord ou ta phrase secrète, puis accepte la liaison.")
                        .font(.subheadline).foregroundStyle(Ink.muted)
                }
                Button { if let page { login.open(page) } } label: { Label("Se connecter", systemImage: "person.crop.circle") }
                    .buttonStyle(WideButtonStyle())
                    .disabled(page == nil)
                    .accessibilityIdentifier("web-login")
                VStack(spacing: 12) {
                    if let page, let host = page.host() {
                        Text("Sur un autre appareil : \(host + page.path())").font(.footnote).foregroundStyle(Ink.muted)
                    }
                    Text(verbatim: start?.userCode ?? "·····")
                        .font(.system(size: 28, weight: .heavy, design: .monospaced)).tracking(6)
                        .textSelection(.enabled)
                        .accessibilityLabel(Text(verbatim: start?.userCode.map(String.init).joined(separator: " ") ?? ""))
                    status.font(.footnote).foregroundStyle(failed ? Theme.error : Ink.muted)
                }
                .padding(16)
                .frame(maxWidth: .infinity)
                .background(Ink.card, in: RoundedRectangle(cornerRadius: 16))
            }
            .multilineTextAlignment(.center)
            .foregroundStyle(.white)
            .padding(Ink.side)
        }
        .background(Ink.background)
        .task(id: generation) { await requestAndPoll() }
        .onDisappear { login.close() }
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
        // Code remplacé : la page ouverte porte l'ancien.
        login.close()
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
        page = URL(string: ApiHostResolver.verificationURL(linkStart, apiHost: apiHost))
        let deadline = Date.now.addingTimeInterval(TimeInterval(linkStart.expiresIn))
        (expiresAt, start) = (deadline, linkStart)
        if !opened, let page {
            opened = true
            login.open(page)
        }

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
