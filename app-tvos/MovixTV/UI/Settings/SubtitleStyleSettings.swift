import SwiftUI

/// Réglages « Sous-titres » : aperçu sur une image du catalogue, puis taille,
/// couleur, police, fond, position et contour. Le lecteur suit le même
/// réglage (`SubtitleOverlay`) ; style par défaut = clé retirée.
struct SubtitleStyleSettingsView: View {
    @Environment(AppModel.self) private var model
    @AppStorage(SubtitleStyle.key) private var stored: String?
    @State private var backdrop: URL?

    private var style: SubtitleStyle { SubtitleStyle.decode(stored) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            preview
                .padding(.bottom, 12)
            row("Taille") {
                ForEach(Self.with(style.size, SubtitleStyle.sizes), id: \.self) { size in
                    pill(Text(verbatim: SubtitleStyle.percent(size)), selected: style.size == size) { update { $0.size = size } }
                }
            }
            row("Couleur") {
                ForEach(Self.with(style.color, SubtitleStyle.colors), id: \.self) { color in
                    pill(Text(Self.colorName(color)), selected: style.color == color) { update { $0.color = color } }
                }
            }
            row("Police") {
                ForEach(SubtitleStyle.fonts, id: \.self) { font in
                    pill(Text(Self.fontName(font)), selected: style.font == font) { update { $0.font = font } }
                }
            }
            row("Fond") {
                ForEach(Self.with(style.background, SubtitleStyle.backgrounds), id: \.self) { value in
                    pill(value == 0 ? Text("Aucun") : Text(verbatim: SubtitleStyle.percent(value)),
                         selected: style.background == value) { update { $0.background = value } }
                }
            }
            row("Position") {
                pill(Text("En bas"), selected: !style.raised) { update { $0.position = "bottom" } }
                pill(Text("Plus haut"), selected: style.raised) { update { $0.position = "raised" } }
            }
            row("Contour") {
                pill(Text("Oui"), selected: style.outline) { update { $0.outline = true } }
                pill(Text("Non"), selected: !style.outline) { update { $0.outline = false } }
            }
            Button { save(SubtitleStyle()) } label: { Text("Rétablir le style par défaut") }
                .buttonStyle(PillButtonStyle())
                .padding(.top, 12)
        }
        .task(id: model.accounts.ageLimit) { await loadBackdrop() }
    }

    /// Une image du catalogue (première rangée de l'accueil) avec une réplique d'exemple.
    private var preview: some View {
        ZStack(alignment: .bottom) {
            LinearGradient(colors: [Color(hex: 0x3A4A5C), Color(hex: 0x1C232B), Color(hex: 0x2B2118)],
                           startPoint: .top, endPoint: .bottom)
            if let backdrop {
                // Bornée : l'image, plus haute que l'aperçu, pousserait la réplique hors du cadre.
                RemoteImage(url: backdrop, maxPixel: 1280, placeholder: .clear)
                    .frame(width: SettingsLayout.width, height: 300)
            }
            SubtitleLine(text: String(localized: "On se retrouve demain à l'aube.\nEt cette fois, ne sois pas en retard.",
                                      bundle: L10n.bundle),
                         style: style, baseSize: 26)
                .padding(.horizontal, 24)
                .padding(.bottom, style.raised ? 80 : 24)
        }
        .frame(width: SettingsLayout.width, height: 300)
        .clipShape(RoundedRectangle(cornerRadius: 20))
        .animation(.easeOut(duration: 0.15), value: style)
    }

    private func loadBackdrop() async {
        guard let spec = model.registry.rows(for: .home).first,
              let found = try? await model.catalog.page(spec, page: 1) else { return }
        backdrop = found.items.lazy.compactMap { TmdbImage.backdrop($0.backdropPath) }.first
    }

    private func update(_ change: (inout SubtitleStyle) -> Void) {
        var next = style
        change(&next)
        save(next)
    }

    private func save(_ next: SubtitleStyle) {
        stored = SubtitleStyle.encode(next)
        model.settings.save(FollowedSettings(subtitles: next))
    }

    /// Valeur choisie sur le site et absente de la liste : ajoutée au bout.
    private static func with<T: Equatable>(_ current: T, _ list: [T]) -> [T] {
        list.contains(current) ? list : list + [current]
    }

    // MARK: Éléments

    private func row<Content: View>(_ name: LocalizedStringKey, @ViewBuilder content: () -> Content) -> some View {
        SettingsChoiceRow(label: name, content: content)
    }

    private func pill(_ label: Text, selected: Bool, action: @escaping () -> Void) -> some View {
        SettingsChoice(label: label, selected: selected, action: action)
    }

    static func colorName(_ id: String) -> LocalizedStringKey {
        switch id {
        case "yellow": "Jaune"
        case "cyan": "Cyan"
        case "green": "Vert"
        case "white": "Blanc"
        default: "Autre"
        }
    }

    static func fontName(_ id: String) -> LocalizedStringKey {
        switch id {
        case "atkinson": "Atkinson Hyperlegible"
        case "lexend": "Lexend"
        case "opendyslexic": "OpenDyslexic"
        case "system": "Système"
        case "serif": "Serif"
        case "monospace": "Chasse fixe"
        default: "Standard"
        }
    }
}
