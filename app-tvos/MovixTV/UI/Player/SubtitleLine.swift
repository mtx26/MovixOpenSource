import SwiftUI

/// Une réplique dans le style choisi : police, couleur, contour et fond.
/// `baseSize` est la taille à 100 %.
struct SubtitleLine: View {
    let text: String
    let style: SubtitleStyle
    var baseSize: CGFloat = 42

    private var size: CGFloat { baseSize * style.scale }

    var body: some View {
        let font = SubtitleStyle.font(style.font, size: size)
        ZStack {
            if style.outline {
                // Contour : la réplique en noir, décalée tout autour.
                let width = max(1.5, size / 20)
                ForEach(Self.outlineOffsets.indices, id: \.self) { index in
                    let offset = Self.outlineOffsets[index]
                    line(font).foregroundStyle(.black)
                        .offset(x: offset.width * width, y: offset.height * width)
                }
            }
            line(font).foregroundStyle(Color(hex: style.colorHex))
        }
        // Sans fond ni contour, une ombre douce garde le texte lisible.
        .shadow(color: .black.opacity(style.outline || style.background > 0 ? 0 : 0.9), radius: size / 12)
        .padding(.horizontal, size / 2)
        .padding(.vertical, size / 6)
        .background(.black.opacity(style.backgroundOpacity), in: RoundedRectangle(cornerRadius: size / 6))
    }

    private func line(_ font: Font) -> some View {
        Text(verbatim: text)
            .font(font)
            .multilineTextAlignment(.center)
            .lineSpacing(size * 0.1)
    }

    private static let outlineOffsets: [CGSize] = [
        CGSize(width: -1, height: -1), CGSize(width: 0, height: -1), CGSize(width: 1, height: -1),
        CGSize(width: -1, height: 0), CGSize(width: 1, height: 0),
        CGSize(width: -1, height: 1), CGSize(width: 0, height: 1), CGSize(width: 1, height: 1),
    ]
}

nonisolated extension SubtitleStyle {
    static func percent(_ value: Int) -> String {
        value.formatted(.percent.scale(1).locale(L10n.locale))
    }

    /// Police d'un id de `fonts` : celle de l'appli par défaut, une police de
    /// lisibilité embarquée, ou une police du système.
    static func font(_ id: String, size: CGFloat) -> Font {
        if let name = embeddedFontName(id) { return .custom(name, fixedSize: size) }
        return switch id {
        case "system": .system(size: size, weight: .semibold)
        case "serif": .system(size: size, weight: .semibold, design: .serif)
        case "monospace": .system(size: size, weight: .semibold, design: .monospaced)
        default: .custom(Theme.FontName.bodySemiBold, fixedSize: size)
        }
    }
}
