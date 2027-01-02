import SwiftUI

/// Liste de la page 4K du site (`/api/vodix/4k`) : ce qui se regarde, et ce qui arrive.
nonisolated struct UhdBoard: Decodable, Sendable {
    /// Dans l'ordre du filtre du site.
    enum Quality: String, CaseIterable, Sendable {
        case all, uhd = "4k", fullHd = "1080p", other
    }

    struct Title: Decodable, Sendable, Identifiable {
        var kind: String
        var tmdb: Int
        var title: String
        var poster: String?
        var backdrop: String?
        var year: String?
        var overview: String?
        var download: Double?
        var transfer: Double?
        var encoding: Double?

        var id: String { "\(kind):\(tmdb)" }

        var item: MediaItem {
            MediaItem(id: tmdb, type: kind == "tv" ? .tv : .movie, title: title, posterPath: poster, backdropPath: backdrop,
                      overview: overview ?? "", rating: nil, year: year)
        }

        /// Étapes à la suite : téléchargement, copie, encodage. Sans copie annoncée, elle suit le téléchargement.
        private var steps: [Double] { [download ?? 0, transfer ?? ((download ?? 0) >= 100 ? 100 : 0), encoding ?? 0] }
        var waiting: Bool { steps.allSatisfy { $0 <= 0 } }
        var ready: Bool { steps.allSatisfy { $0 >= 100 } }
        var ratio: Double { steps.reduce(0, +) / 300 }
    }

    private struct Lossy: Decodable {
        let title: Title?
        init(from decoder: any Decoder) throws { title = try? Title(from: decoder) }
    }

    var qualities: [Quality]
    var available: [Title]
    var upcoming: [Title]

    private enum Keys: String, CodingKey { case qualities, available, upcoming }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: Keys.self)
        qualities = ((try? values.decode([String].self, forKey: .qualities)) ?? []).compactMap(Quality.init(rawValue:))
        available = ((try? values.decode([Lossy].self, forKey: .available)) ?? []).compactMap(\.title)
        upcoming = ((try? values.decode([Lossy].self, forKey: .upcoming)) ?? []).compactMap(\.title)
    }
}

extension MovixApi {
    /// Réponse 2xx lue en JSON ; toute autre réponse est une panne.
    nonisolated func json<T: Decodable & Sendable>(_ type: T.Type, _ method: String = "GET", _ path: String, query: [String: String] = [:],
                                                   headers: [String: String] = [:], body: Data? = nil, timeout: TimeInterval = defaultTimeout) async throws -> T {
        let (data, code) = try await request(method, path, query: query, headers: headers, json: body, timeout: timeout)
        guard (200..<300).contains(code) else { throw MovixApiError.http(code) }
        return try JSONDecoder().decode(type, from: data)
    }

    nonisolated func uhdBoard(_ quality: UhdBoard.Quality, english: Bool) async throws -> UhdBoard {
        var query: [String: String] = [:]
        if english { query["lang"] = "en" }
        if quality != .uhd { query["quality"] = quality.rawValue }
        return try await json(UhdBoard.self, "GET", "api/vodix/4k", query: query)
    }
}

/// « En 4K » : le dernier arrivé en grand, puis les films, les séries et ce qui arrive.
struct UhdScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @State private var quality = UhdBoard.Quality.uhd
    @State private var part = Part.movies
    @State private var query = ""
    @State private var board: UhdBoard?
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

    private struct LoadKey: Hashable {
        var quality: UhdBoard.Quality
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
        .toolbar {
            if let qualities = board?.qualities, qualities.count > 1 {
                Menu {
                    Picker("Qualité", selection: $quality) { ForEach(qualities, id: \.self) { Self.name($0).tag($0) } }
                } label: { Self.name(quality).fontWeight(.semibold) }
            }
        }
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: Text("Chercher un titre en 4K"))
        .refreshable { await load() }
        .task(id: LoadKey(quality: quality, attempt: attempt, revision: model.catalogRevision)) {
            board = nil
            await load()
        }
    }

    private static func name(_ quality: UhdBoard.Quality) -> Text {
        switch quality {
        case .all: Text("Tout")
        case .uhd: Text(verbatim: "4K")
        case .fullHd: Text(verbatim: "1080p")
        case .other: Text("Autres")
        }
    }

    @ViewBuilder
    private func content(_ board: UhdBoard) -> some View {
        if text.isEmpty, let first = board.available.first { hero(first) }
        Picker("Type", selection: $part) { ForEach(Part.allCases, id: \.self) { Text($0.label).tag($0) } }
            .pickerStyle(.segmented).padding(.horizontal, Ink.side)
        let shown = (part == .soon ? board.upcoming : board.available.filter { ($0.kind == "tv") == (part == .series) })
            .filter { text.isEmpty || $0.title.localizedStandardContains(text) }
        if shown.isEmpty {
            StateView(icon: "film", title: text.isEmpty ? "Aucun titre en 4K pour le moment." : "Aucun résultat pour « \(text) »")
        } else if part == .soon {
            LazyVStack(spacing: 12) { ForEach(shown) { soon($0) } }.padding(.horizontal, Ink.side)
        } else {
            PosterGrid(items: shown.map(\.item))
        }
    }

    private func hero(_ title: UhdBoard.Title) -> some View {
        Button { router.open(title.item) } label: {
            Color.clear.aspectRatio(16 / 10, contentMode: .fit)
                .overlay { RemoteImage(url: TmdbImage.backdrop(title.backdrop), maxPixel: 1280, placeholder: Ink.waiting) }
                .overlay { LinearGradient(colors: [.clear, .black.opacity(0.9)], startPoint: .center, endPoint: .bottom) }
                .overlay(alignment: .bottomLeading) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Dernier arrivé").font(.caption.weight(.semibold)).foregroundStyle(Ink.soft)
                        Text(verbatim: title.title).font(.title2.bold()).lineLimit(2)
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
        .padding(.horizontal, Ink.side)
    }

    private func soon(_ title: UhdBoard.Title) -> some View {
        Button { router.open(title.item) } label: {
            HStack(spacing: 14) {
                RemoteImage(url: TmdbImage.poster(title.poster), maxPixel: 342, placeholder: Ink.waiting)
                    .frame(width: 56, height: 84).clipShape(RoundedRectangle(cornerRadius: 8))
                VStack(alignment: .leading, spacing: 6) {
                    Text(verbatim: title.title).font(.subheadline.weight(.semibold)).lineLimit(2).multilineTextAlignment(.leading)
                    Text(title.ready ? "Prêt" : title.waiting ? "En file d'attente" : "En préparation").font(.footnote).foregroundStyle(Ink.muted)
                    if !title.waiting { WatchBar(ratio: title.ratio).clipShape(Capsule()) }
                }
                Spacer(minLength: 0)
            }
            .foregroundStyle(.white).contentShape(.rect)
        }
        .buttonStyle(PressStyle())
    }

    private func load() async {
        failed = false
        do {
            var found = try await model.sources.api.uhdBoard(quality, english: L10n.language == .en)
            found.available = await allowed(found.available)
            found.upcoming = await allowed(found.upcoming)
            if !Task.isCancelled { board = found }
        } catch { if !Task.isCancelled { failed = true } }
    }

    private func allowed(_ titles: [UhdBoard.Title]) async -> [UhdBoard.Title] {
        await model.catalog.allowedOnly(titles) { TitleRef(type: $0.kind == "tv" ? .tv : .movie, id: $0.tmdb) }
    }
}
