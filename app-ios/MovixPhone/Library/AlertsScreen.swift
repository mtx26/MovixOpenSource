import SwiftUI
import UserNotifications

/// Épisode, film ou série attendus ; sans `airDate`, la date n'est pas encore connue.
struct TitleAlert: Identifiable, Hashable {
    /// Liste du compte où elle est rangée.
    var key: String
    var id: String
    var type: MediaType
    var titleId: Int
    var name: String
    var season: Int?
    var episode: Int?
    var airDate: String?
    var daysBefore: Int
    /// Sortie attendue d'un film.
    var release: MovieRelease?

    var wholeShow: Bool { key == ReleaseAlerts.showsKey }

    static func all(_ values: [String: String]) -> [TitleAlert] {
        ReleaseAlerts.keys.flatMap { key in
            Library.alertMap(values[key]).compactMap { id, alert -> TitleAlert? in
                let movie = Library.int(alert["movieId"])
                guard let title = movie ?? Library.int(alert["showId"]) else { return nil }
                return TitleAlert(key: key, id: id, type: movie == nil ? .tv : .movie, titleId: title, name: (alert["showName"] ?? alert["title"]) as? String ?? "",
                                  season: Library.int(alert["season"]), episode: Library.int(alert["episode"]),
                                  airDate: (alert["airDate"] as? String).map { String($0.prefix(10)) }, daysBefore: Library.int(alert["notifyBeforeDays"]) ?? 0,
                                  release: movie == nil ? nil : MovieRelease(rawValue: alert["release"] as? String ?? "") ?? .home)
            }
        }.sorted { ($0.airDate ?? "9", $0.id) < ($1.airDate ?? "9", $1.id) }
    }

    static let delays = [0, 1, 2, 3, 7]

    static func delay(_ days: Int) -> Text {
        switch days {
        case 0: Text("Le jour même")
        case 1: Text("1 jour avant")
        default: Text("\(days) jours avant")
        }
    }

    /// La liste du compte, avec un autre délai pour cette alerte ; déjà annoncée, elle le sera de nouveau.
    func delayed(_ raw: String?, by days: Int) -> String {
        var map = Library.alertMap(raw)
        map[id]?["notifyBeforeDays"] = days
        map[id]?["dismissed"] = false
        map[id]?["lastNotified"] = nil
        return Library.text(map)
    }

    /// Celles à annoncer : l'épisode qui a sa propre cloche ne sonne pas une deuxième fois pour sa série.
    static func announced(_ all: [TitleAlert]) -> [TitleAlert] {
        let episodes = Set(all.filter { $0.key == Library.alertsKey }.map(\.id))
        return all.filter { alert in
            guard alert.wholeShow, let season = alert.season, let episode = alert.episode else { return true }
            return !episodes.contains(Library.alertId(alert.titleId, season, episode))
        }
    }

    /// « Déjà sorti », « Aujourd'hui », « Demain », « Dans 5 jours » ; rien sans date.
    func wait(now: Date = .now) -> Text? {
        let days = Date.ISO8601FormatStyle(timeZone: .current).year().month().day()
        guard let airDate, let out = try? Date(airDate, strategy: days), let left = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: now), to: out).day else { return nil }
        return switch left {
        case ..<0: Text("Déjà sorti")
        case 0: Text("Aujourd'hui")
        case 1: Text("Demain")
        default: Text("Dans \(left) jours")
        }
    }

    func out(now: Date = .now) -> String {
        guard let airDate else { return String(localized: "Date à venir", bundle: L10n.bundle) }
        let day = ReleaseCalendar.outOn(airDate, now: now)
        guard let season, let episode else { return String(localized: "Film \(day)", bundle: L10n.bundle) }
        return String(localized: "S\(season) É\(episode) \(day)", bundle: L10n.bundle)
    }
}

extension AppModel {
    var alertCount: Int { TitleAlert.all(store.values).count }
}

/// Épisodes, films et séries attendus : la même liste que « Mes alertes » du site.
struct AlertsScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @Environment(\.openURL) private var openURL
    @State private var refused = false

    var body: some View {
        let alerts = TitleAlert.all(model.store.values)
        List {
            if refused {
                Button { if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) } } label: {
                    Label("Les notifications sont coupées. Touche ici pour les activer dans les réglages de l'iPhone.", systemImage: "bell.slash").font(.subheadline)
                }
                .listRowBackground(Ink.card)
            }
            ForEach(alerts) { alert in
                row(alert).swipeActions {
                    Button("Supprimer", systemImage: "trash", role: .destructive) {
                        var map = Library.alertMap(model.store[alert.key])
                        map[alert.id] = nil
                        model.store.set(alert.key, Library.text(map))
                    }
                    .tint(Theme.accent)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Ink.background)
        .overlay {
            if alerts.isEmpty {
                StateView(icon: "bell", title: "Aucune alerte", detail: "Sur la fiche d'une série ou d'un film à venir, touche « Plus » puis « M'alerter ». Pour un épisode à venir, appuie longtemps dessus.")
            }
        }
        .navigationTitle(Text("Mes alertes"))
        .task { refused = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .denied && model.alertCount > 0 }
    }

    private func row(_ alert: TitleAlert) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            title(alert)
            Menu {
                Picker("Me prévenir", selection: Binding(get: { alert.daysBefore }, set: { model.store.set(alert.key, alert.delayed(model.store[alert.key], by: $0)) })) {
                    // Un autre délai, choisi sur le site, reste proposé.
                    ForEach(Set(TitleAlert.delays + [alert.daysBefore]).sorted(), id: \.self) { TitleAlert.delay($0).tag($0) }
                }
            } label: { MenuLabel(TitleAlert.delay(alert.daysBefore)) }
                .accessibilityLabel(Text("Me prévenir"))
                .accessibilityValue(TitleAlert.delay(alert.daysBefore))
        }
        .listRowBackground(Ink.card)
    }

    private func title(_ alert: TitleAlert) -> some View {
        Button { router.open(MediaItem(id: alert.titleId, type: alert.type, title: alert.name, posterPath: nil, backdropPath: nil, overview: "", rating: nil, year: nil)) } label: {
            HStack(spacing: 12) {
                Image(systemName: "bell.fill").foregroundStyle(Theme.accent).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: alert.name).font(.headline)
                    Text(verbatim: alert.out()).font(.subheadline).foregroundStyle(Ink.muted)
                    if let release = alert.release { Text(release == .home ? "Sortie à la maison" : "Sortie au cinéma").font(.caption).foregroundStyle(Ink.muted) }
                    if let wait = alert.wait() { Tag(text: wait) }
                    if alert.wholeShow { Text("Tous les nouveaux épisodes").font(.caption).foregroundStyle(Ink.muted) }
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(Ink.muted).accessibilityHidden(true)
            }
            .foregroundStyle(.white)
            .contentShape(.rect)
        }
        .buttonStyle(PressStyle())
    }
}

/// Alertes du compte posées en notifications de l'iPhone, même appli fermée, au délai choisi pour chacune.
enum AlertNotifications {
    /// Le système garde 64 notifications en attente au plus.
    private static let most = 60
    /// Heure de la notification.
    private static let hour = 10

    /// `asking` : une alerte vient d'être ajoutée, c'est le moment de demander l'autorisation.
    static func plan(_ alerts: [TitleAlert], asking: Bool) async {
        let center = UNUserNotificationCenter.current()
        if asking { _ = try? await center.requestAuthorization(options: [.alert, .sound]) }
        // Toutes les notifications en attente sont des alertes : on repart de la liste du compte.
        center.removeAllPendingNotificationRequests()
        let waiting = TitleAlert.announced(alerts).compactMap { alert -> (due: Date, request: UNNotificationRequest)? in
            guard let day = alert.airDate, let due = moment(day, before: alert.daysBefore) else { return nil }
            return (due, request(alert.id, alert.name, alert.out(now: due), .title(alert.type, alert.titleId), due))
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
    /// Message bref au-dessus des onglets ; même nom que sur la télé pour la bannière commune.
    func topNotice() -> some View {
        font(.subheadline.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 18).padding(.vertical, 12)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(Capsule().stroke(Ink.line))
            .padding(.horizontal, Ink.side).padding(.bottom, 8)
            .frame(maxHeight: .infinity, alignment: .bottom)
            .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    /// Alerte du jour : une carte en haut, toucher ouvre la fiche.
    func alertNotice(_ alert: DueAlert, close: @escaping () -> Void) -> some View { modifier(AlertNotice(alert: alert, close: close)) }

    /// Tient les notifications de l'iPhone à jour des alertes du compte.
    func plansAlerts() -> some View { modifier(AlertPlanner()) }
}

private struct AlertNotice: ViewModifier {
    let alert: DueAlert
    let close: () -> Void
    @Environment(Router.self) private var router

    func body(content: Content) -> some View {
        Button {
            close()
            guard let id = alert.tmdbId else { return }
            // La fiche s'ouvre derrière le lecteur : il continue en petit.
            if router.playing != nil || router.live != nil { router.minimized = true }
            router.open(MediaItem(id: id, type: alert.release == nil ? .tv : .movie, title: alert.title, posterPath: nil, backdropPath: nil, overview: "", rating: nil, year: nil))
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    content.font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                    if alert.tmdbId != nil { Text(alert.release == nil ? "Voir la série" : "Voir le film").font(.footnote).foregroundStyle(Ink.soft) }
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                if alert.tmdbId != nil { Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(.white) }
            }
            .padding(.horizontal, 18).padding(.vertical, 14)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(Ink.line))
            .contentShape(.rect)
        }
        .buttonStyle(PressStyle())
        .padding(.horizontal, Ink.side)
        .transition(.move(edge: .top).combined(with: .opacity))
    }
}

private struct AlertPlanner: ViewModifier {
    @Environment(AppModel.self) private var model
    @State private var known: Set<String>?

    func body(content: Content) -> some View {
        content
            .modifier(AlertBanner(active: true))
            .task(id: ReleaseAlerts.keys.map { model.store[$0] }) {
                let alerts = TitleAlert.all(model.store.values)
                let ids = Set(alerts.map(\.id))
                // Rien demandé à l'ouverture de l'appli : seulement quand une alerte s'ajoute.
                let added = known.map { !ids.subtracting($0).isEmpty } ?? false
                known = ids
                await AlertNotifications.plan(alerts, asking: added)
            }
    }
}
