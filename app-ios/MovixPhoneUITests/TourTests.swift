import XCTest

/// Visite des écrans, une capture chacun : faux compte, bibliothèque d'exemple, fiches de TMDB.
@MainActor
final class TourTests: XCTestCase {
    private let app = XCUIApplication()

    private func snapshot(_ name: String, wait: TimeInterval = 4) {
        Thread.sleep(forTimeInterval: wait)
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func tab(_ name: String) { app.buttons["tab-\(name)"].firstMatch.tap() }

    /// Touche un bouton, en descendant dans la page s'il le faut ; absent, l'essai le dit et continue.
    private func open(_ label: String, as name: String) {
        func find() -> XCUIElement? {
            app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@ AND NOT identifier BEGINSWITH 'tab-'", label)).allElementsBoundByIndex.first { $0.isHittable }
        }
        var button = find()
        if button == nil {
            app.swipeUp()
            button = find()
        }
        guard let button else { return XCTFail("« \(label) » introuvable") }
        button.tap()
        snapshot(name)
    }

    private func back() {
        app.navigationBars.buttons.element(boundBy: 0).tap()
        Thread.sleep(forTimeInterval: 1)
    }

    private func launch() {
        continueAfterFailure = true
        app.launchArguments = ["-AppleLanguages", "(fr)"]
        app.launchEnvironment = ["MOVIX_FAKE_ACCOUNT": "1", "MOVIX_FAKE_VIDEO": ProcessInfo.processInfo.environment["MOVIX_FAKE_VIDEO"] ?? ""]
        app.launch()
        XCTAssertTrue(app.buttons["tab-home"].waitForExistence(timeout: 30), app.debugDescription)
    }

    func testEveryScreenOpens() {
        launch()
        snapshot("t01-accueil", wait: 10)
        app.swipeUp()
        snapshot("t02-accueil-bas")

        tab("explore")
        snapshot("t03-explorer")
        for (index, page) in ["Films", "Séries", "Top 10 de Movix", "Calendrier", "Au hasard", "Sagas", "CinéGraph", "Filtrer", "TV en direct"].enumerated() {
            open(page, as: "t1\(index)-\(page)")
            back()
        }

        tab("library")
        snapshot("t30-ma-liste")
        open("En cours", as: "t31-en-cours")

        tab("profile")
        snapshot("t40-profil")
        for (index, page) in ["Mes alertes", "Téléchargements"].enumerated() {
            open(page, as: "t4\(index + 1)-\(page)")
            back()
        }

        tab("search")
        let field = app.textFields["search-field"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        snapshot("t50-recherche", wait: 2)
        field.typeText("dune\n")
        snapshot("t51-resultats", wait: 6)
        app.buttons.matching(identifier: "poster").firstMatch.tap()
        snapshot("t52-fiche", wait: 6)
        app.buttons["Distribution"].firstMatch.swipeLeft()
        open("Commentaires", as: "t53-commentaires")
        app.swipeUp()
        snapshot("t54-fiche-bas", wait: 2)
    }

    /// Ce qui demande un compte : liaison, profils, réglages, pages des membres et TV en direct.
    func testMemberScreensOpen() {
        launch()
        tab("profile")
        if app.buttons["Se connecter"].firstMatch.waitForExistence(timeout: 5) {
            app.buttons["Se connecter"].firstMatch.tap()
            snapshot("u00-autorisation", wait: 2)
            // Question du système, posée hors de l'appli, dans la langue du simulateur.
            let system = XCUIApplication(bundleIdentifier: "com.apple.springboard")
            let allow = system.buttons.matching(NSPredicate(format: "label IN {'Continuer', 'Continue'}")).firstMatch
            XCTAssertTrue(allow.waitForExistence(timeout: 10), "La page de connexion ne s'ouvre pas dans l'appli")
            allow.tap()
            snapshot("u01-relier", wait: 1)
        }
        let member = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Camille'")).firstMatch
        XCTAssertTrue(member.waitForExistence(timeout: 40), app.debugDescription)
        snapshot("u02-apres-liaison", wait: 3)
        // La liaison peut proposer aussitôt le choix du profil.
        if app.buttons["Gérer les profils"].exists { member.tap() } else {
            member.tap()
            snapshot("u03-profils")
            app.buttons["Fermer"].firstMatch.tap()
        }
        snapshot("u04-profil-relie", wait: 3)
        tab("home")
        snapshot("u05-accueil-relie")

        tab("profile")
        app.swipeUp()
        open("Paramètres", as: "u10-parametres")
        for (index, page) in ["Lecture", "Sous-titres", "Apparence", "Accueil", "Anti-spoil", "Mode enfant", "Clé VIP", "Langue", "Clé TMDB", "À propos"].enumerated() {
            open(page, as: "u1\(index + 1)-\(page)")
            back()
        }

        tab("explore")
        for (index, page) in ["WatchParty", "Listes partagées", "Demandes", "Mon année"].enumerated() {
            open(page, as: "u3\(index)-\(page)")
            back()
        }
        open("TV en direct", as: "u40-direct")
        let channel = app.buttons.matching(identifier: "channel").firstMatch
        XCTAssertTrue(channel.waitForExistence(timeout: 10), app.debugDescription)
        channel.tap()
        snapshot("u41-lecteur-direct", wait: 8)
    }
}
