import AuthenticationServices
import UIKit

/// Connexion dans une fenêtre du système, posée sur l'appli : Google y reconnaît le compte déjà ouvert
/// dans Safari. Le site ne rend pas la main à l'appli : elle ferme la fenêtre quand la liaison est acceptée.
final class WebLogin: NSObject, ASWebAuthenticationPresentationContextProviding {
    private var session: ASWebAuthenticationSession?

    func open(_ page: URL) {
        close()
        let next = ASWebAuthenticationSession(url: page, callbackURLScheme: "movix") { @Sendable _, _ in }
        next.presentationContextProvider = self
        next.start()
        session = next
    }

    func close() {
        session?.cancel()
        session = nil
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first ?? ASPresentationAnchor()
    }
}
