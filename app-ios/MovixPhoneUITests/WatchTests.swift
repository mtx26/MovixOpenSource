import XCTest

/// Accueil, fiche, lecture : un film se lance. Faux compte et vidéo libre de
/// `MOVIX_FAKE_VIDEO` ; les fiches viennent de TMDB.
@MainActor
final class WatchTests: XCTestCase {
    private let app = XCUIApplication()

    private func snapshot(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testAMoviePlays() throws {
        let video = try XCTUnwrap(ProcessInfo.processInfo.environment["MOVIX_FAKE_VIDEO"], "MOVIX_FAKE_VIDEO absente")
        continueAfterFailure = false
        app.launchArguments = ["-AppleLanguages", "(fr)"]
        app.launchEnvironment = ["MOVIX_FAKE_ACCOUNT": "1", "MOVIX_EMPTY_LIBRARY": "1", "MOVIX_FAKE_VIDEO": video, "MOVIX_FAKE_VOTE": "1"]
        app.launch()

        let poster = app.buttons.matching(identifier: "poster").firstMatch
        XCTAssertTrue(poster.waitForExistence(timeout: 30), app.debugDescription)
        // Le temps que les affiches arrivent.
        Thread.sleep(forTimeInterval: 4)
        snapshot("1-accueil")
        poster.tap()

        let play = app.buttons["play"]
        XCTAssertTrue(play.waitForExistence(timeout: 15))
        Thread.sleep(forTimeInterval: 3)
        snapshot("2-fiche")
        play.tap()

        // « playing » n'est posé qu'une fois la vidéo en train de défiler.
        let playing = app.descendants(matching: .any)["playing"].firstMatch
        XCTAssertTrue(playing.waitForExistence(timeout: 60), app.debugDescription)
        Thread.sleep(forTimeInterval: 6)
        snapshot("3-lecture")

        XCUIDevice.shared.orientation = .landscapeLeft
        Thread.sleep(forTimeInterval: 3)
        snapshot("4-lecture-couchee")
        let right = app.buttons["Oui"].firstMatch
        XCTAssertTrue(right.waitForExistence(timeout: 5), "Un passage proposé par un membre pose la question")
        app.buttons["Signaler cette proposition"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Horodatage faux"].firstMatch.waitForExistence(timeout: 3))
        snapshot("4a-signaler-passage")
        app.buttons["Annuler"].firstMatch.tap()
        right.tap()
        XCTAssertTrue(right.waitForNonExistence(timeout: 5), "La question part après la réponse")
        XCUIDevice.shared.orientation = .portrait
        Thread.sleep(forTimeInterval: 2)

        // Les commandes se cachent pendant la lecture : un toucher les ramène.
        func reveal(_ name: String) {
            if !app.buttons[name].firstMatch.exists { playing.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5)).tap() }
            XCTAssertTrue(app.buttons[name].firstMatch.waitForExistence(timeout: 5), name)
        }
        for (button, name) in [("VF", "4b-langue"), ("Sous-titres", "4c-sous-titres")] where app.buttons[button].firstMatch.exists {
            app.buttons[button].firstMatch.tap()
            Thread.sleep(forTimeInterval: 2)
            snapshot(name)
            if button == "Sous-titres" { XCTAssertTrue(app.buttons["Style du texte"].firstMatch.isHittable, "Le style se voit sans défiler") }
            app.buttons["Fermer"].firstMatch.tap()
            Thread.sleep(forTimeInterval: 1)
        }
        XCTAssertTrue(app.buttons["Télécharger"].firstMatch.exists, "Le bouton sous la vidéo dit « Télécharger »")
        reveal("Sources")
        app.buttons["Sources"].firstMatch.tap()
        Thread.sleep(forTimeInterval: 2)
        snapshot("5-sources")
        app.buttons["Fermer"].firstMatch.tap()
        Thread.sleep(forTimeInterval: 1)
        // Plus loin dans la rangée.
        app.buttons["Sous-titres"].firstMatch.swipeLeft()
        app.buttons["Paramètres"].firstMatch.tap()
        Thread.sleep(forTimeInterval: 2)
        snapshot("6-reglages")
        app.swipeUp()
        XCTAssertTrue(app.buttons["Réinitialiser la progression"].firstMatch.waitForExistence(timeout: 5), "La progression peut repartir de zéro")
        snapshot("6b-reglages-bas")
        app.buttons["Fermer"].firstMatch.tap()
        Thread.sleep(forTimeInterval: 1)

        reveal("Réduire")
        app.buttons["Réduire"].firstMatch.tap()
        Thread.sleep(forTimeInterval: 2)
        snapshot("7-fenetre")
        XCTAssertTrue(play.isHittable, "La page revient sous la fenêtre")
        app.buttons["Fermer"].firstMatch.tap()
        XCTAssertTrue(play.waitForExistence(timeout: 10))
    }

    /// Fin d'un film : la suite de sa saga, puis trois idées quand la saga est finie.
    func testAMovieEnds() throws {
        let video = try XCTUnwrap(ProcessInfo.processInfo.environment["MOVIX_FAKE_VIDEO"], "MOVIX_FAKE_VIDEO absente")
        continueAfterFailure = false
        app.launchArguments = ["-AppleLanguages", "(fr)"]
        app.launchEnvironment = ["MOVIX_FAKE_ACCOUNT": "1", "MOVIX_EMPTY_LIBRARY": "1", "MOVIX_FAKE_VIDEO": video]
        app.launch()
        XCTAssertTrue(app.buttons.matching(identifier: "poster").firstMatch.waitForExistence(timeout: 30), app.debugDescription)
        app.tabBars.buttons["Recherche"].firstMatch.tap()
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText("dune\n")
        Thread.sleep(forTimeInterval: 6)
        app.buttons.matching(identifier: "poster").firstMatch.tap()
        let play = app.buttons["play"]
        XCTAssertTrue(play.waitForExistence(timeout: 15))
        play.tap()

        let playing = app.descendants(matching: .any)["playing"].firstMatch
        let bar = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Position'")).firstMatch
        let saga = app.buttons["Lancer le film"].firstMatch, ideas = app.staticTexts["Tu pourrais aimer"].firstMatch
        func finish() {
            XCTAssertTrue(playing.waitForExistence(timeout: 60), app.debugDescription)
            // La suite et les idées se cherchent pendant la lecture.
            Thread.sleep(forTimeInterval: 6)
            XCTAssertFalse(saga.exists || ideas.exists, "Rien avant la fin")
            if !bar.exists { playing.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5)).tap() }
            XCTAssertTrue(bar.waitForExistence(timeout: 5))
            bar.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5)).press(forDuration: 0.1, thenDragTo: bar.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 0.5)))
            let deadline = Date().addingTimeInterval(30)
            while !saga.exists, !ideas.exists, Date() < deadline { Thread.sleep(forTimeInterval: 0.5) }
            XCTAssertTrue(saga.exists || ideas.exists, app.debugDescription)
            Thread.sleep(forTimeInterval: 3)
        }
        finish()
        XCTAssertTrue(saga.exists, "« Dune » a une suite")
        snapshot("9-saga")
        XCUIDevice.shared.orientation = .landscapeLeft
        Thread.sleep(forTimeInterval: 3)
        snapshot("9b-saga-couchee")
        XCUIDevice.shared.orientation = .portrait
        Thread.sleep(forTimeInterval: 2)
        for _ in 0..<4 where saga.exists {
            saga.tap()
            XCTAssertTrue(saga.waitForNonExistence(timeout: 10), "La suite se lance")
            finish()
        }
        XCTAssertTrue(ideas.exists, "Saga finie : trois idées")
        snapshot("9c-idees")
        XCUIDevice.shared.orientation = .landscapeLeft
        Thread.sleep(forTimeInterval: 3)
        snapshot("9d-idees-couchee")
        XCUIDevice.shared.orientation = .portrait
        Thread.sleep(forTimeInterval: 2)
        app.buttons["Voir la fiche"].firstMatch.tap()
        XCTAssertTrue(ideas.waitForNonExistence(timeout: 10), "Le lecteur se ferme")
        XCTAssertTrue(play.waitForExistence(timeout: 15), "La fiche s'ouvre")
        snapshot("9e-fiche")
    }

    /// WatchParty depuis la fiche : réglages, film et discussion, réglages du salon, puis départ.
    func testAPartyOpens() throws {
        let video = try XCTUnwrap(ProcessInfo.processInfo.environment["MOVIX_FAKE_VIDEO"], "MOVIX_FAKE_VIDEO absente")
        continueAfterFailure = false
        app.launchArguments = ["-AppleLanguages", "(fr)"]
        app.launchEnvironment = ["MOVIX_FAKE_ACCOUNT": "1", "MOVIX_EMPTY_LIBRARY": "1", "MOVIX_FAKE_VIDEO": video, "MOVIX_FAKE_ESTIMATE": "1"]
        app.launch()
        let poster = app.buttons.matching(identifier: "poster").firstMatch
        XCTAssertTrue(poster.waitForExistence(timeout: 30), app.debugDescription)
        Thread.sleep(forTimeInterval: 4)
        poster.tap()
        XCTAssertTrue(app.buttons["play"].waitForExistence(timeout: 15))
        Thread.sleep(forTimeInterval: 3)
        snapshot("10-fiche-estimee")
        app.buttons["Plus"].firstMatch.tap()
        let party = app.buttons["WatchParty"].firstMatch
        XCTAssertTrue(party.waitForExistence(timeout: 5), app.debugDescription)
        snapshot("10a-menu")
        party.tap()
        let confirm = app.buttons["Ouvrir un salon"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5), app.debugDescription)
        Thread.sleep(forTimeInterval: 1)
        snapshot("10b-reglages")
        confirm.tap()

        let chip = app.buttons["WatchParty · 2"].firstMatch
        XCTAssertTrue(chip.waitForExistence(timeout: 60), app.debugDescription)
        XCTAssertTrue(app.buttons["Inviter"].firstMatch.isHittable, "« Inviter » est au-dessus de la discussion")
        Thread.sleep(forTimeInterval: 2)
        snapshot("10c-salon")
        XCUIDevice.shared.orientation = .landscapeLeft
        Thread.sleep(forTimeInterval: 3)
        snapshot("10d-salon-couche")
        XCUIDevice.shared.orientation = .portrait
        Thread.sleep(forTimeInterval: 2)

        chip.tap()
        let done = app.buttons["Terminé"].firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 1)
        snapshot("10e-reglages-du-salon")
        done.tap()
        XCTAssertTrue(done.waitForNonExistence(timeout: 5), "✓ revient au film")
        chip.tap()
        let leave = app.buttons["Quitter le salon"].firstMatch
        let change = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Changer le contenu'")).firstMatch
        for _ in 0..<4 where !(change.exists && change.isHittable) { app.swipeUp(velocity: .slow) }
        change.tap()
        XCTAssertTrue(app.searchFields.firstMatch.waitForExistence(timeout: 5), "Un autre titre se cherche")
        snapshot("10f-changer")
        app.navigationBars["Changer le contenu"].buttons.firstMatch.tap()
        Thread.sleep(forTimeInterval: 1)
        for _ in 0..<4 where !(leave.exists && leave.isHittable) { app.swipeUp() }
        snapshot("10g-quitter")
        leave.tap()
        XCTAssertTrue(chip.waitForNonExistence(timeout: 5), "Le film continue sans le salon")
        XCTAssertTrue(app.descendants(matching: .any)["playing"].firstMatch.exists)
        Thread.sleep(forTimeInterval: 1)
        snapshot("10h-film-seul")
    }

    /// Aucune source ne répond : les boutons de l'explication se touchent vraiment.
    func testAFailedMovieCloses() {
        continueAfterFailure = false
        app.launchArguments = ["-AppleLanguages", "(fr)"]
        app.launchEnvironment = ["MOVIX_FAKE_ACCOUNT": "1", "MOVIX_EMPTY_LIBRARY": "1", "MOVIX_FAKE_VIDEO": "http://127.0.0.1:9/absent.m3u8"]
        app.launch()
        let poster = app.buttons.matching(identifier: "poster").firstMatch
        XCTAssertTrue(poster.waitForExistence(timeout: 30), app.debugDescription)
        Thread.sleep(forTimeInterval: 4)
        poster.tap()
        let play = app.buttons["play"]
        XCTAssertTrue(play.waitForExistence(timeout: 15))
        play.tap()
        let close = app.buttons["failed-close"]
        XCTAssertTrue(close.waitForExistence(timeout: 120), app.debugDescription)
        snapshot("8-echec")
        XCUIDevice.shared.orientation = .landscapeLeft
        Thread.sleep(forTimeInterval: 3)
        snapshot("8b-echec-couche")
        let reduce = app.buttons["Réduire"].firstMatch
        XCTAssertTrue(reduce.isHittable && app.frame.contains(reduce.frame), "Couché, le haut du lecteur reste dans l'écran")
        XCUIDevice.shared.orientation = .portrait
        Thread.sleep(forTimeInterval: 2)
        app.buttons["Réessayer"].firstMatch.tap()
        // Ici la source échoue aussitôt : la relance peut passer trop vite pour se voir.
        Thread.sleep(forTimeInterval: 3)
        XCTAssertTrue(close.waitForExistence(timeout: 120))
        close.tap()
        XCTAssertTrue(close.waitForNonExistence(timeout: 5), "« Fermer » ferme le lecteur")
        XCTAssertTrue(play.isHittable, "La fiche revient")
    }
}
