import SwiftUI

/// « Au hasard » : un titre tiré parmi les populaires, à lire tout de suite ou à relancer ; ou choisi par le questionnaire.
struct SurpriseScreen: View {
    private enum Kind: CaseIterable, Hashable {
        case movie, series, anime

        var label: LocalizedStringKey {
            switch self {
            case .movie: "Film"
            case .series: "Série"
            case .anime: "Animé"
            }
        }

        var filters: [DiscoverFilter] {
            switch self {
            case .movie: [DiscoverFilter(type: .movie, minRating: 6)]
            case .series: [DiscoverFilter(type: .tv, minRating: 6)]
            // Films et séries, la définition du site.
            case .anime: [MediaType.movie, .tv].map { DiscoverFilter(type: $0, genres: [16], minRating: 6, anime: true) }
            }
        }
    }

    @Environment(AppModel.self) private var model
    @State private var kind = Kind.movie
    @State private var pool: [Kind: [MediaItem]] = [:]
    @State private var pick: MediaItem?
    @State private var failure: Lucky.Failure?
    @State private var quiz = false
    @FocusState private var focused: Spot?

    private enum Spot { case again, quiz }

    var body: some View {
        Group {
            if quiz {
                SuggestionQuiz { quiz = false }
                    // Autre limite d'âge : le questionnaire repart de zéro.
                    .id(model.catalogRevision)
            } else {
                drawn
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        // Autre limite d'âge : le titre tiré avant ne reste pas à l'écran.
        .onChange(of: model.catalogRevision) { (pool, pick) = ([:], nil) }
        .onChange(of: quiz) { if !quiz { focused = .quiz } }
        .task(id: "\(kind)|\(model.catalogRevision)") { await draw() }
    }

    private var drawn: some View {
        DrawnTitle(pick: pick, failure: failure, retry: { Task { await draw() } }) {
            // En panne, « Réessayer » fait la même chose.
            if failure != .down {
                Button { Task { await draw() } } label: { Label("Relancer", systemImage: "dice") }
                    .buttonStyle(PillButtonStyle())
                    .focused($focused, equals: .again)
            }
            Button { quiz = true } label: { Label("Questionnaire", systemImage: "questionmark") }
                .buttonStyle(PillButtonStyle())
                .focused($focused, equals: .quiz)
            if let pick {
                OpenButton(item: pick)
                LaterButton(item: pick)
            }
            HStack(spacing: Theme.Layout.choiceSpacing) {
                ForEach(Kind.allCases, id: \.self) { value in
                    Button {
                        guard value != kind else { return }
                        (kind, pick) = (value, nil)
                    } label: { Text(value.label) }.buttonStyle(PillButtonStyle(selected: value == kind, compact: true))
                }
            }
            .padding(.leading, 40)
        }
        .defaultFocus($focused, .again)
    }

    private func draw() async {
        failure = nil
        if pool[kind, default: []].isEmpty {
            let drawn = await model.catalog.popular(kind.filters)
            guard !Task.isCancelled else { return }
            pool[kind] = drawn.titles
            if let failure = drawn.failure { return self.failure = failure }
        }
        guard let next = pool[kind]?.popLast() else { return }
        withAnimation(.easeOut(duration: 0.25)) { pick = next }
    }
}

extension Catalog {
    /// Trois pages au hasard parmi les vingt premières ; un profil limité en a moins.
    func popular(_ filters: [DiscoverFilter]) async -> (titles: [MediaItem], failure: Lucky.Failure?) {
        var found: [[MediaItem]?] = []
        for number in (Array((2...20).shuffled().prefix(2)) + [1]) where Lucky.pool(found).titles.count < 30 {
            for filter in filters { found.append(try? await page(filter.spec, page: number).items) }
        }
        let drawn = Lucky.pool(found)
        return (drawn.titles.shuffled(), drawn.failure)
    }
}

/// Le titre tiré, et ses boutons.
private struct DrawnTitle<Buttons: View>: View {
    let pick: MediaItem?
    let failure: Lucky.Failure?
    let retry: () -> Void
    @ViewBuilder let buttons: Buttons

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
                    LoadFailure("Tirage impossible", retry: retry)
                } else if pick == nil {
                    Waiting()
                }
                HStack(spacing: Theme.Layout.buttonSpacing) { buttons }
                    .focusSection()
            }
            .padding(.leading, 168)
            .padding(.bottom, 136)
        }
        .ignoresSafeArea()
    }
}

private struct OpenButton: View {
    let item: MediaItem
    @Environment(Router.self) private var router

    var body: some View {
        Button { router.open(item) } label: { Label("Voir la fiche", systemImage: "info.circle") }
            .buttonStyle(PillButtonStyle())
    }
}

private struct LaterButton: View {
    let item: MediaItem
    @Environment(AppModel.self) private var model

    var body: some View {
        if model.canWatchlist(item) {
            let listed = model.isInWatchlist(item)
            Button { model.toggleWatchlist(item) } label: { Label(listed ? "Retirer de « À voir »" : "À voir", systemImage: listed ? "checkmark" : "plus") }
                .buttonStyle(PillButtonStyle())
        }
    }
}

/// Les questions du site, puis un titre qui y répond. Menu : question précédente ; depuis le titre ou la première, « Au hasard ».
private struct SuggestionQuiz: View {
    let onClose: () -> Void
    @Environment(AppModel.self) private var model
    @State private var step = 0
    @State private var answers: [String: [Suggestions.Option]] = [:]
    @State private var pick: MediaItem?
    @State private var failure: Lucky.Failure?
    @State private var seen = Set<String>()
    @State private var asking: Task<Void, Never>?
    @FocusState private var focused: String?

    private static let titles: [LocalizedStringKey] = [
        "Quelle est ton humeur ?", "Avec qui regardes-tu ?", "Quels genres t'attirent ?", "Quelle durée préfères-tu ?",
        "De quelle époque ?", "Qu'est-ce que tu cherches ?",
    ]
    private static let labels: [String: LocalizedStringKey] = [
        "mood_happy": "Joyeux", "mood_sad": "Mélancolique", "mood_relaxed": "Détendu", "mood_excited": "Excité",
        "company_alone": "Seul(e)", "company_partner": "En couple", "company_friends": "Entre amis", "company_family": "En famille",
        "duration_any": "Peu importe", "duration_short": "Court (< 1h30)", "duration_medium": "Moyen (1h30 - 2h)",
        "duration_long": "Long (> 2h)", "duration_series": "Série",
        "era_recent": "Très récent (2020+)", "era_modern": "Moderne (2010s)", "era_2000s": "Années 2000", "era_90s": "Années 90",
        "era_80s": "Années 80", "era_classic": "Classique (avant 1980)", "era_any": "Peu importe l'époque",
        "intention_learn": "Apprendre quelque chose", "intention_escape": "M'évader", "intention_laugh": "Rire", "intention_netflix": "Me détendre",
    ]
    private static let emojis = ["mood": ["😄", "😢", "😌", "🤩"], "company": ["🧘", "💑", "👥", "👨‍👩‍👧"], "intention": ["📚", "🌍", "😂", "🛋️"]]

    private var done: Bool { step == Suggestions.questions.count }

    var body: some View {
        Group {
            if done { result } else { ask(Suggestions.questions[step]) }
        }
        .onExitCommand { if done || step == 0 { onClose() } else { step -= 1 } }
    }

    private func ask(_ question: Suggestions.Question) -> some View {
        let given = answers[question.id] ?? []
        return ZStack(alignment: .topLeading) {
            Theme.background.ignoresSafeArea()
            VStack(alignment: .leading, spacing: 24) {
                ScreenTitle(text: Text(Self.titles[step]))
                HStack(spacing: 8) {
                    Text("Question \(step + 1) sur \(Suggestions.questions.count)")
                    if question.many { Text(verbatim: "·"); Text("choisis-en autant que tu veux") }
                }
                .font(Theme.body(25, weight: .medium))
                .foregroundStyle(Theme.textMuted)
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.chip)
                    Capsule().fill(Theme.accent).frame(width: 420 * CGFloat(step + 1) / CGFloat(Suggestions.questions.count))
                }
                .frame(width: 420, height: 6)
                Group {
                    if question.many { genres(question, given) } else { cards(question, given) }
                }
                .padding(.top, 32)
            }
            .padding(.leading, 168)
            .padding(.top, 72)
        }
        .ignoresSafeArea()
        .id(step)
        // La réponse donnée d'abord, sinon la première.
        .defaultFocus($focused, (given.first ?? question.options[0]).value)
        .onAppear { focused = (given.first ?? question.options[0]).value }
    }

    private func genres(_ question: Suggestions.Question, _ given: [Suggestions.Option]) -> some View {
        VStack(alignment: .leading, spacing: 40) {
            WrapLayout(spacing: 12) {
                ForEach(question.options, id: \.self) { option in
                    Button {
                        answers[question.id] = given.contains(option) ? given.filter { $0 != option } : given + [option]
                    } label: { Text(verbatim: GenreNames.name(option.genres[0], tmdb: option.value)) }
                        .buttonStyle(PillButtonStyle(selected: given.contains(option), compact: true))
                        .focused($focused, equals: option.value)
                }
            }
            .frame(width: 1560, alignment: .leading)
            .focusSection()
            if !given.isEmpty {
                Button { next() } label: { Text("Suivant") }
                    .buttonStyle(PillButtonStyle())
                    // Sur toute la largeur : sinon Bas, depuis un genre plus à droite, ne trouve rien.
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .focusSection()
            }
        }
    }

    private func cards(_ question: Suggestions.Question, _ given: [Suggestions.Option]) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(300), spacing: 44, alignment: .top), count: 5), alignment: .leading, spacing: 44) {
            ForEach(Array(question.options.enumerated()), id: \.element) { index, option in
                Button {
                    answers[question.id] = [option]
                    next()
                } label: {
                    AnswerCard(title: Self.labels["\(question.id)_\(option.value)"] ?? LocalizedStringKey(option.value), emoji: Self.emojis[question.id]?[index],
                               icon: option.length == "series" ? "tv" : question.id == "era" ? "calendar" : "clock")
                }
                .buttonStyle(CardButtonStyle())
                .focused($focused, equals: option.value)
            }
        }
        .focusSection()
    }

    private var result: some View {
        DrawnTitle(pick: pick, failure: failure, retry: suggest) {
            if let pick { OpenButton(item: pick).focused($focused, equals: "open") }
            if failure != .down {
                Button { suggest() } label: { Label("Autre suggestion", systemImage: "dice") }.buttonStyle(PillButtonStyle())
            }
            if let pick { LaterButton(item: pick) }
            Button {
                asking?.cancel()
                (answers, seen, step) = ([:], [], 0)
            } label: { Label("Recommencer", systemImage: "arrow.counterclockwise") }.buttonStyle(PillButtonStyle())
        }
    }

    private func next() {
        step += 1
        if done { suggest() }
    }

    /// Un titre pour ces réponses, jamais deux fois le même ; rien ne convient : un titre au hasard, du même type.
    private func suggest() {
        asking?.cancel()
        (pick, failure) = (nil, nil)
        asking = Task {
            let searches = Suggestions.searches(Suggestions.questions.flatMap { answers[$0.id] ?? [] })
            var found: MediaItem?
            for search in searches where found == nil {
                let items = (try? await model.catalog.page(search.spec, page: search.page).items) ?? []
                found = Lucky.pool([items.filter { !seen.contains($0.key) && ReleaseCalendar.isReadable($0.title) }]).titles.randomElement()
            }
            var down: Lucky.Failure?
            if found == nil {
                let drawn = await model.catalog.popular([DiscoverFilter(type: searches[0].type, minRating: 6)])
                (found, down) = (drawn.titles.first { !seen.contains($0.key) } ?? drawn.titles.first, drawn.failure)
            }
            guard !Task.isCancelled else { return }
            let first = seen.isEmpty
            if let found { seen.insert(found.key) }
            withAnimation(.easeOut(duration: 0.25)) { (pick, failure) = (found, down) }
            if first { focused = "open" }
        }
    }
}

private struct AnswerCard: View {
    let title: LocalizedStringKey
    let emoji: String?
    let icon: String
    @Environment(\.cardState) private var state

    var body: some View {
        VStack(alignment: .leading) {
            if let emoji {
                Text(verbatim: emoji).font(.system(size: 48))
            } else {
                Image(systemName: icon).font(.system(size: 44, weight: .semibold)).foregroundStyle(Theme.accent)
            }
            Spacer(minLength: 0)
            Text(title)
                .font(Theme.body(28, weight: .semibold))
                .foregroundStyle(Theme.text)
                .lineLimit(2)
                .minimumScaleFactor(0.7)
                .multilineTextAlignment(.leading)
        }
        .padding(28)
        .frame(width: 300, height: 190, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Theme.Layout.cornerRadius).fill(Theme.surface))
        .cardFocusEffect(state)
    }
}
