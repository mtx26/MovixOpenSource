import SwiftUI

/// « Ordre des sources » du site : ranger les fournisseurs, et éteindre ceux qui ne doivent pas se lancer tout seuls.
struct SourceOrderForm: View {
    @Environment(AppModel.self) private var model
    @State private var choices = ProfileChoices()

    var body: some View {
        List {
            if let values = choices.values {
                let order = FollowedSettings.SourceOrder(values[FollowedSettings.sourcesKey])
                SwiftUI.Section {
                    ForEach(order.providers, id: \.self) { provider in
                        let at = order.providers.firstIndex(of: provider)!
                        Toggle(isOn: Binding(get: { !order.off.contains(provider) }, set: { on in change(order) { $0.turn(provider, on: on) } })) {
                            Label { Text(verbatim: provider.label) } icon: { Image(systemName: "line.3.horizontal").foregroundStyle(Ink.muted) }
                        }
                        .accessibilityAction(named: Text("Monter")) { if at > 0 { change(order) { $0.move(from: [at], to: at - 1) } } }
                        .accessibilityAction(named: Text("Descendre")) { if at < order.providers.count - 1 { change(order) { $0.move(from: [at], to: at + 2) } } }
                    }
                    .onMove { from, to in change(order) { $0.move(from: from, to: to) } }
                } footer: {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Maintiens une ligne pour la déplacer. Ta version préférée et la qualité passent avant : cet ordre départage. Une source éteinte ne se lance pas toute seule.")
                        ChoicesFooter(choices: choices)
                    }
                }
                Button("Réinitialiser") { change(order) { $0 = .init(nil) } }
            } else {
                ChoicesWaiting(choices: choices) { await choices.load(model) }
            }
        }
        .disabled(choices.busy)
        .task(id: model.accounts.account?.profileId) { await choices.load(model) }
    }

    private func change(_ order: FollowedSettings.SourceOrder, _ edit: (inout FollowedSettings.SourceOrder) -> Void) {
        var next = order
        edit(&next)
        guard next != order else { return }
        guard let text = next.written(over: choices.values?[FollowedSettings.sourcesKey]) else {
            return choices.problem = "Ce réglage vient d'une version plus récente de Movix. Mets l'appli à jour pour le changer."
        }
        Task { await choices.save([FollowedSettings.sourcesKey: text], model) }
    }
}
