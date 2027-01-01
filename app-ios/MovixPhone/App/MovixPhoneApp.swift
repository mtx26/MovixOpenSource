import SwiftUI
import UIKit
import UserNotifications

@main
struct MovixPhoneApp: App {
    @UIApplicationDelegateAdaptor(PhoneDelegate.self) private var delegate
    @State private var model = AppModel()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        // Pas dans l'hôte des tests unitaires.
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil { EncryptedDns.shared.start() }
    }

    var body: some Scene {
        WindowGroup {
            RootScreen()
                .environment(model)
                .environment(\.locale, model.language.locale)
                .preferredColorScheme(.dark)
                // Boutons des barres en blanc, comme les boutons ronds ; les formulaires gardent le rouge.
                .tint(.white)
        }
        .onChange(of: scenePhase) { old, phase in
            switch phase {
            case .active: model.sync.onForeground()
            case .background:
                model.sync.onBackground()
                model.store.flush()
            default: if old == .active { model.store.flush() }
            }
        }
    }
}

/// Seul le lecteur ouvert en grand se couche : les pages restent debout.
final class PhoneDelegate: NSObject, UIApplicationDelegate {
    private static var turns = false

    func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        DownloadStore.shared.start()
        return true
    }

    /// Téléchargement fini pendant que l'appli était fermée.
    func application(_ application: UIApplication, handleEventsForBackgroundURLSession identifier: String, completionHandler: @escaping () -> Void) {
        DownloadStore.shared.onEventsHandled[identifier] = completionHandler
        DownloadStore.shared.start()
    }

    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        Self.turns ? .allButUpsideDown : .portrait
    }

    private static var scene: UIWindowScene? { UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first }

    static func allowTurning(_ on: Bool) {
        guard on != turns else { return }
        turns = on
        scene?.keyWindow?.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
        if !on { turn(.portrait) }
    }

    static func turn(_ mask: UIInterfaceOrientationMask) {
        scene?.requestGeometryUpdate(.iOS(interfaceOrientations: mask)) { _ in }
    }
}

extension PhoneDelegate: @preconcurrency UNUserNotificationCenterDelegate {
    /// Alerte touchée : la fiche de la série s'ouvre.
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler done: @escaping () -> Void) {
        if let link = response.notification.request.content.userInfo["link"] as? String, let url = URL(string: link) { UIApplication.shared.open(url) }
        done()
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler done: @escaping (UNNotificationPresentationOptions) -> Void) { done([.banner, .sound]) }
}

extension AppModel {
    /// Le Top Shelf n'existe que sur l'Apple TV ; le code commun l'appelle après un retrait de « Reprendre ».
    func publishTopShelf() async {}
}
