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
        app.launchEnvironment = ["MOVIX_FAKE_ACCOUNT": "1", "MOVIX_EMPTY_LIBRARY": "1", "MOVIX_FAKE_VIDEO": video]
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
        XCUIDevice.shared.orientation = .portrait
        Thread.sleep(forTimeInterval: 2)

        app.buttons["Fermer"].firstMatch.tap()
        XCTAssertTrue(play.waitForExistence(timeout: 10))
    }
}
