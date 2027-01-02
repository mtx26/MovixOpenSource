import CoreTransferable
import SwiftUI

/// Images d'un titre chez TMDB (`/movie/:id/images`, `/tv/:id/images`).
nonisolated struct TitlePictures: Decodable, Sendable {
    struct Picture: Decodable, Sendable, Hashable, Identifiable {
        var path: String
        var ratio: Double?
        var language: String?
        var width: Int?
        var average: Double?
        var count: Int?

        var id: String { path }

        private enum CodingKeys: String, CodingKey {
            case path = "file_path", ratio = "aspect_ratio", language = "iso_639_1", width, average = "vote_average", count = "vote_count"
        }

        /// Note lissée du site : trois votes à 5/10 ajoutés à chaque image.
        var score: Double { (Double(count ?? 0) * (average ?? 0) + 15) / Double((count ?? 0) + 3) }

        func url(_ size: String) -> URL? {
            // iOS ne lit pas les logos SVG ; TMDB les sert aussi en PNG.
            URL(string: "https://image.tmdb.org/t/p/\(size)\(path.replacingOccurrences(of: ".svg", with: ".png"))")
        }
    }

    enum Kind: CaseIterable, Sendable { case backdrops, posters, logos }

    var backdrops: [Picture]
    var posters: [Picture]
    var logos: [Picture]

    /// Les mieux notées d'abord, comme sur le site.
    func sorted(_ kind: Kind) -> [Picture] {
        let all = switch kind {
        case .backdrops: backdrops
        case .posters: posters
        case .logos: logos
        }
        return all.sorted { ($0.score, $0.count ?? 0, $0.width ?? 0) > ($1.score, $1.count ?? 0, $1.width ?? 0) }
    }
}

/// Image d'origine, téléchargée seulement quand la feuille de partage la demande.
private nonisolated struct PictureFile: Transferable {
    let picture: TitlePictures.Picture

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .jpeg) { try await $0.sent() }.exportingCondition { $0.picture.path.hasSuffix(".jpg") }
        FileRepresentation(exportedContentType: .png) { try await $0.sent() }.exportingCondition { !$0.picture.path.hasSuffix(".jpg") }
    }

    private func sent() async throws -> SentTransferredFile {
        guard let url = picture.url("original") else { throw URLError(.badURL) }
        let (file, response) = try await URLSession.shared.download(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        let named = URL.temporaryDirectory.appending(path: "movix-\(url.lastPathComponent)")
        try? FileManager.default.removeItem(at: named)
        try FileManager.default.moveItem(at: file, to: named)
        return SentTransferredFile(named)
    }
}

/// Arrière-plans, affiches et logos d'un titre, par langue.
struct PictureGallery: View {
    let item: MediaItem
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var pictures: TitlePictures?
    @State private var failed = false
    @State private var kind = TitlePictures.Kind.backdrops
    /// `nil` : toutes ; vide : sans texte.
    @State private var language: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let pictures {
                        let all = pictures.sorted(kind)
                        Picker("Images", selection: $kind) {
                            Text("Arrière-plans").tag(TitlePictures.Kind.backdrops)
                            Text("Affiches").tag(TitlePictures.Kind.posters)
                            Text("Logos").tag(TitlePictures.Kind.logos)
                        }
                        .pickerStyle(.segmented)
                        if !all.isEmpty { languages(all) }
                        let shown = all.filter { language == nil || ($0.language ?? "") == language }
                        if shown.isEmpty { StateView(icon: "photo", title: "Aucune image") }
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) { ForEach(shown) { cell($0) } }
                    } else if failed {
                        StateView(icon: "wifi.slash", title: "Images injoignables", action: "Réessayer") { Task { await load() } }
                    } else {
                        ProgressView().frame(maxWidth: .infinity).padding(60)
                    }
                }
                .padding(Ink.side)
            }
            .background(Ink.background)
            .navigationTitle(Text("Images"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button { dismiss() } label: { Label("Fermer", systemImage: "xmark") }.tint(.white) }
        }
        .preferredColorScheme(.dark)
        .onChange(of: kind) { language = nil }
        .task { await load() }
    }

    private func languages(_ all: [TitlePictures.Picture]) -> some View {
        let codes = Set(all.map { $0.language ?? "" })
        let named = codes.filter { !$0.isEmpty }.map { ($0, name($0)) }.sorted { $0.1.localizedCompare($1.1) == .orderedAscending }
        return Menu {
            Picker("Langue", selection: $language) {
                Text("Toutes les langues").tag(String?.none)
                if codes.contains("") { Text("Sans texte").tag(Optional("")) }
                ForEach(named, id: \.0) { Text(verbatim: $0.1).tag(Optional($0.0)) }
            }
        } label: {
            MenuLabel(language.map { $0.isEmpty ? Text("Sans texte") : Text(verbatim: name($0)) } ?? Text("Toutes les langues"))
        }
    }

    private func name(_ code: String) -> String {
        model.language.locale.localizedString(forLanguageCode: code)?.capitalized ?? code.uppercased()
    }

    private func cell(_ picture: TitlePictures.Picture) -> some View {
        Color.clear
            // Logos : des cases pareilles, le logo entier au milieu.
            .aspectRatio(kind == .logos ? 16 / 9 : max(0.4, picture.ratio ?? 1), contentMode: .fit)
            .overlay { RemoteImage(url: picture.url(kind == .backdrops ? "w780" : "w500"), maxPixel: 700, placeholder: Ink.waiting, fit: kind == .logos).padding(kind == .logos ? 12 : 0) }
            .background(Ink.waiting)
            .clipShape(RoundedRectangle(cornerRadius: Ink.corner))
            .accessibilityHidden(true)
            .overlay(alignment: .bottomTrailing) {
                ShareLink(item: PictureFile(picture: picture), preview: SharePreview(Text(verbatim: item.title))) {
                    Image(systemName: "arrow.down.to.line").font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
                        .frame(width: 44, height: 44).background(.black.opacity(0.55), in: Circle())
                }
                .padding(6)
                .accessibilityLabel(Text("Télécharger l'image"))
            }
    }

    private func load() async {
        failed = false
        do { pictures = try await model.api.get("/\(item.type.path)/\(item.id)/images", ["language": ""]) } catch {
            guard !Task.isCancelled else { return }
            failed = true
        }
    }
}
