import SwiftUI

/// Profil : qui regarde, ses listes et ses pages, puis les réglages.
struct ProfileScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @State private var leaving = false
    @State private var parentalRequest: ParentalRequest?

    var body: some View {
        Page(title: "Profil") {
            VStack(alignment: .leading, spacing: 24) {
                if let account = model.accounts.account {
                    Button { router.overlay = .profiles } label: {
                        HStack(spacing: 16) {
                            ProfileAvatar(profile: LinkedProfile(id: account.profileId, name: account.profileName, avatar: account.avatar), siteHost: model.accounts.siteHost, size: 72).accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(verbatim: account.profileName).font(.title2.bold()).lineLimit(1)
                                Text("Changer de profil").font(.subheadline).foregroundStyle(Ink.muted)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(Ink.muted)
                        }
                        .foregroundStyle(.white)
                        .contentShape(.rect)
                    }
                    .buttonStyle(PressStyle())
                } else {
                    VStack(alignment: .leading, spacing: 14) {
                        Text("Connecte-toi pour retrouver ta liste et tes reprises sur tous tes appareils.").font(.subheadline).foregroundStyle(Ink.soft)
                        Button { router.overlay = .link } label: { Label("Se connecter", systemImage: "person.crop.circle.badge.plus") }.buttonStyle(WideButtonStyle())
                    }
                    .padding(16)
                    .background(Ink.card, in: RoundedRectangle(cornerRadius: 16))
                }
                TileGrid {
                    Tile(title: "À voir", icon: "bookmark", count: model.entries(.watchlist).count) { router.openLibrary(.shelf(.watchlist)) }
                    Tile(title: "En cours", icon: "play", count: model.continueWatching.count) { router.openLibrary(.watching) }
                    Tile(title: "Vu", icon: "eye", count: model.entries(.watched).count) { router.openLibrary(.shelf(.watched)) }
                    Tile(title: "Favoris", icon: "heart", count: model.entries(.favorites).count) { router.openLibrary(.shelf(.favorites)) }
                    if ExplorePage.year.isOpen(ageLimit: model.accounts.ageLimit) { Tile(title: "Mon année", icon: "chart.bar") { router.push(.explore(.year)) } }
                    Tile(title: "Calendrier", icon: "calendar") { router.push(.explore(.calendar)) }
                    Tile(title: "Mes alertes", icon: "bell", count: Library.alerts(model.store.values).count) { router.push(.alerts) }
                    Tile(title: "Téléchargements", icon: "arrow.down.circle") { router.push(.downloads) }
                }
                Button { router.push(.settings(nil)) } label: { Label("Paramètres", systemImage: "gearshape") }
                    .buttonStyle(WideButtonStyle(primary: false))
                if model.accounts.account != nil {
                    Button { leave() } label: { Label("Se déconnecter", systemImage: "rectangle.portrait.and.arrow.right") }
                        .buttonStyle(WideButtonStyle(primary: false))
                }
            }
            .padding(.horizontal, Ink.side)
        }
        .confirmationDialog("Se déconnecter de cet appareil ?", isPresented: $leaving, titleVisibility: .visible) {
            Button("Se déconnecter", role: .destructive) { Task { await model.sync.signOut() } }
        } message: { Text("L'historique et les listes seront effacés de cet iPhone, pas de ton compte. La clé VIP est retirée de l'iPhone.") }
        .parentalGate($parentalRequest)
    }

    /// Profil limité : le code parental d'abord, comme sur les télés.
    private func leave() {
        guard model.accounts.parental.locks(limit: model.accounts.ageLimit) else { return leaving = true }
        parentalRequest = ParentalRequest(kind: .verify) { _ in leaving = true }
    }
}
