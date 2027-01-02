import SwiftUI

/// Page 4K du site, sans sa grande image : ce qui se regarde avec notre source, puis ce qui arrive.
struct UhdScreen: View {
    private struct Page {
        let quality: UhdQuality
        var movies: UhdRow
        var series: UhdRow
        var soon: UhdRow
        var isEmpty: Bool { movies.items.isEmpty && series.items.isEmpty && soon.items.isEmpty }
    }

    @Environment(AppModel.self) private var model
    @State private var quality = UhdQuality.uhd
    @State private var qualities: [UhdQuality] = []
    @State private var page: Page?
    /// Par clé de titre ; un titre sorti de la liste depuis l'ouverture se regarde.
    @State private var states: [String: UhdSteps.Soon] = [:]
    @State private var failed = false
    @State private var loaded = ""
    @FocusState private var focus: String?

    /// Liste à l'écran : un serveur pas encore à jour rend la 4K quoi qu'on demande.
    private var shown: UhdQuality { page?.quality ?? quality }

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 28) {
                    ScreenTitle(text: shown.label.map { Text("En \($0)") } ?? (shown == .all ? Text("Tout le catalogue") : Text("Autres qualités")))
                        .padding(.leading, Theme.Layout.pageLeading)
                    if qualities.count > 1 {
                        HStack(spacing: Theme.Layout.choiceSpacing) {
                            ForEach(qualities, id: \.self) { value in
                                Button { quality = value } label: { Text(value.name) }
                                    .buttonStyle(PillButtonStyle(selected: value == quality, compact: true))
                                    .focused($focus, equals: "q:\(value.rawValue)")
                            }
                        }
                        .padding(.leading, Theme.Layout.pageLeading)
                        // Sur toute la largeur : sinon Haut, depuis une affiche plus à droite, ne trouve rien.
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .focusSection()
                    }
                    content
                }
                .padding(.vertical, 72)
            }
            .scrollClipDisabled()
        }
        .ignoresSafeArea()
        .toolbar(.hidden, for: .navigationBar)
        .opensOnCard(opening, $focus)
        .task(id: "\(quality)|\(model.catalogRevision)") { await load() }
    }

    /// La première affiche, sinon la qualité choisie.
    private var opening: String? {
        guard let page else { return nil }
        for (id, row) in [("m", page.movies), ("s", page.series), ("b", page.soon)] {
            if let first = row.items.first { return "\(id):\(first.key)" }
        }
        return qualities.count > 1 ? "q:\(quality.rawValue)" : nil
    }

    @ViewBuilder private var content: some View {
        if failed {
            LoadFailure("Liste injoignable", movix: true) { Task { await load(again: true) } }
                .padding(.leading, Theme.Layout.pageLeading)
        } else if let page, page.isEmpty {
            Group {
                if model.accounts.ageLimit != 0 {
                    NothingForProfile()
                } else {
                    shown.say("Aucun titre en \(shown.name) pour le moment.", "Aucun titre pour le moment.")
                        .font(Theme.body(30))
                        .foregroundStyle(Theme.textMuted)
                }
            }
            .padding(.leading, Theme.Layout.pageLeading)
        } else if let page {
            VStack(alignment: .leading, spacing: Theme.Layout.rowGap) {
                row("m", page.movies, shown.say("Films en \(shown.name)", "Films")) { self.page?.movies = $0 }
                row("s", page.series, shown.say("Séries en \(shown.name)", "Séries")) { self.page?.series = $0 }
                row("b", page.soon, shown.say("Bientôt en \(shown.name)", "Bientôt disponibles"),
                    note: shown.say("Ces titres ne se regardent pas encore en \(shown.name).", "Ces titres ne se regardent pas encore."), states: states) { self.page?.soon = $0 }
                source
                    .font(Theme.body(27, weight: .medium))
                    .foregroundStyle(Theme.textMuted)
                    .padding(.horizontal, Theme.Layout.pageLeading)
            }
            .id(shown)
        } else {
            Waiting()
        }
    }

    private var source: Text {
        switch shown {
        case .uhd: Text("La 4K se regarde uniquement avec la source Vodix, notre propre source.")
        case .other: Text("Ces titres n’existent pas encore en 4K ni en 1080p : 720p, SD ou qualité non indiquée. Ils se regardent avec la source Vodix.")
        case .all, .fhd: Text("Ces titres se regardent avec la source Vodix, notre propre source.")
        }
    }

    private func row(_ id: String, _ row: UhdRow, _ title: Text, note: Text? = nil, states: [String: UhdSteps.Soon]? = nil, grown: @escaping (UhdRow) -> Void) -> some View {
        UhdTitles(id: id, row: row, title: title, note: note, mixed: shown.label == nil, states: states, focus: $focus, grown: grown)
            // Une rangée compte la place du rail, absent ici.
            .padding(.leading, Theme.Layout.railWidth)
    }

    private func load(again: Bool = false) async {
        // Revenir d'une fiche relance la tâche : la page reste, seul l'avancement est relu.
        let asked = "\(quality)|\(model.catalogRevision)"
        if again || loaded != asked || page == nil {
            failed = false
            page = nil
            do {
                // Restriction illisible : une panne à dire, pas une page vide.
                try await model.catalog.limitNow()
                let board = try await model.movix.uhdBoard(quality, language: language)
                async let movies = longer(UhdRow(board.available.filter { $0.item.type == .movie }))
                async let series = longer(UhdRow(board.available.filter { $0.item.type == .tv }))
                async let soon = longer(UhdRow(board.upcoming))
                let found = await Page(quality: board.quality, movies: movies, series: series, soon: soon)
                guard !Task.isCancelled else { return }
                qualities = board.qualities
                states = soonStates(board, before: [:], seconds: 0)
                page = found
                loaded = asked
                await follow(steps(board))
            } catch {
                if !Task.isCancelled { failed = true }
            }
        } else {
            await follow([:])
        }
    }

    /// Le serveur relit sa liste au plus une fois par minute ; deux lectures donnent la vitesse.
    private func follow(_ first: [String: UhdSteps]) async {
        var before = first
        var at = ContinuousClock.now
        while page?.soon.items.isEmpty == false {
            try? await Task.sleep(for: .seconds(60))
            guard !Task.isCancelled else { return }
            guard let board = try? await model.movix.uhdBoard(quality, language: language), !Task.isCancelled else { continue }
            let now = ContinuousClock.now
            states = soonStates(board, before: before, seconds: (now - at) / .seconds(1))
            before = steps(board)
            at = now
        }
    }

    private var language: String { L10n.language == .en ? "en" : "fr" }

    private func steps(_ board: UhdBoard) -> [String: UhdSteps] {
        Dictionary(board.upcoming.map { ($0.item.key, $0.steps) }, uniquingKeysWith: { $1 })
    }

    private func soonStates(_ board: UhdBoard, before: [String: UhdSteps], seconds: Double) -> [String: UhdSteps.Soon] {
        Dictionary(board.upcoming.map { ($0.item.key, $0.steps.soon(before: before[$0.item.key], seconds: seconds)) }, uniquingKeysWith: { $1 })
    }

    private func longer(_ row: UhdRow) async -> UhdRow { await model.catalog.longer(row) }
}

private extension Catalog {
    func longer(_ row: UhdRow) async -> UhdRow {
        await row.longer { await self.allowedOnly($0) { TitleRef(type: $0.type, id: $0.id) } }
    }
}

private extension UhdQuality {
    var name: String {
        label ?? (self == .all ? String(localized: "Tout", bundle: L10n.bundle) : String(localized: "Autres", bundle: L10n.bundle))
    }

    /// « Films en 4K » ; « Tout » et « Autres » ne se disent pas « en … ».
    func say(_ text: LocalizedStringKey, _ plain: LocalizedStringKey) -> Text { Text(label == nil ? plain : text) }
}

/// Une rangée : les affiches suivantes arrivent quand on approche du bout.
private struct UhdTitles: View {
    let id: String
    let row: UhdRow
    let title: Text
    let note: Text?
    /// Liste qui mélange les qualités : chaque affiche dit la sienne.
    let mixed: Bool
    let states: [String: UhdSteps.Soon]?
    var focus: FocusState<String?>.Binding
    let grown: (UhdRow) -> Void

    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @State private var growing = false

    var body: some View {
        if !row.items.isEmpty {
            let bests = mixed ? Dictionary(row.titles.map { ($0.item.key, $0.best) }, uniquingKeysWith: { first, _ in first }) : [:]
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .firstTextBaseline, spacing: 28) {
                    RowTitle(text: title)
                    note.font(Theme.body(27, weight: .medium)).foregroundStyle(Theme.textMuted).lineLimit(1)
                }
                ScrollView(.horizontal) {
                    LazyHStack(alignment: .top, spacing: Theme.Layout.rowSpacing) {
                        ForEach(Array(row.items.enumerated()), id: \.element.key) { index, item in
                            Button { router.open(item) } label: {
                                UhdCard(item: item, best: bests[item.key] ?? nil, soon: states.map { $0[item.key] ?? .ready })
                            }
                            .buttonStyle(CardButtonStyle())
                            .titleMenu(item)
                            .focused(focus, equals: "\(id):\(item.key)")
                            .onAppear { if index >= row.items.count - 10 { grow() } }
                        }
                    }
                    .padding(.horizontal, Theme.Layout.contentLeading)
                    .padding(.vertical, 20)
                }
                .scrollClipDisabled()
            }
            .rowFocus(focus, row.items.map { "\(id):\($0.key)" })
        }
    }

    private func grow() {
        guard row.hasMore, !growing else { return }
        growing = true
        Task {
            grown(await model.catalog.longer(row))
            growing = false
        }
    }
}

private struct UhdCard: View {
    let item: MediaItem
    let best: String?
    let soon: UhdSteps.Soon?
    @Environment(\.cardState) private var state

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            PosterCard(item: item, mark: mark)
            if let soon {
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: item.title).foregroundStyle(Theme.text)
                    text(soon).foregroundStyle(Theme.textMuted)
                }
                .font(Theme.body(22, weight: .medium))
                .lineLimit(1)
                .frame(width: Theme.Layout.poster.width, alignment: .leading)
                .offset(y: state.focused ? 14 : 0)
            }
        }
    }

    private var mark: TopMark? {
        best.map { $0 == "4K" ? TopMark(text: Text(verbatim: $0), background: Theme.text, color: Theme.background) : TopMark(text: Text(verbatim: $0)) }
    }

    private func text(_ soon: UhdSteps.Soon) -> Text {
        switch soon {
        case .ready: Text("Prêt")
        case .waiting: Text("En file d’attente")
        case .working: Text("En préparation")
        case .time(let minutes): Text("Prêt dans \(Format.duration(minutes: minutes))")
        case .days(let days): Text("Prêt dans \(days) jours")
        }
    }
}
