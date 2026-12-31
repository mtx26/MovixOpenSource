import XCTest

/// Ce que le premier passage n'a pas montré. Le même parcours avant et après : ce qui n'existe pas encore est sauté.
@MainActor
final class CaptureTour: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func photo(_ name: String) {
        let shot = PhotoDuMac.prendre()
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func pause(_ s: Double) { Thread.sleep(forTimeInterval: s) }

    private func appuie(_ touche: XCUIRemote.Button, _ fois: Int = 1) {
        for _ in 0..<fois { XCUIRemote.shared.press(touche); pause(1) }
    }

    private func lance(_ env: [String: String], langue: String = "fr") -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(\(langue))", "-AppleLocale", langue == "fr" ? "fr_FR" : "en_US"]
        // Sans cette adresse, l'appli lit le vrai serveur.
        app.launchEnvironment = ["MOVIX_EMPTY_LIBRARY": "1", "MOVIX_OVERLAY": "none", "MOVIX_API_HOST": "127.0.0.1:8099"].merging(env) { $1 }
        app.launch()
        return app
    }

    private func texte(_ app: XCUIApplication, _ s: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] %@", s)).firstMatch
    }

    /// Premier par ordre alphabétique : le logo revient une fois après le premier lancement, la photo du Mac attend qu'il parte.
    func testAAttente() {
        _ = lance([:])
        pause(25)
        photo("attente")
    }

    private func relie(_ env: [String: String] = [:]) -> XCUIApplication {
        let app = lance(["MOVIX_OVERLAY": "link"].merging(env) { $1 })
        _ = texte(app, "Plus tard").waitForNonExistence(timeout: 40)
        pause(2)
        return app
    }

    /// Rangée du haut d'Explorer : va jusqu'à la tuile, quel que soit le point de départ.
    private func ouvre(_ app: XCUIApplication, _ nom: String) -> Bool {
        let tuile = app.buttons.matching(NSPredicate(format: "label == %@", nom)).firstMatch
        for touche in [XCUIRemote.Button.right, .left] {
            for _ in 0..<10 {
                if tuile.exists, tuile.hasFocus { XCUIRemote.shared.press(.select); pause(8); return true }
                XCUIRemote.shared.press(touche)
                pause(0.7)
            }
            // Le bout gauche ouvre le menu : revenir dans la page.
            XCUIRemote.shared.press(.right)
        }
        photo("absent-\(nom)")
        return false
    }

    private func pages(_ noms: [(String, String)]) {
        let app = relie(["MOVIX_SECTION": "explore"])
        pause(6)
        photo("explorer")
        for (nom, image) in noms where ouvre(app, nom) {
            photo(image)
            appuie(.down)
            pause(2)
            photo(image + "-bas")
            appuie(.menu)
            pause(2)
        }
    }

    func testExplorer1() {
        pages([("Top 10 de Movix", "top10"), ("Sagas", "sagas"), ("Calendrier", "calendrier"), ("Au hasard", "hasard"), ("Filtrer", "filtrer")])
    }

    func testExplorer2() {
        pages([("WatchParty", "watchparty"), ("CinéGraph", "cinegraph"), ("Listes partagées", "listes"), ("Mon année", "annee"), ("Demandes", "demandes")])
    }

    func testExplorerBas() {
        _ = lance(["MOVIX_SECTION": "explore"])
        pause(8)
        for i in 1...4 { appuie(.down); pause(1); photo("explorer-bas-\(i)") }
    }

    func testVitesses() {
        _ = lance(["MOVIX_START": "10", "MOVIX_OVERLAY": "play:movie:693134"])
        pause(12)
        appuie(.playPause)
        photo("lecteur")
        appuie(.up)
        photo("lecteur-haut")
        // Sous-titres, image, source, regarder ensemble, puis vitesse.
        appuie(.right, 4)
        photo("vitesse-bouton")
        appuie(.select)
        pause(2)
        photo("vitesses")
    }
}

@MainActor
enum PhotoDuMac {
    static func prendre() -> XCTAttachment {
        let image = URL(fileURLWithPath: "/tmp/movix-photos/\(UUID().uuidString).png")
        _ = FileManager.default.createFile(atPath: image.path + ".demande", contents: nil)
        for _ in 0..<2000 {
            if let data = try? Data(contentsOf: image) { return XCTAttachment(data: data, uniformTypeIdentifier: "public.png") }
            Thread.sleep(forTimeInterval: 0.2)
        }
        return XCTAttachment(screenshot: XCUIScreen.main.screenshot())
    }
}
