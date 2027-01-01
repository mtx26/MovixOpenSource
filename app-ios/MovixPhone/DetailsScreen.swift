import SwiftUI

/// Fiche courte d'un titre : image, titre, résumé et « Regarder ».
struct DetailsScreen: View {
    let item: MediaItem

    @Environment(AppModel.self) private var model
    @State private var details: Details?
    @State private var target: PlayTarget?

    private var shown: MediaItem { details?.item ?? item }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Color.clear
                    .aspectRatio(16 / 9, contentMode: .fit)
                    .overlay { RemoteImage(url: TmdbImage.backdrop(shown.backdropPath), maxPixel: 1280) }
                    .clipped()
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 16) {
                    Text(verbatim: shown.title)
                        .font(Theme.display(28, extraBold: true))
                        .foregroundStyle(Theme.text)
                    Text(verbatim: facts)
                        .font(Theme.body(15))
                        .foregroundStyle(Theme.textMuted)
                    Button { Task { await play() } } label: {
                        Label("Regarder", systemImage: "play.fill")
                            .font(Theme.body(17, weight: .semibold))
                            .frame(maxWidth: .infinity, minHeight: 36)
                    }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("play")
                    Text(verbatim: shown.overview)
                        .font(Theme.body(16))
                        .foregroundStyle(Theme.textSoft)
                }
                .padding(.horizontal, 16)
            }
            .padding(.bottom, 24)
        }
        .background(Theme.background)
        .navigationBarTitleDisplayMode(.inline)
        .task { details = try? await model.catalog.details(type: item.type, id: item.id) }
        .fullScreenCover(item: $target) { PlayerScreen(target: $0) }
    }

    private var facts: String {
        ([shown.year, details?.runtime.map(Format.duration(minutes:))].compactMap { $0 } + (details?.genres.prefix(2) ?? []))
            .joined(separator: " · ")
    }

    private func play() async {
        let request = item.type == .tv
            ? await model.episodeToPlay(item.id)
            : PlayRequest(type: .movie, tmdbId: item.id)
        target = PlayTarget(request: request, title: shown.title, backdropPath: shown.backdropPath,
                            seasons: request.isTv ? details?.seasonNumbers ?? [] : [])
    }
}

extension PlayTarget: Identifiable {
    var id: String { progressKey }
}
