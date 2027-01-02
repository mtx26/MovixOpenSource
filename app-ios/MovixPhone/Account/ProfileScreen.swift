import SwiftUI

/// Profil : qui regarde, ses listes et ses pages, puis les réglages.
struct ProfileScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @State private var leaving = false
    @State private var parentalRequest: ParentalRequest?
    /// Heures regardées dans l'année du bilan ; le serveur ne compte que par année.
    @State private var hours: Int?
    /// Moyen de connexion du compte ; `nil` : pas encore lu.
    @State private var provider: String?

    var body: some View {
        Page(title: "Profil") {
            VStack(alignment: .leading, spacing: 28) {
                if let account = model.accounts.account {
                    HStack(spacing: 16) {
                        ProfileAvatar(profile: LinkedProfile(id: account.profileId, name: account.profileName, avatar: account.avatar), siteHost: model.accounts.siteHost, size: 76).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 10) {
                            Text(verbatim: account.profileName).font(.title2.bold()).lineLimit(1)
                            Button { router.overlay = .profiles } label: {
                                Label("Changer de profil", systemImage: "person.2").font(.subheadline.weight(.semibold))
                                    .padding(.horizontal, 16).frame(minHeight: 44).background(Ink.card, in: Capsule())
                            }
                            .buttonStyle(PressStyle())
                            .accessibilityLabel(Text("Changer de profil, \(account.profileName)"))
                            HStack(spacing: 10) {
                                if let connection { connection.font(.footnote).foregroundStyle(Ink.muted) }
                                if model.vip.activeKey != nil { Tag(text: Text(verbatim: "VIP"), icon: "crown", color: Ink.vip) }
                            }
                        }
                    }
                    .foregroundStyle(.white)
                } else {
                    VStack(alignment: .leading, spacing: 14) {
                        Text("Connecte-toi pour retrouver ta liste et tes reprises sur tous tes appareils.").font(.subheadline).foregroundStyle(Ink.soft)
                        Button { router.overlay = .link } label: { Label("Se connecter", systemImage: "person.crop.circle.badge.plus") }.buttonStyle(WideButtonStyle())
                    }
                    .padding(16)
                    .background(Ink.card, in: RoundedRectangle(cornerRadius: 16))
                }
                let watched = model.entries(.watched)
                HStack(spacing: 12) {
                    figure(Text(watched.count { $0.type == MediaType.movie.path }, format: .number), "films vus")
                    figure(Text(watched.count { $0.type == MediaType.tv.path }, format: .number), "séries")
                    if let hours { figure(Text("\(hours) h"), "en \(String(YearAnswer.defaultYear()))") }
                }
                if model.accounts.ageLimit == 0, let entry = model.continueWatching.first {
                    VStack(alignment: .leading, spacing: 12) {
                        BlockTitle("Tu en étais là")
                        LastSeen(entry: entry)
                    }
                }
                VStack(alignment: .leading, spacing: 12) {
                    BlockTitle("Ta bibliothèque")
                    TileGrid {
                        Tile(title: "À voir", icon: "bookmark") { router.openLibrary(.shelf(.watchlist)) }
                        Tile(title: "En cours", icon: "play") { router.openLibrary(.watching) }
                        Tile(title: "Vu", icon: "checkmark") { router.openLibrary(.shelf(.watched)) }
                        Tile(title: "Favoris", icon: "heart") { router.openLibrary(.shelf(.favorites)) }
                        Tile(title: "Mes listes", icon: "list.and.film", count: model.customLists.count) { router.openLibrary(.lists) }
                        Tile(title: "Téléchargements", icon: "arrow.down.to.line", count: kept) { router.push(.downloads) }
                        Tile(title: "Mes alertes", icon: "bell", count: model.alertCount) { router.push(.alerts) }
                        Tile(title: "Paramètres", icon: "gearshape") { router.push(.settings(nil)) }
                    }
                }
                if ExplorePage.year.isOpen(ageLimit: model.accounts.ageLimit) {
                    Button { router.push(.explore(.year)) } label: { Label("Wrapped", systemImage: "gift") }.buttonStyle(WideButtonStyle(primary: false))
                }
                if model.accounts.account != nil {
                    Button { leave() } label: { Label("Se déconnecter", systemImage: "rectangle.portrait.and.arrow.right") }
                        .buttonStyle(WideButtonStyle(primary: false))
                }
            }
            .padding(.horizontal, Ink.side)
        }
        .toolbar(.hidden, for: .navigationBar)
        .alert("Se déconnecter de cet appareil ?", isPresented: $leaving) {
            Button("Annuler", role: .cancel) {}
            Button("Se déconnecter", role: .destructive) { Task { await model.sync.signOut() } }
        } message: { Text("L'historique et les listes seront effacés de cet iPhone, pas de ton compte. La clé VIP est retirée de l'iPhone.") }
        .parentalGate($parentalRequest)
        .task(id: [model.accounts.account?.profileId, model.accounts.ageLimit.map(String.init)]) { await loadHours() }
        .task(id: model.accounts.account?.userId) { await loadProvider() }
    }

    private var connection: Text? {
        switch provider {
        case "discord": Text("Connecté avec Discord")
        case "google": Text("Connecté avec Google")
        case "bip39": Text("Connecté avec une phrase secrète")
        default: nil
        }
    }

    private func loadProvider() async {
        provider = nil
        guard let account = model.accounts.account,
              let links = try? await JSONDecoder().decode(AccountLinks.self, from: model.accounts.api.send("GET", "api/auth/links", body: nil, token: account.token)),
              !Task.isCancelled else { return }
        provider = links.account?.provider
    }

    private func loadHours() async {
        hours = nil
        guard let account = model.accounts.account, ExplorePage.year.isOpen(ageLimit: model.accounts.ageLimit),
              let year = try? await model.accounts.api.yearReview(YearAnswer.defaultYear(), token: account.token, profileId: account.profileId),
              !Task.isCancelled else { return }
        hours = (year.wrapped?.stats.totalMinutes ?? year.progress?.current.map { Int($0.minutes) }).map { $0 / 60 }
    }

    private var kept: Int {
        DownloadStore.shared.items.count { $0.isOpen(profile: model.downloadProfile, limit: model.accounts.ageLimit) }
    }

    private func figure(_ value: Text, _ label: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            value.font(.title3.bold())
            Text(label).font(.caption).foregroundStyle(Ink.muted)
        }
        .foregroundStyle(.white)
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Ink.card, in: RoundedRectangle(cornerRadius: Ink.corner))
        .overlay(RoundedRectangle(cornerRadius: Ink.corner).stroke(Ink.line))
        .accessibilityElement(children: .combine)
    }

    /// Profil limité : le code parental d'abord, comme sur les télés.
    private func leave() {
        guard model.accounts.parental.locks(limit: model.accounts.ageLimit) else { return leaving = true }
        parentalRequest = ParentalRequest(kind: .verify) { _ in leaving = true }
    }
}

/// Dernière lecture : toucher la relance.
private struct LastSeen: View {
    let entry: ContinueEntry
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @State private var found: MediaItem?

    var body: some View {
        let item = found ?? entry.placeholderItem
        Button { router.launch(entry, model: model) } label: {
            HStack(spacing: 14) {
                RemoteImage(url: TmdbImage.backdrop(entry.meta?.backdropPath ?? item.backdropPath), maxPixel: 400, placeholder: Color(hex: 0x2A2A2A))
                    .frame(width: 112, height: 70).clipShape(RoundedRectangle(cornerRadius: 8))
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: item.title).font(.subheadline.weight(.semibold)).foregroundStyle(.white).lineLimit(1)
                    if let season = entry.season, let episode = entry.episode { Text("S\(season) É\(episode)") }
                    if entry.progress.duration > 0 { Text("il reste \(Format.duration(minutes: max(1, entry.remainingSeconds / 60)))") }
                }
                .font(.footnote).foregroundStyle(Ink.muted)
                Spacer(minLength: 0)
            }
            .padding(10)
            .background(Ink.card, in: RoundedRectangle(cornerRadius: Ink.corner))
            .overlay(RoundedRectangle(cornerRadius: Ink.corner).stroke(Ink.line))
            .contentShape(.rect)
        }
        .buttonStyle(PressStyle())
        .continueMenu(entry, item: item)
        .task(id: "\(entry.mediaKey)|\(model.catalogRevision)") { found = (try? await model.catalog.details(type: entry.type, id: entry.id))?.item }
    }
}
