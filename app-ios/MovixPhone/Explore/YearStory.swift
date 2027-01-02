import AVFoundation
import Charts
import Photos
import SwiftUI

/// Pages du récit de l'année. Mêmes règles que le site : `src/utils/wrappedStory.ts`.
nonisolated enum YearStory {
    enum Scene: Hashable { case intro, community, time, genres, rhythm, months, eras, quiz, top, race, persona, closing }

    /// Dix pages au plus, jamais une page sans rien à dire.
    static func scenes(_ review: YearReview) -> [Scene] {
        let time: [Scene] = review.stats.totalMinutes >= 1 ? [.time] : []
        let reveal: [Scene] = (review.topContent.count >= 3 ? [.quiz] : []) + (review.topContent.isEmpty ? [] : [.top])
        let genres = review.topGenres.count { $0.percent > 0 }, months = review.monthlyGraph.count { $0.minutes > 0 }
        let comments = review.community?.count ?? 0, first = Double(review.topContent.first?.minutes ?? 0)

        enum Mode { case community, devoted, explorer, regular, balanced }
        let mode: Mode = if comments >= 12 { .community }
            else if review.stats.totalMinutes > 0, first / Double(review.stats.totalMinutes) >= 0.4 { .devoted }
            else if review.stats.uniqueTitles >= 25, review.topGenres.count >= 3 { .explorer }
            else if months >= 6 { .regular }
            else { .balanced }

        var found: [(scene: Scene, score: Int)] = []
        if comments > 0 { found.append((.community, mode == .community ? 100 : 62)) }
        if leader(review.race) != nil { found.append((.race, 92)) }
        if Set(eras(review).map { "\($0.kind):\($0.label)" }).count > 1 { found.append((.eras, mode == .explorer ? 105 : 90)) }
        if genres > 1 { found.append((.genres, mode == .explorer ? 85 : 58)) }
        let record = (review.record?.minutes ?? 0) > 0
        if record || review.clock.count(where: { $0.minutes > 0 }) > 1 { found.append((.rhythm, record ? 104 : mode == .regular ? 95 : 52)) }
        if months > 1 { found.append((.months, mode == .regular ? 80 : 45)) }

        let room = max(0, 10 - 3 - time.count - reveal.count)
        var chosen = found.sorted { $0.score > $1.score }.prefix(room).map(\.scene)
        // La course donne le classement : jamais avant le quiz.
        let after: [Scene] = chosen.contains(.race) ? [.race] : []
        chosen.removeAll { $0 == .race }
        let opening: [Scene] = mode == .community && chosen.first == .community ? [chosen.removeFirst()] + time : time
        return [.intro] + opening + chosen + reveal + after + [.persona, .closing]
    }

    static func eras(_ review: YearReview) -> [YearReview.Era] {
        Array(review.eras.filter {
            $0.fromMonth >= 1 && $0.toMonth <= 12 && $0.fromMonth <= $0.toMonth && $0.share >= ($0.kind == "genre" ? 40 : 60) && $0.coverage >= 70
        }.sorted { $0.fromMonth < $1.fromMonth }.prefix(3))
    }

    /// Minutes cumulées de chaque titre, mois après mois.
    static func totals(_ race: YearReview.Race) -> [(month: Int, minutes: [Double])] {
        var sums = race.items.map { _ in 0.0 }
        return race.months.filter { (1...12).contains($0.month) }.sorted { $0.month < $1.month }.map { month in
            for index in sums.indices where month.minutes.indices.contains(index) { sums[index] += max(0, month.minutes[index]) }
            return (month.month, sums)
        }
    }

    /// Gagnant de la course et mois où il a pris la tête ; rien sans changement de tête.
    static func leader(_ race: YearReview.Race?) -> (index: Int, since: Int)? {
        guard let race, race.items.count >= 2 else { return nil }
        let active = Set(race.months.filter { $0.minutes.contains { $0 > 0 } }.map(\.month))
        let frames = totals(race).filter { active.contains($0.month) }
        guard frames.count >= 3 else { return nil }
        // Une égalité ne change pas la tête.
        let heads = frames.compactMap { frame -> (month: Int, index: Int)? in
            let best = frame.minutes.max() ?? 0
            let ahead = frame.minutes.indices.filter { frame.minutes[$0] == best }
            return ahead.count == 1 ? (frame.month, ahead[0]) : nil
        }
        guard Set(heads.map(\.index)).count > 1, let last = heads.last else { return nil }
        let since = heads.reversed().prefix { $0.index == last.index }.last?.month ?? last.month
        return (last.index, since)
    }

    /// Trois choix, dans un ordre propre au profil : la bonne réponse n'est pas toujours à la même place.
    static func options(_ titles: [YearReview.Title]) -> [YearReview.Title] {
        let three = Array(titles.prefix(3))
        guard three.count == 3 else { return three }
        var hash: UInt32 = 0
        for title in three {
            for char in "\(title.type):\(title.tmdbId.map(String.init) ?? title.title)".unicodeScalars { hash = hash &* 31 &+ char.value }
        }
        return (0..<3).map { three[($0 + Int(hash % 3)) % 3] }
    }

    enum DayPart: CaseIterable { case morning, afternoon, evening, night }

    static func part(_ clock: [YearReview.Hour]) -> DayPart? {
        func part(_ hour: Int) -> DayPart {
            switch hour {
            case 5..<12: .morning
            case 12..<18: .afternoon
            case 18..<23: .evening
            default: .night
            }
        }
        guard clock.contains(where: { $0.minutes > 0 }) else { return nil }
        let sums = Dictionary(clock.map { (part($0.hour), $0.minutes) }, uniquingKeysWith: +)
        return DayPart.allCases.max { (sums[$0] ?? 0) < (sums[$1] ?? 0) }
    }
}

/// Récit de l'année : une page par chiffre, à balayer ou à toucher.
struct YearStoryView: View {
    let review: YearReview
    /// « Tous mes chiffres ».
    let showNumbers: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @Environment(\.accessibilityReduceMotion) private var calm
    @State private var page: Int? = 0
    @State private var guess: YearReview.Title?
    @State private var music = YearMusic()
    @State private var card: UIImage?
    @State private var saved: Bool?

    private var scenes: [YearStory.Scene] { YearStory.scenes(review) }
    private var locale: Locale { model.language.locale }
    private var current: Int { page ?? 0 }

    var body: some View {
        let scenes = scenes
        GeometryReader { area in
            ScrollView(.horizontal) {
                LazyHStack(spacing: 0) {
                    ForEach(Array(scenes.enumerated()), id: \.offset) { index, scene in
                        sheet(scene, index).frame(width: area.size.width, height: area.size.height).clipped()
                            .contentShape(.rect)
                            .onTapGesture { point in go(to: index + (point.x < area.size.width / 3 ? -1 : 1), of: scenes.count) }
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.paging)
            .scrollPosition(id: $page)
            .scrollIndicators(.hidden)
        }
        .ignoresSafeArea()
        .background(Ink.background)
        .overlay(alignment: .top) {
            HStack(spacing: 6) {
                ForEach(scenes.indices, id: \.self) { index in Capsule().fill(index <= current ? Theme.accent : .white.opacity(0.3)).frame(height: 3) }
            }
            .padding(.horizontal, Ink.side).padding(.top, 4)
            .accessibilityElement()
            .accessibilityLabel(Text("Page \(current + 1) sur \(scenes.count)"))
        }
        .navigationTitle(Text(verbatim: ""))
        .toolbarTitleDisplayMode(.inline)
        .toolbar {
            Button { music.toggle() } label: {
                Label(music.playing ? "Couper la musique" : "Mettre la musique", systemImage: music.playing ? "speaker.wave.2" : "speaker.slash")
            }
            .tint(.white)
        }
        .sensoryFeedback(.selection, trigger: page)
        .sensoryFeedback(.success, trigger: saved) { _, done in done == true }
        .alert(saved == true ? "Image enregistrée dans Photos" : "L'image n'a pas pu être enregistrée.", isPresented: Binding(get: { saved != nil }, set: { if !$0 { saved = nil } })) { Button("OK") {} }
        // Un film continue en petit : pas de musique par-dessus.
        .onAppear { if router.playing == nil, router.live == nil { music.play() } }
        .onDisappear { music.stop() }
        .task(id: review) { await draw() }
    }

    private func go(to index: Int, of count: Int) {
        guard (0..<count).contains(index) else { return }
        withAnimation(calm ? nil : .snappy) { page = index }
    }

    // MARK: pages

    private func sheet(_ scene: YearStory.Scene, _ index: Int) -> some View {
        ZStack(alignment: .bottomLeading) {
            if let picture = picture(scene, index) {
                // En surimpression : une image large n'élargit pas la page, le texte resterait hors de l'écran.
                Color.clear.overlay { RemoteImage(url: TmdbImage.landscape(picture), maxPixel: 1400, placeholder: Ink.background) }
                    .clipped().opacity(0.55).accessibilityHidden(true)
            }
            LinearGradient(stops: [.init(color: .black.opacity(0.6), location: 0), .init(color: .clear, location: 0.4), .init(color: .black, location: 0.9)], startPoint: .top, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 6) { content(scene) }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20)
                // Au-dessus de la barre du bas.
                .padding(.bottom, 130)
        }
    }

    /// Avant le quiz, jamais l'affiche du numéro 1.
    private func picture(_ scene: YearStory.Scene, _ index: Int) -> String? {
        let all = review.topContent.compactMap(\.poster_path), others = all.count > 1 ? Array(all.dropFirst()) : all
        return switch scene {
        case .quiz: nil
        case .top, .closing: review.topContent.first?.poster_path
        case .race: YearStory.leader(review.race).flatMap { review.race?.items[$0.index].poster_path } ?? all.first
        case .eras: YearStory.eras(review).last?.title?.poster_path ?? others.first
        default: others.isEmpty ? nil : others[index % others.count]
        }
    }

    @ViewBuilder
    private func content(_ scene: YearStory.Scene) -> some View {
        switch scene {
        case .intro:
            words(Text("Ton Wrapped \(String(review.year)) est prêt"), Text(verbatim: String(review.year)), Text("Balaie ou touche pour avancer"))
        case .community:
            words(Text("Ta voix sur Movix"), Text(review.community?.count ?? 0, format: .number), Text("commentaires et réponses publiés"))
        case .time:
            words(Text("Le temps regardé"), Text(verbatim: Format.duration(minutes: review.stats.totalMinutes)), comparison)
        case .genres:
            let names = review.topGenres.prefix(3).map { GenreNames.name(GenreNames.id(of: $0.name), tmdb: $0.name) }
            words(Text("Tes genres"), Text(verbatim: names.first ?? ""), Text("devant \(names.dropFirst().formatted(.list(type: .and).locale(locale)))"))
        case .rhythm:
            rhythm
        case .months:
            let best = review.monthlyGraph.max { $0.minutes < $1.minutes }
            words(Text("Au fil des mois"), Text(verbatim: month(best?.month ?? 1).capitalized(with: locale)), Text("\(Format.duration(minutes: best?.minutes ?? 0)) regardées pendant ton mois le plus actif."))
            chart
        case .eras:
            Text("Les périodes de ton année").font(.callout.weight(.semibold))
            ForEach(Array(YearStory.eras(review).enumerated()), id: \.offset) { _, era in
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: name(of: era)).font(.system(size: 32, weight: .heavy)).lineLimit(1).minimumScaleFactor(0.6)
                    Text(verbatim: era.fromMonth == era.toMonth ? month(era.fromMonth) : "\(month(era.fromMonth)) – \(month(era.toMonth))").font(.body).foregroundStyle(Ink.soft)
                }
                .accessibilityElement(children: .combine)
            }
        case .quiz:
            quiz
        case .top:
            let top = review.topContent.prefix(5)
            words(top.count >= 5 ? Text("Ton top 5") : Text("Ton numéro 1"), Text(verbatim: top.first?.title ?? ""),
                  top.count > 1 ? Text(verbatim: top.dropFirst().map(\.title).joined(separator: ", ")) : Text(verbatim: Format.duration(minutes: top.first?.minutes ?? 0)))
        case .race:
            if let race = review.race, let leader = YearStory.leader(race) {
                words(Text("La course des titres"), Text(verbatim: race.items[leader.index].title), Text("en tête depuis \(month(leader.since))"))
                raceChart(race, leader.index)
            }
        case .persona:
            if let persona = review.persona {
                words(Text("Ta signature"), Text(verbatim: persona.id.map { L10n.bundle.localizedString(forKey: "persona-\($0)", value: persona.title, table: nil) } ?? persona.title),
                      // Le serveur n'écrit cette phrase qu'en français.
                      locale.language.languageCode == .french ? Text(verbatim: persona.subtitle) : Text("^[\(review.stats.uniqueTitles) titre](inflect: true)"))
            } else {
                words(Text("Ta signature"), Text(review.stats.uniqueTitles, format: .number), Text("Titres uniques"))
            }
        case .closing:
            closing
        }
    }

    private func words(_ above: Text, _ big: Text, _ below: Text?) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            above.font(.callout.weight(.semibold))
            big.font(.system(size: 46, weight: .heavy)).lineLimit(3).minimumScaleFactor(0.5)
            below?.font(.body).foregroundStyle(Ink.soft)
        }
        .accessibilityElement(children: .combine)
    }

    /// Même comparaison que sur le site : jours, sinon films de deux heures, sinon épisodes.
    private var comparison: Text? {
        let minutes = review.stats.totalMinutes, hours = minutes / 60
        if hours >= 24 { return Text("C'est ^[\(hours / 24) jour](inflect: true) sans dormir.") }
        if hours >= 2 { return Text("C'est ^[\(hours / 2) film](inflect: true) de deux heures.") }
        return minutes >= 22 ? Text("C'est ^[\(minutes / 22) épisode](inflect: true) de sitcom.") : nil
    }

    @ViewBuilder
    private var rhythm: some View {
        let record = review.record.flatMap { one in
            (try? Date(String(one.date.prefix(10)), strategy: .iso8601.year().month().day())).map { date in
                Text("Le \(date.formatted(Date.FormatStyle(locale: locale, timeZone: .gmt).day().month(.wide))), tu as regardé \(Format.duration(minutes: one.minutes)). Ton record de l'année.")
            }
        }
        if let part = YearStory.part(review.clock) {
            let day = review.weekdays.max { $0.minutes < $1.minutes }.flatMap { $0.minutes > 0 ? weekday($0.dow) : nil }
            words(Text("Ton rythme"), Text(name(of: part)), day.map { Text("surtout le \($0)") })
            record?.font(.subheadline).foregroundStyle(Ink.muted)
        } else {
            words(Text("Ton rythme"), Text(verbatim: Format.duration(minutes: review.record?.minutes ?? 0)), record)
        }
    }

    @ViewBuilder
    private var quiz: some View {
        let first = review.topContent[0]
        words(Text("Le quiz"), Text("Devine ton numéro 1"), nil)
        ForEach(Array(YearStory.options(review.topContent).enumerated()), id: \.offset) { _, title in
            Button { guess = title } label: {
                HStack {
                    Text(verbatim: title.title).lineLimit(1)
                    Spacer()
                    if guess != nil, title == first { Image(systemName: "checkmark").foregroundStyle(Theme.accent) }
                }
                .padding(.horizontal, 6)
            }
            .buttonStyle(WideButtonStyle(primary: false))
            .disabled(guess != nil)
        }
        .sensoryFeedback(.success, trigger: guess) { _, new in new == first }
        if let guess {
            let time = Format.duration(minutes: first.minutes)
            (guess == first ? Text("Bien vu ! \(first.title) est ton numéro 1, avec \(time) enregistrées.") : Text("C'était \(first.title) : \(time) enregistrées cette année."))
                .font(.body).foregroundStyle(Ink.soft)
        }
    }

    @ViewBuilder
    private var closing: some View {
        words(Text("Ton image à partager"), Text(verbatim: "Movix Wrapped"), Text(verbatim: summary))
        HStack(spacing: 12) {
            Button { Task { await save() } } label: { Text("Enregistrer") }.buttonStyle(WideButtonStyle(primary: false))
            if let card {
                ShareLink(item: Image(uiImage: card), preview: SharePreview(Text(verbatim: "Movix Wrapped \(review.year)"), image: Image(uiImage: card))) {
                    Label("Partager", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(WideButtonStyle())
            }
        }
        .disabled(card == nil)
        .padding(.top, 12)
        Button(action: showNumbers) { Text("Tous mes chiffres") }.buttonStyle(WideButtonStyle(primary: false))
    }

    private var summary: String {
        // L'accord au pluriel n'existe que dans un texte enrichi.
        let titles = AttributedString(localized: "^[\(review.stats.uniqueTitles) titre](inflect: true)", bundle: L10n.bundle, locale: locale)
        return "\(Format.duration(minutes: review.stats.totalMinutes)) · \(String(titles.characters))"
    }

    // MARK: graphiques

    private var chart: some View {
        Chart(review.monthlyGraph, id: \.month) { month in
            BarMark(x: .value(Text("Mois"), String(month.month)), y: .value(Text("Heures"), Double(month.minutes) / 60), width: .ratio(0.62))
                .foregroundStyle(Theme.accent).cornerRadius(4)
        }
        .chartXScale(domain: (1...12).map(String.init))
        .chartYAxis(.hidden)
        .frame(height: 120)
    }

    private func raceChart(_ race: YearReview.Race, _ winner: Int) -> some View {
        let totals = YearStory.totals(race)
        return Chart {
            ForEach(race.items.indices, id: \.self) { index in
                ForEach(totals, id: \.month) { frame in
                    LineMark(x: .value(Text("Mois"), String(frame.month)), y: .value(Text("Heures"), frame.minutes[index] / 60), series: .value(Text("Titre"), race.items[index].title))
                        .foregroundStyle(index == winner ? Theme.accent : .white.opacity(0.35))
                        .lineStyle(StrokeStyle(lineWidth: index == winner ? 4 : 2, lineCap: .round))
                }
            }
        }
        .chartYAxis(.hidden)
        .frame(height: 120)
    }

    // MARK: noms

    private var names: DateFormatter {
        let names = DateFormatter()
        names.locale = locale
        return names
    }

    private func month(_ number: Int) -> String {
        let all = names.standaloneMonthSymbols ?? []
        return all.indices.contains(number - 1) ? all[number - 1] : ""
    }

    private func weekday(_ number: Int) -> String? {
        let all = names.standaloneWeekdaySymbols ?? []
        return all.indices.contains(number - 1) ? all[number - 1] : nil
    }

    private func name(of part: YearStory.DayPart) -> LocalizedStringKey {
        switch part {
        case .morning: "Le matin"
        case .afternoon: "L'après-midi"
        case .evening: "Le soir"
        case .night: "La nuit"
        }
    }

    private func name(of era: YearReview.Era) -> String {
        if era.kind == "genre" { return GenreNames.name(GenreNames.id(of: era.label), tmdb: era.label) }
        return switch era.label {
        case "movie": String(localized: "Films", bundle: L10n.bundle)
        case "anime": String(localized: "Animés", bundle: L10n.bundle)
        default: String(localized: "Séries", bundle: L10n.bundle)
        }
    }

    // MARK: image

    private func draw() async {
        let poster = await { () -> UIImage? in
            guard let url = TmdbImage.landscape(review.topContent.first?.poster_path) else { return nil }
            return await ImagePipeline.shared.image(url, maxPixel: 1400)
        }()
        let renderer = ImageRenderer(content: YearCard(year: review.year, poster: poster, title: review.topContent.first?.title, summary: summary).environment(\.locale, locale))
        renderer.scale = 3
        card = renderer.uiImage
    }

    private func save() async {
        guard let card else { return }
        do { try await Self.keep(card); saved = true } catch { saved = false }
    }

    /// Hors du fil principal : Photos appelle ce bloc sur sa propre file.
    private nonisolated static func keep(_ image: UIImage) async throws {
        try await PHPhotoLibrary.shared().performChanges { _ = PHAssetChangeRequest.creationRequestForAsset(from: image) }
    }
}

/// Image à partager, au format d'une story (1080 × 1920).
private struct YearCard: View {
    let year: Int
    let poster: UIImage?
    let title: String?
    let summary: String

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            Color.black
            if let poster { Image(uiImage: poster).resizable().scaledToFill().frame(width: 360, height: 640).clipped().opacity(0.7) }
            LinearGradient(colors: [.clear, .black], startPoint: .center, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 6) {
                Text(verbatim: "Movix Wrapped \(year)").font(.system(size: 18, weight: .semibold)).foregroundStyle(Theme.accent)
                if let title { Text(verbatim: title).font(.system(size: 34, weight: .heavy)).lineLimit(3).minimumScaleFactor(0.6) }
                Text(verbatim: summary).font(.system(size: 17, weight: .medium))
            }
            .foregroundStyle(.white)
            .padding(24)
        }
        .frame(width: 360, height: 640)
    }
}

/// Musique libre du site (`src/assets/wrapped/CREDITS.md`) : huit mesures en boucle.
@Observable
final class YearMusic {
    private(set) var playing = false
    @ObservationIgnored private let engine = AVAudioEngine()
    @ObservationIgnored private let node = AVAudioPlayerNode()
    /// Huit mesures à 114 battements par minute ; la suite du fichier est une fin.
    private static let loop = 8 * 4 * 60.0 / 114

    func toggle() { if playing { stop() } else { play() } }

    func play() {
        guard !playing, let url = Bundle.main.url(forResource: "wrapped-score", withExtension: "mp3"), let file = try? AVAudioFile(forReading: url) else { return }
        let frames = min(AVAudioFrameCount(Self.loop * file.processingFormat.sampleRate), AVAudioFrameCount(file.length))
        guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: frames), (try? file.read(into: buffer, frameCount: frames)) != nil else { return }
        // Ambiante : le bouton silence de l'iPhone la coupe, et la musique de la personne continue.
        try? AVAudioSession.sharedInstance().setCategory(.ambient)
        if node.engine == nil { engine.attach(node) }
        engine.connect(node, to: engine.mainMixerNode, format: file.processingFormat)
        engine.mainMixerNode.outputVolume = 0.6
        guard (try? engine.start()) != nil else { return }
        node.scheduleBuffer(buffer, at: nil, options: .loops)
        node.play()
        playing = true
    }

    func stop() {
        guard playing else { return }
        node.stop()
        engine.stop()
        playing = false
    }
}
