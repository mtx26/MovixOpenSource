import SwiftUI

/// Quand proposer l'épisode suivant, et quand le lancer : le même réglage que sur le site.
struct NextContentSettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let next = NextContent(model.store.values[NextContent.key])
        SettingsBlock(title: "Proposer l'épisode suivant", detail: "Sans générique connu, la télé utilise le temps choisi.") {
            SettingsChoiceRow {
                pill(Text("Au générique"), next.onCredits) { save(["trigger": "segment"]) }
                pill(Text("Avant la fin"), !next.onCredits) { save(["trigger": "threshold"]) }
            }
            SettingsChoiceRow(label: "Avant la fin") {
                ForEach(Self.choices([25, 30, 60, 120, 300], current: next.byPercentage ? nil : next.timeBeforeEnd), id: \.self) { seconds in
                    pill(Self.span(seconds), !next.byPercentage && next.timeBeforeEnd == seconds) {
                        save(["thresholdMode": "timeBeforeEnd", "timeBeforeEnd": seconds])
                    }
                }
                if next.byPercentage { pill(Text(verbatim: "\(next.percentage) %"), true) {} }
            }
            SettingsChoiceRow(label: "Lancer après") {
                ForEach(Self.choices([0, 5, 10, 15, 20, 30], current: next.autoplaySeconds), id: \.self) { seconds in
                    pill(seconds == 0 ? Text("Jamais") : Self.span(seconds), next.autoplaySeconds == seconds) { save(["autoplaySeconds": seconds]) }
                }
            }
        }
    }

    private func pill(_ label: Text, _ selected: Bool, action: @escaping () -> Void) -> some View {
        SettingsChoice(label: label, selected: selected, action: action)
    }

    private func save(_ changes: [String: Any]) {
        model.store.set(NextContent.key, NextContent.changing(model.store.values[NextContent.key], changes))
    }

    /// Valeur réglée sur le site et absente de la liste : ajoutée au bout.
    private static func choices(_ list: [Int], current: Int?) -> [Int] {
        guard let current, !list.contains(current) else { return list }
        return list + [current]
    }

    /// « 25 s », « 2 min ».
    private static func span(_ seconds: Int) -> Text {
        Text(verbatim: seconds % 60 == 0 ? "\(seconds / 60) min" : "\(seconds) s")
    }
}
