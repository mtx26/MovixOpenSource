import Charts
import SwiftUI

/// Listes publiées par les membres ; le code d'une liste reçue ouvre directement la sienne.
struct SharedListsScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @State private var lists: [SharedList]?
    @State private var failed = false
    @State private var query = ""
    @State private var sort = SharedListSort.recent
    @State private var favoritesOnly = false
    @State private var opening = false
    @State private var unknown = false
    @State private var unreachable = false

    private var shown: [SharedList] { sort.apply(SharedList.search(lists ?? [], query)) }
    private var favorites: [SharedListFavorite] { SharedListFavorite.read(model.store[SharedListFavorite.key]) }

    var body: some View {
        Page(title: "Listes partagées") {
            ChipRow {
                if !favorites.isEmpty || favoritesOnly { Chip(label: Text("Favoris"), icon: "heart", selected: favoritesOnly) { favoritesOnly.toggle() } }
                if !favoritesOnly {
                    Menu {
                        Picker("Tri", selection: $sort) { ForEach(SharedListSort.allCases, id: \.self) { Text($0.label).tag($0) } }
                    } label: { MenuLabel(Text(sort.label)) }
                }
            }
            if let code = SharedList.code(in: query), shown.isEmpty {
                Button { Task { await open(code) } } label: { if opening { ProgressView() } else { Text("Ouvrir la liste") } }
                    .buttonStyle(WideButtonStyle()).padding(.horizontal, Ink.side)
            }
            if unknown {
                Text("Elle n'est plus partagée, ou son lien est incomplet.").font(.subheadline).foregroundStyle(Theme.error).padding(.horizontal, Ink.side)
            }
            if unreachable {
                Text("Le serveur Movix ne répond pas. Vérifie ta connexion, puis réessaie.").font(.subheadline).foregroundStyle(Theme.error).padding(.horizontal, Ink.side)
            }
            if favoritesOnly {
                // Une liste par code privé n'est pas au catalogue : chaque favori s'ouvre par son code.
                let kept = favorites.filter { query.isEmpty || $0.name.localizedStandardContains(query) || $0.author.localizedStandardContains(query) }
                if kept.isEmpty { StateView(icon: "heart", title: "Aucune liste") }
                LazyVStack(spacing: 10) { ForEach(kept) { one in SharedListFavoriteRow(list: one) { Task { await open(one.code) } }.disabled(opening) } }.padding(.horizontal, Ink.side)
            } else if failed {
                StateView(icon: "wifi.slash", title: "Listes injoignables", movix: true, action: "Réessayer") { Task { await load() } }
            } else if lists == nil {
                ProgressView().frame(maxWidth: .infinity).padding(60)
            } else if shown.isEmpty, !unknown, !unreachable {
                StateView(icon: "person.2", title: "Aucune liste")
            }
            if !favoritesOnly { LazyVStack(spacing: 22) { ForEach(shown) { card($0) } }.padding(.horizontal, Ink.side) }
        }
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: Text("Chercher, ou entrer un code"))
        .textInputAutocapitalization(.never).autocorrectionDisabled()
        .onChange(of: query) { (unknown, unreachable) = (false, false) }
        .refreshable { await load() }
        .task { if lists == nil { await load() } }
    }

    private func card(_ list: SharedList) -> some View {
        Button { router.push(.explore(.sharedList(list))) } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 3) {
                    ForEach(0..<4, id: \.self) { index in
                        Color.clear.aspectRatio(2 / 3, contentMode: .fit).overlay {
                            RemoteImage(url: TmdbImage.poster(list.items.indices.contains(index) ? list.items[index].posterPath : nil), maxPixel: 342, placeholder: Ink.waiting)
                        }
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: Ink.corner))
                Text(verbatim: list.name).font(.headline).lineLimit(1)
                HStack(spacing: 8) {
                    ProfileAvatar(profile: LinkedProfile(id: list.author, name: list.author, avatar: list.avatar), siteHost: model.accounts.siteHost, size: 24)
                    Text(verbatim: list.author).lineLimit(1)
                    Text("^[\(list.items.count) titre](inflect: true)").layoutPriority(1)
                    if list.likes > 0 { Label { Text(list.likes, format: .number) } icon: { Image(systemName: "hand.thumbsup") }.labelStyle(TightLabel()) }
                }
                .font(.footnote).foregroundStyle(Ink.muted)
            }
            .foregroundStyle(.white)
        }
        .buttonStyle(PressStyle())
        .accessibilityElement(children: .combine)
    }

    private func load() async {
        failed = false
        do { lists = try await model.accounts.api.sharedLists() } catch { if !Task.isCancelled, lists == nil { failed = true } }
    }

    private func open(_ code: String) async {
        guard !opening else { return }
        opening = true
        defer { opening = false }
        unreachable = false
        do {
            let list = try await model.accounts.api.sharedList(code: code)
            query = ""
            router.push(.explore(.sharedList(list)))
        } catch AccountError.http(404) { unknown = true } catch { unreachable = true }
    }
}

struct SharedListScreen: View {
    let list: SharedList
    @Environment(AppModel.self) private var model
    /// `nil` tant que la restriction d'âge n'est pas vérifiée.
    @State private var titles: [MediaItem]?
    @State private var copied: Bool?
    @State private var reporting = false
    @State private var reported = false
    @State private var reportFailed = false
    /// `nil` tant que le serveur n'a pas donné les nombres.
    @State private var votes: MovixVotes?
    @State private var choice = MovixVotes.Vote.like
    @State private var checking = false
    @State private var signedOut = false
    @State private var voteFailed = false
    @Environment(\.openURL) private var openURL

    /// « 6 titres · 4 films · 1 série · 1 saga » : un type absent n'est pas écrit.
    private var counts: Text {
        let movies = list.titles.count { $0.type == .movie }, shows = list.titles.count - movies, sagas = list.sagas.count
        var text = Text("^[\(list.titles.count + sagas) titre](inflect: true)")
        if movies > 0 { text = text + Text(verbatim: " · ") + Text("^[\(movies) film](inflect: true)") }
        if shows > 0 { text = text + Text(verbatim: " · ") + Text("^[\(shows) série](inflect: true)") }
        if sagas > 0 { text = text + Text(verbatim: " · ") + Text("^[\(sagas) saga](inflect: true)") }
        return text
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(spacing: 12) {
                    ProfileAvatar(profile: LinkedProfile(id: list.author, name: list.author, avatar: list.avatar), siteHost: model.accounts.siteHost, size: 40)
                    VStack(alignment: .leading) {
                        Text("Par \(list.author)").font(.subheadline.weight(.semibold))
                        counts.font(.caption).foregroundStyle(Ink.muted)
                    }
                }
                .padding(.horizontal, Ink.side)
                VoteRow(votes: votes) { vote in
                    choice = vote
                    if model.accounts.account == nil { signedOut = true } else { checking = true }
                }
                .padding(.horizontal, Ink.side)
                Button {
                    guard copied != true else { return }
                    copied = model.createList(list.name, with: list.items)
                } label: { Label(copied == true ? "Ajoutée" : "Copier dans mes listes", systemImage: copied == true ? "checkmark" : "plus") }
                    .buttonStyle(WideButtonStyle(primary: false)).padding(.horizontal, Ink.side)
                if copied == false { Text("Copie impossible.").font(.subheadline).foregroundStyle(Theme.error).padding(.horizontal, Ink.side) }
                if let titles {
                    if !list.sagas.isEmpty, model.accounts.ageLimit == 0 {
                        Strip(title: Text("Sagas"), icon: "square.stack.3d.up") { ForEach(list.sagas) { SagaButton(saga: $0) } }
                    } else if titles.isEmpty {
                        StateView(icon: "film.stack", title: "Aucun titre à montrer.")
                    }
                    PosterGrid(items: titles)
                } else {
                    ProgressView().frame(maxWidth: .infinity).padding(60)
                }
            }
            .padding(.top, 8).padding(.bottom, 24)
        }
        .background(Ink.background)
        .navigationTitle(Text(verbatim: list.name))
        .toolbar { SharedListActions(list: list, reporting: $reporting, reported: reported) }
        .alert("Pourquoi la signaler ?", isPresented: $reporting) {
            Button("Annuler", role: .cancel) {}
            ForEach(CommentReport.allCases.filter { $0 != .spoiler }, id: \.self) { reason in Button(reason.label) { Task { await report(reason) } } }
        }
        .alert("Le signalement n'est pas parti. Réessaie.", isPresented: $reportFailed) { Button("OK") {} }
        .alert("Connecte-toi pour voter.", isPresented: $signedOut) { Button("OK") {} }
        .alert("Ton vote n'est pas passé. Réessaie.", isPresented: $voteFailed) { Button("OK") {} }
        .sheet(isPresented: $checking) {
            RobotCheck(detail: "On vérifie que tu n'es pas un robot. Ton vote est envoyé juste après.") {
                openURL(SiteLink.page("list/\(list.code)", host: model.accounts.siteHost))
            } onToken: { token in Task { await vote(token) } }
                .environment(\.locale, model.language.locale)
        }
        .sensoryFeedback(.success, trigger: votes?.mine) { _, new in new != nil }
        .task(id: model.accounts.account?.token) { await loadVotes() }
        .task(id: model.catalogRevision) {
            let all = list.titles
            titles = model.accounts.ageLimit == 0 ? all : await model.catalog.allowedOnly(all) { TitleRef(type: $0.type, id: $0.id) }
        }
    }

    private func loadVotes() async {
        if let found = try? await model.accounts.api.votes(list, account: model.accounts.account), !Task.isCancelled { votes = found }
    }

    private func vote(_ token: String) async {
        guard let account = model.accounts.account else { return }
        // Sans connaître son vote, le serveur retirerait un vote identique déjà posé.
        if votes == nil { await loadVotes() }
        guard let before = votes else { return voteFailed = true }
        do {
            votes = try await model.accounts.api.vote(before.voting(choice).mine, list: list, token: token, origin: SiteLink.origin(host: model.accounts.siteHost), account: account)
        } catch {
            model.accounts.leaveIfRevoked(error, token: account.token)
            voteFailed = true
        }
    }

    private func report(_ reason: CommentReport) async {
        guard let account = model.accounts.account else { return }
        do {
            try await model.accounts.api.report(list, reason, account: account)
            reported = true
        } catch AccountError.http(409) {
            reported = true
        } catch {
            model.accounts.leaveIfRevoked(error, token: account.token)
            reportFailed = true
        }
    }
}

/// Titres demandés par les membres, et l'état de ses propres demandes.
struct RequestsScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @State private var scope = RequestFeed.Scope.all
    @State private var filter = RequestFilter()
    @State private var feed = RequestFeed()
    @State private var attempt = 0
    @State private var showsGuide = false

    private var query: RequestFeed.Query {
        RequestFeed.Query(scope: scope, filter: scope == .all ? filter : RequestFilter(), profile: model.accounts.account?.profileId, attempt: attempt)
    }

    var body: some View {
        Page(title: "Demandes") {
            Button { router.push(.tool(.newRequest)) } label: { Label("Demander un titre", systemImage: "plus") }
                .buttonStyle(WideButtonStyle()).padding(.horizontal, Ink.side)
            if model.accounts.account != nil {
                Picker("Demandes", selection: $scope) {
                    Text("Toutes").tag(RequestFeed.Scope.all)
                    Text("Mes demandes").tag(RequestFeed.Scope.made)
                    Text("Mes votes").tag(RequestFeed.Scope.voted)
                }
                .pickerStyle(.segmented).padding(.horizontal, Ink.side)
            }
            if scope == .all {
                Picker("Type", selection: $filter.type) {
                    Text("Tous").tag(MediaType?.none)
                    Text("Films").tag(Optional(MediaType.movie))
                    Text("Séries").tag(Optional(MediaType.tv))
                }
                .pickerStyle(.segmented).padding(.horizontal, Ink.side)
                ChipRow {
                    Menu {
                        Picker("Tri", selection: $filter.sort) {
                            ForEach(RequestFilter.Sort.allCases, id: \.self) { $0 == .votes ? Text("Les plus demandées").tag($0) : Text("Les plus récentes").tag($0) }
                        }
                    } label: { MenuLabel(filter.sort == .votes ? Text("Les plus demandées") : Text("Les plus récentes")) }
                    Menu {
                        Picker("Statut", selection: $filter.status) {
                            Text("Tous les statuts").tag(TitleRequest.Status?.none)
                            ForEach(TitleRequest.Status.allCases, id: \.self) { Text($0.label).tag(Optional($0)) }
                        }
                    } label: { MenuLabel(filter.status.map { Text($0.label) } ?? Text("Tous les statuts")) }
                }
            }
            if feed.failed {
                StateView(icon: "wifi.slash", title: "Demandes injoignables", movix: true, action: "Réessayer") { attempt += 1 }
            } else if let requests = feed.items {
                if requests.isEmpty {
                    switch scope {
                    case .made: StateView(icon: "text.badge.plus", title: "Tu n'as pas encore fait de demande", detail: "Demande un film ou une série qui manque.")
                    case .voted: StateView(icon: "text.badge.plus", title: "Tu n'as pas encore voté pour une demande")
                    case .all where filter.type != nil || filter.status != nil || !filter.search.isEmpty:
                        StateView(icon: "line.3.horizontal.decrease", title: "Aucune demande ne correspond à ces filtres.")
                    case .all: StateView(icon: "text.badge.plus", title: "Aucune demande", detail: "Demande un film ou une série qui manque.")
                    }
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 14)], spacing: 20) {
                    ForEach(Array(requests.enumerated()), id: \.element.id) { index, request in
                        RequestCard(request: request)
                            .onAppear { if index >= requests.count - 8 { Task { await feed.more(from: model.accounts) } } }
                    }
                }
                .padding(.horizontal, Ink.side)
                if feed.hasMore { ProgressView().frame(maxWidth: .infinity) }
            } else {
                ProgressView().frame(maxWidth: .infinity).padding(60)
            }
        }
        .searchable(text: $filter.search, placement: .navigationBarDrawer(displayMode: .always), prompt: Text("Rechercher une demande"))
        .autocorrectionDisabled()
        // La recherche ne porte que sur toutes les demandes.
        .onChange(of: filter.search) { if !filter.search.isEmpty { scope = .all } }
        .onChange(of: scope) { if scope != .all { filter.search = "" } }
        .toolbar { Button { showsGuide = true } label: { Label("Lexique des demandes", systemImage: "info.circle") } }
        .sheet(isPresented: $showsGuide) { RequestGuide() }
        .onChange(of: model.accounts.account == nil) { scope = .all }
        .task(id: query) { await feed.load(query, from: model.accounts) }
    }
}

/// Le serveur ne rend que l'identifiant : l'affiche et le titre viennent de TMDB.
private struct RequestCard: View {
    let request: TitleRequest
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @State private var item: MediaItem?

    var body: some View {
        Button { router.push(.explore(.request(request))) } label: {
            VStack(alignment: .leading, spacing: 8) {
                PosterCard(item: item ?? request.card(), width: nil)
                HStack {
                    StatusBadge(status: request.status)
                    Spacer()
                    Label { Text(request.votes, format: .number) } icon: { Image(systemName: request.voted ? "hand.thumbsup.fill" : "hand.thumbsup") }
                        .labelStyle(TightLabel()).font(.caption).foregroundStyle(Ink.muted)
                        .accessibilityLabel(Text("Votes : \(request.votes)"))
                }
            }
        }
        .buttonStyle(PressStyle())
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("request")
        .task(id: request.tmdbId) { item = await model.title(of: request) }
    }
}

/// Une demande : son état, ce qu'en dit l'équipe, son historique.
struct RequestScreen: View {
    let request: TitleRequest
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @Environment(\.openURL) private var openURL
    @State private var item: MediaItem?
    /// Son vote et le compte, une fois changés ici.
    @State private var changed: (voted: Bool, votes: Int)?
    @State private var checking = false
    @State private var voteFailed = false

    private var voted: Bool { changed?.voted ?? request.voted }
    private var votes: Int { changed?.votes ?? request.votes }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(alignment: .top, spacing: 14) {
                    RemoteImage(url: TmdbImage.poster(item?.posterPath), maxPixel: 513, placeholder: Ink.waiting)
                        .frame(width: 110, height: 165).clipShape(RoundedRectangle(cornerRadius: Ink.corner))
                    VStack(alignment: .leading, spacing: 10) {
                        Text(verbatim: item?.title ?? " ").font(.title2.bold())
                        StatusBadge(status: request.status, size: 14)
                        (request.season.map { Text("Saison \($0)") } ?? (request.type == .movie ? Text("Film") : Text("Toute la série")))
                            .font(.subheadline).foregroundStyle(Ink.muted)
                        Text("Votes : \(votes)").font(.subheadline).foregroundStyle(Ink.muted)
                    }
                }
                Button { if model.accounts.account == nil { router.overlay = .link } else { checking = true } } label: {
                    Label(voted ? "Retirer mon vote" : "Voter", systemImage: voted ? "hand.thumbsup.fill" : "hand.thumbsup")
                }
                .buttonStyle(WideButtonStyle(primary: !voted))
                Button { router.open(item ?? request.card()) } label: { Label("Voir la fiche", systemImage: "info.circle") }.buttonStyle(WideButtonStyle(primary: false))
                if request.status == .rejected, let reason = request.history.last(where: { $0.status == .rejected })?.reason {
                    section("Raison du refus") { Text(verbatim: reason) }
                }
                if !request.notes.isEmpty {
                    section("Note de l'équipe") { ForEach(Array(request.notes.enumerated()), id: \.offset) { Text(verbatim: $1) } }
                }
                if !request.history.isEmpty {
                    section("Historique") {
                        ForEach(Array(request.history.enumerated().reversed()), id: \.offset) { _, step in
                            VStack(alignment: .leading, spacing: 5) {
                                HStack {
                                    StatusBadge(status: step.status)
                                    if let date = step.date { Text(date, format: .dateTime.day().month(.wide).year()).foregroundStyle(Ink.muted) }
                                }
                                if let reason = step.reason { Text(verbatim: reason) }
                            }
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Ink.side)
            .padding(.bottom, 24)
        }
        .background(Ink.background)
        .navigationTitle(Text("Demande"))
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $checking) {
            RobotCheck(detail: "On vérifie que tu n'es pas un robot. Ton vote est envoyé juste après.") {
                openURL(SiteLink.page("wishboard", host: model.accounts.siteHost))
            } onToken: { token in Task { await vote(!voted, token) } }
                .environment(\.locale, model.language.locale)
        }
        .alert("Ton vote n'est pas passé. Réessaie.", isPresented: $voteFailed) { Button("OK") {} }
        .task(id: model.catalogRevision) { item = await model.title(of: request) }
    }

    private func vote(_ on: Bool, _ token: String) async {
        guard let account = model.accounts.account else { return }
        do {
            try await model.accounts.api.vote(on, request: request.id, token: token, origin: SiteLink.origin(host: model.accounts.siteHost), account: account)
            changed = (on, max(0, votes + (on ? 1 : -1)))
        } catch AccountError.http(409) {
            // Déjà compté, depuis un autre appareil.
            changed = (true, votes)
        } catch {
            model.accounts.leaveIfRevoked(error, token: account.token)
            voteFailed = true
        }
    }

    private func section<Content: View>(_ title: LocalizedStringKey, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            BlockTitle(title)
            content()
        }
        .font(.subheadline)
    }
}

/// Bilan de l'année : le récit d'abord, puis les chiffres.
struct YearScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @State private var year = YearAnswer.defaultYear()
    @State private var answer: YearAnswer?
    @State private var failed = false
    @State private var attempt = 0
    @State private var numbers = false

    private struct Query: Hashable { var year: Int, attempt: Int, profile: String? }

    private var locale: Locale { model.language.locale }
    private var years: [Int] { (YearAnswer.firstYear...max(YearAnswer.firstYear, Calendar.current.component(.year, from: Date()))).reversed() }

    var body: some View {
        Group {
            if let review = answer?.wrapped, !numbers { YearStoryView(review: review) { numbers = true } } else { page }
        }
        .task(id: Query(year: year, attempt: attempt, profile: model.accounts.account?.profileId)) {
            (answer, failed) = (nil, false)
            guard let account = model.accounts.account else { return }
            do {
                let found = try await model.accounts.api.yearReview(year, token: account.token, profileId: account.profileId)
                if !Task.isCancelled { answer = found }
            } catch {
                guard !Task.isCancelled else { return }
                model.accounts.leaveIfRevoked(error, token: account.token)
                failed = true
            }
        }
    }

    private var page: some View {
        Page(title: "Mon année") {
            ChipRow { ForEach(years, id: \.self) { value in Chip(label: Text(verbatim: "\(value)"), selected: value == year) { year = value } } }
            VStack(alignment: .leading, spacing: 24) {
                if model.accounts.account == nil {
                    StateView(icon: "person.crop.circle", title: "Lie ton compte Movix pour voir ton année.", action: "Se connecter") { router.overlay = .link }
                } else if failed {
                    StateView(icon: "wifi.slash", title: "Bilan injoignable", movix: true, action: "Réessayer") { attempt += 1 }
                } else if let answer {
                    if let review = answer.wrapped {
                        content(review)
                    } else if model.store.values[Library.dataCollectionKey] == "false" {
                        StateView(icon: "chart.bar", title: "Collecte de données désactivée", detail: "Active-la dans les paramètres pour avoir ton bilan.")
                    } else {
                        notYet(answer.progress)
                    }
                } else {
                    ProgressView().frame(maxWidth: .infinity).padding(60)
                }
            }
            .padding(.horizontal, Ink.side)
        }
    }

    private func notYet(_ progress: YearAnswer.Progress?) -> some View {
        let percent = progress?.completionPercent ?? 0
        return VStack(alignment: .leading, spacing: 16) {
            BlockTitle("Pas encore de bilan")
            Text("Il faut avoir regardé un peu plus cette année-là.").font(.subheadline).foregroundStyle(Ink.muted)
            WatchBar(ratio: Double(percent) / 100).clipShape(Capsule())
            Text("Progression : \(percent) %").font(.subheadline)
            if let have = progress?.current, let need = progress?.requirements {
                line("Temps regardé", "\(Format.duration(minutes: Int(have.minutes))) / \(Format.duration(minutes: Int(need.minutes)))")
                line("Titres uniques", "\(have.uniqueTitles) / \(need.uniqueTitles)")
                line("Séances", "\(have.sessions) / \(need.sessions)")
                line("Jours actifs", "\(have.activeDays) / \(need.activeDays)")
            }
        }
    }

    private func line(_ label: LocalizedStringKey, _ value: String) -> some View {
        HStack { Text(label).foregroundStyle(Ink.muted); Spacer(); Text(verbatim: value).monospacedDigit() }
            .font(.subheadline).accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func content(_ review: YearReview) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: Format.duration(minutes: review.stats.totalMinutes)).font(.system(size: 56, weight: .heavy)).foregroundStyle(Theme.accent).lineLimit(1).minimumScaleFactor(0.4)
            Text("regardées en \(String(review.year))").font(.headline).foregroundStyle(Ink.muted)
        }
        Button { numbers = false } label: { Label("Revoir mon année", systemImage: "play.fill") }.buttonStyle(WideButtonStyle())
        TileGrid {
            number(Text(review.stats.uniqueTitles, format: .number), "Titres")
            if let days = review.stats.totalActiveDays { number(Text(days, format: .number), "Jours actifs") }
            if let streak = review.stats.longestStreak { number(Text(streak, format: .number), "Jours d'affilée") }
            if let top = review.stats.topPercent { number(Text("Top \(top) %"), "des membres") }
        }
        if let persona = review.persona {
            HStack(spacing: 16) {
                Text(verbatim: persona.emoji).font(.system(size: 44)).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: persona.id.map { L10n.bundle.localizedString(forKey: "persona-\($0)", value: persona.title, table: nil) } ?? persona.title).font(.headline)
                    // Le serveur n'écrit cette phrase qu'en français.
                    if locale.language.languageCode == .french { Text(verbatim: persona.subtitle).font(.subheadline).foregroundStyle(Ink.muted) }
                }
            }
            .accessibilityElement(children: .combine)
        }
        let top = review.topContent.compactMap { title in title.item.map { (item: $0, minutes: title.minutes) } }.prefix(5)
        if !top.isEmpty {
            BlockTitle("Tes titres de l'année")
            ForEach(Array(top.enumerated()), id: \.offset) { _, title in
                Button { router.open(title.item) } label: {
                    HStack(spacing: 12) {
                        RemoteImage(url: TmdbImage.poster(title.item.posterPath), maxPixel: 342, placeholder: Ink.waiting)
                            .frame(width: 48, height: 72).clipShape(RoundedRectangle(cornerRadius: 8))
                        VStack(alignment: .leading, spacing: 3) {
                            Text(verbatim: title.item.title).font(.subheadline.weight(.semibold))
                            Text(verbatim: Format.duration(minutes: title.minutes)).font(.caption).foregroundStyle(Ink.muted)
                        }
                        Spacer(minLength: 0)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(PressStyle())
            }
        }
        if review.monthlyGraph.contains(where: { $0.minutes > 0 }) {
            BlockTitle("Mois par mois")
            Chart(review.monthlyGraph, id: \.month) { month in
                BarMark(x: .value(Text("Mois"), String(month.month)), y: .value(Text("Heures"), Double(month.minutes) / 60), width: .ratio(0.62))
                    .foregroundStyle(Theme.accent).cornerRadius(4)
            }
            .chartXScale(domain: (1...12).map(String.init))
            .frame(height: 200)
        }
        if !review.topGenres.isEmpty {
            BlockTitle("Genres")
            ForEach(Array(review.topGenres.prefix(5).enumerated()), id: \.offset) { _, genre in
                VStack(spacing: 6) {
                    line(LocalizedStringKey(stringLiteral: GenreNames.name(GenreNames.id(of: genre.name), tmdb: genre.name)), "\(genre.percent) %")
                    WatchBar(ratio: Double(genre.percent) / 100).clipShape(Capsule())
                }
            }
        }
    }

    private func number(_ value: Text, _ label: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            value.font(.title.bold()).lineLimit(1).minimumScaleFactor(0.7)
            Text(label).font(.footnote).foregroundStyle(Ink.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Ink.card, in: RoundedRectangle(cornerRadius: Ink.corner))
        .accessibilityElement(children: .combine)
    }
}
