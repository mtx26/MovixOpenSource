import SwiftUI

/// Alertes du jour, montrées quelques secondes en haut de l'écran.
struct AlertBanner: ViewModifier {
    @Environment(AppModel.self) private var model
    let active: Bool
    @State private var shown: [EpisodeAlert] = []
    /// Changement de jour, pour un appareil laissé allumé.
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
