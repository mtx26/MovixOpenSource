import SwiftUI
import UserNotifications

/// Film attendu ; sans `airDate`, sa date n'est pas encore connue.
struct MovieAlert: Identifiable, Hashable {
    var id: Int
    var title: String
    var release: MovieRelease
    var airDate: String?
    var daysBefore: Int

    static func all(_ raw: String?) -> [MovieAlert] {
        Library.alertMap(raw).values.compactMap { alert in
            guard let id = Library.int(alert["movieId"]) else { return nil }
            return MovieAlert(id: id, title: alert["title"] as? String ?? "", release: MovieRelease(rawValue: alert["release"] as? String ?? "") ?? .home,
                              airDate: (alert["airDate"] as? String).map { String($0.prefix(10)) }, daysBefore: Library.int(alert["notifyBeforeDays"]) ?? 0)
        }.sorted { ($0.airDate ?? "9", $0.id) < ($1.airDate ?? "9", $1.id) }
    }
}

extension AppModel {
    var alertCount: Int { Library.alerts(store.values).count + MovieAlert.all(store[ReleaseAlerts.moviesKey]).count }
}

/// Épisodes et films attendus : la même liste que « Mes alertes » du site.
struct AlertsScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @Environment(\.openURL) private var openURL
    @State private var refused = false

    var body: some View {
        let alerts = Library.alerts(model.store.values), movies = MovieAlert.all(model.store[ReleaseAlerts.moviesKey])
        List {
            if refused {
                Button { if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) } } label: {
                    Label("Les notifications sont coupées. Touche ici pour les activer dans les réglages de l'iPhone.", systemImage: "bell.slash").font(.subheadline)
                }
                .listRowBackground(Ink.card)
            }
            ForEach(alerts) { alert in
                row(.tv, alert.showId, alert.showName, Text("S\(alert.season) É\(alert.episode) \(ReleaseCalendar.outOn(alert.airDate))"))
                .swipeActions { Button("Supprimer", role: .destructive) { model.store.setAll(Library.removeAlert(model.store.values, alert.id)) } }
            }
            ForEach(movies) { alert in
                row(.movie, alert.id, alert.title, alert.airDate.map { Text("Film \(ReleaseCalendar.outOn($0))") } ?? Text("Date à venir"))
                    .swipeActions {
                        Button("Supprimer", role: .destructive) {
                            model.store.set(ReleaseAlerts.moviesKey, ReleaseAlerts.remove(model.store[ReleaseAlerts.moviesKey], alert.id))
                        }
                    }
            }
        }
        .scrollContentBackground(.hidden)
        .contentMargins(.bottom, Ink.tabBar, for: .scrollContent)
        .background(Ink.background)
        .overlay {
            if alerts.isEmpty, movies.isEmpty {
                StateView(icon: "bell", title: "Aucune alerte", detail: "Sur la fiche d'un film à venir, touche « Plus » puis « M'alerter ». Pour un épisode à venir, appuie longtemps dessus.")
            }
        }
        .navigationTitle(Text("Mes alertes"))
        .task { refused = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .denied && model.alertCount > 0 }
    }

    private func row(_ type: MediaType, _ id: Int, _ title: String, _ detail: Text) -> some View {
        Button { router.open(MediaItem(id: id, type: type, title: title, posterPath: nil, backdropPath: nil, overview: "", rating: nil, year: nil)) } label: {
            HStack(spacing: 12) {
                Image(systemName: "bell.fill").foregroundStyle(Theme.accent).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: title).font(.headline)
                    detail.font(.subheadline).foregroundStyle(Ink.muted)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(Ink.muted).accessibilityHidden(true)
            }
            .foregroundStyle(.white)
            .contentShape(.rect)
        }
        .listRowBackground(Ink.card)
    }
}

/// Alertes du compte posées en notifications de l'iPhone, même appli fermée : la veille pour un épisode, au délai choisi pour un film.
enum AlertNotifications {
    private static let prefix = "episode-", moviePrefix = "movie-"
    /// Le système garde 64 notifications en attente au plus.
    private static let most = 60
    /// Heure de la notification.
    private static let hour = 10

    /// `asking` : une alerte vient d'être ajoutée, c'est le moment de demander l'autorisation.
    static func plan(_ alerts: [EpisodeAlert], _ movies: [MovieAlert], asking: Bool) async {
        let center = UNUserNotificationCenter.current()
        if asking { _ = try? await center.requestAuthorization(options: [.alert, .sound]) }
        let old = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(prefix) || $0.hasPrefix(moviePrefix) }
        center.removePendingNotificationRequests(withIdentifiers: old)
        var waiting: [(due: Date, request: UNNotificationRequest)] = []
        for alert in alerts {
            guard let due = moment(alert.airDate) else { continue }
            waiting.append((due, request(prefix + alert.id, alert.showName,
                                         String(localized: "S\(alert.season) É\(alert.episode) \(ReleaseCalendar.outOn(alert.airDate, now: due))", bundle: L10n.bundle),
                                         .title(.tv, alert.showId), due)))
        }
        for movie in movies {
            guard let day = movie.airDate, let due = moment(day, before: movie.daysBefore) else { continue }
            waiting.append((due, request(moviePrefix + String(movie.id), movie.title,
                                         String(localized: "Film \(ReleaseCalendar.outOn(day, now: due))", bundle: L10n.bundle), .title(.movie, movie.id), due)))
        }
        for one in waiting.sorted(by: { $0.due < $1.due }).prefix(most) { try? await center.add(one.request) }
    }

    private static func request(_ id: String, _ title: String, _ body: String, _ link: DeepLink, _ due: Date) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        (content.title, content.body, content.sound) = (title, body, .default)
        content.userInfo = ["link": link.url.absoluteString]
        let parts = Calendar.current.dateComponents([.year, .month, .day, .hour], from: due)
        return UNNotificationRequest(identifier: id, content: content, trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false))
    }

    /// `before` jours avant, sinon le jour même ; `nil` : trop tard.
    static func moment(_ day: String, before: Int = 1, now: Date = .now, calendar: Calendar = .current) -> Date? {
        let numbers = day.split(separator: "-").compactMap { Int($0) }
        guard numbers.count == 3,
              let out = calendar.date(from: DateComponents(year: numbers[0], month: numbers[1], day: numbers[2], hour: hour)) else { return nil }
        return [calendar.date(byAdding: .day, value: -before, to: out), out].compactMap(\.self).first { $0 > now }
    }
}

extension View {
    /// Message bref en haut de l'écran ; même nom que sur la télé pour la bannière commune.
    func topNotice() -> some View {
        font(.subheadline.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 18).padding(.vertical, 12)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(Capsule().stroke(Ink.line))
            .padding(.horizontal, Ink.side).padding(.top, 8)
            .transition(.move(edge: .top).combined(with: .opacity))
    }

    /// Tient les notifications de l'iPhone à jour des alertes du compte.
    func plansAlerts() -> some View { modifier(AlertPlanner()) }
}

private struct AlertPlanner: ViewModifier {
    @Environment(AppModel.self) private var model
    @State private var known: Set<String>?

    func body(content: Content) -> some View {
        content
            .modifier(AlertBanner(active: true))
            .task(id: [model.store[Library.alertsKey], model.store[ReleaseAlerts.moviesKey]]) {
                let alerts = Library.alerts(model.store.values), movies = MovieAlert.all(model.store[ReleaseAlerts.moviesKey])
                let ids = Set(alerts.map(\.id) + movies.map { "movie_\($0.id)" })
                // Rien demandé à l'ouverture de l'appli : seulement quand une alerte s'ajoute.
                let added = known.map { !ids.subtracting($0).isEmpty } ?? false
                known = ids
                await AlertNotifications.plan(alerts, movies, asking: added)
            }
    }
}
