import SwiftUI

/// Questionnaire de la page Suggestions du site : mêmes questions, mêmes genres derrière chaque réponse.
nonisolated enum Suggestions {
    struct Answer: Sendable {
        var label: LocalizedStringResource?
        var genres: [Int] = []
        var series = false
        var runtime: ClosedRange<Int>?
        var years: ClosedRange<Int>?
    }

    struct Question: Sendable {
        var title: LocalizedStringResource
        var answers: [Answer]
    }

    /// Place de la question des genres, à plusieurs réponses ; elle se remplit avec la liste des genres.
    static let genresStep = 2

    static func questions(now: Date = Date()) -> [Question] {
        let year = max(2020, Calendar(identifier: .gregorian).component(.year, from: now))
        return [
            Question(title: "Quelle est ton humeur ?", answers: [
                Answer(label: "😄 Joyeux", genres: [35, 12, 16]), Answer(label: "😢 Mélancolique", genres: [18, 10749]),
                Answer(label: "😌 Détendu", genres: [35, 10751, 99]), Answer(label: "🤩 Excité", genres: [28, 12, 53]),
            ]),
            Question(title: "Avec qui regardes-tu ?", answers: [
                Answer(label: "🧘 Seul(e)", genres: [53, 9648, 27, 878]), Answer(label: "💑 En couple", genres: [10749, 35, 18]),
                Answer(label: "👥 Entre amis", genres: [35, 28, 12, 27]), Answer(label: "👨‍👩‍👧 En famille", genres: [10751, 16, 12, 14]),
            ]),
            Question(title: "Quels genres t'attirent ?", answers: []),
            Question(title: "Quelle durée préfères-tu ?", answers: [
                Answer(label: "Peu importe"), Answer(label: "Court (moins d'1 h 30)", runtime: 1...90), Answer(label: "Moyen (1 h 30 à 2 h 30)", runtime: 90...150),
                Answer(label: "Long (plus de 2 h 30)", runtime: 150...999), Answer(label: "Série", series: true),
            ]),
            Question(title: "De quelle époque ?", answers: [
                Answer(label: "Très récent (depuis 2020)", years: 2020...year), Answer(label: "Moderne (années 2010)", years: 2010...2019),
                Answer(label: "Années 2000", years: 2000...2009), Answer(label: "Années 90", years: 1990...1999), Answer(label: "Années 80", years: 1980...1989),
                Answer(label: "Classique (avant 1980)", years: 1900...1979), Answer(label: "Peu importe l'époque"),
            ]),
            Question(title: "Qu'est-ce que tu cherches ?", answers: [
                Answer(label: "📚 Apprendre quelque chose", genres: [99, 36, 878]), Answer(label: "🌍 M'évader", genres: [14, 12, 878, 10752]),
                Answer(label: "😂 Rire", genres: [35, 10402]), Answer(label: "🛋️ Me détendre", genres: [10749, 18, 53]),
            ]),
        ]
    }

    /// Recherches à essayer, de la plus précise à la plus large : les trois genres les plus cités, puis le premier seul.
    static func filters(_ answers: [Answer]) -> [DiscoverFilter] {
        var counts: [Int: Int] = [:], order: [Int] = []
        for genre in answers.flatMap(\.genres) {
            if counts[genre] == nil { order.append(genre) }
            counts[genre, default: 0] += 1
        }
        let top = order.enumerated().sorted { (counts[$1.element]!, $0.offset) < (counts[$0.element]!, $1.offset) }.prefix(3).map(\.element)
        let series = answers.contains(where: \.series)
        let base = DiscoverFilter(years: answers.compactMap(\.years).first, votes: 50, runtime: series ? nil : answers.compactMap(\.runtime).first)
        return [top, Array(top.prefix(1))].map { genres in
            var filter = base
            filter.genres = Set(genres)
            return series ? filter.with(type: .tv) : filter
        }
    }
}

struct SuggestionsScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    private let questions = Suggestions.questions()
    @State private var mode = Mode.start
    /// Une réponse par question déjà passée.
    @State private var answers: [Suggestions.Answer] = []
    @State private var genres: Set<Int> = []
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
            BlockTitle(verbatim: L10n.bundle.localizedString(forKey: one.title.key, value: nil, table: nil))
            if step == Suggestions.genresStep {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: 8)], spacing: 8) {
                    ForEach(GenreNames.sorted(.movie).filter { $0.id != 10770 }) { genre in
                        let on = genres.contains(genre.id)
                        Button { if on { genres.remove(genre.id) } else { genres.insert(genre.id) } } label: {
                            Text(verbatim: genre.name).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
                                .foregroundStyle(.white).padding(.horizontal, 8).frame(maxWidth: .infinity, minHeight: 44)
                                .background(on ? Theme.accent : Ink.card, in: RoundedRectangle(cornerRadius: 10))
                        }
                        .buttonStyle(PressStyle())
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
            } else {
                VStack(spacing: 10) {
                    ForEach(one.answers.indices, id: \.self) { index in
                        Button { reply(one.answers[index]) } label: {
                            Text(verbatim: L10n.bundle.localizedString(forKey: one.answers[index].label?.key ?? "", value: nil, table: nil))
                        }
                        .buttonStyle(WideButtonStyle(primary: false))
                    }
                }
            }
            HStack(spacing: 10) {
                Button { if answers.isEmpty { mode = .start } else { answers.removeLast() } } label: { Text("Question précédente") }
                    .buttonStyle(WideButtonStyle(primary: false))
                if step == Suggestions.genresStep {
                    Button { reply(Suggestions.Answer(genres: genres.sorted())) } label: { Text("Suivant") }.buttonStyle(WideButtonStyle())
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
                Button { router.open(pick) } label: { Text("Voir la fiche") }.buttonStyle(WideButtonStyle())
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

    private func reply(_ answer: Suggestions.Answer) {
        answers.append(answer)
        if answers.count == questions.count { again() }
    }

    private func again() {
        (mode, pick, failed) = (.result, nil, false)
        search += 1
    }

    private func find() async {
        let series = answers.contains(where: \.series)
        for filter in random ? [] : Suggestions.filters(answers) {
            for page in 1...3 {
                guard let found = try? await model.catalog.page(filter.spec, page: page) else { break }
                if Task.isCancelled || take(found.items) { return }
                if !found.hasMore { break }
            }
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
