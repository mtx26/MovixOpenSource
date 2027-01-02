import XCTest

/// Corrections de l'Apple TV : ce qui n'existe pas encore est sauté.
@MainActor
final class CaptureTour: XCTestCase {
    override func setUp() { continueAfterFailure = true }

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

    private func lance(_ env: [String: String], relie: Bool = true) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(fr)", "-AppleLocale", "fr_FR"]
        app.launchEnvironment = ["MOVIX_EMPTY_LIBRARY": "1", "MOVIX_API_HOST": "127.0.0.1:8099", "MOVIX_OVERLAY": relie ? "link" : "none"].merging(env) { $1 }
        app.launch()
        if relie { _ = texte(app, "Plus tard").waitForNonExistence(timeout: 40) }
        pause(6)
        return app
    }

    private func texte(_ app: XCUIApplication, _ s: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] %@", s)).firstMatch
    }

    @discardableResult
    private func focus(_ app: XCUIApplication, _ ou: String) -> String {
        let e = app.descendants(matching: .any).matching(NSPredicate(format: "hasFocus == true AND label != ''")).firstMatch
        let nom = e.exists ? e.label : "rien"
        print("FOCUS \(ou) : \(nom)")
        return nom
    }

    /// Avance jusqu'à l'élément dont le nom contient `mot`.
    private func va(_ app: XCUIApplication, _ mot: String, _ touche: XCUIRemote.Button, _ fois: Int = 10) -> Bool {
        for _ in 0..<fois {
            if focus(app, mot).localizedCaseInsensitiveContains(mot) { return true }
            appuie(touche)
        }
        print("INTROUVABLE \(mot)")
        return false
    }

    /// Menus de la barre de lecture : au-dessus du temps.
    private func ouvreMenu(_ app: XCUIApplication, _ mot: String) -> Bool {
        appuie(.select); appuie(.up)
        return va(app, mot, .right, 6) || va(app, mot, .left, 8)
    }

    func testReprendre() {
        let app = lance(["MOVIX_DETAILS": "movie:693134"])
        focus(app, "fiche"); photo("a-reprendre")
    }

    func testAccueilDecembre() {
        let app = lance(["MOVIX_FAKE_DAY": "2026-12-15"])
        focus(app, "accueil"); photo("a-accueil-annee")
    }

    func testFicheSerie() {
        let app = lance(["MOVIX_DETAILS": "tv:94605"])
        appuie(.down, 2); pause(2); focus(app, "saisons"); photo("a-saisons")
        appuie(.right, 4); pause(3); focus(app, "après la dernière saison"); photo("a-speciaux")
        appuie(.down, 3); pause(2); focus(app, "équipe"); photo("a-equipe")
        appuie(.right, 24); pause(1); focus(app, "bout"); appuie(.select); pause(4); focus(app, "toute l'équipe"); photo("a-equipe-page")
    }

    func testPlateforme() {
        let app = lance(["MOVIX_SECTION": "explore"])
        let tuile = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Netflix'")).firstMatch
        for ligne in 0..<4 where !(tuile.exists && tuile.hasFocus) {
            for _ in 0..<7 where !(tuile.exists && tuile.hasFocus) { appuie(ligne % 2 == 0 ? .right : .left) }
            if !(tuile.exists && tuile.hasFocus) { appuie(.down) }
        }
        focus(app, "plateforme"); appuie(.select); pause(8); photo("a-plateforme")
    }

    func testSources() {
        let app = lance(["MOVIX_OVERLAY": "play:movie:693134"], relie: false)
        pause(8); photo("a-lecture")
        guard ouvreMenu(app, "Source") else { return photo("a-sources-absentes") }
        appuie(.select); photo("a-sources-mesure")
        pause(16); focus(app, "sources"); photo("a-sources")
        appuie(.down, 3); photo("a-sources-bas")
    }

    func testSalon() {
        let app = lance(["MOVIX_FAKE_ACCOUNT": "1", "MOVIX_OVERLAY": "play:movie:693134"], relie: false)
        pause(8)
        guard ouvreMenu(app, "ensemble") else { return photo("a-salon-absent") }
        appuie(.select); focus(app, "menu"); photo("a-salon-menu")
        appuie(.select); pause(4); photo("a-salon-ouvert")
        appuie(.menu); pause(1)
        guard ouvreMenu(app, "ensemble") else { return photo("a-salon-absent") }
        appuie(.select)
        guard va(app, "Personnes", .down) else { return photo("a-personnes-absentes") }
        photo("a-salon"); appuie(.select); focus(app, "liste"); photo("a-personnes")
        if va(app, "Léa", .down, 5) { appuie(.select); focus(app, "options"); photo("a-personne-options") }
        appuie(.menu, 2); pause(1)
        guard ouvreMenu(app, "ensemble") else { return }
        appuie(.select)
        if va(app, "Paramètres", .down) { appuie(.select); focus(app, "réglages"); photo("a-salon-reglages") }
    }

    /// Accueil, menu de gauche avant et après OK, et rangées du bas.
    func testAccueil() {
        let app = lance([:])
        photo("a-accueil")
        for i in 1...5 { appuie(.down, 2); pause(1); focus(app, "rangée \(i)"); photo("a-accueil-\(i)") }
        appuie(.menu); pause(2); focus(app, "menu de gauche"); photo("a-rail")
        appuie(.down); focus(app, "entrée suivante"); photo("a-rail-suivante")
        appuie(.select); pause(4); focus(app, "après OK"); photo("a-rail-ok")
    }

    // Six points acceptés le 2 janvier.
    func testEstime() {
        let app = lance(["MOVIX_DETAILS": "movie:157336"])
        pause(3); focus(app, "estimé"); photo("s-estime")
    }

    func testDates() {
        let app = lance(["MOVIX_PAGE": "calendar"])
        pause(10); appuie(.down); focus(app, "date"); photo("s-dates")
    }

    func testSalonsPublics() {
        let app = lance(["MOVIX_FAKE_ACCOUNT": "1", "MOVIX_SECTION": "party", "MOVIX_OVERLAY": "none"], relie: false)
        pause(4); appuie(.down, 2); focus(app, "salon public"); photo("s-salons")
    }

    func testFavoris() {
        let app = lance(["MOVIX_SECTION": "watchlist"])
        guard va(app, "Favoris", .right) else { return photo("s-favoris-absent") }
        appuie(.select); pause(5); photo("s-favoris-haut")
        appuie(.down, 2); pause(1); focus(app, "sous les titres"); photo("s-favoris")
        appuie(.down); pause(1); focus(app, "listes"); photo("s-favoris-listes")
    }

    func testBoucle() {
        let app = lance(["MOVIX_OVERLAY": "play:movie:693134"], relie: false)
        pause(8)
        guard ouvreMenu(app, "Paramètres") else { return photo("s-boucle-absente") }
        appuie(.select); focus(app, "menu"); photo("s-boucle")
        appuie(.select); pause(1)
        guard ouvreMenu(app, "Paramètres") else { return }
        appuie(.select); focus(app, "boucle choisie"); photo("s-boucle-active")
    }

    func testSerie() {
        let app = lance(["MOVIX_OVERLAY": "play:tv:94605:1:2"], relie: false)
        pause(8)
        guard ouvreMenu(app, "Paramètres") else { return photo("s-serie-absente") }
        appuie(.select); appuie(.down); appuie(.select); focus(app, "choix"); photo("s-serie-choix")
        appuie(.down); appuie(.select); focus(app, "question"); photo("s-serie")
    }

    func testSagas() {
        let app = lance([:])
        for _ in 0..<24 { if focus(app, "rangée").localizedCaseInsensitiveContains("saga") { break }; appuie(.down) }
        appuie(.right, 24); pause(1); focus(app, "bout"); photo("s-sagas")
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
