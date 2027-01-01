import SwiftUI

/// Calendrier des trente prochains jours : épisodes des séries suivies, cinéma, plateformes, nouvelles séries.
struct CalendarScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @State private var scope = CalendarScope.all
    @State private var feed = CalendarFeed()
    @FocusState private var tab: CalendarScope?

    var body: some View {
        let days = feed.days(scope)
        ZStack {
            Theme.background.ignoresSafeArea()
            ScrollView(.vertical) {
                LazyVStack(alignment: .leading, spacing: 28) {
                    ScreenTitle(text: Text("Calendrier"))
                    HStack(spacing: Theme.Layout.choiceSpacing) {
                        ForEach(CalendarScope.allCases, id: \.self) { value in
                            Button { scope = value } label: { Text(value.label) }.buttonStyle(PillButtonStyle(selected: value == scope, compact: true))
                                .focused($tab, equals: value)
                        }
                    }
                    .focusSection()
                    .padding(.bottom, 16)
                    if feed.partial {
                        Text("Certaines sorties n'ont pas pu être chargées.").font(Theme.body(26)).foregroundStyle(Theme.textMuted)
                    }
                    if days.isEmpty {
                        switch feed.state {
                        case .loading: Waiting()
                        case .failed:
                            LoadFailure("Calendrier injoignable") { Task { await feed.load(model) } }
                        case .done:
                            Text(feed.lists.allSatisfy(\.isEmpty) ? "Rien de prévu dans les trente prochains jours." : "Rien à afficher avec ces filtres.")
                                .font(Theme.body(30))
                                .foregroundStyle(Theme.textMuted)
                        }
                    }
                    ForEach(days, id: \.day) { day, events in
                        VStack(alignment: .leading, spacing: 16) {
                            (day == feed.window.from ? Text("Aujourd'hui") : Text(verbatim: ReleaseCalendar.label(day, locale: model.language.locale)))
                                .font(Theme.body(30, weight: .semibold))
                                .foregroundStyle(day == feed.window.from ? Theme.accent : Theme.text)
                            ScrollView(.horizontal) {
                                LazyHStack(alignment: .top, spacing: Theme.Layout.rowSpacing) {
                                    ForEach(events) { event in
                                        Button { router.open(event.item) } label: { CalendarCard(event: event) }
                                            .buttonStyle(CardButtonStyle())
                                            .titleMenu(event.item)
                                    }
                                }
                                .padding(.vertical, 20)
                            }
                            .scrollClipDisabled()
                        }
                        .focusSection()
                    }
                }
                .padding(.leading, Theme.Layout.pageLeading)
                .padding(.vertical, 72)
            }
            .scrollClipDisabled()
        }
        .ignoresSafeArea()
        .toolbar(.hidden, for: .navigationBar)
        .opensOnTab(scope, $tab, failed: feed.state == .failed, loaded: feed.state == .done)
        .task(id: model.catalogRevision) { await feed.load(model) }
    }
}

private struct CalendarCard: View {
    let event: CalendarEvent
    @Environment(AppModel.self) private var model
    @Environment(\.cardState) private var state

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            PosterCard(item: event.item)
                .overlay(alignment: .topTrailing) {
                    if event.mine {
                        Image(systemName: "bookmark.fill").foregroundStyle(Theme.accent).padding(10)
                            .accessibilityLabel(Text("Mes titres"))
                    }
                }
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: event.item.title).foregroundStyle(Theme.text)
                event.detail.foregroundStyle(Theme.textMuted)
            }
            .font(Theme.body(22, weight: .medium))
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .frame(width: Theme.Layout.poster.width, alignment: .leading)
            .offset(y: state.focused ? 14 : 0)
        }
    }
}

extension View {
    /// Message bref, en haut et au milieu de l'écran.
    func topNotice() -> some View {
        font(Theme.body(28, weight: .semibold))
            .foregroundStyle(Theme.text)
            .padding(.horizontal, 36)
            .frame(height: 80)
            .background(Capsule().fill(Theme.surface))
            .padding(.top, 48)
            .transition(.move(edge: .top).combined(with: .opacity))
    }
}

/// Alertes du jour, montrées quelques secondes en haut de l'écran.
struct AlertBanner: ViewModifier {
    @Environment(AppModel.self) private var model
    let active: Bool
    @State private var shown: [EpisodeAlert] = []
    /// Changement de jour, pour une télé laissée allumée.
    @State private var day = 0

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .top) {
                if active, let first = shown.first {
                    Label {
                        let out = ReleaseCalendar.outOn(first.airDate)
                        switch shown.count {
                        case 1: Text("\(first.showName) S\(first.season) É\(first.episode) \(out)")
                        case 2: Text("\(first.showName) S\(first.season) É\(first.episode) \(out), et une autre sortie")
                        default: Text("\(first.showName) S\(first.season) É\(first.episode) \(out), et \(shown.count - 1) autres sorties")
                        }
                    } icon: { Image(systemName: "bell.fill").foregroundStyle(Theme.accent) }
                    .topNotice()
                }
            }
            // Relu quand la synchro apporte les alertes posées sur le site.
            .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: DispatchQueue.main)) { _ in day += 1 }
            .task(id: "\(active)|\(day)|\(model.store[Library.alertsKey] ?? "")") {
                guard active, shown.isEmpty else { return }
                let (due, changes) = Library.dueAlerts(model.store.values)
                model.store.setAll(changes)
                guard !due.isEmpty else { return }
                Task {
                    withAnimation { shown = due }
                    try? await Task.sleep(for: .seconds(8))
                    withAnimation { shown = [] }
                }
            }
    }
}
