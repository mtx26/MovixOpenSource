import SwiftUI

/// « Tu pourrais aimer » : trois films à la fin d'un film. Le film choisi montre ses infos ; OK ouvre sa fiche.
struct Ideas: View {
    let films: [MediaItem]
    let onClose: () -> Void
    let onOpen: (MediaItem) -> Void

    @Environment(AppModel.self) private var model
    /// Durée, âge et genres ne sont que dans la fiche ; le reste s'affiche sans l'attendre.
    @State private var details: [Int: Details] = [:]
    @State private var at = 0
    @FocusState private var focused: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 40) {
            Text("Tu pourrais aimer")
                .font(Theme.display(64, extraBold: true))
                .tracking(-64 * 0.02)
                .foregroundStyle(Theme.text)
            HStack(alignment: .top, spacing: Theme.Layout.gridSpacing) {
                ForEach(Array(films.enumerated()), id: \.element.id) { index, film in
                    Button { onOpen(film) } label: { PosterCard(item: film) }
                        .buttonStyle(CardButtonStyle())
                        .focused($focused, equals: index)
                        .accessibilityLabel(Text(verbatim: film.title))
                }
                if films.indices.contains(at) { info(films[at]) }
            }
        }
        .padding(.leading, Theme.Layout.pageLeading)
        .padding(.trailing, Theme.Layout.pageTrailing)
        .padding(.bottom, 96)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        .background(LinearGradient(stops: [
            .init(color: .black, location: 0.08), .init(color: .black.opacity(0.88), location: 0.48), .init(color: .black.opacity(0.35), location: 1),
        ], startPoint: .bottom, endPoint: .top))
        .ignoresSafeArea()
        .onExitCommand(perform: onClose)
        .onChange(of: focused) { if let focused { at = focused } }
        .task {
            await Task.yield()
            focused = 0
        }
        .task {
            for film in films {
                guard var found = try? await model.catalog.details(type: .movie, id: film.id) else { continue }
                // Les mêmes infos que sur les autres télés : ni réalisateur, ni statut.
                found.makers = []
                found.status = nil
                found.item.releasedOn = nil
                details[film.id] = found
            }
        }
    }

    private func info(_ film: MediaItem) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: film.title)
                .font(Theme.display(44))
                .foregroundStyle(Theme.text)
                .lineLimit(1)
            MetaLine(item: film, details: details[film.id], full: true)
                .padding(.top, 10)
            Text(verbatim: film.overview)
                .font(Theme.body(27))
                .lineSpacing(9)
                .foregroundStyle(Theme.textSoft)
                .lineLimit(3)
                .frame(maxWidth: 860, alignment: .leading)
                .padding(.top, 12)
        }
        .frame(maxWidth: .infinity, minHeight: Theme.Layout.poster.height, maxHeight: Theme.Layout.poster.height, alignment: .topLeading)
        .overlay(alignment: .bottomLeading) {
            Text("OK : voir la fiche · Retour : quitter")
                .font(Theme.body(25, weight: .medium))
                .foregroundStyle(Theme.textMuted)
                .offset(y: 44)
        }
        .padding(.leading, 36)
    }
}
