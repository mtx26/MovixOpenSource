import SwiftUI

/// Parties de « Ma liste ».
enum LibraryPart: Hashable {
    case shelf(Shelf)
    case watching
    case list(String)
}

/// Titres gardés : à voir, en cours, vus, favoris et listes perso, le dernier ajouté d'abord.
struct LibraryScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    /// Titres et affiches lus sur TMDB pour les entrées qui n'en ont pas (marques posées par le serveur).
    @State private var filled: [String: MediaItem] = [:]
    /// Titres visibles pour un profil limité.
    @State private var allowed: [MediaItem]?
    @State private var allowedKey: LoadKey?
    @State private var naming: Naming?
    @State private var name = ""
    @State private var deleting = false

    private enum Naming { case new, rename }

    private struct LoadKey: Equatable {
        var revision: Int
        var keys: [String]
    }

    private var part: LibraryPart { router.libraryPart }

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
        case .watching: model.continueWatching.map(\.placeholderItem)
        case .list: (list?.items ?? []).compactMap { item($0.id, $0.type, $0.title, $0.posterPath) }
        }
        return all.filter { seen.insert($0.key).inserted }.map { filled[$0.key] ?? $0 }
    }

    /// Sagas rangées dans la partie ouverte.
    private var sagas: [Saga] {
        guard model.accounts.ageLimit == 0 else { return [] }
        return switch part {
        case .shelf(.watched), .watching: []
        case .shelf(let shelf): Library.sagas(model.store.values, shelf)
        case .list: (list?.items ?? []).filter { $0.type == "collection" }.map { Saga(id: $0.id, name: $0.title, posterPath: $0.posterPath) }
        }
    }

    var body: some View {
        let all = stored
        let key = LoadKey(revision: model.catalogRevision, keys: all.map(\.key))
        let items = model.accounts.ageLimit == 0 ? all : (allowedKey == key ? allowed : nil)
        Page(title: "Ma liste") {
            ChipRow {
                chip(.shelf(.watchlist), Text("À voir"), "bookmark")
                chip(.watching, Text("En cours"), "play")
                chip(.shelf(.watched), Text("Vu"), "eye")
                chip(.shelf(.favorites), Text("Favoris"), "heart")
                ForEach(model.customLists) { chip(.list($0.id), Text(verbatim: $0.name), "list.bullet") }
                Chip(label: Text("Nouvelle liste"), icon: "plus") { ask(.new, "") }
            }
            if let list {
                HStack(spacing: 10) {
                    Button { ask(.rename, list.name) } label: { Label("Renommer", systemImage: "pencil") }
                    Button { deleting = true } label: { Label("Supprimer", systemImage: "trash") }
                }
                .buttonStyle(WideButtonStyle(primary: false))
                .padding(.horizontal, Ink.side)
            }
            if let items {
                if items.isEmpty, sagas.isEmpty {
                    StateView(icon: "bookmark", title: all.isEmpty ? "C'est vide pour l'instant" : "Rien pour ce profil ici",
                              detail: all.isEmpty ? emptyMessage : "Les titres de ta liste ne sont pas disponibles pour ce profil.")
                }
                if !sagas.isEmpty { Strip(title: Text("Sagas"), icon: "square.stack.3d.up") { ForEach(sagas) { SagaButton(saga: $0) } } }
                if part == .watching { watching(items) } else { PosterGrid(items: items) }
            } else {
                ProgressView().frame(maxWidth: .infinity).padding(40)
            }
        }
        .task(id: key) {
            await fill(all)
            guard model.accounts.ageLimit != 0 else { return }
            let found = await model.catalog.allowedOnly(all) { TitleRef(type: $0.type, id: $0.id) }
            guard !Task.isCancelled else { return }
            allowed = found
            allowedKey = key
        }
        .sensoryFeedback(.selection, trigger: part)
        .alert(naming == .rename ? "Renommer la liste" : "Nouvelle liste", isPresented: Binding(get: { naming != nil }, set: { if !$0 { naming = nil } })) {
            TextField("Nom de la liste", text: $name)
            Button("Annuler", role: .cancel) {}
            Button("Enregistrer") { save(naming) }
        }
        .confirmationDialog("Supprimer cette liste ?", isPresented: $deleting, titleVisibility: .visible) {
            Button("Supprimer", role: .destructive) {
                guard let list else { return }
                router.libraryPart = .shelf(.watchlist)
                model.deleteList(list.id)
            }
        } message: { Text("« \(list?.name ?? "") » sera supprimée partout.") }
        // Autre profil, ou liste supprimée ailleurs.
        .onChange(of: model.customLists.map(\.id)) {
            if case .list = part, list == nil { router.libraryPart = .shelf(.watchlist) }
        }
    }

    private func chip(_ value: LibraryPart, _ label: Text, _ icon: String) -> some View {
        Chip(label: label, icon: icon, selected: part == value) { router.libraryPart = value }
    }

    private func watching(_ items: [MediaItem]) -> some View {
        let byKey = Dictionary(items.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
        return LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 14)], spacing: 14) {
            ForEach(model.continueWatching.filter { byKey[$0.placeholderItem.key] != nil }) { entry in
                let item = byKey[entry.placeholderItem.key] ?? entry.placeholderItem
                Button { router.launch(entry, model: model) } label: {
                    PosterCard(item: item, width: nil, ratio: entry.ratio, footnote: Format.continueSubtitle(entry))
                }
                .buttonStyle(PressStyle())
                .continueMenu(entry, item: item)
            }
        }
        .padding(.horizontal, Ink.side)
    }

    private var emptyMessage: LocalizedStringKey {
        switch part {
        case .shelf(.watchlist): "Ajoute un film ou une série depuis sa fiche."
        case .watching: "Ce que tu commences arrive ici tout seul."
        case .shelf(.favorites): "Ajoute un favori depuis une fiche, avec le cœur."
        case .shelf(.watched): "Les films et les séries vus en entier arrivent ici."
        case .list: "Cette liste est vide. Ajoute un titre depuis sa fiche, avec le bouton « Listes »."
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
