import SwiftUI

/// Repère de `seek.vtt` : la case d'une planche qui montre ce moment.
nonisolated struct SeekCue: Equatable, Sendable {
    var start: Double
    var url: URL
    var box: CGRect

    /// Repères triés, mêmes règles que `parseSpriteVtt` du site : une planche d'un autre hôte est ignorée.
    static func list(_ text: String, base: URL) -> [SeekCue] {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        return zip(lines, lines.dropFirst()).compactMap { timing, target -> SeekCue? in
            guard let arrow = timing.range(of: " --> "), let start = seconds(timing[..<arrow.lowerBound]),
                  let mark = target.range(of: "#xywh=", options: .backwards),
                  let url = URL(string: String(target[..<mark.lowerBound]), relativeTo: base)?.absoluteURL,
                  url.scheme == base.scheme, url.host() == base.host(), url.port == base.port else { return nil }
            let box = target[mark.upperBound...].split(separator: ",").compactMap { Int($0) }
            guard box.count == 4, box[2] > 0, box[3] > 0 else { return nil }
            return SeekCue(start: start, url: url, box: CGRect(x: box[0], y: box[1], width: box[2], height: box[3]))
        }.sorted { $0.start < $1.start }
    }

    /// Le dernier repère commencé ; avant le premier, le premier.
    static func at(_ time: Double, in cues: [SeekCue]) -> SeekCue? { cues.last { $0.start <= time } ?? cues.first }

    private static func seconds(_ text: Substring) -> Double? {
        let parts = text.replacing(",", with: ".").split(separator: ":").map { Double($0) }
        guard (2...3).contains(parts.count), !parts.contains(nil) else { return nil }
        return parts.reduce(0) { $0 * 60 + ($1 ?? 0) }
    }
}

/// Images du film pendant qu'on avance. Seul Vodix en publie, à côté de son manifeste.
@Observable
final class SeekPreview {
    private(set) var image: CGImage?

    @ObservationIgnored private var file: URL?
    @ObservationIgnored private var headers: [String: String] = [:]
    @ObservationIgnored private var cues: [SeekCue]?
    /// Planches décodées, la plus récente en dernier. Une seule prend des dizaines de Mo : pas plus de trois.
    @ObservationIgnored private var sheets: [(url: URL, image: CGImage)] = []
    @ObservationIgnored private var loading: Task<Void, Never>?
    @ObservationIgnored private var wanted = 0.0

    /// Autre source : tout ce qui venait de la précédente est oublié.
    func open(_ source: PlaybackSource?) {
        let next = source.flatMap { $0.provider == .vodix ? $0.streamUrl.flatMap(URL.init(string:)) : nil }.flatMap { URL(string: "seek.vtt", relativeTo: $0)?.absoluteURL }
        open(next, headers: source?.headers ?? [:])
    }

    func open(_ file: URL?, headers: [String: String]) {
        guard file != self.file else { return }
        loading?.cancel()
        (self.file, self.headers, cues, sheets, loading, image) = (file, headers, nil, [], nil, nil)
    }

    /// Image de ce moment, tout de suite si sa planche est là. `nil` : le doigt est levé.
    func show(_ time: Double?) {
        guard let time else { return image = nil }
        wanted = time
        if !draw(), loading == nil, file != nil { loading = Task { await load() } }
    }

    /// Faux : il manque la planche de ce moment.
    private func draw() -> Bool {
        guard let cues else { return false }
        guard let cue = SeekCue.at(wanted, in: cues) else { return true }
        guard let sheet = sheets.first(where: { $0.url == cue.url }) else { return false }
        image = sheet.image.cropping(to: cue.box)
        return true
    }

    private func load() async {
        defer { if !Task.isCancelled { loading = nil } }
        if cues == nil, let file {
            let data = await fetch(file)
            guard !Task.isCancelled else { return }
            // Pas d'images pour cette vidéo : on n'insiste pas.
            cues = data.map { SeekCue.list(String(decoding: $0, as: UTF8.self), base: file) } ?? []
        }
        // Le doigt a pu passer à une autre planche pendant le chargement.
        while let cues, let cue = SeekCue.at(wanted, in: cues), !draw() {
            let sheet = await fetch(cue.url).flatMap(UIImage.init(data:))?.byPreparingForDisplay()?.cgImage
            guard !Task.isCancelled, let sheet else { return }
            sheets = sheets.suffix(2) + [(cue.url, sheet)]
        }
    }

    private func fetch(_ url: URL) async -> Data? {
        var request = URLRequest(url: url)
        for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }
        guard let (data, response) = try? await URLSession.shared.data(for: request) else { return nil }
        return (response as? HTTPURLResponse).map { $0.statusCode == 200 } ?? true ? data : nil
    }
}

/// L'image au-dessus de la barre, sous le doigt.
struct SeekBubble: View {
    static let width: CGFloat = 176
    let image: CGImage
    let time: Double

    var body: some View {
        VStack(spacing: 5) {
            Image(decorative: image, scale: 1).resizable().scaledToFill()
                .frame(width: Self.width, height: 99)
                .clipShape(.rect(cornerRadius: 10))
                .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(.white, lineWidth: 2) }
            Text(verbatim: clock(time)).font(.subheadline.bold().monospacedDigit()).shadow(radius: 3)
        }
    }
}
