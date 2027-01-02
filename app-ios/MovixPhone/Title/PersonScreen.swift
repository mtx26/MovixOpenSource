import SwiftUI

/// Filmographie d'une personne : photo, biographie, puis ses titres les plus connus.
struct PersonScreen: View {
    let person: CastMember
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @State private var page: PersonPage?
    @State private var failed = false
    @State private var unfolded = false

    private var name: String { page.map(\.name).flatMap { $0.isEmpty ? nil : $0 } ?? person.name }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                VStack(spacing: 10) {
                    PersonPhoto(name: name, path: page?.profilePath ?? person.profilePath, size: 132, large: true)
                    Text(verbatim: name).font(.title.bold()).multilineTextAlignment(.center)
                    if let job = page?.profession() { Tag(text: Text(verbatim: job)) }
                    if let meta { Text(verbatim: meta).font(.subheadline).foregroundStyle(Ink.muted).multilineTextAlignment(.center) }
                }
                .frame(maxWidth: .infinity)
                .padding(.horizontal, Ink.side)
                if let page {
                    if !page.biography.isEmpty {
                        Button { unfolded.toggle() } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                if page.biographyIsEnglish { Text("Pas de biographie en français : voici celle en anglais.").font(.footnote).foregroundStyle(Ink.muted) }
                                Text(verbatim: page.biography).font(.subheadline).foregroundStyle(Ink.soft).lineLimit(unfolded ? nil : 4).multilineTextAlignment(.leading)
                                Text(unfolded ? "Réduire" : "Lire la suite").font(.subheadline.weight(.semibold))
                            }
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .padding(.horizontal, Ink.side)
                    }
                    if ExplorePage.cineGraph(nil).isOpen(ageLimit: model.accounts.ageLimit) {
                        Button {
                            router.push(.explore(.cineGraph(CineEntity(kind: .person, tmdbId: person.id, title: name, image: page.profilePath ?? person.profilePath))))
                        } label: { Label("CinéGraph", systemImage: "point.3.connected.trianglepath.dotted") }
                            .buttonStyle(WideButtonStyle(primary: false))
                            .padding(.horizontal, Ink.side)
                    }
                    if page.isEmpty { StateView(icon: "film", title: "Aucun titre à montrer") }
                    if page.madeFirst { credits("Réalisation et scénario", "megaphone", page.made) }
                    credits("Films", "film", page.movies)
                    credits("Séries", "tv", page.series)
                    if !page.madeFirst { credits("Réalisation et scénario", "megaphone", page.made) }
                } else if failed {
                    StateView(icon: "wifi.slash", title: "Filmographie injoignable", action: "Réessayer") { Task { await load() } }
                } else {
                    ProgressView().frame(maxWidth: .infinity).padding(40)
                }
            }
            .foregroundStyle(.white)
            .padding(.bottom, 24)
        }
        .background(Ink.background)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                ShareLink(item: SiteLink.person(person.id, host: model.accounts.siteHost)) { Label("Partager", systemImage: "square.and.arrow.up") }
            }
        }
        .task(id: model.catalogRevision) { await load() }
    }

    @ViewBuilder
    private func credits(_ title: LocalizedStringKey, _ icon: String, _ list: [PersonCredit]) -> some View {
        if !list.isEmpty {
            Strip(title: Text(title) + Text(verbatim: " · \(list.count)"), icon: icon) { ForEach(list, id: \.item.key) { PosterButton(item: $0.item) } }
        }
    }

    /// « Né le 27 décembre 1995 · 31 ans · New York », et les films déjà vus.
    private var meta: String? {
        guard let page else { return nil }
        let seen = Library.ids(model.store[Shelf.watched.key(.movie)]).intersection(page.movies.map(\.item.id)).count
        let parts = [page.life(), page.placeOfBirth, seen == 0 ? nil : seen == 1
            ? String(localized: "1 film vu sur \(page.movies.count)", bundle: L10n.bundle) : String(localized: "\(seen) films vus sur \(page.movies.count)", bundle: L10n.bundle)].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private func load() async {
        failed = false
        do { page = try await model.catalog.person(id: person.id) } catch { failed = page == nil && !Task.isCancelled }
    }
}

struct PersonButton: View {
    let person: CastMember
    @Environment(Router.self) private var router

    var body: some View {
        Button { router.open(person) } label: {
            VStack(spacing: 8) {
                PersonPhoto(name: person.name, path: person.profilePath, size: 88)
                VStack(spacing: 2) {
                    Text(verbatim: person.name).font(.footnote.weight(.semibold)).foregroundStyle(.white)
                    if let role = person.character { Text(verbatim: role).font(.caption).foregroundStyle(Ink.muted) }
                }
                .lineLimit(2)
                .multilineTextAlignment(.center)
            }
            .frame(width: 104)
        }
        .buttonStyle(PressStyle())
        .accessibilityElement(children: .combine)
    }
}

/// Membre de l'équipe : photo, nom et métiers sur une ligne.
struct CrewRow: View {
    let person: CastMember
    @Environment(Router.self) private var router

    var body: some View {
        Button { router.open(person) } label: {
            HStack(spacing: 14) {
                PersonPhoto(name: person.name, path: person.profilePath, size: 48)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: person.name).font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                    if let role = person.character { Text(verbatim: role).font(.footnote).foregroundStyle(Ink.muted) }
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, Ink.side).padding(.vertical, 11)
            .overlay(alignment: .bottom) { Ink.line.frame(height: 0.5) }
            .contentShape(.rect)
        }
        .buttonStyle(PressStyle())
        .accessibilityElement(children: .combine)
    }
}

/// Photo ronde d'une personne, ses initiales à défaut.
struct PersonPhoto: View {
    let name: String
    let path: String?
    let size: CGFloat
    var large = false

    var body: some View {
        ZStack {
            Circle().fill(Ink.card)
            if let url = large ? TmdbImage.portrait(path) : TmdbImage.profile(path) {
                RemoteImage(url: url, maxPixel: Int(size * 3), placeholder: .clear)
            } else {
                Text(verbatim: name.split(separator: " ").prefix(2).compactMap { $0.first.map { String($0).uppercased() } }.joined())
                    .font(.system(size: size * 0.32, weight: .bold)).foregroundStyle(Ink.muted)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .accessibilityHidden(true)
    }
}
