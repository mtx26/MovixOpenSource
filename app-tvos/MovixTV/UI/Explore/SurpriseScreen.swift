import SwiftUI

/// « Au hasard » : un titre tiré parmi les populaires, à lire tout de suite ou à relancer.
struct SurpriseScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @State private var kind = SurpriseKind.movie
    @State private var pool: [SurpriseKind: [MediaItem]] = [:]
    @State private var pick: MediaItem?
    @State private var failure: Lucky.Failure?
    @FocusState private var againFocused: Bool

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            Theme.background.ignoresSafeArea()
            FullBackdrop(path: pick?.backdropPath)
            // Sans grande image, l'affiche dit de quel titre il s'agit.
            if let pick, pick.backdropPath == nil {
                PosterCard(item: pick, size: CGSize(width: 480, height: 720))
                    .padding(168)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
            }
            VStack(alignment: .leading, spacing: 52) {
                if let pick { HeroInfo(item: pick, details: nil) }
                if failure == .nothing {
                    NothingForProfile()
                } else if failure == .down {
                    LoadFailure("Tirage impossible") { Task { await draw() } }
                } else if pick == nil {
                    Waiting()
                }
                HStack(spacing: Theme.Layout.buttonSpacing) {
                    // En panne, « Réessayer » fait la même chose.
                    if failure != .down {
                        Button { Task { await draw() } } label: { Label("Relancer", systemImage: "dice") }
                            .buttonStyle(PillButtonStyle())
                            .focused($againFocused)
                    }
                    if let pick {
                        Button { router.open(pick) } label: { Label("Voir la fiche", systemImage: "info.circle") }
                            .buttonStyle(PillButtonStyle())
                        if model.canWatchlist(pick) {
                            let listed = model.isInWatchlist(pick)
                            Button { model.toggleWatchlist(pick) } label: { Label(listed ? "Retirer de « À voir »" : "À voir", systemImage: listed ? "checkmark" : "plus") }
                                .buttonStyle(PillButtonStyle())
                        }
                    }
                    HStack(spacing: Theme.Layout.choiceSpacing) {
                        ForEach(SurpriseKind.allCases, id: \.self) { value in
                            Button {
                                guard value != kind else { return }
                                (kind, pick) = (value, nil)
                            } label: { Text(value.label) }.buttonStyle(PillButtonStyle(selected: value == kind, compact: true))
                        }
                    }
                    .padding(.leading, 40)
                }
                .focusSection()
                .defaultFocus($againFocused, true)
            }
            .padding(.leading, 168)
            .padding(.bottom, 136)
        }
        .ignoresSafeArea()
        .toolbar(.hidden, for: .navigationBar)
        // Autre limite d'âge : le titre tiré avant ne reste pas à l'écran.
        .onChange(of: model.catalogRevision) { (pool, pick) = ([:], nil) }
        .task(id: "\(kind)|\(model.catalogRevision)") { await draw() }
    }

    private func draw() async {
        failure = nil
        if pool[kind, default: []].isEmpty {
            let drawn = await kind.draw(model.catalog)
            guard !Task.isCancelled else { return }
            pool[kind] = drawn.titles.shuffled()
            if let failure = drawn.failure { return self.failure = failure }
        }
        guard let next = pool[kind]?.popLast() else { return }
        withAnimation(.easeOut(duration: 0.25)) { pick = next }
    }
}
