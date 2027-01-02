import SwiftUI

/// Couleurs de l'appli iPhone : celles de la page de style de Movix, fond noir.
enum Ink {
    static let background = Color.black
    static let card = Color(hex: 0x1F1F1F)
    static let line = Color.white.opacity(0.1)
    static let muted = Color(hex: 0xA1A1AA)
    static let soft = Color(hex: 0xD4D4D8)
    static let star = Color(hex: 0xFACC15)
    static let vip = Color(hex: 0xFBBF24)
    /// Image pas encore chargée.
    static let waiting = Color(hex: 0x1A1A1A)
    /// Bord gauche et droit de toutes les pages.
    static let side: CGFloat = 12
    static let corner: CGFloat = 12
    /// Grands boutons ; les cartes gardent `corner`.
    static let button: CGFloat = 14
    /// Hauteur de la barre d'onglets, pour poser la vidéo réduite au-dessus.
    static let tabBar: CGFloat = 84
}

/// Bouton plein : rouge pour l'action principale, gris sinon.
struct WideButtonStyle: ButtonStyle {
    var primary = true
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var calm

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(.white)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .frame(maxWidth: .infinity, minHeight: 50)
            .padding(.horizontal, 12)
            .background(primary ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(.white.opacity(0.1)), in: RoundedRectangle(cornerRadius: Ink.button))
            .overlay { if !primary { RoundedRectangle(cornerRadius: Ink.button).stroke(Ink.line) } }
            .opacity(enabled ? (configuration.isPressed ? 0.7 : 1) : 0.45)
            .scaleEffect(configuration.isPressed && !calm ? 0.95 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// « À voir », à côté du bouton principal d'un titre proposé.
struct WatchlistButton: View {
    let item: MediaItem
    @Environment(AppModel.self) private var model

    var body: some View {
        let listed = model.isInWatchlist(item)
        Button { model.toggleWatchlist(item) } label: { Label("À voir", systemImage: listed ? "checkmark" : "plus") }
            .buttonStyle(WideButtonStyle(primary: false))
            .accessibilityAddTraits(listed ? .isSelected : [])
    }
}

/// Retour visuel au toucher, sans habillage.
struct PressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var calm

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.7 : 1)
            .scaleEffect(configuration.isPressed && !calm ? 0.95 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// Bouton rond de l'en-tête d'une page.
struct RoundButton: View {
    let title: LocalizedStringKey
    let icon: String
    var on = false
    var badge = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .background(on ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(.ultraThinMaterial), in: Circle())
                .overlay(Circle().stroke(Ink.line))
                .overlay(alignment: .topTrailing) {
                    if badge { Circle().fill(Theme.accent).frame(width: 9, height: 9).offset(x: -9, y: 10) }
                }
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(Text(title))
    }
}

/// Choix parmi plusieurs (onglets, filtres) : le choisi est rouge plein.
struct Chip: View {
    let label: Text
    var icon: String?
    var selected = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                if let icon { Image(systemName: icon) }
                label.lineLimit(1)
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .frame(minHeight: 40)
            .background(selected ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Ink.card), in: RoundedRectangle(cornerRadius: 10))
            .overlay { if !selected { RoundedRectangle(cornerRadius: 10).stroke(Ink.line) } }
            .contentShape(.rect)
        }
        .buttonStyle(PressStyle())
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Bouton qui ouvre un menu d'Apple : le choix en cours, sur une ligne.
struct MenuLabel: View {
    let title: Text

    init(_ title: Text) { self.title = title }

    var body: some View {
        HStack(spacing: 7) {
            title.lineLimit(1)
            Image(systemName: "chevron.up.chevron.down").font(.caption)
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(.white)
        .padding(.horizontal, 14)
        .frame(minHeight: 40)
        .background(Ink.card, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Ink.line))
        .contentShape(.rect)
    }
}

/// Rangée de choix qui défile jusqu'aux bords de l'écran.
struct ChipRow<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) { content }.padding(.horizontal, Ink.side).padding(.vertical, 2)
        }
    }
}

/// Onglets d'une fiche : le choisi est souligné en rouge.
struct TabRow<Value: Hashable>: View {
    let values: [Value]
    let selected: Value
    let label: (Value) -> Text
    let action: (Value) -> Void

    var body: some View {
        ScrollViewReader { scroll in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 22) {
                    ForEach(values, id: \.self) { value in
                        let on = value == selected
                        Button { action(value) } label: {
                            label(value).font(.subheadline.weight(.semibold)).foregroundStyle(on ? .white : Ink.muted)
                                .frame(minHeight: 46)
                                .overlay(alignment: .bottom) { if on { Capsule().fill(Theme.accent).frame(height: 3) } }
                                .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(on ? .isSelected : [])
                        .id(value)
                    }
                }
                .padding(.horizontal, Ink.side)
            }
            .onChange(of: selected) { withAnimation { scroll.scrollTo(selected, anchor: .center) } }
        }
        .overlay(alignment: .bottom) { Ink.line.frame(height: 0.5) }
    }
}

/// Petite étiquette (« FILM », « 2026 », « 12+ »).
struct Tag: View {
    let text: Text
    var icon: String?
    var color: Color = .white

    var body: some View {
        HStack(spacing: 4) {
            if let icon { Image(systemName: icon).font(.system(size: 10, weight: .bold)) }
            text.textCase(.uppercase)
        }
        .font(.system(size: 10, weight: .bold))
        .foregroundStyle(color)
        .padding(.horizontal, 9)
        .frame(minHeight: 24)
        .background(color == .white ? Color.black.opacity(0.75) : color.opacity(0.18), in: Capsule())
        .overlay(Capsule().stroke(color.opacity(color == .white ? 0.18 : 0.5)))
    }
}

/// Carré d'un menu (Explorer, Profil).
struct Tile: View {
    let title: LocalizedStringKey
    let icon: String
    var count: Int?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Image(systemName: icon).font(.system(size: 20, weight: .medium)).frame(height: 24)
                    Spacer()
                    if let count, count > 0 { Text(verbatim: "\(count)").font(.subheadline).foregroundStyle(Ink.muted) }
                }
                Text(title).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .foregroundStyle(.white)
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Ink.card, in: RoundedRectangle(cornerRadius: Ink.corner))
        }
        .buttonStyle(PressStyle())
    }
}

/// Une grille paresseuse laissait des rangées vides après un aller-retour dans la page.
private struct TwoColumns: Layout {
    private let gap: CGFloat = 12

    private func heights(_ views: Subviews, _ width: CGFloat) -> [CGFloat] {
        stride(from: 0, to: views.count, by: 2).map { first in
            views[first..<min(first + 2, views.count)].map { $0.sizeThatFits(.init(width: width, height: nil)).height }.max() ?? 0
        }
    }

    private func column(_ width: CGFloat) -> CGFloat { max(0, (width - gap) / 2) }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.replacingUnspecifiedDimensions().width
        let rows = heights(subviews, column(width))
        return CGSize(width: width, height: rows.reduce(0, +) + gap * CGFloat(max(0, rows.count - 1)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let width = column(bounds.width)
        var y = bounds.minY
        for (row, height) in heights(subviews, width).enumerated() {
            for index in row * 2..<min(row * 2 + 2, subviews.count) {
                subviews[index].place(at: CGPoint(x: bounds.minX + CGFloat(index % 2) * (width + gap), y: y), proposal: .init(width: width, height: height))
            }
            y += height + gap
        }
    }
}

/// Deux colonnes de carrés.
struct TileGrid<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        TwoColumns { content }
    }
}

struct BlockTitle: View {
    let text: Text

    init(_ key: LocalizedStringKey) { text = Text(key) }
    init(verbatim: String) { text = Text(verbatim: verbatim) }

    var body: some View {
        text.font(.title3.bold()).foregroundStyle(.white).accessibilityAddTraits(.isHeader)
    }
}

/// Place d'un bloc pas encore chargé, traversée par un reflet.
struct WaitingBlock: View {
    var corner = Ink.corner
    @Environment(\.accessibilityReduceMotion) private var calm
    @State private var passed = false

    var body: some View {
        RoundedRectangle(cornerRadius: corner).fill(Ink.waiting)
            .overlay {
                if !calm {
                    GeometryReader { area in
                        LinearGradient(colors: [.clear, Color(hex: 0x2A2A2A), .clear], startPoint: .leading, endPoint: .trailing)
                            .offset(x: passed ? area.size.width : -area.size.width)
                            .onAppear { withAnimation(.linear(duration: 1.5).repeatForever(autoreverses: false)) { passed = true } }
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: corner))
    }
}

/// Attente, panne ou page vide : le même écran partout.
struct StateView: View {
    var icon: String?
    let title: LocalizedStringKey
    var detail: LocalizedStringKey?
    /// La page vient du serveur Movix : avec internet, c'est lui qui est en panne.
    var movix = false
    var action: LocalizedStringKey?
    var perform: () -> Void = {}

    private var advice: LocalizedStringKey? {
        if let detail { return detail }
        guard icon == "wifi.slash" else { return nil }
        return movix && EncryptedDns.shared.online ? "Le serveur Movix ne répond pas. Réessaie dans un instant." : "Vérifie ta connexion, puis réessaie."
    }

    var body: some View {
        VStack(spacing: 12) {
            if let icon { Image(systemName: icon).font(.system(size: 24)).foregroundStyle(Ink.soft).frame(width: 56, height: 56).background(.white.opacity(0.1), in: Circle()).accessibilityHidden(true) }
            Text(title).font(.headline)
            if let advice { Text(advice).font(.subheadline).foregroundStyle(Ink.muted) }
            if let action {
                Button(action: perform) { Text(action) }
                    .buttonStyle(WideButtonStyle())
                    .frame(maxWidth: 220)
                    .padding(.top, 8)
            }
        }
        .multilineTextAlignment(.center)
        .padding(32)
        .frame(maxWidth: .infinity)
    }
}

/// Page ordinaire : fond noir, grand titre.
struct Page<Content: View>: View {
    let title: LocalizedStringKey
    var subtitle: Text?
    /// Première page d'un onglet : le titre prend la place du bouton Retour.
    var root = false
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if let subtitle { subtitle.font(.subheadline).foregroundStyle(Ink.muted).padding(.horizontal, Ink.side) }
                content
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 4)
            .padding(.bottom, 24)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Ink.background)
        .navigationTitle(Text(title))
        .toolbarTitleDisplayMode(root ? .inlineLarge : .large)
    }
}

/// Progression d'une lecture, en bas d'une image ou d'un bouton.
struct WatchBar: View {
    let ratio: Double
    var color: Color = Theme.accent

    var body: some View {
        GeometryReader { area in
            Rectangle().fill(.white.opacity(0.28))
            Rectangle().fill(color).frame(width: area.size.width * min(max(ratio, 0), 1))
        }
        .frame(height: 4)
        .accessibilityHidden(true)
    }
}

extension View {
    /// Champ de saisie posé dans une page : coins de 8 px, contour blanc pendant la saisie.
    func fieldBox() -> some View { modifier(FieldBox()) }
}

private struct FieldBox: ViewModifier {
    @FocusState private var typing: Bool

    func body(content: Content) -> some View {
        content
            .focused($typing)
            .padding(.horizontal, 14).frame(minHeight: 48)
            .background(Color(hex: 0x2A2A2A), in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(typing ? .white : Ink.line))
    }
}
