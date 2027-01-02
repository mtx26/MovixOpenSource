import AVFoundation
import SwiftUI

/// Feuille du lecteur : sources, langue, sous-titres, réglages, épisodes ou salon.
struct PlayerSheet: View {
    let deck: PlayerDeck
    let panel: PlayerPanel
    @Environment(\.dismiss) private var dismiss

    private var title: LocalizedStringKey {
        switch panel {
        case .sources: "Changer de source"
        case .audio: "Audio"
        case .subtitles: "Sous-titres"
        case .settings: "Paramètres"
        case .episodes: "Épisodes"
        case .party: "WatchParty"
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                switch panel {
                case .sources: SourceList(controller: deck.controller) { dismiss() }
                case .audio: AudioList(controller: deck.controller)
                case .subtitles: SubtitleList(controller: deck.controller)
                case .settings: PlayerSettings(deck: deck)
                case .episodes: ScrollView { EpisodeList(controller: deck.controller) { dismiss() }.padding(Ink.side) }
                case .party: PartySheet(controller: deck.controller)
                }
            }
            .scrollContentBackground(.hidden)
            .navigationTitle(Text(title))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }.accessibilityLabel(Text("Fermer")).tint(.white)
                }
            }
        }
        .tint(Theme.accent)
        .presentationDetents([.medium, .large])
        .presentationBackground(Ink.card)
    }
}

/// Une ligne qu'on choisit : texte, précision, coche.
struct PickRow: View {
    let title: Text
    var detail: Text?
    var icon: String?
    var chosen = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                if let icon { Image(systemName: icon).foregroundStyle(Ink.star) }
                VStack(alignment: .leading, spacing: 2) {
                    title.foregroundStyle(.white)
                    if let detail { detail.font(.footnote).foregroundStyle(Ink.muted) }
                }
                Spacer(minLength: 8)
                if chosen { Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(Theme.accent) }
            }
            .contentShape(.rect)
        }
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }
}

private struct SourceList: View {
    let controller: PlayerController
    let onPick: () -> Void

    var body: some View {
        // L'avancement des extractions et des mesures ne s'annonce que par les menus.
        let _ = controller.menus.revision
        let quality = controller.quality.results
        let check = PlayerMenuRules.checkRow(progress: controller.quality.progress, results: quality)
        let device = controller.deviceRows(), onDevice = Set(device.map(\.id))
        let groups = PlayerMenuRules.groups(controller.sources.filter { !$0.extracted } + device, limit: PlaybackSettings.maxQuality())
        let best = QualityCheck.best(quality)
        List {
            SwiftUI.Section {
                PickRow(title: Text(verbatim: check.title), detail: Text(verbatim: check.subtitle), icon: "sparkle.magnifyingglass", action: controller.checkQuality)
            }
            ForEach(groups, id: \.provider) { group in
                SwiftUI.Section {
                    ForEach(group.sources) { row($0, onDevice.contains($0.id), quality, best) }
                } header: { Text(verbatim: "\(group.provider.label) (\(group.sources.count))") }
            }
        }
        .overlay { if groups.isEmpty { StateView(icon: "server.rack", title: "Aucune source pour l'instant") } }
    }

    private func row(_ source: PlaybackSource, _ device: Bool, _ quality: [String: QualityResult], _ best: Set<String>) -> some View {
        let extraction: ExtractionState? = controller.extractingId == source.id ? .running : device ? controller.extractions.state(source) : nil
        // Pendant une extraction, la mesure d'avant ne vaut plus.
        let result = extraction == .running && !source.playable ? nil : quality[source.id]
        let note = PlayerMenuRules.note(result: result, extraction: extraction, playable: source.playable, failed: controller.failedIds.contains(source.id))
        let isBest = best.contains(source.id)
        let detail = [device ? String(localized: "Extraction sur l'iPhone", bundle: L10n.bundle) : String(localized: "Serveur Movix", bundle: L10n.bundle), isBest ? String(localized: "Meilleure qualité", bundle: L10n.bundle) : nil].compactMap(\.self).joined(separator: " · ")
        return PickRow(title: Text(verbatim: PlayerMenuRules.title(source, device: device, result: result, note: note, grouped: true)),
                       detail: Text(verbatim: detail), icon: isBest ? "star.fill" : nil, chosen: source.id == controller.current?.id) {
            controller.select(source)
            onPick()
        }
    }
}

/// Langues contenues dans la source lue.
private struct AudioList: View {
    let controller: PlayerController
    @Environment(AppModel.self) private var model
    @State private var group: AVMediaSelectionGroup?
    @State private var audio: Int?

    var body: some View {
        let _ = controller.menus.revision
        List {
            SwiftUI.Section {
                if let group, group.options.count > 1 {
                    ForEach(group.options.indices, id: \.self) { index in
                        PickRow(title: Text(verbatim: group.options[index].displayName(with: model.language.locale)), chosen: index == audio) { choose(index) }
                    }
                } else {
                    PickRow(title: controller.subtitles.version.label.map { Text(verbatim: $0) } ?? Text("Audio"), chosen: true) {}
                }
            } footer: { Text("Pour une autre langue, change de source.") }
        }
        .task(id: controller.current?.id) {
            guard let item = controller.player.currentItem, let found = try? await item.asset.loadMediaSelectionGroup(for: .audible) else { return group = nil }
            group = found
            audio = item.currentMediaSelection.selectedMediaOption(in: found).flatMap(found.options.firstIndex(of:))
        }
    }

    /// Le contrôleur voit le changement et retient la langue, comme depuis le menu du système sur la télé.
    private func choose(_ index: Int) {
        guard let group, let item = controller.player.currentItem else { return }
        audio = index
        item.select(group.options[index], in: group)
    }
}

private struct SubtitleList: View {
    let controller: PlayerController
    @Environment(AppModel.self) private var model

    private var subtitles: SubtitleController { controller.subtitles }

    var body: some View {
        let _ = controller.menus.revision
        let found = Set(subtitles.searched.map(\.url))
        let own = subtitles.tracks.filter { $0.embeddedIndex != nil || !found.contains($0.url) }
        let online = SubtitleController.shortlist(subtitles.searched)
        List {
            // En premier : sous une longue liste de langues, personne ne le trouve.
            SwiftUI.Section { NavigationLink { SettingsDestination(page: .subtitles) } label: { Label("Style du texte", systemImage: "textformat.size") } }
            SwiftUI.Section {
                PickRow(title: Text("Désactivés"), chosen: subtitles.selected == nil) { subtitles.choose(nil) }
                ForEach(Array(own.enumerated()), id: \.offset) { track($1) }
            }
            if subtitles.selected != nil, subtitles.selected?.embeddedIndex == nil { adjust }
            if !online.isEmpty { SwiftUI.Section("En ligne") { ForEach(Array(online.enumerated()), id: \.offset) { track($1) } } }
        }
    }

    private func track(_ track: SubtitleTrack) -> some View {
        PickRow(title: Text(verbatim: SubtitleController.title(track)), detail: track.source.map { Text(verbatim: $0) }, chosen: track == subtitles.selected) { subtitles.choose(track) }
    }

    private var adjust: some View {
        SwiftUI.Section {
            Stepper(value: Binding(get: { subtitles.delay }, set: { subtitles.setDelay($0) }), in: -Subtitles.maxDelay...Subtitles.maxDelay, step: 0.5) {
                LabeledContent("Synchro", value: SubtitleController.delayLabel(subtitles.delay, locale: model.language.locale))
            }
            if subtitles.canTranslate, let language = subtitles.selected?.lang {
                Picker("Traduire", selection: Binding(get: { subtitles.translation?.language }, set: { subtitles.chooseTranslation($0) })) {
                    Text("Texte d'origine").tag(String?.none)
                    ForEach(SubtitleController.translationLanguages(track: language), id: \.self) { code in
                        Text(verbatim: model.language.locale.localizedString(forLanguageCode: code)?.capitalized ?? code).tag(Optional(code))
                    }
                }
                if subtitles.translation?.running == true { Label("Traduction en cours…", systemImage: "translate").foregroundStyle(Ink.muted) }
            }
        } footer: { Text("Plus : les sous-titres arrivent plus tard. Moins : plus tôt.") }
    }
}

/// Ce qui n'a pas déjà son bouton à côté : ni la langue, ni les sous-titres, ni la vitesse.
private struct PlayerSettings: View {
    let deck: PlayerDeck
    @Environment(AppModel.self) private var model
    @State private var autoplay = PlaybackSettings.autoplayNext()
    @State private var resetting = false

    private var controller: PlayerController { deck.controller }

    var body: some View {
        let _ = controller.menus.revision
        Form {
            if !controller.imageLevels.isEmpty {
                Picker("Qualité", selection: Binding(get: { controller.imageLevel?.id }, set: { id in controller.chooseImage(controller.imageLevels.first { $0.id == id }) })) {
                    Text("Auto").tag(Int?.none)
                    ForEach(controller.imageLevels) { Text(verbatim: $0.label).tag(Optional($0.id)) }
                }
            }
            Picker("Format", selection: Binding(get: { deck.fills }, set: { deck.fills = $0 })) {
                Text("Ajuster").tag(false)
                Text("Remplir").tag(true)
            }
            Toggle("Enchaîner l'épisode suivant", isOn: Binding(get: { autoplay }, set: {
                autoplay = $0
                PlaybackSettings.setAutoplayNext($0)
                model.settings.save(FollowedSettings(autoplay: $0))
            }))
            if !controller.inParty {
                Toggle("Lecture en boucle", isOn: Binding(get: { deck.loops }, set: { deck.loops = $0 }))
                SwiftUI.Section {
                    Button("Réinitialiser la progression") { restart([controller.target.progressKey]) }
                } footer: { Text("Remet la lecture au début pour ce film ou cet épisode.") }
                if controller.target.request.isTv {
                    SwiftUI.Section {
                        Button("Réinitialiser toute la série", role: .destructive) { resetting = true }
                    } footer: { Text("Chaque épisode repartira du début.") }
                }
            }
        }
        .alert("Réinitialiser toute la série ?", isPresented: $resetting) {
            Button("Annuler", role: .cancel) {}
            Button("Réinitialiser", role: .destructive) { restart(Library.seriesProgressKeys(model.store.values, tvId: controller.target.request.tmdbId)) }
        } message: { Text("La progression de tous les épisodes est effacée.") }
    }

    private func restart(_ keys: [String]) {
        model.store.setAll(Dictionary(uniqueKeysWithValues: keys.map { ($0, String?.none) }))
        deck.seek(to: 0)
        controller.show(String(localized: "Progression effacée", bundle: L10n.bundle))
    }
}

extension Library {
    /// Progression de tous les épisodes d'une série ; une autre série dont le numéro commence pareil n'y est pas.
    nonisolated static func seriesProgressKeys(_ values: [String: String], tvId: Int) -> [String] {
        values.keys.filter { $0.hasPrefix("progress_tv_\(tvId)_s") }
    }
}
