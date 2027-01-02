import SwiftUI

/// Écran racine : la barre d'onglets d'Apple, une pile de pages par onglet.
struct RootScreen: View {
    @Environment(AppModel.self) private var model
    @State private var router = Router()
    @State private var started = false

    var body: some View {
        @Bindable var router = router
        tabs
        .sheet(item: $router.overlay, onDismiss: {
            router.afterOverlay?()
            router.afterOverlay = nil
        }) { overlay in
            Group {
                switch overlay {
                case .link: LinkScreen()
                case .profiles: ProfilePickerScreen()
                case .lists(let item): ListPickerScreen(item: item).presentationDetents([.medium, .large])
                case .party(let target): NewPartySheet(target: target)
                }
            }
            .environment(model)
            .environment(router)
            .environment(\.locale, model.language.locale)
            .preferredColorScheme(.dark)
        }
        .overlay { if let target = router.playing { PlayerScreen(target: target).id(router.launches).transition(.move(edge: .bottom)) } }
        .overlay { if let live = router.live { LivePlayerScreen(target: live).id(live).transition(.move(edge: .bottom)) } }
        .animation(.spring(response: 0.35, dampingFraction: 0.9), value: router.playing == nil)
        .animation(.spring(response: 0.35, dampingFraction: 0.9), value: router.live == nil)
        .alert(router.upcoming?.target.request.isTv == false ? "Film à venir" : "Épisode à venir", isPresented: $router.askingUpcoming) {
            Button("Annuler", role: .cancel) {}
            Button("Regarder quand même") { if let upcoming = router.upcoming { router.play(upcoming.target, party: upcoming.party) } }
        } message: {
            Text("\(router.upcoming?.day ?? ""). Les lecteurs peuvent être indisponibles. Tu peux quand même essayer de lancer la lecture.")
        }
        .newAddressPrompt()
        .plansAlerts()
        .environment(router)
        .sensoryFeedback(.selection, trigger: router.tab)
        .task { await start() }
        // Aussi juste après la connexion : les avatars se lisent à l'adresse du site.
        .task(id: model.accounts.account?.token) { await model.accounts.refreshSiteHost() }
        .onChange(of: model.accounts.account == nil) { _, gone in if gone { DebridItem.forgetAll() } }
        .onChange(of: model.accounts.ageLimit) {
            model.accountChanged()
            if model.accounts.ageLimit != 0 { router.leaveClosedPages() }
        }
        .onChange(of: model.accounts.currentProfileGone) {
            if model.accounts.currentProfileGone, router.playing == nil { router.overlay = .profiles }
        }
        .onOpenURL { url in
            guard let link = DeepLink(url: url) else { return }
            router.restart()
            switch link {
            case .title(let type, let id):
                router.open(MediaItem(id: id, type: type, title: "", posterPath: nil, backdropPath: nil, overview: "", rating: nil, year: nil))
            case .play(let request): router.launch(PlayTarget(request: request, title: ""), model: model)
            }
        }
    }

    /// Retoucher l'onglet ouvert passe aussi par ici : `select` ramène à sa première page.
    private var selected: Binding<AppTab> { Binding(get: { router.tab }, set: { router.select($0) }) }

    @ViewBuilder
    private var tabs: some View {
        if #available(iOS 18, *) {
            TabView(selection: selected) {
                ForEach(AppTab.allCases, id: \.self) { tab in
                    // La recherche a son propre bouton, à part, sur iOS 26.
                    Tab(tab.title, systemImage: tab.icon, value: tab, role: tab == .search ? .search : nil) { stack(tab) }
                }
            }
            .tint(Theme.accent)
            .shrinkingTabBar()
        } else {
            TabView(selection: selected) {
                ForEach(AppTab.allCases, id: \.self) { tab in
                    stack(tab).tabItem { Label(tab.title, systemImage: tab.icon) }.tag(tab)
                }
            }
            .tint(Theme.accent)
        }
    }

    private func stack(_ tab: AppTab) -> some View {
        NavigationStack(path: router.binding(tab)) {
            page(tab).navigationDestination(for: Route.self) { destination($0) }
        }
        // Le rouge est pour l'onglet choisi : dans les pages, les boutons des barres restent blancs.
        .tint(.white)
    }

    @ViewBuilder
    private func page(_ tab: AppTab) -> some View {
        switch tab {
        case .home: HomeScreen()
        case .explore: ExploreScreen()
        case .library: LibraryScreen()
        case .profile: ProfileScreen()
        case .search: SearchScreen()
        }
    }

    @ViewBuilder
    private func destination(_ route: Route) -> some View {
        switch route {
        case .details(let item): DetailsScreen(item: item)
        case .person(let person): PersonScreen(person: person)
        case .collection(let spec): CollectionScreen(spec: spec)
        case .browse(let page): BrowseScreen(page: page)
        case .explore(let page): ExploreDestination(page: page)
        case .provider(let provider): ProviderScreen(provider: provider)
        case .settings(let page): if let page { SettingsDestination(page: page) } else { SettingsScreen() }
        case .parties: PartiesScreen()
        case .live: LiveScreen()
        case .alerts: AlertsScreen()
        case .notices: NoticesScreen()
        case .downloads: DownloadsScreen()
        case .download(let target): DownloadScreen(target: target)
        case .tool(let page): ToolDestination(page: page)
        }
    }

    private func start() async {
        guard !started else { return }
        started = true
        model.sync.onForeground()
        if model.accounts.account != nil, model.profilePrompt, model.accounts.profiles.count > 1, router.playing == nil { router.overlay = .profiles }
    }
}

/// Movix a changé d'adresse pour un domaine inconnu : rien n'y part sans l'accord de la personne.
private struct NewAddressPrompt: ViewModifier {
    @Environment(AppModel.self) private var model
    @State private var parentalRequest: ParentalRequest?
    @State private var domain = ""
    @State private var asking = false

    func body(content: Content) -> some View {
        content
            .onChange(of: model.proposedDomain, initial: true) { _, proposed in
                if let proposed { domain = proposed }
                asking = proposed != nil
            }
            .alert("Nouvelle adresse de Movix ?", isPresented: $asking) {
                Button("Plus tard", role: .cancel) { model.refuseDomain() }
                Button("Utiliser \(domain)") { accept(domain) }
            } message: {
                Text("Une liste publique annonce \(domain), que l'appli ne connaît pas. Accepte seulement si c'est bien l'adresse du site que tu utilises : ton compte et ta clé VIP y seront envoyés.")
            }
            .parentalGate($parentalRequest)
    }

    private func accept(_ domain: String) {
        model.refuseDomain()
        let trust = { _ = Task { await model.acceptDomain(domain) } }
        if model.accounts.parental.locks(limit: model.accounts.ageLimit) {
            parentalRequest = ParentalRequest(kind: .verify, trustingCopy: true) { _ in trust() }
        } else {
            trust()
        }
    }
}

private extension View {
    /// Sur iOS 26, la barre se réduit quand on descend dans la page.
    @ViewBuilder
    func shrinkingTabBar() -> some View {
        if #available(iOS 26, *) { tabBarMinimizeBehavior(.onScrollDown) } else { self }
    }

    func newAddressPrompt() -> some View { modifier(NewAddressPrompt()) }
}
