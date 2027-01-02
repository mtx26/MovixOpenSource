import SwiftUI

/// Chiffres de toutes les demandes (`stats` de `GET /api/wishboard`).
nonisolated struct RequestStats: Decodable, Sendable, Equatable {
    var total: Int, pending: Int, added: Int, movies: Int, shows: Int

    private enum Root: String, CodingKey { case stats }
    private enum CodingKeys: String, CodingKey { case total, pending, added = "added_this_month", movies, shows = "tv" }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Root.self).nestedContainer(keyedBy: CodingKeys.self, forKey: .stats)
        // MySQL rend ses sommes en texte.
        func number(_ key: CodingKeys) throws -> Int {
            if let number = try? c.decode(Int.self, forKey: key) { return number }
            return Int(try c.decode(String.self, forKey: key)) ?? 0
        }
        (total, pending, added, movies, shows) = (try number(.total), try number(.pending), try number(.added), try number(.movies), try number(.shows))
    }
}

/// Ce que veut dire chaque état d'une demande, et où en sont les demandes.
struct RequestGuide: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var stats: RequestStats?

    private static let states: [(TitleRequest.Status, LocalizedStringKey)] = [
        (.pending, "Elle attend des votes."),
        (.searching, "L'équipe cherche une source."),
        (.added, "Validé : le titre arrive, ou il est déjà là."),
        (.notFound, "Aucune source pour le moment."),
        (.tooRecent, "Le titre vient de sortir."),
        (.rejected, "Par exemple, le titre est déjà sur Movix."),
    ]

    var body: some View {
        NavigationStack {
            List {
                SwiftUI.Section {
                    ForEach(Self.states, id: \.0) { status, meaning in
                        VStack(alignment: .leading, spacing: 8) {
                            StatusBadge(status: status, size: 14)
                            Text(meaning).font(.subheadline).foregroundStyle(Ink.soft)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                if let stats {
                    SwiftUI.Section("Statistiques") {
                        number("En attente", stats.pending)
                        number("Ajoutés ce mois", stats.added)
                        number("Films", stats.movies)
                        number("Séries", stats.shows)
                        number("Demandes au total", stats.total)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Ink.background)
            .navigationTitle(Text("Lexique des demandes"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button { dismiss() } label: { Label("Fermer", systemImage: "xmark") }.tint(.white) }
        }
        .preferredColorScheme(.dark)
        .task {
            // Sans réponse, le lexique seul suffit.
            guard let data = try? await model.accounts.api.send("GET", "api/wishboard?limit=1", body: nil, token: nil) else { return }
            stats = try? JSONDecoder().decode(RequestStats.self, from: data)
        }
    }

    private func number(_ title: LocalizedStringKey, _ value: Int) -> some View {
        LabeledContent { Text(value, format: .number).monospacedDigit() } label: { Text(title) }
    }
}
