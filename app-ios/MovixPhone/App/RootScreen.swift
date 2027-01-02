import SwiftUI

/// Écran racine : une pile de pages par onglet, sous la barre flottante.
struct RootScreen: View {
    @Environment(AppModel.self) private var model
    @State private var router = Router()
    /// Onglets déjà ouverts : les autres ne chargent rien.
    @State private var opened: Set<AppTab> = [.home]
    @State private var started = false
    @State private var keyboard = false

    var body: some View {
        @Bindable var router = router
        ZStack(alignment: .bottom) {
            Ink.background.ignoresSafeArea()
            ForEach(AppTab.allCases.filter { opened.contains($0) || $0 == router.tab }, id: \.self) { tab in
                let shown = tab == router.tab
                NavigationStack(path: router.binding(tab)) {
                    page(tab).navigationDestination(for: Route.self) { destination($0) }
                }
                .opacity(shown ? 1 : 0)
                .allowsHitTesting(shown)
                .accessibilityHidden(!shown)
            }
            if !keyboard { TabBar() }
        }
        .ignoresSafeArea(.keyboard, edges: keyboard ? [] : .bottom)
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in keyboard = true }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in keyboard = false }
        .onChange(of: router.tab) { opened.insert(router.tab) }
        .sheet(item: $router.overlay) { overlay in
            Group {
                switch overlay {
                case .link: LinkScreen()
                case .profiles: ProfilePickerScreen()
                case .lists(let item): ListPickerScreen(item: item).presentationDetents([.medium, .large])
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
            Button("Regarder quand même") { if let upcoming = router.upcoming { router.play(upcoming.target) } }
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

/// Barre flottante : quatre onglets dans une capsule, la recherche à part, sous le pouce.
private struct TabBar: View {
    @Environment(Router.self) private var router
    @Namespace private var place

    var body: some View {
        HStack(spacing: 12) {
            HStack(spacing: 0) {
                ForEach(AppTab.allCases.filter { $0 != .search }, id: \.self) { tab in
                    button(tab) {
                        VStack(spacing: 3) {
                            Image(systemName: tab.icon).font(.system(size: 19, weight: .medium)).frame(height: 23)
                            Text(tab.title).font(.system(size: 10, weight: .semibold)).lineLimit(1)
                        }
                        .frame(maxWidth: .infinity, minHeight: 54)
                        .background { if router.tab == tab { Capsule().fill(Theme.accent).matchedGeometryEffect(id: "on", in: place) } }
                    }
                }
            }
            .padding(4)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(Capsule().stroke(Ink.line))
            button(.search) {
                Image(systemName: AppTab.search.icon)
                    .font(.system(size: 21, weight: .medium))
                    .frame(width: 62, height: 62)
                    .background(router.tab == .search ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(.ultraThinMaterial), in: Circle())
                    .overlay(Circle().stroke(Ink.line))
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 20)
        .padding(.bottom, 2)
        // Le contenu s'efface sous la barre au lieu d'y être coupé net.
        .background(alignment: .bottom) {
            LinearGradient(colors: [.clear, .black.opacity(0.9)], startPoint: .top, endPoint: .bottom)
                .frame(height: 130)
                .ignoresSafeArea()
                .allowsHitTesting(false)
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.85), value: router.tab)
    }

    private func button<Label: View>(_ tab: AppTab, @ViewBuilder label: () -> Label) -> some View {
        Button { router.select(tab) } label: { label().contentShape(.rect) }
            .buttonStyle(PressStyle())
            .accessibilityLabel(Text(tab.title))
            .accessibilityAddTraits(router.tab == tab ? [.isSelected, .isButton] : .isButton)
            .accessibilityIdentifier("tab-\(tab.rawValue)")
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
    func newAddressPrompt() -> some View { modifier(NewAddressPrompt()) }
}
