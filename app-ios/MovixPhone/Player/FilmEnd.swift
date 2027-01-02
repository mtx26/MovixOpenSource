import SwiftUI

/// Fin d'un film : la suite de sa saga, ou « Tu pourrais aimer » et ses trois films. Mêmes règles que le site
/// et les télés : rien pendant le générique, rien ne part tout seul.
struct FilmEnd: View {
    let deck: PlayerDeck
    let lying: Bool
    let onClose: () -> Void

    private var controller: PlayerController { deck.controller }
    private var shown: Bool { controller.phase == .playing && controller.filmShown }

    var body: some View {
        ZStack {
            if shown {
                Color.black.onAppear { deck.panel = nil }
                Group {
                    if let film = controller.film {
                        SagaNext(film: film, lying: lying, onPlay: controller.playFilm, onReplay: controller.replay, onClose: onClose)
                    } else {
                        FilmIdeas(films: controller.ideas, lying: lying, onReplay: controller.replay, onClose: onClose)
                    }
                }
                .padding(.horizontal, lying ? 64 : 20)
                .frame(maxWidth: 820)
            }
        }
        .foregroundStyle(.white)
        .animation(.easeInOut(duration: 0.25), value: shown)
    }
}

/// Même écran que l'épisode suivant.
private struct SagaNext: View {
    let film: MediaItem
    let lying: Bool
    let onPlay: () -> Void
    let onReplay: () -> Void
    let onClose: () -> Void

    var body: some View {
        let layout = lying ? AnyLayout(HStackLayout(spacing: 32)) : AnyLayout(VStackLayout(spacing: 24))
        layout {
            Color.clear.aspectRatio(16 / 9, contentMode: .fit)
                .overlay { RemoteImage(url: TmdbImage.backdrop(film.backdropPath ?? film.posterPath), maxPixel: 780, placeholder: Ink.waiting) }
                .clipShape(RoundedRectangle(cornerRadius: 16))
            VStack(alignment: .leading, spacing: 10) {
                Text("La suite de la saga").font(.subheadline.weight(.semibold)).foregroundStyle(Ink.muted)
                Text(verbatim: film.title).font(.title2.bold()).lineLimit(2)
                if let year = film.year { Text(verbatim: year).font(.subheadline).foregroundStyle(Ink.muted) }
                Button(action: onPlay) { Label("Lancer le film", systemImage: "play.fill") }.buttonStyle(WideButtonStyle()).padding(.top, 8)
                Button("Revoir", action: onReplay).buttonStyle(WideButtonStyle(primary: false))
                Button("Fermer le lecteur", action: onClose).font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 44)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// Un premier toucher choisit le film et montre ses infos ; le second, ou « Voir la fiche », ouvre sa fiche.
private struct FilmIdeas: View {
    let films: [MediaItem]
    let lying: Bool
    let onReplay: () -> Void
    let onClose: () -> Void

    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    /// Durée, âge et genres ne sont que dans la fiche ; le reste s'affiche sans l'attendre.
    @State private var details: [Int: Details] = [:]
    @State private var at = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Tu pourrais aimer").font(.title2.bold()).accessibilityAddTraits(.isHeader)
            let layout = lying ? AnyLayout(HStackLayout(alignment: .top, spacing: 24)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 16))
            layout {
                HStack(spacing: 12) { ForEach(Array(films.enumerated()), id: \.element.id) { poster($0.offset, $0.element) } }
                    .frame(maxWidth: lying ? 330 : .infinity)
                if films.indices.contains(at) { info(films[at]) }
            }
        }
        .sensoryFeedback(.selection, trigger: at)
        .task {
            for film in films { details[film.id] = try? await model.catalog.details(type: .movie, id: film.id) }
        }
    }

    private func poster(_ index: Int, _ film: MediaItem) -> some View {
        Button { if at == index { open(film) } else { at = index } } label: {
            Color.clear.aspectRatio(2 / 3, contentMode: .fit)
                .overlay { RemoteImage(url: TmdbImage.poster(film.posterPath), placeholder: Ink.waiting) }
                .clipShape(RoundedRectangle(cornerRadius: Ink.corner))
                .padding(3)
                .overlay { RoundedRectangle(cornerRadius: Ink.corner + 3).stroke(.white, lineWidth: at == index ? 2 : 0) }
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(Text(verbatim: film.title))
        .accessibilityAddTraits(at == index ? .isSelected : [])
    }

    private func info(_ film: MediaItem) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(verbatim: film.title).font(.headline).lineLimit(2)
            Text(Format.starred(facts(film))).font(.footnote).foregroundStyle(Ink.soft).lineLimit(2)
            // Toujours la même place : les boutons ne bougent pas d'un film à l'autre.
            Text(verbatim: film.overview).font(.footnote).foregroundStyle(Ink.soft)
                .lineLimit(lying ? 3 : 5, reservesSpace: true)
            Button("Voir la fiche") { open(film) }.buttonStyle(WideButtonStyle()).padding(.top, 4)
            let layout = lying ? AnyLayout(HStackLayout(spacing: 12)) : AnyLayout(VStackLayout(spacing: 8))
            layout {
                Button("Revoir", action: onReplay).buttonStyle(WideButtonStyle(primary: false))
                Button("Fermer le lecteur", action: onClose).font(.subheadline.weight(.semibold)).frame(minHeight: 44)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func facts(_ film: MediaItem) -> String {
        let more = details[film.id]
        var facts: [String?] = [film.year, more?.certification]
        if let rating = film.rating, rating > 0 { facts.append("★ " + Format.rating(rating, locale: model.language.locale)) }
        facts.append(more?.runtime.map(Format.duration(minutes:)))
        facts.append(more?.genres.prefix(3).joined(separator: ", "))
        return facts.compactMap(\.self).filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// La fiche prend la place du lecteur : Retour revient à celle du film fini.
    private func open(_ film: MediaItem) {
        onClose()
        router.open(film)
    }
}
