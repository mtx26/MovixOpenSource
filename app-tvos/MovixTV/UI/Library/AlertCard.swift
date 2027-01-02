import SwiftUI

/// Une alerte : l'affiche et le jour, ce qui sort, quand, et le rappel choisi.
struct AlertCard: View {
    let alert: PendingAlert
    let item: MediaItem
    @Environment(\.cardState) private var state

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            PosterCard(item: item, mark: mark)
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: item.title).foregroundStyle(Theme.text)
                Group {
                    Text(verbatim: alert.awaited)
                    Text(verbatim: alert.outOn.capitalizedFirst).minimumScaleFactor(0.85)
                    // Pas de `Label` : sa marge couperait « Le jour même ».
                    HStack(spacing: 8) {
                        Image(systemName: "bell")
                        Text(PendingAlert.reminder(alert.daysBefore))
                    }
                }
                .foregroundStyle(Theme.textMuted)
            }
            .font(Theme.body(22, weight: .medium))
            .lineLimit(1)
            .frame(width: Theme.Layout.poster.width, alignment: .leading)
            .offset(y: state.focused ? 14 : 0)
        }
    }

    private var mark: TopMark? {
        alert.daysUntil().map { days in
            switch days {
            case ..<0: TopMark(text: Text("Déjà sorti"))
            case 0: TopMark(text: Text("Aujourd'hui"), background: Theme.accent)
            case 1: TopMark(text: Text("Demain"), background: Theme.text, color: Theme.background)
            default: TopMark(text: Text("Dans \(days) jours"))
            }
        }
    }
}

extension PendingAlert {
    /// « S3 É1 », « Tous les nouveaux épisodes » ou « Sortie au cinéma ».
    var awaited: String {
        if let release {
            return release == .cinema ? String(localized: "Sortie au cinéma", bundle: L10n.bundle) : String(localized: "Sortie à la maison", bundle: L10n.bundle)
        }
        guard !wholeShow, let season, let episode else { return String(localized: "Tous les nouveaux épisodes", bundle: L10n.bundle) }
        return String(localized: "S\(season) É\(episode)", bundle: L10n.bundle)
    }

    /// « sort le lun. 11 janv. » : tient sous une affiche.
    var outOn: String {
        guard let day = airDate.flatMap(ReleaseCalendar.date) else { return String(localized: "Date à venir", bundle: L10n.bundle) }
        let name = day.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).locale(L10n.locale))
        return String(localized: "sort le \(name)", bundle: L10n.bundle)
    }

    static func reminder(_ days: Int) -> LocalizedStringKey {
        switch days {
        case 0: "Le jour même"
        case 1: "1 jour avant"
        default: "\(days) jours avant"
        }
    }
}

extension View {
    /// Menu d'une alerte : sa fiche, son rappel, sa suppression.
    func alertMenu(_ asked: Binding<PendingAlert?>, title: String) -> some View { modifier(AlertMenu(asked: asked, title: title)) }
}

private struct AlertMenu: ViewModifier {
    @Binding var asked: PendingAlert?
    let title: String
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router

    func body(content: Content) -> some View {
        content.dialog("\(title)", message: "\(asked.map { $0.awaited + " · " + $0.outOn } ?? "")",
                       isPresented: Binding { asked != nil } set: { if !$0 { asked = nil } }, stacked: true, actions: actions)
    }

    private var actions: [DialogAction] {
        guard let alert = asked else { return [] }
        func edit(_ days: Int?) -> () -> Void {
            let key = ReleaseAlerts.key(of: alert.id)
            return { model.store.set(key, ReleaseAlerts.edit(model.store[key], alert.id, daysBefore: days)) }
        }
        return [DialogAction(label: "Voir la fiche", icon: "info.circle") { router.open(alert.item) }]
            + [0, 1, 7].map { DialogAction(label: PendingAlert.reminder($0), icon: $0 == alert.daysBefore ? "checkmark" : "bell", action: edit($0)) }
            + [DialogAction(label: "Supprimer l'alerte", icon: "trash", action: edit(nil))]
    }
}
