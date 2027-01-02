import SwiftUI

/// Alertes du jour, montrées quelques secondes en haut de l'écran.
struct AlertBanner: ViewModifier {
    @Environment(AppModel.self) private var model
    let active: Bool
    @State private var shown: [DueAlert] = []
    /// Changement de jour, pour un appareil laissé allumé.
    @State private var day = 0

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .top) {
                if active, let first = shown.first {
                    Label {
                        switch shown.count {
                        case 1: text(first)
                        case 2: text(first) + Text(", et une autre sortie")
                        default: text(first) + Text(", et \(shown.count - 1) autres sorties")
                        }
                    } icon: { Image(systemName: "bell.fill").foregroundStyle(Theme.accent) }
                    .alertNotice(first) { withAnimation { shown = [] } }
                }
            }
            // Relu quand la synchro apporte les alertes posées sur le site.
            .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: DispatchQueue.main)) { _ in day += 1 }
            .task(id: "\(active)|\(day)|\(ReleaseAlerts.keys.map { model.store[$0] ?? "" })") {
                guard active, shown.isEmpty else { return }
                // Dans sa propre tâche : une date changée relance celle-ci.
                let fresh = await Task { await model.refreshAlertDates() }.value
                let (due, changes) = Library.dueAlerts(model.store.values, fresh: fresh)
                model.store.setAll(changes)
                guard !due.isEmpty else { return }
                Task {
                    withAnimation { shown = due }
                    try? await Task.sleep(for: .seconds(8))
                    withAnimation { shown = [] }
                }
            }
    }

    private func text(_ alert: DueAlert) -> Text {
        let out = ReleaseCalendar.outOn(alert.airDate)
        return switch alert.release {
        case .home: Text("\(alert.title) \(out) à la maison")
        case .cinema: Text("\(alert.title) \(out) au cinéma")
        case nil: Text("\(alert.title) S\(alert.season ?? 1) É\(alert.episode ?? 1) \(out)")
        }
    }
}
