import SwiftUI

extension MovixApi {
    /// Réponse 2xx lue en JSON ; toute autre réponse est une panne.
    nonisolated func json<T: Decodable & Sendable>(_ type: T.Type, _ method: String = "GET", _ path: String, query: [String: String] = [:],
                                                   headers: [String: String] = [:], body: Data? = nil, timeout: TimeInterval = defaultTimeout) async throws -> T {
        let (data, code) = try await request(method, path, query: query, headers: headers, json: body, timeout: timeout)
        guard (200..<300).contains(code) else { throw MovixApiError.http(code) }
        return try JSONDecoder().decode(type, from: data)
    }
}

/// « En 4K », et rien d'autre : le dernier arrivé en grand, puis les films, les séries et ce qui arrive.
struct UhdScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @State private var part = Part.movies
    @State private var query = ""
    @State private var board: Board?
    /// Où en est chaque titre de « Bientôt ».
    @State private var states: [String: UhdSteps.Soon] = [:]
    @State private var failed = false
    @State private var attempt = 0

    private enum Part: CaseIterable {
        case movies, series, soon

        var label: LocalizedStringKey {
            switch self {
            case .movies: "Films"
            case .series: "Séries"
            case .soon: "Bientôt"
            }
        }
    }

    /// Ce que le profil a le droit de voir de la liste du serveur.
    private struct Board {
        var available: [UhdTitle]
        var upcoming: [UhdTitle]
    }

    private struct LoadKey: Hashable {
        var attempt: Int
        var revision: Int
    }

    private var text: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        Page(title: "En 4K") {
            if let board {
                content(board)
            } else if failed {
                StateView(icon: "wifi.slash", title: "Liste injoignable", movix: true, action: "Réessayer") { attempt += 1 }
            } else {
                ProgressView().frame(maxWidth: .infinity).padding(100)
            }
        }
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: Text("Chercher un titre en 4K"))
        .refreshable { await load() }
        .task(id: LoadKey(attempt: attempt, revision: model.catalogRevision)) {
            board = nil
            await load()
            await follow()
        }
    }

    @ViewBuilder
    private func content(_ board: Board) -> some View {
        if text.isEmpty, let first = board.available.first { hero(first) }
        Picker("Type", selection: $part) { ForEach(Part.allCases, id: \.self) { Text($0.label).tag($0) } }
            .pickerStyle(.segmented).padding(.horizontal, Ink.side)
        let shown = (part == .soon ? board.upcoming : board.available.filter { ($0.item.type == .tv) == (part == .series) })
            .filter { text.isEmpty || $0.item.title.localizedStandardContains(text) }
        if shown.isEmpty {
            StateView(icon: "film", title: text.isEmpty ? "Aucun titre en 4K pour le moment." : "Aucun résultat pour « \(text) »")
        } else if part == .soon {
            LazyVStack(spacing: 12) { ForEach(shown, id: \.item.key) { soon($0) } }.padding(.horizontal, Ink.side)
        } else {
            PosterGrid(items: shown.map(\.item))
        }
    }

    /// La grande image ouvre la fiche ; une série se lance depuis ses épisodes, comme sur le site.
    private func hero(_ title: UhdTitle) -> some View {
        VStack(spacing: 12) {
            picture(title)
            HStack(spacing: 10) {
                if title.item.type == .movie {
                    Button { router.launch(title.item, model: model, wantsUHD: true) } label: { Label("Regarder en 4K", systemImage: "play.fill") }
                    .buttonStyle(WideButtonStyle())
                }
                Button { router.open(title.item) } label: { Label("Voir la fiche", systemImage: "info.circle") }
                    .buttonStyle(WideButtonStyle(primary: title.item.type == .tv))
            }
        }
        .padding(.horizontal, Ink.side)
    }

    private func pill(_ title: UhdTitle) -> Text {
        let name = title.best ?? "4K"
        return title.isNew() ? Text("Nouveau en \(name)") : Text("Disponible en \(name)")
    }

    private func facts(_ title: UhdTitle) -> Text {
        let rest = [title.item.year, title.runtime.map(Format.duration(minutes:))].compactMap(\.self)
        return (title.item.type == .tv ? Text("Série") : Text("Film")) + Text(verbatim: rest.map { " · " + $0 }.joined())
    }

    private func picture(_ title: UhdTitle) -> some View {
        Button { router.open(title.item) } label: {
            Color.clear.aspectRatio(16 / 10, contentMode: .fit)
                .overlay { RemoteImage(url: TmdbImage.backdrop(title.item.backdropPath), maxPixel: 1280, placeholder: Ink.waiting) }
                .overlay { LinearGradient(colors: [.clear, .black.opacity(0.9)], startPoint: .center, endPoint: .bottom) }
                .overlay(alignment: .bottomLeading) {
                    VStack(alignment: .leading, spacing: 4) {
                        pill(title).font(.caption.weight(.semibold)).padding(.horizontal, 10).frame(minHeight: 26)
                            .background(.black.opacity(0.6), in: Capsule()).overlay(Capsule().stroke(Ink.line))
                        Text(verbatim: title.item.title).font(.title2.bold()).lineLimit(2)
                        facts(title).font(.footnote).foregroundStyle(Ink.soft)
                        Text("Se regarde avec la source Vodix.").font(.caption).foregroundStyle(Ink.soft)
                    }
                    .multilineTextAlignment(.leading).foregroundStyle(.white).padding(16)
                }
                .clipShape(RoundedRectangle(cornerRadius: 16))
                .contentShape(.rect)
        }
        .buttonStyle(PressStyle())
        .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: 16))
        .titleMenu(title.item)
    }

    private func soon(_ title: UhdTitle) -> some View {
        let state = states[title.item.key] ?? title.steps.soon(before: nil, seconds: 0)
        return Button { router.open(title.item) } label: {
            HStack(spacing: 14) {
                RemoteImage(url: TmdbImage.poster(title.item.posterPath), maxPixel: 342, placeholder: Ink.waiting)
                    .frame(width: 56, height: 84).clipShape(RoundedRectangle(cornerRadius: 8))
                VStack(alignment: .leading, spacing: 6) {
                    Text(verbatim: title.item.title).font(.subheadline.weight(.semibold)).lineLimit(2).multilineTextAlignment(.leading)
                    words(state).font(.footnote).foregroundStyle(Ink.muted)
                    if state != .waiting { WatchBar(ratio: (title.steps.download + title.steps.transfer + title.steps.encoding) / 300).clipShape(Capsule()) }
                }
                Spacer(minLength: 0)
            }
            .foregroundStyle(.white).contentShape(.rect)
        }
        .buttonStyle(PressStyle())
    }

    private func words(_ state: UhdSteps.Soon) -> Text {
        switch state {
        case .ready: Text("Prêt")
        case .waiting: Text("En file d’attente")
        case .working: Text("En préparation")
        case .time(let minutes): Text("Prêt dans \(Format.duration(minutes: minutes))")
        case .days(let days): Text("Prêt dans \(days) jours")
        }
    }

    private func load() async {
        failed = false
        do {
            let found = try await read()
            if !Task.isCancelled { (board, states) = (found, [:]) }
        } catch { if !Task.isCancelled { failed = true } }
    }

    private func read() async throws -> Board {
        let found = try await model.sources.api.uhdBoard(.uhd, language: L10n.language == .en ? "en" : "fr")
        return Board(available: await allowed(found.available), upcoming: await allowed(found.upcoming))
    }

    /// Le serveur relit sa liste au plus une fois par minute ; deux lectures donnent la vitesse, donc le temps restant.
    private func follow() async {
        var at = ContinuousClock.now
        while board?.upcoming.isEmpty == false {
            try? await Task.sleep(for: .seconds(60))
            guard !Task.isCancelled else { return }
            let old = Dictionary(board?.upcoming.map { ($0.item.key, $0.steps) } ?? [], uniquingKeysWith: { first, _ in first })
            guard let found = try? await read(), !Task.isCancelled else { continue }
            let now = ContinuousClock.now, seconds = (now - at) / .seconds(1)
            at = now
            states = Dictionary(found.upcoming.map { ($0.item.key, $0.steps.soon(before: old[$0.item.key], seconds: seconds)) }, uniquingKeysWith: { first, _ in first })
            board = found
        }
    }

    private func allowed(_ titles: [UhdTitle]) async -> [UhdTitle] {
        await model.catalog.allowedOnly(titles) { TitleRef(type: $0.item.type, id: $0.item.id) }
    }
}
