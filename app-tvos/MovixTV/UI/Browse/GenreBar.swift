import SwiftUI

/// Pastilles de genres au-dessus de la bannière. `nil` : « Tout », les rangées habituelles.
struct GenreBar: View {
    static let height: CGFloat = 128

    let page: BrowsePage
    @Binding var genre: Int?

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                chip(nil, "Tout")
                ForEach(GenrePages.genres(page), id: \.self) { id in
                    if let name = Self.name(id) { chip(id, name) }
                }
            }
            .padding(.leading, Theme.Layout.contentLeading)
            .padding(.trailing, 80)
            .padding(.vertical, 12)
        }
        .scrollClipDisabled()
        .padding(.top, 28)
        .frame(height: Self.height, alignment: .top)
        // Voile : les pastilles restent lisibles sur une image claire.
        .background(LinearGradient(colors: [Theme.background.opacity(0.78), Theme.background.opacity(0)], startPoint: .top, endPoint: .bottom))
        .focusSection()
    }

    private func chip(_ id: Int?, _ name: LocalizedStringKey) -> some View {
        Button { genre = id } label: { Text(name) }
            .buttonStyle(PillButtonStyle(selected: genre == id))
    }

    /// Mêmes noms que sur Android TV et LG : ceux de TMDB restent en partie en anglais.
    private static func name(_ id: Int) -> LocalizedStringKey? {
        switch id {
        case 28: "Action"
        case 12: "Aventure"
        case 35: "Comédie"
        case 18: "Drame"
        case 27: "Horreur"
        case 53: "Thriller"
        case 878: "Science-fiction"
        case 10749: "Romance"
        case 16: "Animation"
        case 80: "Policier"
        case 14: "Fantastique"
        case 10751: "Famille"
        case 9648: "Mystère"
        case 99: "Documentaire"
        case 10752: "Guerre"
        case 36: "Histoire"
        case 10402: "Musique"
        case 37: "Western"
        case 10759: "Action et aventure"
        case 10765: "SF et fantastique"
        case 10762: "Jeunesse"
        case 10764: "Téléréalité"
        case 10766: "Feuilleton"
        case 10768: "Guerre et politique"
        default: nil
        }
    }
}
