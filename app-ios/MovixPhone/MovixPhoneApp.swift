import SwiftUI
import UIKit

@main
struct MovixPhoneApp: App {
    @State private var model = AppModel()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        // Pas dans l'hôte des tests unitaires.
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil { EncryptedDns.shared.start() }
    }

    var body: some Scene {
        WindowGroup {
            HomeScreen()
                .environment(model)
                .environment(\.locale, model.language.locale)
                .preferredColorScheme(.dark)
                .tint(Theme.accent)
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

extension AppModel {
    /// Le Top Shelf n'existe que sur l'Apple TV ; le code commun l'appelle après un retrait de « Reprendre ».
    func publishTopShelf() async {}
}
