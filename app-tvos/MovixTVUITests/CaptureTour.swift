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

    private func lance(_ env: [String: String], langue: String = "fr", coupee: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(\(langue))", "-AppleLocale", langue == "fr" ? "fr_FR" : "en_US"]
        if coupee { app.launchArguments += ["-movix_tv_autoplay_next", "<false/>"] }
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

    private func relie(_ env: [String: String] = [:], coupee: Bool = false) -> XCUIApplication {
        // Chaque essai part du même profil, quel que soit l'ordre.
        _ = try? Data(contentsOf: URL(string: "http://127.0.0.1:8099/neuf")!)
        let app = lance(["MOVIX_OVERLAY": "link"].merging(env) { $1 }, coupee: coupee)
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

    /// Direct en panne : l'attente, les trois boutons, puis le menu des chaînes.
    func testDirectPanne() {
        let app = lance(["MOVIX_SECTION": "live"])
        pause(8)
        photo("direct-liste")
        appuie(.down, 2)
        appuie(.select)
        photo("direct-attente")
        _ = app.buttons["Retour"].waitForExistence(timeout: 60)
        pause(1)
        photo("direct-panne")
        appuie(.right)
        appuie(.select)
        pause(1)
        photo("direct-chaines")
        appuie(.menu)
        appuie(.right)
        photo("direct-retour")
        appuie(.select)
        pause(2)
        photo("direct-ferme")
    }

    /// Grille d'affiches, dont une absente et une illisible.
    func testGrille() {
        _ = lance(["MOVIX_SECTION": "search", "MOVIX_QUERY": "dune"])
        pause(12)
        appuie(.down, 3)
        pause(2)
        photo("grille-recherche")
        appuie(.down)
        pause(2)
        photo("grille-recherche-bas")
    }

    /// Épisode lancé depuis « Reprendre », puis quitté : la rangée et la sélection doivent se voir.
    func testRetourReprendre() {
        _ = relie()
        pause(18)
        photo("reprendre-accueil")
        // Film d'abord, épisode ensuite.
        appuie(.right)
        pause(4)
        photo("bandeau-episode")
        appuie(.select)
        pause(14)
        photo("reprendre-lecture")
        appuie(.menu)
        pause(2)
        photo("reprendre-retour-1")
        appuie(.menu)
        pause(5)
        photo("reprendre-retour-2")
    }

    /// Film de « Reprendre » arrivé au bout : sa carte disparaît, le focus doit rester sur l'accueil.
    func testFilmFini() {
        _ = relie()
        pause(18)
        photo("fini-avant")
        appuie(.select)
        pause(14)
        photo("fini-retour")
        appuie(.down)
        pause(2)
        photo("fini-bas")
    }

    /// Cartes retirées par leur menu : la dernière de la rangée, puis la seule qui reste.
    func testCarteRetiree() {
        let app = relie()
        pause(18)
        appuie(.right)
        retire(app)
        photo("retiree-derniere")
        retire(app)
        photo("retiree-seule")
        appuie(.menu)
        photo("retiree-retour")
    }

    private func retire(_ app: XCUIApplication) {
        XCUIRemote.shared.press(.select, forDuration: 1.5)
        pause(2)
        // « Retirer de « Reprendre » » est la dernière ligne du menu.
        for _ in 0..<8 { XCUIRemote.shared.press(.down); pause(0.4) }
        photo("retiree-menu")
        appuie(.select)
        pause(3)
    }

    /// Suite choisie au bout de l'épisode : le nouveau commence à 85 s sur 120, sa carte n'a pas à paraître.
    func testSuiteChoisie() {
        _ = lance(["MOVIX_START": "85", "MOVIX_OVERLAY": "play:tv:95396:2:4"], coupee: true)
        pause(36)
        for i in 1...7 { photo("bout-\(i)"); pause(2) }
        XCUIRemote.shared.press(.select)
        for i in 1...6 { photo("suite-\(i)"); pause(0.5) }
        // La barre de lecture doit être revenue.
        pause(3)
        appuie(.playPause)
        photo("suite-barre")
    }

    /// Bout de l'épisode, puis Retour : la carte était seule, un appui doit quitter.
    func testBoutRetour() {
        _ = lance(["MOVIX_START": "100", "MOVIX_OVERLAY": "play:tv:95396:2:4"], coupee: true)
        pause(40)
        photo("bout-retour-avant")
        appuie(.menu)
        pause(2)
        photo("bout-retour-1")
        appuie(.menu)
        pause(2)
        photo("bout-retour-2")
        pause(3)
        photo("bout-retour-3")
    }

    /// Film en VOSTFR, son français et anglais : la piste cochée dans le menu Audio, dernier bouton du lecteur.
    func testSon() {
        _ = lance(["MOVIX_START": "10", "MOVIX_OVERLAY": "play:movie:438631"])
        pause(30)
        appuie(.playPause)
        appuie(.up)
        appuie(.right, 9)
        photo("son-bouton")
        appuie(.select)
        for i in 1...3 { photo("son-menu-\(i)"); pause(1.5) }
    }

    func testAnglais() {
        _ = lance([:], langue: "en")
        pause(20)
        photo("anglais")
    }

    func testRecherche() {
        for (nom, mots) in [("saga", "harry potter"), ("personne", "florence pugh")] {
            _ = lance(["MOVIX_SECTION": "search", "MOVIX_QUERY": mots])
            pause(16)
            photo("recherche-\(nom)")
        }
    }

    /// Le compte répond 12 s après les autres rangées.
    func testReprendreOuverture() {
        _ = relie()
        for i in 0...7 { photo("ouverture-\(i)"); pause(4) }
    }

    func testReprendreAppui() {
        _ = relie()
        appuie(.right)
        for i in 0...7 { photo("appui-\(i)"); pause(4) }
    }

    /// Trois épisodes enchaînés sans toucher la télécommande (générique dès 100 s), puis la question.
    func testToujours() {
        _ = lance(["MOVIX_START": "104", "MOVIX_OVERLAY": "play:tv:66732:1:1"])
        pause(44)
        for i in 1...12 { photo("toujours-\(i)"); pause(4) }
    }

    /// Même serveur sur un autre port : le compte y a l'anti-spoil. Menu Épisodes du lecteur, premier bouton.
    func testAntiSpoil() {
        _ = relie(["MOVIX_API_HOST": "127.0.0.1:8097"])
        pause(18)
        appuie(.right)
        pause(4)
        photo("anti-spoil-bandeau")
        appuie(.select)
        pause(14)
        appuie(.playPause)
        appuie(.up)
        photo("anti-spoil-lecteur")
        appuie(.select)
        pause(2)
        photo("anti-spoil-episodes")
    }

    /// Marge et grilles des pages d'Explorer, chiffres du Top 10, fond des filtres.
    func testMarges() {
        for (nom, image) in [("Top 10 de Movix", "marge-top10"), ("Sagas", "marge-sagas"), ("Calendrier", "marge-calendrier"), ("Filtrer", "marge-filtrer"), ("CinéGraph", "marge-cinegraph")] {
            let app = lance(["MOVIX_SECTION": "explore"])
            pause(8)
            guard ouvre(app, nom) else { continue }
            pause(9)
            photo(image)
            guard nom == "Filtrer" else { continue }
            // Un genre choisi : son bouton passe en gris plus clair.
            appuie(.right)
            appuie(.select)
            appuie(.down)
            appuie(.select)
            pause(5)
            photo("marge-filtrer-choisi")
        }
    }

    /// Demandes, puis « Mon année », avec un compte lié.
    func testMembres() {
        for (page, image) in [("requests", "demandes"), ("year", "annee")] {
            _ = relie(["MOVIX_SECTION": "explore", "MOVIX_PAGE": page])
            pause(30)
            photo("\(image)-haut")
            appuie(.down, 3)
            pause(3)
            photo("\(image)-bas")
        }
    }

    /// Serveur et catalogue coupés : le même message de page injoignable partout.
    func testPannes() {
        _ = try? Data(contentsOf: URL(string: "http://127.0.0.1:8099/coupe/1")!)
        defer { _ = try? Data(contentsOf: URL(string: "http://127.0.0.1:8099/coupe/0")!) }
        for page in ["requests", "year", "sharedLists"] {
            _ = relie(["MOVIX_SECTION": "explore", "MOVIX_PAGE": page])
            pause(12)
            photo("panne-\(page)")
        }
        for (nom, image) in [("Top 10 de Movix", "panne-top10"), ("Sagas", "panne-sagas"), ("Calendrier", "panne-calendrier")] {
            let app = lance(["MOVIX_SECTION": "explore"])
            pause(8)
            guard ouvre(app, nom) else { continue }
            pause(12)
            photo(image)
        }
        _ = lance([:])
        pause(15)
        photo("panne-accueil")
        appuie(.left)
        pause(1)
        photo("panne-accueil-menu")
        _ = lance(["MOVIX_DETAILS": "movie:238"])
        pause(15)
        photo("panne-fiche")
        _ = lance(["MOVIX_SECTION": "live"])
        pause(15)
        photo("panne-direct")
        _ = lance(["MOVIX_OVERLAY": "play:movie:27205"])
        pause(45)
        photo("panne-lecteur")
    }

    /// Profil limité à 12 ans : film classé 16, puis la TV en direct.
    func testMessages() {
        _ = try? Data(contentsOf: URL(string: "http://127.0.0.1:8099/profil/p2")!)
        defer { _ = try? Data(contentsOf: URL(string: "http://127.0.0.1:8099/profil/p1")!) }
        _ = relie(["MOVIX_DETAILS": "movie:550"])
        pause(12)
        photo("message-restreint")
        _ = relie(["MOVIX_SECTION": "live"])
        pause(8)
        photo("message-direct")
    }

    /// Épisode pas encore sorti : la question, Annuler, puis Continuer quand même.
    func testConfirmer() {
        _ = lance(["MOVIX_DETAILS": "tv:138503"])
        pause(14)
        appuie(.down)
        appuie(.right)
        appuie(.select)
        pause(4)
        appuie(.down)
        appuie(.select)
        pause(3)
        photo("confirmer-question")
        appuie(.select)
        pause(3)
        photo("confirmer-annule")
        appuie(.select)
        pause(3)
        appuie(.right)
        photo("confirmer-continuer")
        appuie(.select)
        pause(15)
        photo("confirmer-lecture")
    }

    /// Genres d'Explorer, puis la fiche d'un film policier.
    func testGenres() {
        _ = lance(["MOVIX_SECTION": "explore"])
        pause(8)
        appuie(.down, 2)
        pause(2)
        photo("genres-explorer")
        _ = lance(["MOVIX_DETAILS": "movie:238"])
        pause(12)
        photo("genres-fiche")
        // Film de science-fiction : TMDB écrit « Science-Fiction », Movix « Science-fiction ».
        let app = lance(["MOVIX_DETAILS": "movie:27205"])
        pause(12)
        if ouvre(app, "CinéGraph") { pause(12); photo("genres-cinegraph") }
    }

    /// Épisode de « Reprendre » regardé jusqu'au bout : au retour, la carte et le bandeau disent le même, le suivant.
    func testRetourSuivant() {
        _ = relie(["MOVIX_START": "112"], coupee: true)
        pause(18)
        appuie(.right)
        pause(4)
        photo("suivant-avant")
        appuie(.select)
        pause(22)
        photo("suivant-bout")
        appuie(.menu)
        XCUIRemote.shared.press(.menu)
        for i in 1...4 { pause(1.5); photo("suivant-retour-\(i)") }
    }

    /// Fiche d'une série dont la saison 3 est annoncée sans épisode.
    func testSaisons() {
        _ = lance(["MOVIX_DETAILS": "tv:95396"])
        pause(14)
        photo("saisons-fiche")
        for i in 1...3 { appuie(.down); pause(2); photo("saisons-bas-\(i)") }
        // Saison 2 connue mais pas sortie : son onglet, sans être comptée.
        _ = lance(["MOVIX_DETAILS": "tv:138503"])
        pause(14)
        photo("saison-a-venir-fiche")
        appuie(.down)
        pause(2)
        photo("saison-a-venir-onglets")
        appuie(.right)
        appuie(.select)
        pause(4)
        appuie(.down)
        pause(2)
        photo("saison-a-venir-episodes")
    }

    /// Chaque section des Paramètres, dans l'ordre de la colonne.
    func testParametres() {
        _ = relie(["MOVIX_SECTION": "settings"])
        pause(8)
        for i in 1...12 {
            photo("parametres-\(i < 10 ? "0" : "")\(i)")
            appuie(.down)
            pause(1.5)
        }
    }

    /// Menu ouvert, « À voir », le direct, une recherche sans résultat, « Qui regarde ? » et Au hasard.
    func testEcrans() {
        var app = relie()
        pause(14)
        photo("ecran-accueil")
        appuie(.down)
        pause(2)
        photo("ecran-accueil-bas")
        appuie(.left, 2)
        pause(1)
        photo("ecran-menu")
        for section in ["movies", "watchlist", "explore", "live"] {
            _ = relie(["MOVIX_SECTION": section])
            pause(14)
            photo("ecran-\(section)")
        }
        _ = lance(["MOVIX_SECTION": "search", "MOVIX_QUERY": "zzqqxxw"])
        pause(10)
        photo("ecran-sans-resultat")
        _ = relie()
        app = lance(["MOVIX_OVERLAY": "profiles", "MOVIX_EMPTY_LIBRARY": "0"])
        pause(8)
        photo("ecran-profils")
        app = lance(["MOVIX_SECTION": "explore"])
        pause(8)
        if ouvre(app, "Au hasard") { pause(5); photo("ecran-hasard") }
    }

    /// Une saga, un film et ses boutons, un animé, et une personne dans la distribution.
    func testFiches() {
        var app = lance(["MOVIX_SECTION": "explore"])
        pause(8)
        if ouvre(app, "Sagas") {
            pause(10)
            photo("fiche-sagas")
            appuie(.right)
            appuie(.select)
            pause(14)
            photo("fiche-saga")
        }
        app = lance(["MOVIX_DETAILS": "tv:37854"])
        pause(16)
        photo("fiche-anime")
        appuie(.down, 2)
        pause(2)
        photo("fiche-anime-bas")
        app = lance(["MOVIX_DETAILS": "movie:693134"])
        pause(14)
        photo("fiche-film")
        appuie(.right, 2)
        photo("fiche-film-bouton")
        appuie(.down, 4)
        pause(2)
        photo("fiche-film-bas")
        _ = app
    }

    /// Carte de CinéGraph, rangée de personnes, puis « Pourquoi c'est là ? ».
    func testCineGraph() {
        let app = lance(["MOVIX_DETAILS": "movie:27205"])
        pause(14)
        guard ouvre(app, "CinéGraph") else { return }
        pause(12)
        photo("cine-carte")
        for i in 1...3 { appuie(.down); pause(1.5); photo("cine-rangee-\(i)") }
        appuie(.select)
        pause(4)
        photo("cine-pourquoi")
    }

    /// Champs de texte : au repos, choisis, clavier ouvert, puis texte gardé au retour.
    func testChamps() {
        _ = lance(["MOVIX_SECTION": "explore", "MOVIX_PAGE": "sharedLists"])
        pause(10)
        photo("champ-listes")
        appuie(.up, 2)
        photo("champ-listes-haut")
        _ = lance(["MOVIX_SECTION": "explore", "MOVIX_PAGE": "cinegraph"])
        pause(10)
        photo("champ-cinegraph")
        _ = relie(["MOVIX_SECTION": "settings"])
        pause(6)
        appuie(.down, 7)
        appuie(.right)
        photo("champ-vip-page")
        appuie(.select)
        pause(3)
        photo("champ-vip")
        appuie(.select)
        pause(3)
        photo("champ-vip-clavier")
        appuie(.select, 2)
        appuie(.menu)
        pause(2)
        photo("champ-vip-retour")
        _ = relie()
        _ = lance(["MOVIX_OVERLAY": "manageProfiles", "MOVIX_EMPTY_LIBRARY": "0"])
        pause(8)
        photo("champ-profils")
        appuie(.select)
        pause(3)
        photo("champ-profil")
        appuie(.right)
        photo("champ-profil-nom")
    }

    /// Accueil d'un compte lié, rangée par rangée, puis une plateforme ouverte, et Animés.
    func testAccueil() {
        _ = relie()
        pause(20)
        photo("accueil-01")
        appuie(.down)
        pause(2)
        photo("accueil-02")
        appuie(.select)
        pause(8)
        photo("accueil-plateforme")
        appuie(.menu)
        pause(3)
        for n in 3...18 {
            appuie(.down)
            pause(n > 12 ? 5 : 3)
            photo(String(format: "accueil-%02d", n))
        }
        _ = relie(["MOVIX_SECTION": "anime"])
        pause(14)
        appuie(.down)
        pause(2)
        photo("animes-rangees")
    }

    /// Page choisie dans le menu : le focus y reste, puis → entre dans la page. Filtres : après « Effacer », le premier bouton a le focus.
    func testMenu() {
        _ = relie()
        pause(14)
        appuie(.left, 2)
        appuie(.down)
        appuie(.select)
        pause(8)
        photo("menu-choisi")
        appuie(.right)
        pause(2)
        photo("menu-page")
        let app = lance(["MOVIX_SECTION": "explore"])
        pause(8)
        guard ouvre(app, "Filtrer") else { return }
        appuie(.right)
        appuie(.select)
        appuie(.down)
        appuie(.select)
        pause(5)
        photo("menu-filtre")
        let effacer = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Effacer")).firstMatch
        appuie(.up)
        for _ in 0..<10 where !(effacer.exists && effacer.hasFocus) { appuie(.right) }
        guard effacer.exists, effacer.hasFocus else { photo("absent-Effacer"); return }
        appuie(.select)
        pause(4)
        photo("menu-filtre-efface")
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
