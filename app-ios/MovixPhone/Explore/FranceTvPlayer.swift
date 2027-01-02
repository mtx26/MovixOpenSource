import AVFoundation
import Observation
import SwiftUI
import WebKit

/// Réponse du serveur pour une vidéo. L'appli ne lit que celles sans protection ; les clés ne sont pas utilisées.
nonisolated struct FranceTvStream: Decodable, Sendable {
    /// Adresse lisible par le lecteur de l'iPhone ; `nil` : la page du site prend le relais.
    let playable: URL?

    private enum Keys: String, CodingKey {
        case manifest = "manifest_url", proxied = "proxied_manifest_url", type = "manifest_type", keys, pssh, errors = "key_errors", encrypted = "is_hls_aes"
    }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: Keys.self)
        func filled(_ key: Keys) -> Bool { (try? values.nestedUnkeyedContainer(forKey: key))?.isAtEnd == false }
        let protected = filled(.keys) || filled(.pssh) || filled(.errors) || (try? values.decode(Bool.self, forKey: .encrypted)) == true
        guard (try? values.decode(String.self, forKey: .type)) == "hls", !protected else { playable = nil; return }
        // Le relais est souvent donné sans son domaine, que l'appli ne connaît pas : l'adresse d'origine sert alors.
        playable = [Keys.proxied, .manifest].lazy
            .compactMap { try? values.decode(String.self, forKey: $0) }
            .compactMap(URL.init(string:))
            .first { $0.scheme == "https" && $0.host() != nil }
    }
}

/// Vidéo à ouvrir depuis la fiche d'un programme.
struct FranceTvVideo: Identifiable {
    let title: String
    let token: String
    var id: String { token }
}

/// Commandes d'une vidéo hors catalogue : ni sources, ni reprise.
@Observable
final class ClipDeck: VideoDeck {
    var position = 0.0
    var duration = 0.0
    var scrub: Double?

    override var canHide: Bool { super.canHide && scrub == nil }

    func read() {
        position = player.currentTime().seconds
        let length = player.currentItem?.duration.seconds ?? 0
        duration = length.isFinite ? length : 0
    }

    func jump(_ seconds: Double) { seek(to: player.currentTime().seconds + seconds) }

    func seek(to seconds: Double) {
        guard seconds.isFinite, duration > 0 else { return }
        position = min(max(0, seconds), max(0, duration - 1))
        player.seek(to: CMTime(seconds: position, preferredTimescale: 600))
        touch()
    }
}

/// Lecture d'une vidéo de France TV : notre lecteur, sinon la page du site, toujours dans l'appli.
struct FranceTvPlayerScreen: View {
    let video: FranceTvVideo

    private enum Phase { case loading, playing, site, failed }

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var phase = Phase.loading
    @State private var deck = ClipDeck(AVPlayer())
    @State private var attempt = 0
    @State private var pull: CGFloat = 0

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            switch phase {
            case .loading: ProgressView().accessibilityLabel(Text("Ouverture de la vidéo…"))
            case .playing: player
            case .site: site
            case .failed: StateView(icon: "wifi.slash", title: "France TV ne répond pas", action: "Réessayer") { attempt += 1 }
            }
        }
        .overlay(alignment: .topTrailing) {
            if phase != .playing { closeButton.padding(6) }
        }
        .foregroundStyle(.white)
        .task(id: attempt) { await open() }
        .onChange(of: scenePhase) { if scenePhase == .background, !deck.playsElsewhere { deck.player.pause() } }
        .onChange(of: model.accounts.ageLimit) { if model.accounts.ageLimit != 0 { dismiss() } }
        .onDisappear {
            deck.close()
            deck.player.replaceCurrentItem(with: nil)
            PhoneDelegate.allowTurning(false)
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }

    private var closeButton: some View {
        Button { dismiss() } label: { Image(systemName: "xmark").font(.system(size: 18, weight: .medium)).frame(width: 44, height: 44).contentShape(.rect) }
            .accessibilityLabel(Text("Fermer"))
    }

    private var site: some View {
        SitePage(url: SiteLink.page("ftv/watch/\(video.token)", host: model.accounts.siteHost), key: model.vip.activeKey) { phase = .failed }
            .padding(.top, 52)
    }

    private func open() async {
        phase = .loading
        guard let key = model.vip.activeKey else { return phase = .failed }
        // Le jeton est déjà encodé pour la page du site ; la requête encode elle-même.
        let token = video.token.removingPercentEncoding ?? video.token
        let found = try? await model.sources.api.json(FranceTvStream.self, "GET", "api/media/drm/extract", query: ["token": token],
                                                      headers: ["x-access-key": key], timeout: 60)
        guard !Task.isCancelled else { return }
        guard let found else { return phase = .failed }
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
        PhoneDelegate.allowTurning(true)
        guard let url = found.playable else { return phase = .site }
        deck.player.replaceCurrentItem(with: AVPlayerItem(url: url))
        phase = .playing
        deck.player.play()
        while (try? await Task.sleep(for: .milliseconds(500))) != nil {
            deck.read()
            // France TV peut refuser l'adresse d'origine selon le pays : le site, lui, passe par son relais.
            if deck.player.currentItem?.status == .failed {
                deck.player.replaceCurrentItem(with: nil)
                return phase = .site
            }
        }
    }

    // MARK: Notre lecteur

    private var player: some View {
        GeometryReader { area in
            let lying = area.size.width > area.size.height
            ZStack {
                VideoSurface(deck: deck).ignoresSafeArea()
                    .accessibilityElement().accessibilityLabel(Text("Vidéo")).accessibilityAction { deck.controls.toggle() }
                Color.black.opacity(deck.controls && !deck.locked ? 0.45 : 0.001).ignoresSafeArea()
                    .contentShape(.rect)
                    .onTapGesture { deck.controls.toggle() }
                    .modifier(VideoSlides(deck: deck, lying: lying, size: area.size, active: true, pull: $pull, onMinimize: { dismiss() }))
                    .accessibilityHidden(true)
                if deck.locked { UnlockButton(deck: deck) } else if deck.controls { bars(lying).transition(.opacity) }
                if let gauge = deck.gauge { GaugeHint(icon: gauge.icon, value: gauge.value) }
            }
            .offset(y: pull)
        }
        .animation(.easeOut(duration: 0.18), value: deck.controls)
        .persistentSystemOverlays(deck.controls ? .automatic : .hidden)
    }

    private func bars(_ lying: Bool) -> some View {
        ZStack {
            HStack(spacing: lying ? 72 : 44) {
                button("Reculer de 10 secondes", "gobackward.10", size: 30) { deck.jump(-10) }
                Button(action: deck.toggle) {
                    ZStack {
                        if deck.waiting { ProgressView().controlSize(.large) } else {
                            Image(systemName: deck.playing ? "pause.fill" : "play.fill").font(.system(size: 40)).contentTransition(.symbolEffect(.replace))
                        }
                    }
                    .frame(width: 64, height: 64)
                }
                .accessibilityLabel(Text(deck.playing ? "Pause" : "Lecture"))
                button("Avancer de 10 secondes", "goforward.10", size: 30) { deck.jump(10) }
            }
            VStack(spacing: 0) {
                HStack(spacing: 2) {
                    Text(verbatim: video.title).font(.headline).lineLimit(1).padding(.leading, 8)
                    Spacer(minLength: 0)
                    button("Verrouiller l'écran", "lock.open") {
                        deck.locked = true
                        deck.controls = false
                    }
                    if deck.canPip { button("Image dans l'image", "pip.enter", action: deck.togglePip) }
                    RouteButton().frame(width: 44, height: 44).accessibilityLabel(Text(verbatim: "AirPlay"))
                    closeButton
                }
                Spacer(minLength: 0)
                HStack(spacing: 10) {
                    Text(verbatim: clock(deck.scrub ?? deck.position))
                    SeekBar(position: deck.position, duration: deck.duration, loaded: deck.loaded, scrub: $deck.scrub, seek: { deck.seek(to: $0) }, jump: { deck.jump($0) })
                    Text(verbatim: "-" + clock(deck.duration - (deck.scrub ?? deck.position)))
                    button(lying ? "Quitter le plein écran" : "Plein écran",
                           lying ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right", size: 16) {
                        PhoneDelegate.turn(lying ? .portrait : .landscape)
                    }
                }
                .font(.caption.weight(.medium).monospacedDigit()).padding(.leading, 8)
            }
            .padding(6)
        }
    }

    private func button(_ title: LocalizedStringKey, _ icon: String, size: CGFloat = 18, action: @escaping () -> Void) -> some View {
        Button { action(); deck.touch() } label: {
            Image(systemName: icon).font(.system(size: size, weight: .medium)).frame(width: 44, height: 44).contentShape(.rect)
        }
        .accessibilityLabel(Text(title))
    }
}

/// Page du site dans l'appli, avec le VIP de l'appli. Rien n'est gardé après la fermeture.
struct SitePage: UIViewRepresentable {
    let url: URL
    let key: String?
    let onFail: () -> Void
    /// Messages de la page (`movixCheck`) ; seule la page elle-même est écoutée, pas ses cadres.
    var onMessage: (([String: String]) -> Void)?

    func makeCoordinator() -> Guide { Guide(host: url.host(), onFail: onFail, onMessage: onMessage) }

    func makeUIView(context: Context) -> WKWebView {
        let setup = WKWebViewConfiguration()
        setup.allowsInlineMediaPlayback = true
        setup.mediaTypesRequiringUserActionForPlayback = []
        setup.websiteDataStore = .nonPersistent()
        // La clé n'est posée que sur le domaine du site, jamais dans un cadre d'un autre domaine.
        if let key, let host = url.host(), let data = try? JSONEncoder().encode([host, key]) {
            let script = "(([h,k])=>{if(location.protocol==='https:'&&location.hostname===h){localStorage.setItem('access_code',k);localStorage.setItem('is_vip','true')}})(\(String(decoding: data, as: UTF8.self)))"
            setup.userContentController.addUserScript(WKUserScript(source: script, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        }
        if onMessage != nil { setup.userContentController.add(context.coordinator, name: Self.messages) }
        let view = WKWebView(frame: .zero, configuration: setup)
        view.navigationDelegate = context.coordinator
        view.isOpaque = false
        view.backgroundColor = .black
        #if DEBUG
        // Essais sans le site : une page qui répond comme lui.
        if onMessage != nil, DebugFakeAccount.enabled {
            view.loadHTMLString("<body style='background:#1f1f1f;color:#fff;font:60px sans-serif'>Vérification d'essai<script>const s=m=>webkit.messageHandlers.movixCheck.postMessage(m);s({type:'ready'});setTimeout(()=>s({type:'token',token:'essai'}),4000)</script>", baseURL: url)
            return view
        }
        #endif
        view.load(URLRequest(url: url))
        return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {}

    static func dismantleUIView(_ view: WKWebView, coordinator: Guide) {
        view.configuration.userContentController.removeScriptMessageHandler(forName: messages)
        view.loadHTMLString("", baseURL: nil)
    }

    private static let messages = "movixCheck"

    final class Guide: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        let host: String?
        let onFail: () -> Void
        let onMessage: (([String: String]) -> Void)?
        private var loaded = false

        init(host: String?, onFail: @escaping () -> Void, onMessage: (([String: String]) -> Void)?) { (self.host, self.onFail, self.onMessage) = (host, onFail, onMessage) }

        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.frameInfo.isMainFrame, message.frameInfo.securityOrigin.host == host, let body = message.body as? [String: String] else { return }
            onMessage?(body)
        }

        /// Une publicité ou un lien ne remplace pas la page.
        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
            guard action.targetFrame?.isMainFrame != false, let url = action.request.url, url.scheme != "about" else { return .allow }
            return url.scheme == "https" && url.host() == host ? .allow : .cancel
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { loaded = true }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) {
            if !loaded { onFail() }
        }
    }
}
