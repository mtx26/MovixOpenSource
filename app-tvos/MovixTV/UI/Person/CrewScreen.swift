import SwiftUI

/// « Distribution et équipe » : tout le monde, acteurs d'un côté, équipe de l'autre.
struct CrewScreen: View {
    let item: MediaItem
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @State private var details: Details?
    @State private var failed = false
    @State private var crew = false
    @FocusState private var tab: Bool?

    private var people: [CastMember] { (crew ? details?.crew : details?.actors) ?? [] }

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: Theme.Layout.titleGap) {
                    ScreenTitle(text: Text("Distribution et équipe"))
                    if let details {
                        HStack(spacing: Theme.Layout.choiceSpacing) {
                            if !details.actors.isEmpty { pill(Text("Distribution"), false) }
                            if !details.crew.isEmpty { pill(Text("Équipe"), true) }
                        }
                        .focusSection()
                        LazyVGrid(columns: Array(repeating: GridItem(.fixed(CastCard.photo + 32), spacing: 20, alignment: .top), count: 6), alignment: .leading, spacing: Theme.Layout.gridSpacing) {
                            ForEach(people, id: \.id) { person in
                                Button { router.open(person) } label: { CastCard(person: person) }.buttonStyle(CardButtonStyle())
                            }
                        }
                        .padding(.top, Theme.Layout.tabsGap - Theme.Layout.titleGap)
                        .focusSection()
                    } else if failed {
                        LoadFailure("Catalogue injoignable") { Task { await load() } }
                    } else {
                        Waiting()
                    }
                }
                .padding(.leading, Theme.Layout.pageLeading)
                .padding(.trailing, Theme.Layout.pageTrailing)
                .padding(.vertical, 72)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollClipDisabled()
        }
        .ignoresSafeArea()
        .toolbar(.hidden, for: .navigationBar)
        .opensOnTab(crew, $tab, failed: failed, loaded: details != nil)
        .task { await load() }
    }

    private func pill(_ label: Text, _ value: Bool) -> some View {
        Button { crew = value } label: { label }
            .buttonStyle(PillButtonStyle(selected: value == crew, compact: true))
            .focused($tab, equals: value)
    }

    private func load() async {
        guard details == nil else { return }
        failed = false
        do {
            let found = try await model.catalog.details(type: item.type, id: item.id)
            crew = found.actors.isEmpty
            details = found
        } catch { failed = !Task.isCancelled }
    }
}
