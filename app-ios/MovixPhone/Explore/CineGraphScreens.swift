import SwiftUI

/// CinéGraph : choix du point de départ.
struct CineStartScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @State private var query = ""
    @State private var trending: [CineEntity] = []
    @State private var found: [CineEntity]?
    @State private var failed = false
    @State private var attempt = 0

    private var typed: String { query.trimmingCharacters(in: .whitespaces) }

    var body: some View {
        Page(title: "CinéGraph", subtitle: Text("Choisis un film, une série ou un artiste : la carte montre ce qui y est lié, et pourquoi.")) {
            if typed.count < 2 { BlockTitle("Tendances").padding(.horizontal, Ink.side) }
            if failed {
                StateView(icon: "wifi.slash", title: "Catalogue injoignable", action: "Réessayer") { attempt += 1 }
            } else if let shown = typed.count < 2 ? (trending.isEmpty ? nil : trending) : found {
                if shown.isEmpty { StateView(icon: "magnifyingglass", title: "Aucun résultat.") }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 14, alignment: .top)], spacing: 20) {
                    ForEach(shown) { entity in
                        Button { router.push(.explore(.cineGraph(entity))) } label: { CineCard(entity: entity, caption: caption(entity), color: Ink.muted) }
                            .buttonStyle(PressStyle())
                    }
                }
                .padding(.horizontal, Ink.side)
            } else {
                ProgressView().frame(maxWidth: .infinity).padding(60)
            }
        }
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: Text("Film, série, artiste"))
        .autocorrectionDisabled()
        .task(id: "\(typed)|\(attempt)|\(model.catalogRevision)") { await load() }
    }

    private func caption(_ entity: CineEntity) -> String {
        if entity.kind == .person { return entity.knownFor ?? "" }
        let type = entity.kind == .tv ? String(localized: "Série", bundle: L10n.bundle) : String(localized: "Film", bundle: L10n.bundle)
        return [type, entity.year].compactMap { $0 }.joined(separator: " · ")
    }

    private func load() async {
        failed = false
        do {
            if typed.count < 2 {
                found = nil
                if trending.isEmpty { trending = try await model.cineGraph.trending() }
            } else {
                // Une recherche par pause dans la frappe, pas par lettre.
                try await Task.sleep(for: .milliseconds(300))
                let results = try await model.cineGraph.search(typed)
                try Task.checkCancellation()
                found = results
            }
        } catch {
            if !Task.isCancelled { failed = true }
        }
    }
}

/// La carte : ce qui est lié au centre, une rangée par raison.
struct CineMapScreen: View {
    let center: CineEntity
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @State private var map: CineMap?
    @State private var failed = false
    @State private var selected: Selection?
    @State private var attempt = 0

    private struct Selection: Identifiable { var id: String }

    /// Cartes ouvertes jusqu'à celle-ci ; aucun titre n'y est deux fois (voir `explore`).
    private var trail: [CineEntity] {
        let steps = router.path.compactMap { if case .explore(.cineGraph(let step)) = $0 { step } else { nil } }
        return steps.lastIndex { $0.id == center.id }.map { Array(steps[...$0]) } ?? []
    }

    var body: some View {
        ScrollView {
            if trail.count > 1 { path }
            if let map {
                VStack(alignment: .leading, spacing: 30) {
                    VStack(spacing: 12) {
                        CineImage(entity: map.root, size: 120)
                        Text(verbatim: map.root.title).font(.title.bold()).multilineTextAlignment(.center)
                        Button { open(map.root) } label: { map.root.kind == .person ? Text("Voir le profil") : Text("Voir la fiche") }
                            .buttonStyle(WideButtonStyle(primary: false)).frame(maxWidth: 240)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, Ink.side)
                    if map.zones.isEmpty { StateView(icon: "point.3.connected.trianglepath.dotted", title: "Pas assez de liens trouvés autour de « \(map.root.title) ».") }
                    ForEach(map.zones) { zone($0, map) }
                }
                .foregroundStyle(.white)
                .padding(.bottom, 24)
            } else if failed {
                StateView(icon: "wifi.slash", title: "Carte injoignable", detail: "Vérifie ta connexion, puis réessaie.", action: "Réessayer") { attempt += 1 }.padding(.top, 100)
            } else {
                VStack(spacing: 14) { ProgressView(); Text("Recherche des liens…").foregroundStyle(Ink.muted) }.padding(.top, 160)
            }
        }
        .frame(maxWidth: .infinity)
        .background(Ink.background)
        .navigationTitle(Text("CinéGraph"))
        .navigationBarTitleDisplayMode(.inline)
        .task(id: "\(attempt)|\(model.catalogRevision)") {
            failed = false
            do { map = try await model.cineGraph.map(center) } catch { if !Task.isCancelled { failed = true } }
        }
        .sheet(item: $selected) { selection in
            if let map {
                CineWhySheet(map: map, key: selection.id, open: open, explore: explore)
                    .presentationDetents([.medium, .large])
                    .environment(\.locale, model.language.locale)
                    .preferredColorScheme(.dark)
            }
        }
    }

    /// « Dune › Timothée Chalamet › Dune : Deuxième partie » : toucher une étape y revient.
    private var path: some View {
        ScrollViewReader { scroll in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(trail) { step in
                        if step.id == center.id {
                            Text(verbatim: step.title).fontWeight(.semibold).foregroundStyle(.white).accessibilityAddTraits(.isSelected).id(step.id)
                        } else {
                            Button { explore(step) } label: { Text(verbatim: step.title).foregroundStyle(Ink.soft).frame(minHeight: 44).contentShape(.rect) }
                                .buttonStyle(PressStyle())
                            Image(systemName: "chevron.right").font(.caption2.weight(.semibold)).foregroundStyle(Ink.muted).accessibilityHidden(true)
                        }
                    }
                }
                .font(.subheadline)
                .lineLimit(1)
            }
            .contentMargins(.horizontal, Ink.side, for: .scrollContent)
            .onAppear { scroll.scrollTo(center.id, anchor: .trailing) }
        }
    }

    private func zone(_ zone: CineZone, _ map: CineMap) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Label { Text(verbatim: CineText.title(zone, map)) } icon: { Image(systemName: zone.kind.icon) }.font(.title3.bold()).foregroundStyle(zone.kind.color)
                Text(verbatim: CineText.about(zone, map)).font(.footnote).foregroundStyle(Ink.muted)
            }
            .padding(.horizontal, Ink.side)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 14) {
                    ForEach(map.items(of: zone)) { item in
                        Button { selected = Selection(id: item.id) } label: { CineCard(entity: item.entity, caption: CineText.chip(item), color: zone.kind.color) }
                            .buttonStyle(PressStyle())
                    }
                }
                .padding(.horizontal, Ink.side)
            }
        }
    }

    private func open(_ entity: CineEntity) {
        selected = nil
        if let item = entity.item { router.open(item) } else { router.open(entity.member) }
    }

    private func explore(_ entity: CineEntity) {
        selected = nil
        // Titre déjà sur le chemin : on y revient, au lieu de l'ajouter une seconde fois.
        if let known = router.path.lastIndex(where: { if case .explore(.cineGraph(let step)) = $0 { step?.id == entity.id } else { false } }) {
            router.path = Array(router.path[...known])
        } else {
            router.push(.explore(.cineGraph(entity)))
        }
    }
}

private struct CineImage: View {
    let entity: CineEntity
    let size: CGFloat

    var body: some View {
        if entity.kind == .person {
            PersonPhoto(name: entity.title, path: entity.image, size: size)
        } else {
            RemoteImage(url: TmdbImage.poster(entity.image), maxPixel: Int(size * 4.5), placeholder: Ink.waiting)
                .frame(width: size, height: size * 1.5).clipShape(RoundedRectangle(cornerRadius: 10))
        }
    }
}

private struct CineCard: View {
    let entity: CineEntity
    let caption: String
    let color: Color

    var body: some View {
        VStack(spacing: 8) {
            CineImage(entity: entity, size: 104)
            VStack(spacing: 2) {
                Text(verbatim: entity.title).font(.footnote.weight(.semibold)).foregroundStyle(.white)
                Text(verbatim: caption).font(.caption).foregroundStyle(color)
            }
            .lineLimit(2).multilineTextAlignment(.center)
        }
        .frame(width: 104)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "\(entity.title), \(caption)"))
    }
}

/// « Pourquoi c'est là ? »
private struct CineWhySheet: View {
    let map: CineMap
    @State var key: String
    let open: (CineEntity) -> Void
    let explore: (CineEntity) -> Void

    /// « Film · 2024 · ★ 8,2 » ; rien pour un artiste.
    private func facts(_ entity: CineEntity) -> String? {
        guard entity.kind != .person else { return nil }
        let type = entity.kind == .tv ? String(localized: "Série", bundle: L10n.bundle) : String(localized: "Film", bundle: L10n.bundle)
        let rating = entity.rating.flatMap { $0 > 0 ? "★ " + Format.rating($0, locale: L10n.locale) : nil }
        return [type, entity.year, rating].compactMap(\.self).joined(separator: " · ")
    }

    var body: some View {
        ScrollView {
            if let item = map.items[key] {
                VStack(alignment: .leading, spacing: 20) {
                    HStack(alignment: .top, spacing: 14) {
                        CineImage(entity: item.entity, size: 84)
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Pourquoi c'est là ?").font(.subheadline.weight(.semibold)).foregroundStyle(item.zone.color)
                            Text(verbatim: item.entity.title).font(.title2.bold())
                            if let facts = facts(item.entity) { Text(verbatim: facts).font(.subheadline).foregroundStyle(Ink.muted) }
                        }
                    }
                    ForEach(CineText.reasons(item, map), id: \.self) { reason in
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Circle().fill(item.zone.color).frame(width: 7, height: 7)
                            Text(verbatim: reason)
                        }
                    }
                    if let overview = item.entity.overview, !overview.isEmpty { Text(verbatim: overview).font(.subheadline).foregroundStyle(Ink.soft).lineLimit(3) }
                    HStack(spacing: 10) {
                        Button { explore(item.entity) } label: { Text("Explorer d'ici") }.buttonStyle(WideButtonStyle())
                        Button { open(item.entity) } label: { item.entity.kind == .person ? Text("Voir le profil") : Text("Voir la fiche") }.buttonStyle(WideButtonStyle(primary: false))
                    }
                    if let title = item.entity.item { WatchlistButton(item: title) }
                    let linked = item.related.compactMap { map.items[$0] }
                    if !linked.isEmpty {
                        BlockTitle("Aussi lié dans cette carte")
                        ScrollView(.horizontal, showsIndicators: false) {
                            LazyHStack(alignment: .top, spacing: 14) {
                                ForEach(linked) { other in
                                    Button { key = other.id } label: { CineCard(entity: other.entity, caption: CineText.chip(other), color: other.zone.color) }.buttonStyle(PressStyle())
                                }
                            }
                        }
                    }
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(Ink.side)
                .padding(.top, 14)
            }
        }
        .background(Ink.background)
    }
}
