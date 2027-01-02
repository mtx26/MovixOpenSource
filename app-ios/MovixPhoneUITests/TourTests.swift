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

    private func tab(_ name: String) {
        // Réduite pendant le défilement, la barre cache ses onglets : remonter la rouvre.
        let button = app.tabBars.buttons[name].firstMatch
        if !button.isHittable { app.swipeDown() }
        // Arrivée en haut de page, elle peut rester réduite : toucher l'onglet restant la rouvre.
        if !button.waitForExistence(timeout: 3) { app.tabBars.buttons.firstMatch.tap() }
        button.tap()
    }

    /// Ouvre un onglet de la fiche : descend jusqu'à la rangée, puis la fait glisser si l'onglet dépasse.
    private func detailsTab(_ label: String, as name: String, wait: TimeInterval) {
        let button = app.buttons[label].firstMatch
        for _ in 0..<10 {
            let height = app.frame.height
            let inRow = button.exists && button.frame.minY > 60 && button.frame.maxY < height - 120
            if inRow, button.frame.minX >= 0, button.frame.maxX <= app.frame.width, button.isHittable { break }
            let from = CGVector(dx: 0.8, dy: inRow ? button.frame.midY / height : 0.7)
            let to = inRow ? CGVector(dx: 0.3, dy: from.dy) : CGVector(dx: 0.8, dy: 0.35)
            app.coordinate(withNormalizedOffset: from)
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: to), withVelocity: .slow, thenHoldForDuration: 0.2)
        }
        button.tap()
        snapshot(name, wait: wait)
    }

    /// Touche un bouton, en descendant dans la page s'il le faut ; absent, l'essai le dit et continue.
    @discardableResult
    private func open(_ label: String, as name: String, wait: TimeInterval = 4) -> Bool {
        func find() -> XCUIElement? {
            let tabs = app.tabBars.firstMatch, bar = tabs.exists ? tabs.frame : .zero
            let pages = app.navigationBars.firstMatch, top = pages.exists ? pages.frame : .zero
            return app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", label)).allElementsBoundByIndex
                .first { button in
                    let frame = button.frame
                    // Une tuile passée sous la barre du haut ne reçoit pas le toucher ; un bouton de la barre, si.
                    return button.isHittable && !bar.contains(CGPoint(x: frame.midX, y: frame.midY)) && (frame.minY >= top.maxY || top.insetBy(dx: 0, dy: -2).contains(frame))
                }
        }
        // Sans élan d'abord : un balayage rapide saute par-dessus des lignes.
        func step() {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35)), withVelocity: .slow, thenHoldForDuration: 0.2)
        }
        var button = find()
        for swipe in [step, step, step, app.swipeUp, app.swipeUp, app.swipeDown, app.swipeDown, app.swipeDown] as [() -> Void] where button == nil {
            swipe()
            button = find()
        }
        guard let button else {
            XCTFail("« \(label) » introuvable")
            return false
        }
        button.tap()
        snapshot(name, wait: wait)
        return true
    }

    private func back() {
        app.navigationBars.buttons.element(boundBy: 0).tap()
        Thread.sleep(forTimeInterval: 1)
    }

    private func launch() {
        continueAfterFailure = true
        app.launchArguments = ["-AppleLanguages", "(fr)"]
        app.launchEnvironment = ["MOVIX_FAKE_ACCOUNT": "1", "MOVIX_FAKE_DAY": "2026-12-15", "MOVIX_FAKE_VIDEO": ProcessInfo.processInfo.environment["MOVIX_FAKE_VIDEO"] ?? ""]
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["Accueil"].waitForExistence(timeout: 30), app.debugDescription)
    }

    func testEveryScreenOpens() {
        launch()
        snapshot("t01-accueil", wait: 10)
        app.swipeUp()
        snapshot("t02-accueil-bas")
        if open("Netflix", as: "t02b-plateforme", wait: 6) { back() }

        tab("Explorer")
        snapshot("t03-explorer")
        for (index, page) in ["Films", "Séries", "Top 10", "Calendrier", "Roulette", "Sagas", "CinéGraph", "TV en direct", "4K", "Suggestions", "Tutos", "Adresses officielles"].enumerated() {
            if open(page, as: "t1\(index)-\(page)") { back() }
        }

        XCTAssertFalse(app.buttons["Débrideur"].exists, "Le Débrideur demande une clé VIP")
        open("Suggestions", as: "t23-suggestions", wait: 1)
        if open("Questionnaire", as: "t24-question", wait: 1) { back() }
        open("Tutos", as: "t25-tutos", wait: 1)
        if open("Mon FAI", as: "t26-tuto", wait: 1) { back() }
        back()
        open("Calendrier", as: "t27-calendrier", wait: 1)
        app.navigationBars.buttons["Nouvelle entrée"].firstMatch.tap()
        let title = app.textFields["Titre"].firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        title.tap()
        title.typeText("Soirée film")
        snapshot("t28-nouvelle-entree", wait: 1)
        app.navigationBars.buttons["Ajouter"].firstMatch.tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Soirée film'")).firstMatch.waitForExistence(timeout: 5))
        snapshot("t29-entree-ajoutee", wait: 1)
        app.buttons["Filtres"].firstMatch.tap()
        open("Mes entrées", as: "t29b-filtres-calendrier", wait: 1)
        XCTAssertTrue(app.buttons["Effacer (1)"].firstMatch.exists, "Un filtre décoché est compté")
        app.buttons["Voir"].firstMatch.tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Soirée film'")).firstMatch.waitForNonExistence(timeout: 5), "Une source décochée disparaît")
        app.buttons["Filtres"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Effacer (1)"].firstMatch.waitForExistence(timeout: 5))
        app.buttons["Effacer (1)"].firstMatch.tap()
        app.buttons["Voir"].firstMatch.tap()
        Thread.sleep(forTimeInterval: 1)
        back()

        open("Films", as: "t20-films", wait: 1)
        app.navigationBars.buttons["Filtres"].firstMatch.tap()
        Thread.sleep(forTimeInterval: 1)
        app.buttons["Filtres"].firstMatch.tap()
        snapshot("t21-filtres", wait: 2)
        open("Plus d'options", as: "t21b-options", wait: 1)
        XCTAssertTrue(app.switches["Masquer les titres non sortis"].firstMatch.exists, "Les cases du site sont là")
        open("Année", as: "t21c-annee", wait: 1)
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS 'Année précise'")).firstMatch.exists, "On choisit aussi une année précise")
        open("Genre", as: "t22-filtre-genre", wait: 1)
        open("Mots-clés", as: "t22b-mots-cles", wait: 1)
        XCTAssertTrue(app.searchFields["Chercher un mot-clé"].firstMatch.exists, "Les mots-clés se cherchent")
        app.navigationBars["Mots-clés"].buttons.firstMatch.tap()
        Thread.sleep(forTimeInterval: 1)
        app.buttons["Fermer"].firstMatch.tap()
        Thread.sleep(forTimeInterval: 1)
        back()
        back()

        tab("Bibliothèque")
        snapshot("t30-ma-liste")
        open("En cours", as: "t31-en-cours")

        tab("Profil")
        snapshot("t40-profil")
        for (index, page) in ["Téléchargements", "Mes alertes"].enumerated() {
            if open(page, as: "t4\(index + 1)-\(page)") { back() }
        }

        tab("Recherche")
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        snapshot("t50-recherche", wait: 2)
        field.typeText("dune\n")
        snapshot("t51-resultats", wait: 6)
        app.buttons.matching(identifier: "poster").firstMatch.tap()
        snapshot("t52-fiche", wait: 6)
        snapshot("t53-fiche-onglets", wait: 1)
        app.swipeUp()
        snapshot("t54-fiche-bas", wait: 2)
        app.swipeDown()
        app.swipeDown()
        open("Télécharger", as: "t55-telecharger")
        open("Télécharger sur l'iPhone", as: "t56-telechargement-lance")
        XCTAssertTrue(app.navigationBars["Téléchargements"].exists, "Lancer un téléchargement ouvre « Téléchargements »")
        let cancel = app.buttons["cancel-download"].firstMatch
        XCTAssertTrue(cancel.waitForExistence(timeout: 5), "Un téléchargement s'annule")
        cancel.tap()
        XCTAssertTrue(cancel.waitForNonExistence(timeout: 5), "Le téléchargement annulé disparaît")
    }

    /// Série que TVmaze et Netflix découpent autrement ; TVmaze peut ne pas répondre, seule l'image le dit.
    func testEpisodeListsShow() {
        launch()
        tab("Recherche")
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("la casa de papel\n")
        Thread.sleep(forTimeInterval: 6)
        app.buttons.matching(identifier: "poster").firstMatch.tap()
        Thread.sleep(forTimeInterval: 10)
        XCTAssertFalse(app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'inflect'")).firstMatch.exists, "pluriel affiché en brut")
        app.swipeUp(velocity: .slow)
        snapshot("t57-liste-episodes", wait: 2)
        if app.buttons["TMDB"].firstMatch.exists, open("TMDB", as: "t58-liste-tmdb", wait: 3) {
            XCTAssertFalse(app.buttons["Saison 5"].exists, "TMDB compte trois saisons")
        }
    }

    /// Ce qui demande un compte : liaison, profils, réglages, pages des membres et TV en direct.
    func testMemberScreensOpen() {
        launch()
        tab("Profil")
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
        tab("Accueil")
        snapshot("u05-accueil-relie")
        let wrapped = app.buttons["Fermer l'annonce du Wrapped"].firstMatch
        XCTAssertTrue(wrapped.waitForExistence(timeout: 10), "La carte du Wrapped est là en décembre")
        app.swipeUp(velocity: .slow)
        snapshot("u05b-wrapped", wait: 1)
        wrapped.tap()
        XCTAssertTrue(wrapped.waitForNonExistence(timeout: 5), "La croix ferme la carte")
        tab("Bibliothèque")
        open("En cours", as: "u06-en-cours", wait: 3)
        // Revenir sur « En cours » ne relit pas tout depuis le début.
        app.buttons["À voir"].firstMatch.tap()
        app.buttons["En cours"].firstMatch.tap()
        XCTAssertEqual(app.activityIndicators.count, 0, "« En cours » garde sa liste pendant la mise à jour")
        app.buttons.matching(identifier: "poster").firstMatch.press(forDuration: 1.2)
        snapshot("u06b-appui-long", wait: 1)
        XCTAssertTrue(app.buttons["Voir la fiche"].firstMatch.exists, "L'appui long ouvre le menu")
        app.buttons["Supprimer de l'historique"].firstMatch.tap()
        XCTAssertTrue(app.alerts.buttons["Supprimer"].waitForExistence(timeout: 5), "L'effacement se confirme")
        snapshot("u06c-historique", wait: 1)
        app.alerts.buttons["Annuler"].tap()
        let started = app.buttons.matching(identifier: "poster").firstMatch
        started.press(forDuration: 1.2)
        app.buttons["Retirer de « En cours »"].firstMatch.tap()
        let undo = app.buttons["Annuler"].firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 5), "Un retrait s'annule")
        snapshot("u06d-annuler", wait: 1)
        XCTAssertFalse(started.exists, "Le titre est retiré")
        undo.tap()
        XCTAssertTrue(started.waitForExistence(timeout: 5), "« Annuler » le remet")
        // Glisser : la corbeille, rouge.
        let row = started.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5))
        row.press(forDuration: 0.05, thenDragTo: row.withOffset(CGVector(dx: -120, dy: 0)))
        let bin = app.buttons["Retirer"].firstMatch
        XCTAssertTrue(bin.waitForExistence(timeout: 5), "Glisser montre la corbeille")
        snapshot("u06e-glisser", wait: 1)
        bin.tap()
        XCTAssertTrue(undo.waitForExistence(timeout: 5), "Un titre glissé se remet aussi")
        undo.tap()
        open("Listes", as: "u07-listes", wait: 1)
        app.buttons["Nouvelle liste"].firstMatch.tap()
        let listName = app.alerts.textFields.firstMatch
        XCTAssertTrue(listName.waitForExistence(timeout: 5))
        listName.typeText("Soirée SF")
        app.alerts.buttons["Enregistrer"].tap()
        open("Partager", as: "u08-partager", wait: 2)
        open("Partager par code", as: "u09-partage-verification", wait: 2)
        XCTAssertTrue(app.buttons["Copier le lien"].firstMatch.waitForExistence(timeout: 15), "La liste est partagée après la vérification")
        snapshot("u09b-partagee", wait: 1)
        app.buttons["Terminé"].firstMatch.tap()

        tab("Profil")
        app.swipeUp()
        open("Paramètres", as: "u10-parametres")
        for (index, page) in ["Lecture", "Passer les séquences", "Sous-titres", "Apparence", "Accueil", "Performance", "Anti-spoil", "Mode enfant", "Clé VIP", "Parrainage", "Confidentialité",
                                   "Sessions actives", "Comptes liés", "Données", "Langue", "Clé TMDB", "À propos"].enumerated() {
            if open(page, as: "u1\(String(UnicodeScalar(UInt8(97 + index))))-\(page)") { back() }
        }
        open("Lecture", as: "u1r-lecture", wait: 1)
        if open("Ordre des sources", as: "u1s-ordre-sources") { back() }
        back()

        back()
        open("Se déconnecter", as: "u20-deconnexion", wait: 2)
        XCTAssertTrue(app.alerts.buttons["Annuler"].exists, "Se déconnecter peut s'annuler")
        app.alerts.buttons["Annuler"].tap()

        tab("Explorer")
        open("Wrapped", as: "u30a-recit")
        let advice = app.staticTexts["Balaie ou touche pour avancer"].firstMatch
        XCTAssertTrue(advice.exists && app.frame.contains(advice.frame), "Le texte du Wrapped tient dans l'écran")
        for _ in 0..<4 { app.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.3)).tap(); Thread.sleep(forTimeInterval: 1) }
        snapshot("u30b-recit-milieu", wait: 1)
        // La page d'après est déjà prête, hors de l'écran : seule sa place dit laquelle est montrée.
        let numbers = app.buttons["Tous mes chiffres"]
        for _ in 0..<6 where !(numbers.exists && app.frame.contains(numbers.frame)) { app.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.3)).tap(); Thread.sleep(forTimeInterval: 1) }
        snapshot("u30c-recit-fin", wait: 2)
        open("Tous mes chiffres", as: "u30d-chiffres", wait: 2)
        back()
        for (index, page) in ["Wrapped", "WatchParty", "Listes partagées", "Greenlight"].enumerated() {
            if open(page, as: "u3\(index)-\(page)") { back() }
        }
        open("Greenlight", as: "u34-demandes", wait: 1)
        open("Lexique des demandes", as: "u34b-lexique", wait: 2)
        XCTAssertTrue(app.staticTexts["Statistiques"].firstMatch.exists, "Les chiffres des demandes s'affichent")
        app.buttons["Fermer"].firstMatch.tap()
        Thread.sleep(forTimeInterval: 1)
        app.buttons.matching(identifier: "request").firstMatch.tap()
        snapshot("u34c-demande", wait: 3)
        XCTAssertTrue(app.buttons["Retirer mon vote"].firstMatch.exists, "On peut retirer son vote")
        back()
        open("Demander un titre", as: "u35-demande-type", wait: 2)
        open("Film", as: "u36-demande-titre", wait: 1)
        let wanted = app.searchFields.firstMatch
        XCTAssertTrue(wanted.waitForExistence(timeout: 5))
        wanted.tap()
        wanted.typeText("Dune")
        snapshot("u37-demande-resultats", wait: 6)
        open("Dune", as: "u38-demande-confirmation", wait: 2)
        open("Envoyer la demande", as: "u39-demande-fin", wait: 2)
        XCTAssertTrue(app.buttons["Terminé"].firstMatch.exists, "La demande part")
        back()
        back()

        open("Listes partagées", as: "u39a-listes", wait: 1)
        app.buttons.matching(NSPredicate(format: "label CONTAINS 'Soirée ciné'")).firstMatch.tap()
        Thread.sleep(forTimeInterval: 3)
        app.buttons["Ajouter aux favoris"].firstMatch.tap()
        app.buttons["J'aime"].firstMatch.tap()
        let liked = NSPredicate(format: "isSelected == true")
        expectation(for: liked, evaluatedWith: app.buttons["J'aime"].firstMatch)
        waitForExpectations(timeout: 15)
        snapshot("u39b-liste", wait: 1)
        back()
        if open("Favoris", as: "u39c-listes-favorites", wait: 1) { back() }

        open("TV en direct", as: "u40-direct")
        let channel = app.buttons.matching(identifier: "channel").firstMatch
        XCTAssertTrue(channel.waitForExistence(timeout: 10), app.debugDescription)
        channel.tap()
        snapshot("u41-lecteur-direct", wait: 8)
        // La chaîne se réduit comme un film, et la page revient dessous.
        if !app.buttons["Réduire"].firstMatch.exists { app.descendants(matching: .any)["live-playing"].firstMatch.tap() }
        app.buttons["Réduire"].firstMatch.tap()
        snapshot("u42-direct-reduit", wait: 2)
        XCTAssertTrue(channel.isHittable, "La liste revient sous la fenêtre")
        app.buttons["Fermer"].firstMatch.tap()
        Thread.sleep(forTimeInterval: 1)

        // Une chaîne et une liste partagée favorites se retrouvent sous les titres.
        app.buttons["Ajouter aux favoris"].firstMatch.tap()
        tab("Bibliothèque")
        open("Favoris", as: "u43-favoris", wait: 4)
        let kept = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Soirée ciné'")).firstMatch
        for _ in 0..<4 where !kept.exists { app.swipeUp() }
        XCTAssertTrue(kept.exists, "La liste partagée est dans les favoris")
        XCTAssertTrue(app.staticTexts["Chaînes TV"].firstMatch.exists, "La chaîne est dans les favoris")
        snapshot("u44-favoris-chaines-listes", wait: 1)

        // Commenter : le texte, la vérification anti-robot d'essai, puis le commentaire dans la liste.
        tab("Recherche")
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        search.typeText("dune\n")
        let poster = app.buttons.matching(identifier: "poster").firstMatch
        XCTAssertTrue(poster.waitForExistence(timeout: 15))
        poster.tap()
        Thread.sleep(forTimeInterval: 6)
        open("Plus", as: "u49a-plus", wait: 2)
        // Referme le menu sans rien choisir.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()
        Thread.sleep(forTimeInterval: 1)
        detailsTab("Images", as: "u49b-images", wait: 6)
        detailsTab("Commentaires", as: "u50-commentaires", wait: 3)
        let comment = app.descendants(matching: .any)["comment-field"].firstMatch
        XCTAssertTrue(comment.waitForExistence(timeout: 5), app.debugDescription)
        comment.tap()
        comment.typeText("Une vraie claque.")
        snapshot("u51-commentaire-ecrit", wait: 1)
        app.buttons["Envoyer"].firstMatch.tap()
        snapshot("u52-verification", wait: 2)
        let written = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Une vraie claque.'")).firstMatch
        XCTAssertTrue(written.waitForExistence(timeout: 15), "Le commentaire part après la vérification")
        snapshot("u53-commentaire-envoye", wait: 1)
        open("Répondre", as: "u54-repondre", wait: 2)
    }
}
