import SwiftUI

/// Filtres du calendrier, ceux du site ; ils restent sur l'appareil. Seul ce qui est décoché est gardé :
/// une source ajoutée plus tard est donc montrée.
nonisolated struct CalendarFilter: RawRepresentable, Equatable {
    var hidden: Set<String>

    init(rawValue: String) { hidden = Set(rawValue.split(separator: ",").map(String.init)) }

    var rawValue: String { hidden.sorted().joined(separator: ",") }

    func keeps(_ source: CalendarSource, _ category: CalendarCategory) -> Bool {
        !hidden.contains(source.rawValue) && !hidden.contains(category.rawValue)
    }

    mutating func toggle(_ name: String) {
        if hidden.remove(name) == nil { hidden.insert(name) }
    }
}

extension CalendarSource {
    var label: LocalizedStringKey {
        switch self {
        case .newReleases: "Sorties du moment"
        case .airingEpisodes: "Séries en diffusion"
        case .animeReleases: "Sorties d'animés"
        case .watchlistEpisodes: "Épisodes de « À voir »"
        case .watchlistMovies: "Films de « À voir »"
        case .alerts: "Mes alertes"
        case .continueWatching: "Séries en cours"
        case .custom: "Mes entrées"
        }
    }
}

struct CalendarFilterSheet: View {
    @Binding var filter: CalendarFilter
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Group {
                    SwiftUI.Section("Ce qui remplit le calendrier") {
                        ForEach(CalendarSource.allCases, id: \.self) { row($0.rawValue, Text($0.label)) }
                    }
                    SwiftUI.Section("Catégories") {
                        ForEach(CalendarCategory.allCases, id: \.self) { row($0.rawValue, Text($0.label)) }
                    }
                }
                .listRowBackground(Color(hex: 0x2C2C2E))
            }
            .scrollContentBackground(.hidden)
            .navigationTitle("Filtres")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }.accessibilityLabel(Text("Fermer"))
                }
            }
            .safeAreaInset(edge: .bottom) {
                FilterButtons(count: filter.hidden.count, see: Text("Voir"), clear: { filter.hidden = [] }, done: { dismiss() })
            }
        }
        .foregroundStyle(.white)
        .presentationBackground(Ink.card)
        .sensoryFeedback(.selection, trigger: filter)
    }

    private func row(_ name: String, _ title: Text) -> some View {
        PickRow(title: title, chosen: !filter.hidden.contains(name)) { filter.toggle(name) }
    }
}

/// Bas d'une feuille de filtres : tout enlever, ou voir le résultat.
struct FilterButtons: View {
    let count: Int
    let see: Text
    let clear: () -> Void
    let done: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Button { withAnimation { clear() } } label: { Text("Effacer (\(count))") }
                .buttonStyle(WideButtonStyle(primary: false)).disabled(count == 0)
            Button(action: done) { see }.buttonStyle(WideButtonStyle())
        }
        .padding(16)
        .background(Ink.card)
    }
}
