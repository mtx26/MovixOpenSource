import SwiftUI

struct SuggestionsScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    private let questions = Suggestions.questions
    @State private var mode = Mode.start
    /// Réponses à chaque question déjà passée ; plusieurs pour les genres.
    @State private var answers: [[Suggestions.Option]] = []
    @State private var genres: [Suggestions.Option] = []
    @State private var random = false
    @State private var pick: MediaItem?
    @State private var shown: Set<String> = []
    @State private var failed = false
    /// Rien trouvé parce que le catalogue ne répond pas.
    @State private var offline = false
    @State private var search = 0

    private enum Mode { case start, asking, result }

    var body: some View {
        Page(title: "Suggestions", subtitle: Text("Trouve ta prochaine obsession.")) {
            Group {
                switch mode {
                case .start: start
                case .asking: question
                case .result: result
                }
            }
            .padding(.horizontal, Ink.side)
        }
        .sensoryFeedback(.selection, trigger: answers.count)
        // Autre limite d'âge : le titre proposé avant ne reste pas à l'écran.
        .onChange(of: model.catalogRevision) { if mode == .result { again() } }
        .task(id: search) { if search > 0 { await find() } }
    }

    private var start: some View {
        VStack(spacing: 12) {
            HStack(spacing: 10) {
                Button { (mode, answers, random) = (.asking, [], false) } label: { Text("Questionnaire") }.buttonStyle(WideButtonStyle())
                Button { random = true; again() } label: { Label("Aléatoire", systemImage: "dice") }.buttonStyle(WideButtonStyle(primary: false))
            }
            StateView(icon: "lightbulb", title: "Six questions", detail: "Réponds, et Movix te propose un titre.")
        }
    }

    private var question: some View {
        let step = min(answers.count, questions.count - 1), one = questions[step]
        return VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 6) {
                ForEach(questions.indices, id: \.self) { Capsule().fill($0 <= step ? Theme.accent : Ink.card).frame(height: 4) }
            }
            .accessibilityElement().accessibilityLabel(Text("Question \(step + 1) sur \(questions.count)"))
            BlockTitle(SuggestionNames.titles[step])
            if one.many {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: 8)], spacing: 8) {
                    ForEach(one.options, id: \.self) { option in
                        let on = genres.contains(option)
                        Button { genres = on ? genres.filter { $0 != option } : genres + [option] } label: {
                            Text(verbatim: GenreNames.name(option.genres[0], tmdb: option.value)).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
                                .foregroundStyle(.white).padding(.horizontal, 8).frame(maxWidth: .infinity, minHeight: 44)
                                .background(on ? Theme.accent : Ink.card, in: RoundedRectangle(cornerRadius: 10))
                        }
                        .buttonStyle(PressStyle())
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
            } else {
                VStack(spacing: 10) {
                    ForEach(Array(one.options.enumerated()), id: \.offset) { index, option in
                        Button { reply([option]) } label: {
                            HStack(spacing: 8) {
                                if let emoji = SuggestionNames.emojis[one.id]?[index] { Text(verbatim: emoji).accessibilityHidden(true) }
                                Text(SuggestionNames.label(one, option))
                            }
                        }
                        .buttonStyle(WideButtonStyle(primary: false))
                    }
                }
            }
            HStack(spacing: 10) {
                Button { if answers.isEmpty { mode = .start } else { answers.removeLast() } } label: { Text("Question précédente") }
                    .buttonStyle(WideButtonStyle(primary: false))
                if one.many {
                    Button { reply(genres) } label: { Text("Suivant") }.buttonStyle(WideButtonStyle())
                }
            }
        }
    }

    @ViewBuilder
    private var result: some View {
        if let pick {
            VStack(alignment: .leading, spacing: 16) {
                Button { router.open(pick) } label: { PosterCard(item: pick, width: nil) }
                    .buttonStyle(PressStyle()).titleMenu(pick).frame(maxWidth: 215).frame(maxWidth: .infinity)
                Text(verbatim: pick.overview).font(.subheadline).foregroundStyle(Ink.soft).lineLimit(4)
                HStack(spacing: 10) {
                    Button { router.open(pick) } label: { Text("Voir la fiche") }.buttonStyle(WideButtonStyle())
                    WatchlistButton(item: pick)
                }
                HStack(spacing: 10) {
                    Button { again() } label: { Text("Autre suggestion") }.buttonStyle(WideButtonStyle(primary: false))
                    restart
                }
            }
        } else if failed {
            VStack(spacing: 12) {
                if offline {
                    StateView(icon: "wifi.slash", title: "Catalogue injoignable", detail: "Vérifie ta connexion, puis réessaie.", action: "Réessayer") { again() }
                } else {
                    StateView(icon: "film", title: "Aucune suggestion trouvée", action: "Réessayer") { again() }
                }
                restart
            }
        } else {
            ProgressView().frame(maxWidth: .infinity).padding(100)
        }
    }

    private var restart: some View {
        Button { (mode, answers, genres, pick) = (.start, [], [], nil) } label: { Text("Recommencer") }.buttonStyle(WideButtonStyle(primary: false))
    }

    private func reply(_ answer: [Suggestions.Option]) {
        answers.append(answer)
        if answers.count == questions.count { again() }
    }

    private func again() {
        (mode, pick, failed) = (.result, nil, false)
        search += 1
    }

    private func find() async {
        let given = answers.flatMap(\.self), series = given.contains { $0.length == "series" }
        for search in random ? [] : Suggestions.searches(given) {
            let items = (try? await model.catalog.page(search.spec, page: search.page).items) ?? []
            if Task.isCancelled || take(items.filter { ReleaseCalendar.isReadable($0.title) }) { return }
        }
        // Le hasard complète, comme sur le site.
        let kind: SurpriseKind = random ? (Bool.random() ? .movie : .series) : series ? .series : .movie
        let drawn = await kind.draw(model.catalog)
        if Task.isCancelled || take(drawn.titles) { return }
        offline = drawn.failure == .down
        failed = true
    }

    /// Un titre au hasard, jamais deux fois le même.
    private func take(_ items: [MediaItem]) -> Bool {
        guard let item = Lucky.pool([items]).titles.filter({ !shown.contains($0.key) }).randomElement() else { return false }
        shown.insert(item.key)
        withAnimation(.easeOut(duration: 0.25)) { pick = item }
        return true
    }
}
