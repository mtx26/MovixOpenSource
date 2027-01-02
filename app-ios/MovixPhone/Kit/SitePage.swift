import SwiftUI
import WebKit

/// Page du site dans l'appli. Rien n'est gardé après la fermeture.
struct SitePage: UIViewRepresentable {
    let url: URL
    let onFail: () -> Void
    /// Messages de la page (`movixCheck`) ; seule la page elle-même est écoutée, pas ses cadres.
    var onMessage: (([String: String]) -> Void)?

    func makeCoordinator() -> Guide { Guide(host: url.host(), onFail: onFail, onMessage: onMessage) }

    func makeUIView(context: Context) -> WKWebView {
        let setup = WKWebViewConfiguration()
        setup.allowsInlineMediaPlayback = true
        setup.mediaTypesRequiringUserActionForPlayback = []
        setup.websiteDataStore = .nonPersistent()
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
