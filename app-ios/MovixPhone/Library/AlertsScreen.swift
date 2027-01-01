import SwiftUI
import UserNotifications

/// Épisodes attendus : la même liste que « Mes alertes » du site.
struct AlertsScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @Environment(\.openURL) private var openURL
    @State private var refused = false

    var body: some View {
        let alerts = Library.alerts(model.store.values)
        List {
            if refused {
                Button { if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) } } label: {
                    Label("Les notifications sont coupées. Touche ici pour les activer dans les réglages de l'iPhone.", systemImage: "bell.slash").font(.subheadline)
                }
                .listRowBackground(Ink.card)
            }
            ForEach(alerts) { alert in
                Button { router.open(MediaItem(id: alert.showId, type: .tv, title: alert.showName, posterPath: nil, backdropPath: nil, overview: "", rating: nil, year: nil)) } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "bell.fill").foregroundStyle(Theme.accent).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(verbatim: alert.showName).font(.headline)
                            Text("S\(alert.season) É\(alert.episode) \(ReleaseCalendar.outOn(alert.airDate))").font(.subheadline).foregroundStyle(Ink.muted)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(Ink.muted).accessibilityHidden(true)
                    }
                    .foregroundStyle(.white)
                    .contentShape(.rect)
                }
                .listRowBackground(Ink.card)
                .swipeActions { Button("Supprimer", role: .destructive) { model.store.setAll(Library.removeAlert(model.store.values, alert.id)) } }
            }
        }
        .scrollContentBackground(.hidden)
        .contentMargins(.bottom, Ink.tabBar, for: .scrollContent)
        .background(Ink.background)
        .overlay {
            if alerts.isEmpty {
                StateView(icon: "bell", title: "Aucune alerte", detail: "Appui long sur un épisode à venir, puis « Me prévenir de la sortie » : l'iPhone t'avertit la veille de sa sortie.")
            }
        }
        .navigationTitle(Text("Mes alertes"))
        .task { refused = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .denied && !alerts.isEmpty }
    }
}

/// Alertes du compte posées en notifications de l'iPhone : la veille, comme sur le site, et même appli fermée.
enum AlertNotifications {
    private static let prefix = "episode-"
    /// Le système garde 64 notifications en attente au plus.
    private static let most = 60
    /// Heure de la notification.
    private static let hour = 10

    /// `asking` : une alerte vient d'être ajoutée, c'est le moment de demander l'autorisation.
    static func plan(_ alerts: [EpisodeAlert], asking: Bool) async {
        let center = UNUserNotificationCenter.current()
        if asking { _ = try? await center.requestAuthorization(options: [.alert, .sound]) }
        let old = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(prefix) }
        center.removePendingNotificationRequests(withIdentifiers: old)
        for alert in alerts.prefix(most) {
            guard let due = moment(alert.airDate) else { continue }
            let content = UNMutableNotificationContent()
            content.title = alert.showName
            content.body = String(localized: "S\(alert.season) É\(alert.episode) \(ReleaseCalendar.outOn(alert.airDate, now: due))", bundle: L10n.bundle)
            content.sound = .default
            content.userInfo = ["link": DeepLink.title(.tv, alert.showId).url.absoluteString]
            let parts = Calendar.current.dateComponents([.year, .month, .day, .hour], from: due)
            try? await center.add(UNNotificationRequest(identifier: prefix + alert.id, content: content, trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)))
        }
    }

    /// La veille, sinon le jour même ; `nil` : trop tard.
    static func moment(_ day: String, now: Date = .now, calendar: Calendar = .current) -> Date? {
        let numbers = day.split(separator: "-").compactMap { Int($0) }
        guard numbers.count == 3,
              let out = calendar.date(from: DateComponents(year: numbers[0], month: numbers[1], day: numbers[2], hour: hour)) else { return nil }
        return [calendar.date(byAdding: .day, value: -1, to: out), out].compactMap(\.self).first { $0 > now }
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
            .task(id: model.store[Library.alertsKey]) {
                let alerts = Library.alerts(model.store.values), ids = Set(alerts.map(\.id))
                // Rien demandé à l'ouverture de l'appli : seulement quand une alerte s'ajoute.
                let added = known.map { !ids.subtracting($0).isEmpty } ?? false
                known = ids
                await AlertNotifications.plan(alerts, asking: added)
            }
    }
}
