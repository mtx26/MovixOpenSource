import Foundation

/// Ce que le lecteur propose maintenant, en un bouton ou deux. Mêmes règles sur la télé et sur l'iPhone ;
/// chacun dessine le sien.
enum PlayerPrompt: Equatable {
    case vote, cancelPause, rejoin, retryParty
    case stopWaiting(PartyMember)
    case skip(MediaSegment)
    /// Fin d'épisode. `counting` : décompte en cours ; `credits` : générique gardé, qui peut encore se passer.
    case next(counting: Bool, credits: MediaSegment?)
}

extension PlayerController {
    var prompt: PlayerPrompt? {
        if let party = model.party {
            if party.voting { return .vote }
            if party.canCancelPause { return .cancelPause }
            if party.gap != nil { return .rejoin }
            if let member = party.skippable.first { return .stopWaiting(member) }
        }
        // Rien à passer : la lecture est celle du salon.
        if guided, model.party?.canControl != true { return nil }
        // La fin d'un film a ses propres boutons.
        if filmShown { return nil }
        let segment = PlaybackRules.activeSegment(segments, at: position).flatMap { skipSettings.offers($0, at: position) ? $0 : nil }
        if let segment, guided || !(PlaybackRules.isClosing(segment, duration: duration) && next != nil && !looping) { return .skip(segment) }
        if !guided, !looping, next != nil, nextOffered || PlaybackRules.nearEnd(segments, at: position, duration: duration, settings: nextContent) {
            return .next(counting: nextUp.countdown != nil, credits: nextUp.creditsKept ? segment : nil)
        }
        return model.partyLost != nil ? .retryParty : nil
    }

    /// Fiche de l'épisode suivant, sans ce que l'anti-spoil masque.
    var nextEpisode: Episode? {
        guard let next else { return nil }
        let watched = Library.watchedEpisodes(libraryValues, target.request.tmdbId)
        return seasonEpisodes[next.season]?.first { $0.number == next.episode }.map {
            // Le nom d'anime-sama (« Episode 62 ») ne dévoile rien.
            target.request.isAnimeMode ? $0 : AntiSpoiler.read(libraryValues).maskedNext($0, watched: watched.contains("S\(next.season)E\(next.episode)"))
        }
    }
}

extension SegmentKind {
    @MainActor var skipLabel: String {
        switch self {
        case .intro: String(localized: "Passer l'intro", bundle: L10n.bundle)
        case .recap: String(localized: "Passer le résumé", bundle: L10n.bundle)
        case .preview: String(localized: "Passer l'aperçu", bundle: L10n.bundle)
        case .outro, .credits: String(localized: "Passer le générique", bundle: L10n.bundle)
        }
    }
}
