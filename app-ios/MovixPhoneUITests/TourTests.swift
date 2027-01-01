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
        let button = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", label)).allElementsBoundByIndex.first { $0.isHittable }
        guard let button else { return XCTFail("« \(label) » introuvable") }
        button.tap()
        snapshot(name)
    }

    private func back() {
        app.navigationBars.buttons.element(boundBy: 0).tap()
        Thread.sleep(forTimeInterval: 1)
    }

    func testEveryScreenOpens() {
        continueAfterFailure = true
        app.launchArguments = ["-AppleLanguages", "(fr)"]
        app.launchEnvironment = ["MOVIX_FAKE_ACCOUNT": "1"]
        app.launch()
        XCTAssertTrue(app.buttons["tab-home"].waitForExistence(timeout: 30), app.debugDescription)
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
        app.swipeUp()
        snapshot("t53-fiche-bas", wait: 2)
        open("Commentaires", as: "t54-commentaires")
    }
}
