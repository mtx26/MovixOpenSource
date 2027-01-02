#if os(iOS)
import Foundation
import SwiftUI
import Testing
@testable import MovixTV

/// Règles propres à l'appli iPhone : notifications, commentaires et téléchargements.
@MainActor
struct PhoneRulesTests {
    private func date(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }

    private var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    /// Mêmes règles que `spriteSheet.ts` du site.
    @Test func seekCuesReadTheSheetOfTheirMoment() throws {
        let base = try #require(URL(string: "https://v.test/jeton/seek.vtt"))
        let cues = SeekCue.list("""
        WEBVTT

        00:00:10.000 --> 00:00:20.000
        seek-000.jpg#xywh=320,0,320,180

        00:00.000 --> 00:10.000
        seek-000.jpg#xywh=0,0,320,180

        01:00:00.000 --> 01:00:10.000
        https://ailleurs.test/seek-001.jpg#xywh=0,0,320,180

        01:00:10.000 --> 01:00:20.000
        seek-001.jpg#xywh=0,0,0,180
        """, base: base)
        #expect(cues.map(\.start) == [0, 10])
        #expect(cues.first?.url.absoluteString == "https://v.test/jeton/seek-000.jpg")
        #expect(SeekCue.at(-1, in: cues)?.start == 0)
        #expect(SeekCue.at(10, in: cues)?.box.minX == 320)
        #expect(SeekCue.at(9_999, in: cues)?.start == 10)
        #expect(SeekCue.at(1, in: []) == nil)
    }

    @Test func seekPreviewShowsTheRightSquare() async throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        // Deux cases de tailles différentes : la taille dit laquelle est montrée.
        try UIGraphicsImageRenderer(size: CGSize(width: 100, height: 20), format: format).jpegData(withCompressionQuality: 1) { _ in }
            .write(to: folder.appending(path: "seek-000.jpg"))
        try Data("WEBVTT\n\n00:00.000 --> 00:10.000\nseek-000.jpg#xywh=0,0,30,20\n\n00:10.000 --> 00:20.000\nseek-000.jpg#xywh=30,0,70,20\n".utf8)
            .write(to: folder.appending(path: "seek.vtt"))
        let preview = SeekPreview()
        preview.open(folder.appending(path: "seek.vtt"), headers: [:])
        preview.show(12)
        for _ in 0..<100 where preview.image == nil { try await Task.sleep(for: .milliseconds(20)) }
        #expect(preview.image?.width == 70)
        // La planche est là : la case suit le doigt sans attendre.
        preview.show(2)
        #expect(preview.image?.width == 30)
        preview.show(nil)
        #expect(preview.image == nil)
    }

    @Test func alertsComeTheDayBeforeOrTheSameDay() {
        func moment(_ now: String) -> Date? { AlertNotifications.moment("2027-01-12", now: date(now), calendar: utc) }
        #expect(moment("2027-01-05T08:00:00Z") == date("2027-01-11T10:00:00Z"))
        #expect(moment("2027-01-11T12:00:00Z") == date("2027-01-12T10:00:00Z"))
        #expect(moment("2027-01-12T12:00:00Z") == nil)
        #expect(AlertNotifications.moment("bientôt") == nil)
    }

    @Test func aShowAlertWaitsForItsNextEpisodeAndRingsOnce() {
        let show = MediaItem(id: 7, type: .tv, title: "Série", posterPath: nil, backdropPath: nil, overview: "", rating: nil, year: nil)
        let waiting = TitleAlert.all([ReleaseAlerts.showsKey: ReleaseAlerts.addShow(nil, show: show, next: nil, daysBefore: 7)])
        #expect(waiting.count == 1 && waiting[0].wholeShow && waiting[0].airDate == nil && waiting[0].daysBefore == 7)
        let day = "2027-03-01"
        var values = [ReleaseAlerts.showsKey: ReleaseAlerts.addShow(nil, show: show, next: DatedEpisode(season: 2, episode: 1, airDate: day), daysBefore: 1)]
        #expect(TitleAlert.announced(TitleAlert.all(values)).map(\.id) == ["show_7"])
        let episode = Episode(number: 1, title: "", overview: "", airDate: day)
        values.merge(Library.toggleAlert(values, show: show, season: 2, episode: episode, airDate: day).compactMapValues(\.self)) { $1 }
        #expect(TitleAlert.all(values).count == 2)
        #expect(TitleAlert.announced(TitleAlert.all(values)).map(\.id) == ["7_s2_e1"])
    }

    @Test func accountPagesReadTheServer() throws {
        let sessions = Data(#"{"success":true,"data":{"count":1,"items":[{"id":"a1","userId":"4","userAgent":null,"deviceInfo":{"version":1,"browser":null,"browserVersion":null,"operatingSystem":"iOS","deviceType":"tv"},"createdAt":"2027-01-01T10:00:00.000Z","accessedAt":null}]}}"#.utf8)
        let session = try #require(AccountSession.list(sessions).first)
        #expect(session.id == "a1" && session.deviceInfo?.operatingSystem == "iOS")
        #expect(AccountSession.date(session.createdAt) == date("2027-01-01T10:00:00Z") && AccountSession.date(session.accessedAt) == nil)
        let links = Data(#"{"success":true,"account":{"provider":"google","authMethod":null},"links":{"google":{"linked":true,"linkedAt":null},"discord":{"linked":false}}}"#.utf8)
        let found = try JSONDecoder().decode(AccountLinks.self, from: links)
        #expect(found.account?.provider == "google" && found.links["google"]?.linked == true && found.links["discord"]?.linked == false)
    }

    @Test func exportKeepsOnlyTheLibrary() {
        let values = ["watchlist_movie": "[]", "access_code": "VIP", "movix_tv_sync_outbox": "[]", "auth_token": "x"]
        #expect(DataForm.exported(values) == ["watchlist_movie": "[]"])
    }

    @Test func importKeepsOnlyTheLibrary() {
        let file = Data(#"{"watchlist_movie":[{"id":1}],"progress_7":"{\"position\":5}","access_code":"VIP","auth_token":"x"}"#.utf8)
        #expect(DataForm.imported(file) == ["watchlist_movie": #"[{"id":1}]"#, "progress_7": #"{"position":5}"#])
        #expect(DataForm.imported(Data("[1]".utf8)) == nil && DataForm.imported(Data("rien".utf8)) == nil)
    }

    @Test func picturesAreSortedLikeTheSite() throws {
        let data = Data(#"{"backdrops":[{"file_path":"/a.jpg","vote_average":10,"vote_count":1},{"file_path":"/b.jpg","vote_average":8,"vote_count":20,"iso_639_1":"fr"}],"posters":[],"logos":[{"file_path":"/l.svg"}]}"#.utf8)
        let found = try JSONDecoder().decode(TitlePictures.self, from: data)
        #expect(found.sorted(.backdrops).map(\.path) == ["/b.jpg", "/a.jpg"])
        #expect(found.logos.first?.url("w500")?.absoluteString == "https://image.tmdb.org/t/p/w500/l.png")
    }

    @Test func requestStatsReadTextAndNumbers() throws {
        let stats = try JSONDecoder().decode(RequestStats.self, from: Data(#"{"requests":[],"stats":{"total":5,"pending":"2","added_this_month":"1","movies":"3","tv":0}}"#.utf8))
        #expect(stats.total == 5 && stats.pending == 2 && stats.added == 1 && stats.movies == 3 && stats.shows == 0)
    }

    @Test func resettingASeriesLeavesTheOthers() {
        let values = ["progress_tv_12_s1_e1": "{}", "progress_tv_12_s2_e3": "{}", "progress_tv_123_s1_e1": "{}", "progress_12": "{}"]
        #expect(Library.seriesProgressKeys(values, tvId: 12).sorted() == ["progress_tv_12_s1_e1", "progress_tv_12_s2_e3"])
    }

    @Test func commentsAreReadAsTheServerSendsThem() throws {
        let data = Data(#"{"comments":[{"id":4,"profile_id":"p1","username":"Nina","avatar":null,"content":"Bien","is_spoiler":1,"is_vip":0,"is_admin":0,"is_edited":1,"created_at":1798800000000,"repliesCount":2,"reactions":3,"userReaction":true},{"id":5}],"total":2,"hasMore":true}"#.utf8)
        let page = try CommentPage(data, .comment)
        let first = try #require(page.items.first)
        #expect(page.items.count == 1 && page.total == 2 && page.hasMore)
        #expect(first.spoiler && first.edited && first.liked && !first.vip)
        #expect(first.replies == 2 && first.likes == 3 && first.date == Date(timeIntervalSince1970: 1_798_800_000))
        #expect(throws: (any Error).self) { try CommentPage(Data("[]".utf8), .comment) }
    }

    @Test func aDownloadStaysInsideItsProfileAndAgeLimit() {
        func item(_ limit: Int) -> Download {
            Download(key: "k", type: .movie, tmdbId: 1, title: "A", source: "", profile: "p1", limit: limit)
        }
        #expect(item(0).isOpen(profile: "p1", limit: 0))
        #expect(!item(0).isOpen(profile: "p2", limit: 0))
        #expect(!item(0).isOpen(profile: "p1", limit: 12))
        #expect(!item(16).isOpen(profile: "p1", limit: 12))
        #expect(item(12).isOpen(profile: "p1", limit: 16))
        #expect(!item(0).isOpen(profile: "p1", limit: nil))
    }

    @Test func personalDatesFollowTheRulesOfTheSite() {
        func entry(_ date: String, _ rhythm: CalendarEntry.Recurrence, until: String? = nil) -> CalendarEntry {
            CalendarEntry(title: "A", date: date, recurrence: rhythm.rawValue, recurrenceUntil: until)
        }
        #expect(entry("2027-03-20", .none).falls(on: "2027-03-20") && !entry("2027-03-20", .none).falls(on: "2027-03-27"))
        // Le changement d'heure du 28 mars ne décale pas la semaine.
        let weekly = entry("2027-03-20", .weekly, until: "2027-04-03")
        #expect(weekly.falls(on: "2027-04-03") && !weekly.falls(on: "2027-04-02") && !weekly.falls(on: "2027-04-10") && !weekly.falls(on: "2027-03-13"))
        #expect(entry("2027-01-31", .monthly).falls(on: "2027-03-31") && !entry("2027-01-31", .monthly).falls(on: "2027-02-28"))
        #expect(entry("2024-02-29", .yearly).falls(on: "2028-02-29") && !entry("2024-02-29", .yearly).falls(on: "2027-02-28"))
    }

    @Test func personalDatesKeepTheFormatOfTheSite() throws {
        let raw = #"[{"id":"a","title":"Ciné","date":"2027-01-05","time":"20:30","category":"event","recurrence":"none","link":{"mediaType":"movie","tmdbId":1,"posterPath":null},"createdAt":"x"},{"id":"b","title":"Faux","date":"2027-02-31"},3]"#
        let read = CalendarEntry.read(raw)
        #expect(read.map(\.id) == ["a"] && read[0].kind == .other && read[0].time == "20:30")
        #expect(CalendarEntry.read(CalendarEntry.write(read)) == read)
        #expect(CalendarEntry.read("oups").isEmpty)
        // Suit le compte, et part de l'appareil avec lui.
        #expect(SyncMerge.isSynced(CalendarEntry.key))
    }

    @Test func datesAddedOnTwoDevicesAreBothKept() throws {
        let phone = try #require(CalendarEntry.write([CalendarEntry(id: "a", title: "A", date: "2027-01-05")]))
        let site = try #require(CalendarEntry.write([CalendarEntry(id: "b", title: "B", date: "2027-01-06")]))
        #expect(Set(CalendarEntry.read(SyncMerge.union(phone, site)).map(\.id)) == ["a", "b"])
    }

    @Test func unlockedLinksStayInTheirProfile() throws {
        let defaults = try #require(UserDefaults(suiteName: "debrid-\(UUID().uuidString)"))
        DebridItem.write([DebridItem(source: "s", link: "l", filename: "f", size: 1, service: .deepbrid)], profile: "p1", defaults)
        #expect(DebridItem.read(profile: "p1", defaults).count == 1 && DebridItem.read(profile: "p2", defaults).isEmpty)
        DebridItem.forgetAll(defaults)
        #expect(DebridItem.read(profile: "p1", defaults).isEmpty)
    }

    @Test func suggestionsSearchTheMostQuotedGenres() {
        let questions = Suggestions.questions()
        // Joyeux, entre amis, aucun genre choisi, long, années 90, rire.
        let filters = Suggestions.filters([questions[0].answers[0], questions[1].answers[2], .init(), questions[3].answers[3], questions[4].answers[3], questions[5].answers[2]])
        #expect(filters.map(\.genres) == [[35, 12, 16], [35]])
        #expect(filters[0].years == 1990...1999 && filters[0].runtime == 120...999 && filters[0].type == .movie)
        let series = Suggestions.filters([questions[0].answers[3], questions[3].answers[4]])
        #expect(series[0].type == .tv && series[0].runtime == nil)
    }

    @Test func aSizeIsOnlyGuessedWhenTheQualityIsKnown() {
        #expect(DownloadScreen.estimatedSize(quality: "1080p", minutes: 120) == 3_150_000_000)
        #expect(DownloadScreen.estimatedSize(quality: "HD", minutes: 120) == nil && DownloadScreen.estimatedSize(quality: "4K", minutes: nil) == nil)
    }

    @Test func theListIn4KSkipsWhatItCannotRead() throws {
        let board = try JSONDecoder().decode(UhdBoard.self, from: Data(#"{"qualities":["all","4k","8k"],"available":[{"kind":"movie","tmdb":1,"title":"A"},{"kind":"movie"}],"upcoming":[{"kind":"tv","tmdb":2,"title":"B","download":100,"encoding":0}]}"#.utf8))
        #expect(board.qualities == [.all, .uhd] && board.available.map(\.item.key) == ["movie:1"])
        #expect(!board.upcoming[0].waiting && !board.upcoming[0].ready)
    }

    @Test func everyGuideOfTheSiteIsThere() {
        #expect(HelpGuide.all(english: false).count == HelpGuide.all(english: true).count && HelpGuide.all(english: false).count > 20)
    }

    /// Roulette : les filtres valent pour les films et les séries, sauf quand l'autre type n'a pas l'équivalent.
    @Test func rouletteFilters() {
        let action = DiscoverFilter(genres: [28], minRating: 7)
        let both = SurpriseKind.filters(action, for: nil)
        #expect(both.map(\.type) == [.movie, .tv])
        #expect(both.map(\.genres) == [[28], [10759]])
        #expect(both.allSatisfy { $0.minRating == 7 })
        #expect(SurpriseKind.filters(DiscoverFilter(genres: [27]), for: nil).map(\.type) == [.movie])
        #expect(SurpriseKind.filters(DiscoverFilter(person: .init(id: 1, name: "A")), for: nil).map(\.type) == [.movie])
        #expect(SurpriseKind.filters(DiscoverFilter(type: .tv), for: .series).map(\.type) == [.tv])
        #expect(SurpriseKind.filters(DiscoverFilter(), for: .anime).allSatisfy { $0.anime && $0.genres == [16] })
    }

    /// Un favori du site reste tel quel quand l'appli en ajoute ou en retire un autre.
    @Test func sharedListFavorites() throws {
        let site = #"[{"addedAt":"2026-12-01T10:00:00.000Z","isVip":true,"itemCount":4,"listName":"Noël","shareCode":"AAAA1111","username":"Léa"}]"#
        let list = SharedList(code: "BBBB2222", name: "Été", author: "Camille", avatar: nil, items: [])
        let added = SharedListFavorite.toggled(site, list)
        #expect(SharedListFavorite.read(added).map(\.code) == ["AAAA1111", "BBBB2222"])
        #expect(added?.contains(#""isVip":true"#) == true)
        #expect(SharedListFavorite.toggled(added, list) == site)
        #expect(SharedListFavorite.read("abc").isEmpty)
    }

    @Test func sharedListSorts() {
        func list(_ code: String, _ likes: Int, _ updated: Double) -> SharedList {
            SharedList(code: code, name: code, author: "", avatar: nil, items: [], likes: likes, sharedAt: 0, updatedAt: updated)
        }
        let all = [list("b", 1, 5), list("a", 3, 1), list("c", 1, 9)]
        #expect(SharedListSort.likes.apply(all).map(\.code) == ["a", "c", "b"])
        #expect(SharedListSort.leastLikes.apply(all).map(\.code) == ["c", "b", "a"])
        #expect(SharedListSort.name.apply(all).map(\.code) == ["a", "b", "c"])
    }

    @Test func keywordsAndOffers() {
        let params = DiscoverFilter(keywords: [.init(id: 7, name: "a"), .init(id: 9, name: "b")], offer: "rent", anime: true).spec.params
        #expect(params["with_keywords"] == "210024,7,9")
        #expect(params["with_watch_monetization_types"] == "rent" && params["watch_region"] == "FR")
    }

    /// Codes propres à OpenSubtitles : un nom, jamais « EA », et le Brésil à part du Portugal.
    @MainActor @Test func subtitleVariants() {
        func title(_ lang: String) -> String { SubtitleController.title(SubtitleTrack(url: lang, label: lang, lang: lang, format: "srt", source: "OpenSubtitles")) }
        #expect(title("ea").count > 2 && title("zt").count > 2)
        #expect(title("pb") != title("pt"))
    }

    /// Les styles du site gardent la taille et la police ; une couleur choisie s'écrit comme sur le site.
    @Test func subtitlePresets() {
        var style = SubtitleStyle()
        style.size = 150
        style.font = "lexend"
        let yellow = style.wearing(SubtitleStyle.presets[3])
        #expect(yellow.size == 150 && yellow.font == "lexend" && yellow.color == "#fcd34d" && yellow.outline && yellow.background == 0)
        #expect(SubtitleStyle.hex(of: Color(red: 1, green: 0, blue: 0.5)) == "#ff0080")
    }

    private func year(_ more: String) throws -> YearReview {
        let titles = ["A", "B", "C"].enumerated().map { #"{"title":"\#($0.element)","type":"movie","minutes":\#(90 - $0.offset * 20),"tmdbId":\#($0.offset + 1)}"# }.joined(separator: ",")
        return try JSONDecoder().decode(YearReview.self, from: Data(#"{"year":2026,"stats":{"totalMinutes":900,"uniqueTitles":9},"topContent":[\#(titles)]\#(more)}"#.utf8))
    }

    /// Récit de l'année : les pages du site, le quiz avant le classement.
    @Test func yearStory() throws {
        #expect(YearStory.scenes(try year("")) == [.intro, .time, .quiz, .top, .persona, .closing])
        let full = try year(#","topGenres":[{"name":"Drame","percent":60},{"name":"Action","percent":20}],"listeningClock":[{"hour":20,"minutes":50},{"hour":9,"minutes":5}],"story":{"race":{"items":[{"title":"A","type":"movie","minutes":90},{"title":"B","type":"movie","minutes":70}],"months":[{"month":1,"minutes":[0,40.5]},{"month":2,"minutes":[10,10]},{"month":3,"minutes":[80,19.5]}]},"eras":[{"fromMonth":1,"toMonth":2,"kind":"genre","label":"Drame","share":30,"coverage":90}]}"#)
        #expect(YearStory.scenes(full) == [.intro, .time, .genres, .rhythm, .quiz, .top, .race, .persona, .closing])
        #expect(YearStory.leader(full.race)?.index == 0 && YearStory.leader(full.race)?.since == 3)
        #expect(YearStory.part(full.clock) == .evening && YearStory.eras(full).isEmpty)
        #expect(Set(YearStory.options(full.topContent).map(\.title)) == ["A", "B", "C"])
    }

    /// Changer le délai garde le reste de l'alerte, et la réactive.
    @Test func alertDelay() throws {
        let raw = ReleaseAlerts.add(nil, movie: MediaItem(id: 9, type: .movie, title: "Film", posterPath: nil, backdropPath: nil, overview: "", rating: nil, year: nil),
                                    release: .cinema, airDate: "2030-01-10", daysBefore: 1)
        let alert = try #require(TitleAlert.all([ReleaseAlerts.moviesKey: raw]).first)
        let after = try #require(TitleAlert.all([ReleaseAlerts.moviesKey: alert.delayed(raw, by: 3)]).first)
        #expect(after.daysBefore == 3 && after.airDate == "2030-01-10" && after.name == "Film")
    }

    /// Code de parrainage : mêmes formes acceptées que sur le site.
    @Test func referralCode() {
        #expect(Referral.code(" k7mp-2qxa ") == "K7MP2QXA")
        #expect(Referral.code("https://movix.fake/?ref=K7MP2QXA&x=1") == "K7MP2QXA")
        #expect(Referral.code("K7MP2QX") == nil && Referral.code("K7MP2QX0") == nil && Referral.code("") == nil)
    }

    /// Carte du Wrapped : décembre seulement, et plus une fois fermée, jusqu'à l'année suivante.
    @Test func wrappedCard() {
        #expect(WrappedCard.year(date("2026-12-01T00:00:00Z"), closed: 2025, calendar: utc) == 2026)
        #expect(WrappedCard.year(date("2026-12-31T00:00:00Z"), closed: 2026, calendar: utc) == nil)
        #expect(WrappedCard.year(date("2027-01-02T00:00:00Z"), closed: 0, calendar: utc) == nil)
    }

    /// Page d'une plateforme : un titre dans une seule rangée, et rien sans affiche, sans résumé ou resté en chinois.
    @Test func providerPage() {
        func title(_ id: Int, _ type: MediaType, name: String = "Titre", poster: String? = "/a.jpg", overview: String = "Résumé", genre: Int = 18) -> ProviderPage.Title {
            ProviderPage.Title(item: MediaItem(id: id, type: type, title: name, posterPath: poster, backdropPath: "/b.jpg", overview: overview, rating: Double(id % 10),
                                               year: nil, releasedOn: String(format: "2026-01-%02d", id)), genres: [genre], popularity: Double(id))
        }
        let page = ProviderPage((1...20).map { title($0, .movie, genre: $0 <= 5 ? 27 : 18) } + (21...27).map { title($0, .tv, genre: 35) }
            + [title(28, .movie, name: "无间道"), title(29, .movie, poster: nil), title(30, .movie, overview: ""), title(20, .movie)])
        #expect(page.hero.count == 5 && page.hero.allSatisfy { ($0.rating ?? 0) >= 7 })
        #expect(page.rows.map(\.kind) == [.trending, .recent(.tv), .recent(.movie), .genre(27)])
        #expect(page.rows[0].items.map(\.id) == Array((18...27).reversed()))
        #expect(page.rows[1].items.map(\.id) == Array((21...27).reversed()) && page.rows[2].items.count == 15)
        #expect(page.rows[3].items.map(\.id) == [5, 4, 3, 2, 1])
        #expect(ProviderPage([]).rows.isEmpty)
    }

    /// Demander un titre : sans saison pour un film, aucune saison pour toute la série.
    @Test func requestBody() {
        #expect(RequestKind.movie.body(id: 7, seasons: [2])["season_numbers"] == nil)
        #expect(RequestKind.series.body(id: 7, seasons: [2])["season_numbers"] as? [Int] == [])
        #expect(RequestKind.season.body(id: 7, seasons: [3, 1])["season_numbers"] as? [Int] == [1, 3])
        #expect(RequestKind.season.body(id: 7, seasons: [])["media_type"] as? String == "tv")
    }
}
#endif
