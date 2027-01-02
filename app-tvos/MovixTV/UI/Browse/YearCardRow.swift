import SwiftUI

/// « Ton année sur Movix est prête », au-dessus de « Reprendre ».
struct YearCardRow: View {
    static let rowID = "year"
    static let open = "year|open"
    private static let close = "year|close"

    let year: Int
    let posters: [String]
    var focus: FocusState<String?>.Binding
    let onClose: () -> Void
    @Environment(Router.self) private var router
    @Environment(\.rootFocus) private var rootFocus

    var body: some View {
        HStack(spacing: 24) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Mon année \(String(year))").font(Theme.body(24, weight: .semibold)).foregroundStyle(Theme.accent)
                Text("Ton année sur Movix est prête").font(Theme.display(38)).foregroundStyle(Theme.text)
                Text("Ton temps passé, ton n° 1, tes genres.").font(Theme.body(25)).foregroundStyle(Theme.textMuted)
                HStack(spacing: Theme.Layout.buttonSpacing) {
                    Button { router.path.append(.explore(.year)) } label: { Label("Voir mon année", systemImage: "play.fill") }
                        .focused(focus, equals: Self.open)
                        .prefersRootFocus(true, in: rootFocus)
                    Button(action: onClose) { Label("Ne plus afficher", systemImage: "xmark") }
                        .focused(focus, equals: Self.close)
                }
                .buttonStyle(PillButtonStyle())
                .padding(.top, 16)
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            // Plus hautes que la carte, et décalées : elles dépassent en haut et en bas.
            ForEach(Array(posters.enumerated()), id: \.element) { index, path in
                RemoteImage(url: TmdbImage.poster(path), maxPixel: 276)
                    .frame(width: Theme.Layout.poster.width, height: Theme.Layout.poster.height)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.Layout.cornerRadius))
                    .offset(y: [28, 0, 42][index % 3])
            }
            .accessibilityHidden(true)
        }
        .padding(.horizontal, 48)
        .frame(height: 250)
        .background(Theme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 28))
        .padding(.leading, Theme.Layout.contentLeading)
        .padding(.trailing, Theme.Layout.pageTrailing)
        .rowFocus(focus, [Self.open, Self.close])
    }
}
