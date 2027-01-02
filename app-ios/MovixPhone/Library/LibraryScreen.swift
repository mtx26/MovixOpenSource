import SwiftUI

/// Parties de la bibliothèque.
enum LibraryPart: Hashable {
    case shelf(Shelf)
    case watching
    /// Toutes les listes perso, puis l'une d'elles.
    case lists
    case list(String)
}

/// Titres gardés : à voir, en cours, vus, favoris et listes perso, le dernier ajouté d'abord.
struct LibraryScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    /// Titres et affiches lus sur TMDB pour les entrées qui n'en ont pas (marques posées par le serveur).
    @State private var filled: [String: MediaItem] = [:]
    /// Titres visibles pour un profil limité, gardés d'une partie à l'autre.
    @State private var allowed: [LoadKey: [MediaItem]] = [:]
    @State private var naming: Naming?
    @State private var name = ""
    @State private var deleting = false
    @State private var sharing = false
    /// « En cours » ; `nil` : pas encore lu.
    @State private var loaded: AppModel.InProgress?
    @State private var loadedProfile: String?
    /// Films ou séries seulement ; `nil` : tout.
    @State private var type: MediaType?
    @State private var note: Note?
    /// Retirés d'« En cours », le temps de pouvoir annuler : le serveur ne sait pas les remettre.
    @State private var withdrawn: Set<String> = []
    @State private var erasing: Erasing?
    @Environment(\.scenePhase) private var scenePhase

    /// Message en bas de l'écran ; sans `undo`, rien à annuler.
    private struct Note: Identifiable {
        let id = UUID()
        var text: Text
        var undo: (() -> Void)?
        /// Retrait définitif, une fois le message parti.
        var settle: () -> Void = {}
    }

    private struct Erasing { var item: MediaItem; var entry: ContinueEntry }

    private enum Naming { case new, rename }

    private struct LoadKey: Hashable {
        var revision: Int
        var keys: [String]
    }

    private struct StartedKey: Equatable {
        var open: Bool
        var profileId: String?
    }

    private var part: LibraryPart { router.libraryPart }
    private var shelf: Shelf? { if case .shelf(let shelf) = part { shelf } else { nil } }
    private var started: [ContinueEntry] { part == .watching ? (loaded.map(model.stillInProgress) ?? []).filter { !withdrawn.contains($0.mediaKey) } : [] }

    private var list: CustomList? {
        guard case .list(let id) = part else { return nil }
        return model.customLists.first { $0.id == id }
    }

    private var stored: [MediaItem] {
        func item(_ id: Int, _ type: String, _ title: String, _ poster: String?) -> MediaItem? {
            MediaType(rawValue: type).map {
                MediaItem(id: id, type: $0, title: title, posterPath: poster, backdropPath: nil, overview: "", rating: nil, year: nil)
            }
        }
        var seen = Set<String>()
        let all: [MediaItem] = switch part {
        case .shelf(let shelf): model.entries(shelf).compactMap { item($0.id, $0.type, $0.title, $0.poster_path) }
        case .watching: started.compactMap { item($0.id, $0.type.path, $0.meta?.title ?? "", $0.posterPath) }
        case .lists: []
        case .list: (list?.items ?? []).compactMap { item($0.id, $0.type, $0.title, $0.posterPath) }
        }
        return all.filter { seen.insert($0.key).inserted }.map { filled[$0.key] ?? $0 }
    }

    /// Sagas rangées dans la partie ouverte.
    private var sagas: [Saga] {
        guard model.accounts.ageLimit == 0, type != .tv else { return [] }
        return switch part {
        case .shelf(.watched), .watching, .lists: []
        case .shelf(let shelf): Library.sagas(model.store.values, shelf)
        case .list: (list?.items ?? []).filter { $0.type == "collection" }.map { Saga(id: $0.id, name: $0.title, posterPath: $0.posterPath) }
        }
    }

    /// Chaînes et listes partagées, sous les titres favoris ; fermées à un profil limité.
    private var others: Bool {
        part == .shelf(.favorites) && type == nil && model.accounts.ageLimit == 0
            && !(Library.liveFavorites(model.store.values).isEmpty && SharedListFavorite.read(model.store[SharedListFavorite.key]).isEmpty)
    }

    var body: some View {
        let all = stored
        let key = LoadKey(revision: model.catalogRevision, keys: all.map(\.key))
        let waiting = part == .watching && loaded == nil
        let known = waiting ? nil : model.accounts.ageLimit == 0 ? all : allowed[key]
        let items = known?.filter { type == nil || $0.type == type }
        let entries = Dictionary(started.map { ($0.mediaKey, $0) }) { first, _ in first }
        // Une vraie liste : le balayage pour retirer vient du système.
        List {
            Group {
                TabRow(values: [.shelf(.watchlist), .watching, .shelf(.watched), .shelf(.favorites), .lists], selected: list == nil ? part : .lists, label: tabName) {
                    router.libraryPart = $0
                }
                if let list {
                    VStack(alignment: .leading, spacing: 12) {
                        BlockTitle(verbatim: list.name)
                        HStack(spacing: 10) {
                            Button { ask(.rename, list.name) } label: { Label("Renommer", systemImage: "pencil") }
                            Button { deleting = true } label: { Label("Supprimer", systemImage: "trash") }
                        }
                        .buttonStyle(WideButtonStyle(primary: false))
                        // Les listes partagées sont fermées à un profil limité.
                        if model.accounts.account != nil, model.accounts.ageLimit == 0 {
                            Button { sharing = true } label: { Label("Partager", systemImage: "square.and.arrow.up") }.buttonStyle(WideButtonStyle(primary: false))
                        }
                    }
                    .padding(.horizontal, Ink.side)
                }
                if part == .lists {
                    Button { ask(.new, "") } label: { Label("Nouvelle liste", systemImage: "plus") }
                        .buttonStyle(WideButtonStyle()).padding(.horizontal, Ink.side)
                    if model.customLists.isEmpty { StateView(icon: "list.bullet", title: "Aucune liste personnalisée") }
                } else if let items {
                    if known?.isEmpty == false || type != nil {
                        Picker("Type", selection: $type) {
                            Text("Tout").tag(MediaType?.none)
                            Text("Films").tag(MediaType?.some(.movie))
                            Text("Séries").tag(MediaType?.some(.tv))
                        }
                        .pickerStyle(.segmented).padding(.horizontal, Ink.side)
                    }
                    if items.isEmpty, sagas.isEmpty, type != nil {
                        StateView(icon: "line.3.horizontal.decrease", title: "Rien ne correspond à ces filtres.")
                    } else if items.isEmpty, sagas.isEmpty, !others {
                        StateView(icon: "bookmark", title: all.isEmpty ? emptyTitle : "Rien pour ce profil ici",
                                  detail: all.isEmpty ? emptyMessage : "Les titres de ta liste ne sont pas disponibles pour ce profil.")
                    }
                    if !sagas.isEmpty { Strip(title: Text("Sagas"), icon: "square.stack.3d.up") { ForEach(sagas) { SagaButton(saga: $0) } } }
                } else {
                    ProgressView().frame(maxWidth: .infinity).padding(40)
                }
            }
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 10, trailing: 0))
            .listRowBackground(Color.clear)
            if part == .lists {
                ForEach(model.customLists) { listRow($0) }
                    .onMove { from, to in
                        var ids = model.customLists.map(\.id)
                        ids.move(fromOffsets: from, toOffset: to)
                        model.orderLists(ids)
                    }
            } else {
                ForEach(items ?? [], id: \.key) { item in
                    LibraryRow(item: item, entry: entries[item.key], shelf: shelf, list: list, remove: { remove(item, entries[item.key]) }) { entry in
                        erasing = Erasing(item: filled[item.key] ?? item, entry: entry)
                    }
                        .listRowInsets(EdgeInsets(top: 10, leading: Ink.side, bottom: 10, trailing: Ink.side))
                        .listRowBackground(Color.clear)
                        .listRowSeparatorTint(Ink.line)
                        .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
                        // La teinte blanche de l'appli cacherait la corbeille, blanche aussi.
                        .swipeActions { Button("Retirer", systemImage: "trash", role: .destructive) { remove(item, entries[item.key]) }.tint(Theme.accent) }
                        .accessibilityActions { if list != nil { moveActions { shift(item.key, by: $0, in: (items ?? []).map(\.key)) } } }
                }
                // Seules les listes perso ont un ordre choisi.
                .onMove(perform: itemMove((items ?? []).map(\.key)))
                if others { OtherFavorites { settle(); note = Note(text: $0) } }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .contentMargins(.bottom, 24, for: .scrollContent)
        .background(Ink.background)
        .navigationTitle(Text("Bibliothèque"))
        .toolbarTitleDisplayMode(.inlineLarge)
        .task { model.tidyWatchlist() }
        .task(id: StartedKey(open: part == .watching, profileId: model.accounts.account?.profileId)) {
            // Au retour sur « En cours », la liste déjà lue reste affichée pendant qu'elle se met à jour.
            let profile = model.accounts.account?.profileId
            if profile != loadedProfile { (loaded, loadedProfile) = (nil, profile) }
            guard part == .watching else { return }
            let found = await model.loadInProgress()
            if !Task.isCancelled { loaded = found }
        }
        .task(id: key) {
            await fill(all)
            guard model.accounts.ageLimit != 0 else { return }
            let found = await model.catalog.allowedOnly(all) { TitleRef(type: $0.type, id: $0.id) }
            guard !Task.isCancelled else { return }
            allowed[key] = found
        }
        .sensoryFeedback(.selection, trigger: part)
        .safeAreaInset(edge: .bottom) { if let note { NoteBar(text: note.text, undo: note.undo.map { undo in { undo(); self.note = nil } }) } }
        .animation(.easeOut(duration: 0.2), value: note?.id)
        .task(id: note?.id) {
            guard note != nil else { return }
            // Assez pour lire et toucher « Annuler » ; VoiceOver demande plus de temps.
            try? await Task.sleep(for: .seconds(UIAccessibility.isVoiceOverRunning ? 15 : 6))
            if !Task.isCancelled { settle() }
        }
        .onDisappear(perform: settle)
        .onChange(of: scenePhase) { if scenePhase == .background { settle() } }
        .alert("Supprimer « \(erasing?.item.title ?? "") » de l'historique ?", isPresented: Binding(get: { erasing != nil }, set: { if !$0 { erasing = nil } })) {
            Button("Annuler", role: .cancel) {}
            Button("Supprimer", role: .destructive) { if let erasing { Task { await erase(erasing) } } }
        } message: {
            Text("Sa progression, ses épisodes vus et ses marques « Vu » seront effacés. Ça impactera aussi tes statistiques (temps visionné). Cette action est définitive.")
        }
        .alert(naming == .rename ? "Renommer la liste" : "Nouvelle liste", isPresented: Binding(get: { naming != nil }, set: { if !$0 { naming = nil } })) {
            TextField("Nom de la liste", text: $name)
            Button("Annuler", role: .cancel) {}
            Button("Enregistrer") { save(naming) }
        }
        .sheet(isPresented: $sharing) { if let list { ShareListSheet(list: list).environment(\.locale, model.language.locale) } }
        .alert("Supprimer cette liste ?", isPresented: $deleting) {
            Button("Annuler", role: .cancel) {}
            Button("Supprimer", role: .destructive) {
                guard let list else { return }
                router.libraryPart = .lists
                model.deleteList(list.id)
            }
        } message: { Text("« \(list?.name ?? "") » sera supprimée partout.") }
        // Autre profil, ou liste supprimée ailleurs.
        .onChange(of: model.customLists.map(\.id)) {
            if case .list = part, list == nil { router.libraryPart = .lists }
        }
    }

    private func tabName(_ part: LibraryPart) -> Text {
        switch part {
        case .shelf(.watchlist): Text("À voir")
        case .shelf(.watched): Text("Vu")
        case .shelf(.favorites): Text("Favoris")
        case .watching: Text("En cours")
        case .lists, .list: Text("Listes")
        }
    }

    private func listRow(_ list: CustomList) -> some View {
        Button { router.libraryPart = .list(list.id) } label: {
            HStack(spacing: 14) {
                let posters = list.items.compactMap(\.posterPath).prefix(3)
                if !posters.isEmpty {
                    HStack(spacing: 4) {
                        ForEach(Array(posters.enumerated()), id: \.offset) { _, path in
                            RemoteImage(url: TmdbImage.poster(path), maxPixel: 200, placeholder: Ink.waiting)
                                .frame(width: 40, height: 60).clipShape(RoundedRectangle(cornerRadius: 6))
                        }
                    }
                    .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: list.name).font(.headline).lineLimit(1)
                    Text("^[\(list.items.count) titre](inflect: true)").font(.footnote).foregroundStyle(Ink.muted)
                }
                Spacer(minLength: 0)
                Grip()
            }
            .foregroundStyle(.white).frame(minHeight: 60).contentShape(.rect)
        }
        .accessibilityActions { moveActions { step in
            let ids = model.customLists.map(\.id)
            if let moved = ids.shifting(list.id, by: step) { model.orderLists(moved) }
        } }
        .listRowBackground(Color.clear)
        .listRowSeparatorTint(Ink.line)
    }

    /// Ranger sans glisser, avec VoiceOver.
    @ViewBuilder
    private func moveActions(_ move: @escaping (Int) -> Void) -> some View {
        Button("Monter") { move(-1) }
        Button("Descendre") { move(1) }
    }

    private func itemMove(_ keys: [String]) -> ((IndexSet, Int) -> Void)? {
        guard let list else { return nil }
        return { from, to in
            var keys = keys
            keys.move(fromOffsets: from, toOffset: to)
            model.order(keys, inList: list.id)
        }
    }

    private func shift(_ key: String, by step: Int, in keys: [String]) {
        if let list, let moved = keys.shifting(key, by: step) { model.order(moved, inList: list.id) }
    }

    private func remove(_ item: MediaItem, _ entry: ContinueEntry?) {
        settle()
        let text = Text("« \(item.title) » retiré")
        if part == .watching {
            guard let entry else { return }
            withdrawn.insert(entry.mediaKey)
            note = Note(text: text, undo: { withdrawn.remove(entry.mediaKey) }, settle: {
                model.hideFromContinue(entry)
                withdrawn.remove(entry.mediaKey)
            })
            return
        }
        let before = model.store.values
        switch part {
        case .shelf(let shelf): model.toggle(shelf, item)
        case .list(let id): model.toggle(item.listItem, inList: id)
        case .watching, .lists: return
        }
        let after = model.store.values, profile = model.accounts.account?.profileId
        // Remises telles quelles : la place dans la liste et les épisodes vus reviennent aussi.
        let changed = Set(before.keys).union(after.keys).filter { before[$0] != after[$0] && SyncMerge.isSynced($0) }
        note = Note(text: text, undo: {
            guard model.accounts.account?.profileId == profile else { return }
            model.store.setAll(Dictionary(uniqueKeysWithValues: changed.map { ($0, before[$0]) }))
        })
    }

    private func settle() {
        note?.settle()
        note = nil
    }

    private func erase(_ target: Erasing) async {
        settle()
        do {
            try await model.eraseHistory(target.entry)
            note = Note(text: Text("Supprimé de l'historique"))
        } catch { note = Note(text: Text("Impossible de supprimer ce titre pour l'instant. Réessaie dans un moment.")) }
    }

    private var emptyTitle: LocalizedStringKey {
        switch part {
        case .shelf(.watchlist): "Ta liste est vide."
        case .watching: historyOff ? "Historique désactivé" : "Rien en cours"
        case .shelf(.favorites): "Tu n'as pas encore de favoris"
        case .shelf(.watched): "Aucun titre vu"
        case .lists, .list: "Cette liste est vide"
        }
    }

    private var historyOff: Bool { Library.historyDisabled(model.store.values) }

    private var emptyMessage: LocalizedStringKey {
        switch part {
        case .shelf(.watchlist): "Ajoute un film ou une série depuis sa fiche."
        case .watching: historyOff ? "Tu as coupé l'historique dans les paramètres : rien n'est enregistré pour ce profil." : "Lance un film ou un épisode : il apparaîtra ici tant que tu ne l'as pas fini."
        case .shelf(.favorites): "Ajoute un favori depuis une fiche, avec le cœur."
        case .shelf(.watched): "Les films que tu finis et les séries dont tu as vu tous les épisodes sortis arrivent ici."
        case .lists, .list: "Ajoute un titre depuis sa fiche, avec le bouton « Listes »."
        }
    }

    private func ask(_ naming: Naming, _ name: String) {
        self.name = name
        self.naming = naming
    }

    private func save(_ naming: Naming?) {
        let name = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(CustomList.nameLimit))
        guard !name.isEmpty else { return }
        if naming == .rename {
            if let list { model.renameList(list.id, name) }
        } else {
            let known = Set(model.customLists.map(\.id))
            _ = model.createList(name)
            if let new = model.customLists.first(where: { !known.contains($0.id) }) { router.libraryPart = .list(new.id) }
        }
    }

    /// Complète titres et affiches manquants, quelques fiches à la fois.
    private func fill(_ items: [MediaItem]) async {
        let missing = items.filter { $0.title.isEmpty || $0.posterPath == nil }
        for start in stride(from: 0, to: missing.count, by: 6) {
            let found = await withTaskGroup(of: MediaItem?.self) { group in
                for item in missing[start..<min(start + 6, missing.count)] {
                    group.addTask { [catalog = model.catalog] in try? await catalog.details(type: item.type, id: item.id).item }
                }
                var found: [MediaItem] = []
                for await item in group { if let item { found.append(item) } }
                return found
            }
            guard !Task.isCancelled else { return }
            for item in found { filled[item.key] = item }
        }
    }
}

/// Un titre de la bibliothèque : toucher ouvre la fiche, le rond lance la lecture, appui long ouvre le menu.
private struct LibraryRow: View {
    let item: MediaItem
    /// Titre en cours : où il en est.
    let entry: ContinueEntry?
    var shelf: Shelf?
    /// Titre d'une liste perso : on le range en tenant les trois traits.
    var list: String?
    let remove: () -> Void
    let erase: (ContinueEntry) -> Void
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @State private var details: Details?

    private var shown: MediaItem { details?.item ?? item }

    private var facts: String {
        let runtime = item.type == .movie ? details?.runtime.flatMap { $0 > 0 ? Format.duration(minutes: $0) : nil } : nil
        return [String(localized: item.type == .tv ? "Série" : "Film", bundle: L10n.bundle), shown.year, runtime].compactMap(\.self).joined(separator: " · ")
    }

    var body: some View {
        HStack(spacing: 14) {
            // Sans effet d'appui à nous : il s'ajouterait à celui du menu d'Apple.
            Button { router.open(shown) } label: { title.contentShape(.rect) }
                .buttonStyle(.plain)
                .accessibilityIdentifier("poster")
                // Sur le titre seul : ailleurs, l'appui long range la ligne.
                .titleMenu(shown, started: entry, list: list, shelf: shelf, preview: AnyView(title.frame(width: 300).padding(14).background(Ink.card)),
                           remove: remove, erase: entry.map { entry in { erase(entry) } })
            Button { if let entry { router.launch(entry, model: model) } else { router.launch(shown, model: model) } } label: {
                Image(systemName: "play.fill").foregroundStyle(.white).frame(width: 44, height: 44).background(Ink.card, in: Circle())
            }
            .accessibilityLabel(Text(entry == nil ? "Regarder" : "Reprendre"))
            if list != nil { Grip() }
        }
        // Deux boutons dans une ligne : sans style, la ligne entière les toucherait ensemble.
        .buttonStyle(PressStyle())
        .task(id: model.catalogRevision) { details = try? await model.catalog.details(type: item.type, id: item.id) }
    }

    private var title: some View {
        HStack(spacing: 14) {
            RemoteImage(url: TmdbImage.poster(shown.posterPath), maxPixel: 342, placeholder: Ink.waiting)
                .frame(width: 56, height: 84).clipShape(RoundedRectangle(cornerRadius: 8))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: shown.title).font(.subheadline.weight(.semibold)).foregroundStyle(.white).lineLimit(2).multilineTextAlignment(.leading)
                Text(verbatim: facts).font(.footnote).foregroundStyle(Ink.muted).lineLimit(1)
                if let entry {
                    Text(verbatim: Format.continueSubtitle(entry) ?? "").font(.footnote).foregroundStyle(Ink.soft).lineLimit(1)
                    if entry.ratio > 0 { WatchBar(ratio: entry.ratio).clipShape(Capsule()).frame(maxWidth: 150).padding(.top, 3) }
                } else if let rating = shown.rating, rating > 0 {
                    Label { Text(verbatim: Format.rating(rating, locale: model.language.locale)) } icon: { Image(systemName: "star.fill") }
                        .labelStyle(TightLabel()).font(.footnote).foregroundStyle(Ink.star)
                }
            }
            Spacer(minLength: 0)
        }
    }
}

/// Retrait fait, avec « Annuler ».
private struct NoteBar: View {
    let text: Text
    let undo: (() -> Void)?

    var body: some View {
        HStack(spacing: 12) {
            text.font(.subheadline).lineLimit(3)
            Spacer(minLength: 0)
            if let undo {
                Button("Annuler", action: undo)
                    .font(.subheadline.weight(.semibold)).padding(.horizontal, 14).frame(minHeight: 44)
                    .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
                    .buttonStyle(PressStyle())
            }
        }
        .foregroundStyle(.white)
        .frame(minHeight: 44)
        .padding(.leading, 14).padding([.vertical, .trailing], 6)
        .background(Ink.card, in: RoundedRectangle(cornerRadius: Ink.corner))
        .overlay(RoundedRectangle(cornerRadius: Ink.corner).stroke(Ink.line))
        .padding(.horizontal, Ink.side).padding(.bottom, 8)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}

/// Trois traits d'une ligne qui se déplace.
private struct Grip: View {
    var body: some View {
        Image(systemName: "line.3.horizontal").font(.body.weight(.medium)).foregroundStyle(Ink.muted)
            .frame(width: 30, height: 44).contentShape(.rect).accessibilityHidden(true)
    }
}

private extension [String] {
    /// L'élément déplacé d'un rang ; `nil` au bout de la liste.
    func shifting(_ value: String, by step: Int) -> [String]? {
        guard let index = firstIndex(of: value), indices.contains(index + step) else { return nil }
        var out = self
        out.swapAt(index, index + step)
        return out
    }
}

/// « Ajouter à une liste » : les listes perso avec une coche, et « Nouvelle liste ».
struct ListPickerScreen: View {
    let item: CustomList.Item
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var naming = false
    @State private var name = ""
    /// Titre complété depuis la fiche, si la carte n'avait ni nom ni affiche.
    @State private var details: Details?

    private var target: CustomList.Item { details?.item.listItem ?? item }

    var body: some View {
        NavigationStack {
            List {
                SwiftUI.Section {
                    ForEach(model.customLists) { list in
                        let added = list.contains(id: item.id, type: item.type)
                        Button { model.toggle(target, inList: list.id) } label: {
                            HStack(spacing: 14) {
                                Image(systemName: added ? "checkmark.circle.fill" : "circle").foregroundStyle(added ? Theme.accent : Ink.muted)
                                Text(verbatim: list.name).lineLimit(1)
                                Spacer()
                                Text(verbatim: "\(list.items.count)").foregroundStyle(Ink.muted)
                            }
                        }
                        .accessibilityAddTraits(added ? .isSelected : [])
                    }
                    Button { name = ""; naming = true } label: { Label("Nouvelle liste", systemImage: "plus") }
                } header: { Text(verbatim: target.title) }
                    .foregroundStyle(.white)
            }
            .navigationTitle(Text("Ajouter à une liste"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Terminé") { dismiss() } }
        }
        .alert("Nouvelle liste", isPresented: $naming) {
            TextField("Nom de la liste", text: $name)
            Button("Annuler", role: .cancel) {}
            Button("Enregistrer") {
                let name = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(CustomList.nameLimit))
                if !name.isEmpty { _ = model.createList(name, with: [target]) }
            }
        }
        .task {
            guard item.posterPath == nil || item.title.isEmpty, let type = MediaType(rawValue: item.type) else { return }
            details = try? await model.catalog.details(type: type, id: item.id)
        }
    }
}

/// « Chaînes TV » et « Listes partagées » : chaque carte est une ligne de la liste.
private struct OtherFavorites: View {
    /// Dit pourquoi une liste ne s'ouvre pas.
    let say: (Text) -> Void
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    /// Avec leurs autres serveurs, quand la TV en direct répond.
    @State private var known: [LiveChannel] = []
    @State private var opening = false

    var body: some View {
        let values = model.store.values
        let kept = Library.liveFavorites(values), lists = SharedListFavorite.read(values[SharedListFavorite.key])
        let channels = known.isEmpty ? kept : known.filter { Library.isLiveFavorite(values, $0) }
        Group {
            if !kept.isEmpty {
                BlockTitle("Chaînes TV").padding(.top, 14).task(id: kept.map(\.id)) { known = await LiveGuide(model).favoriteChannels() }
                ForEach(channels) { LiveRow(channel: $0, list: channels) }
            }
            if !lists.isEmpty {
                BlockTitle("Listes partagées").padding(.top, 14)
                ForEach(lists) { one in SharedListFavoriteRow(list: one) { Task { await open(one.code) } }.disabled(opening) }
            }
        }
        .listRowInsets(EdgeInsets(top: 5, leading: Ink.side, bottom: 5, trailing: Ink.side))
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }

    private func open(_ code: String) async {
        guard !opening else { return }
        opening = true
        defer { opening = false }
        do {
            router.push(.explore(.sharedList(try await model.accounts.api.sharedList(code: code))))
        } catch AccountError.http(404) {
            say(Text("Elle n'est plus partagée, ou son lien est incomplet."))
        } catch {
            say(Text("Le serveur Movix ne répond pas. Vérifie ta connexion, puis réessaie."))
        }
    }
}
