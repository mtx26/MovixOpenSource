import SwiftUI

/// Réglages d'un salon pas encore ouvert.
struct PartyPlan: Hashable {
    var name: String
    var mode: PartyMode
    var isPublic: Bool
}

extension AppModel {
    func createParty(_ controller: PlayerController, _ plan: PartyPlan) async throws {
        controller.openingParty = true
        defer { controller.openingParty = false }
        try await createParty(controller, name: plan.name, mode: plan.mode, isPublic: plan.isPublic)
    }
}

/// Salon du lecteur : l'ouvrir, puis inviter, et pour l'hôte le régler.
struct PartySheet: View {
    let controller: PlayerController
    /// Ferme la feuille : on revient sur la vidéo.
    let close: () -> Void
    @Environment(AppModel.self) private var model

    var body: some View {
        if let party = model.party {
            RoomForm(party: party, controller: controller, close: close)
                .toolbar { ToolbarItem(placement: .topBarTrailing) { PartyCheck(label: "Terminé", action: close) } }
        } else {
            PartySetup(close: close) { plan in
                guard !controller.openingParty else { return }
                try await model.createParty(controller, plan)
                close()
            }
        }
    }
}

/// « WatchParty » depuis une fiche : les réglages, puis le titre se lance et le salon s'ouvre.
struct NewPartySheet: View {
    let target: PlayTarget
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router

    var body: some View {
        NavigationStack {
            PartySetup(close: { router.overlay = nil }) { plan in
                router.afterOverlay = { [router, model] in router.launch(target, model: model, party: plan) }
                router.overlay = nil
            }
            .scrollContentBackground(.hidden)
            .navigationTitle(Text(verbatim: "WatchParty"))
            .navigationBarTitleDisplayMode(.inline)
        }
        .tint(Theme.accent)
        .presentationDetents([.medium, .large])
        .presentationBackground(Ink.card)
    }
}

/// Coche en haut à droite : valider.
private struct PartyCheck: View {
    let label: LocalizedStringKey
    let action: () -> Void

    var body: some View {
        Button(action: action) { Image(systemName: "checkmark").fontWeight(.semibold) }.accessibilityLabel(Text(label)).tint(Theme.accent)
    }
}

private struct PartySetup: View {
    let close: () -> Void
    let open: (PartyPlan) async throws -> Void
    @Environment(AppModel.self) private var model
    @State private var name = ""
    @State private var mode = PartyMode.fluid
    @State private var isPublic = false
    @State private var busy = false
    @State private var problem: String?

    private var typed: String { name.trimmingCharacters(in: .whitespaces) }

    var body: some View {
        Form {
            SwiftUI.Section { TextField("Ton nom", text: $name).partyName($name) } footer: { if let problem { Text(verbatim: problem).foregroundStyle(Theme.error) } }
            SwiftUI.Section {
                Picker("Mode", selection: $mode) { ForEach([PartyMode.fluid, .synchro], id: \.self) { Text(verbatim: $0.label).tag($0) } }
                    .pickerStyle(.segmented)
            } footer: { Text(verbatim: mode.hint) }
            SwiftUI.Section { Toggle("Visible dans les salons publics", isOn: $isPublic) }
        }
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button(action: close) { Image(systemName: "xmark") }.accessibilityLabel(Text("Annuler")).tint(.white)
            }
            ToolbarItem(placement: .topBarTrailing) {
                if busy { ProgressView() } else { PartyCheck(label: "Ouvrir un salon", action: confirm).disabled(typed.isEmpty) }
            }
        }
        .onAppear { if name.isEmpty { name = model.partyName.isEmpty ? AppModel.partyFallbackName : model.partyName } }
    }

    private func confirm() {
        (busy, problem) = (true, nil)
        Task {
            defer { busy = false }
            do { try await open(PartyPlan(name: typed, mode: mode, isPublic: isPublic)) } catch { problem = PartyProblem.text(error) }
        }
    }
}

/// Au-dessus de la discussion : le code du salon et « Inviter ».
struct PartyInvite: View {
    let party: WatchParty
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Code du salon").font(.caption).foregroundStyle(Ink.muted)
                Text(verbatim: party.ticket.roomCode).font(.headline.monospaced()).textSelection(.enabled)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            ShareLink(item: party.link(host: model.accounts.siteHost)) {
                Label("Inviter", systemImage: "square.and.arrow.up").font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 14).frame(minHeight: 44)
                    .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
            }
            .buttonStyle(PressStyle())
        }
        .foregroundStyle(.white)
        .padding(.leading, 14).padding([.vertical, .trailing], 8)
        .background(Ink.card, in: RoundedRectangle(cornerRadius: Ink.corner))
        .overlay(RoundedRectangle(cornerRadius: Ink.corner).stroke(Ink.line))
        .padding(.horizontal, Ink.side)
    }
}

private extension WatchParty {
    func link(host: String?) -> URL { SiteLink.page("watchparty/join/\(ticket.roomCode)", host: host) }
}

private struct RoomForm: View {
    let party: WatchParty
    let controller: PlayerController
    let close: () -> Void
    @Environment(AppModel.self) private var model
    @State private var removing: PartyMember?

    private var link: URL { party.link(host: model.accounts.siteHost) }

    var body: some View {
        let count = party.room.maxParticipants.map { "\(party.members.count)/\($0)" } ?? "\(party.members.count)"
        Form {
            SwiftUI.Section {
                HStack(spacing: 16) {
                    QRCodeView(text: link.absoluteString).padding(8).frame(width: 110, height: 110).background(Theme.text, in: RoundedRectangle(cornerRadius: Ink.corner))
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Code du salon").font(.footnote).foregroundStyle(Ink.muted)
                        Text(verbatim: party.ticket.roomCode).font(.title.bold().monospaced()).textSelection(.enabled)
                    }
                }
                ShareLink(item: link) { Label("Inviter", systemImage: "square.and.arrow.up") }
            }
            if party.isHost, !party.requests.isEmpty {
                SwiftUI.Section {
                    ForEach(party.requests) { request in
                        VStack(alignment: .leading, spacing: 10) {
                            Text("\(request.nickname) demande les commandes")
                            HStack {
                                Button("Accepter") { party.answer(request, yes: true) }.buttonStyle(.borderedProminent)
                                Button("Refuser") { party.answer(request, yes: false) }.buttonStyle(.bordered)
                            }
                        }
                    }
                }
            }
            SwiftUI.Section("Participants (\(count))") { ForEach(party.members) { person($0) } }
            if party.pauseLeft == 0, party.vote == nil || party.canPause {
                SwiftUI.Section {
                    Menu(party.canPause ? "Lancer une pause minutée" : "Demander une pause") {
                        ForEach([30, 60, 120, 180, 300, 600], id: \.self) { seconds in
                            Button { party.pause(seconds: seconds) } label: { Text(verbatim: PartySync.gapText(Double(seconds))) }
                        }
                    }
                } footer: { Text(party.canPause ? "La vidéo s'arrête pour tous, puis reprend toute seule." : "Un vote est lancé : la majorité doit accepter.") }
            }
            if party.isHost { settings } else {
                SwiftUI.Section {
                    LabeledContent("Mode", value: party.room.mode.label)
                    if !party.canControl { Button(party.asked ? "Demande envoyée à l'hôte" : "Demander les commandes") { party.askControl() }.disabled(party.asked) }
                } footer: { Text(verbatim: party.room.mode.hint) }
            }
            Button("Quitter le salon", role: .destructive) {
                model.leaveParty()
                close()
            }
        }
        .alert("Retirer \(removing?.nickname ?? "") du salon ?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } })) {
            Button("Annuler", role: .cancel) {}
            Button("Retirer du salon", role: .destructive) { if let removing { party.remove(removing) } }
        }
    }

    private func person(_ member: PartyMember) -> some View {
        let inControl = party.inControl(member.id)
        return HStack {
            Text(verbatim: member.nickname)
            Spacer()
            if member.id == party.room.hostId { Text("Hôte").foregroundStyle(Ink.muted) } else if inControl { Text("Co-hôte").foregroundStyle(Ink.muted) }
            if !party.isMe(member) {
                let muted = party.muted.contains(member.id)
                Menu {
                    Button(muted ? "Afficher ses messages" : "Masquer ses messages") { if muted { party.muted.remove(member.id) } else { party.muted.insert(member.id) } }
                    if party.isHost, inControl { Button("Reprendre les commandes") { party.takeBack(from: member) } }
                    if party.isHost { Button("Retirer du salon", role: .destructive) { removing = member } }
                } label: { Image(systemName: "ellipsis").frame(width: 44, height: 32) }
                    .accessibilityLabel(Text("Plus"))
            }
        }
    }

    private var settings: some View {
        let seats = party.room.maxParticipants ?? 10
        return SwiftUI.Section {
            NavigationLink { PartyContentScreen(controller: controller, close: close) } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Changer le contenu")
                    Text("Choisir un autre film ou épisode").font(.footnote).foregroundStyle(Ink.muted)
                }
            }
            // Classique ne se choisit plus : il reste le secours d'un serveur qui ne connaît pas les deux autres.
            Picker("Mode", selection: Binding(get: { party.room.mode }, set: { party.set($0) })) {
                ForEach(PartyMode.allCases.filter { $0 != .classic || party.room.mode == .classic }, id: \.self) { Text(verbatim: $0.label).tag($0) }
            }
            Toggle("Tout le monde commande", isOn: Binding(get: { party.room.controlMode == "democratic" }, set: { party.share(control: $0) }))
            Toggle("Visible dans les salons publics", isOn: Binding(get: { party.room.isPublic == true }, set: { party.setPublic($0) }))
            Toggle("Chat ouvert", isOn: Binding(get: { party.room.chatEnabled != false }, set: { party.setChat($0) }))
            Picker("Participants maximum", selection: Binding(get: { seats }, set: { party.setSeats($0) })) {
                ForEach(Set(WatchParty.seats + [seats]).sorted().filter { $0 >= party.members.count }, id: \.self) { Text(verbatim: "\($0)").tag($0) }
            }
        } header: { Text("Paramètres du salon") } footer: { Text(verbatim: party.room.mode.hint) }
    }
}

extension View {
    /// Nom montré aux autres : même longueur que sur le site.
    func partyName(_ name: Binding<String>) -> some View {
        onChange(of: name.wrappedValue) { _, now in if now.count > WatchParty.longestName { name.wrappedValue = String(now.prefix(WatchParty.longestName)) } }
            .autocorrectionDisabled()
    }
}

/// « WatchParty » : entrer dans un salon par son code, ou dans un salon public.
struct PartiesScreen: View {
    @State var code = ""
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @State private var name = ""
    @State private var rooms: [PublicParty]?
    @State private var failed = false
    @State private var joining: String?
    @State private var problem: String?
    /// Salon du code tapé.
    @State private var info: PartyInfo?

    var body: some View {
        Page(title: "WatchParty", subtitle: Text("Regarde à plusieurs, chacun chez soi. Pour ouvrir un salon, touche « Plus » puis « WatchParty » sur une fiche.")) {
            VStack(alignment: .leading, spacing: 12) {
                field("Code du salon", $code).textInputAutocapitalization(.characters).autocorrectionDisabled()
                field("Ton nom", $name).partyName($name)
                if let info {
                    Text(verbatim: info.title).font(.headline)
                    Text(info.participantCount >= info.maxParticipants ? "Complet" : "\(info.participantCount) sur \(info.maxParticipants)").font(.subheadline).foregroundStyle(Ink.muted)
                }
                if let problem { Text(verbatim: problem).font(.subheadline).foregroundStyle(Theme.error) }
                Button { join(PartyTicket.code(in: code)) } label: { if joining != nil { ProgressView() } else { Text("Rejoindre") } }.buttonStyle(WideButtonStyle())
            }
            .padding(.horizontal, Ink.side)
            VStack(alignment: .leading, spacing: 12) {
                BlockTitle("Salons publics")
                if let rooms, !rooms.isEmpty { ForEach(rooms) { card($0) } } else if rooms != nil {
                    Text("Aucun salon public en ce moment.").foregroundStyle(Ink.muted)
                } else if failed {
                    StateView(title: "Salons injoignables", action: "Réessayer") { Task { await load() } }
                } else { ProgressView().frame(maxWidth: .infinity) }
            }
            .padding(.horizontal, Ink.side)
        }
        .refreshable { await load() }
        .task {
            if name.isEmpty { name = model.partyName }
            // Relue pendant que l'écran est ouvert, comme sur le site.
            while !Task.isCancelled {
                await load()
                try? await Task.sleep(for: .seconds(30))
            }
        }
        .task(id: PartyTicket.code(in: code)) {
            (info, problem) = (nil, nil)
            guard let code = PartyTicket.code(in: code) else { return }
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            // Une panne ne se dit qu'à l'appui sur « Rejoindre ».
            do { info = try await model.accounts.api.partyInfo(code: code) } catch AccountError.http(404) {
                if !Task.isCancelled { problem = PartyProblem.text(AccountError.http(404)) }
            } catch {}
        }
    }

    private func field(_ label: LocalizedStringKey, _ text: Binding<String>) -> some View {
        TextField(label, text: text)
            .fieldBox()
    }

    private func card(_ room: PublicParty) -> some View {
        Button { join(room.code) } label: {
            HStack(spacing: 14) {
                RemoteImage(url: TmdbImage.poster(room.posterPath), maxPixel: 342, placeholder: Ink.waiting).frame(width: 74, height: 110).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: room.title).font(.headline).lineLimit(2)
                    HStack(spacing: 10) {
                        Label(room.isFull ? "Complet" : "\(room.participantCount) sur \(room.maxParticipants)", systemImage: "person.2.fill")
                        if let season = room.seasonNumber, let episode = room.episodeNumber { Text("S\(season) É\(episode)") }
                    }
                    .font(.footnote).foregroundStyle(Ink.muted)
                }
                Spacer()
                if joining == room.code { ProgressView() } else { Image(systemName: "chevron.right").foregroundStyle(Ink.muted) }
            }
            .foregroundStyle(.white)
            .multilineTextAlignment(.leading)
            .padding(.trailing, 14)
            .background(Ink.card)
            .clipShape(RoundedRectangle(cornerRadius: Ink.corner))
        }
        .buttonStyle(PressStyle())
        .disabled(room.isFull)
    }

    private func load() async {
        failed = false
        do { rooms = try await model.accounts.api.publicParties() } catch { if !Task.isCancelled, rooms == nil { failed = true } }
    }

    private func join(_ code: String?) {
        guard joining == nil else { return }
        guard let code else { return problem = String(localized: "Le code du salon a 6 caractères.", bundle: L10n.bundle) }
        let name = name.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return problem = String(localized: "Choisis d'abord le nom que verront les autres.", bundle: L10n.bundle) }
        (joining, problem) = (code, nil)
        Task {
            defer { joining = nil }
            do { router.play(try await model.joinParty(code: code, name: name), joining: true) } catch { problem = PartyProblem.text(error) }
        }
    }
}
