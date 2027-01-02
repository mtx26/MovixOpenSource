import AVFoundation
import Observation

/// Titre gardé sur l'iPhone, pour le regarder sans connexion.
struct Download: Codable, Identifiable, Hashable {
    enum State: String, Codable { case loading, ready, failed }

    /// Nom de la tâche du système : un nouvel essai du même titre en prend un autre.
    var id = UUID().uuidString
    /// Titre et profil.
    var key: String
    var type: MediaType
    var tmdbId: Int
    var season: Int?
    var episode: Int?
    var anime: Bool?
    var title: String
    var episodeTitle: String?
    var backdropPath: String?
    /// Version et qualité de la source gardée.
    var source: String
    /// Profil qui l'a gardé, et sa restriction d'âge à ce moment.
    var profile: String
    var limit: Int
    var state = State.loading
    var ratio = 0.0
    /// Place du fichier : elle survit aux mises à jour de l'appli.
    var place: Data?
    /// Lue par le relais de l'appli : le téléchargement s'arrête si elle est quittée.
    var needsApp = false

    var target: PlayTarget {
        PlayTarget(request: PlayRequest(type: type, tmdbId: tmdbId, season: season, episode: episode, anime: anime),
                   title: title, backdropPath: backdropPath, episodeTitle: episodeTitle)
    }

    /// Un profil ne voit que les siens, et plus rien si sa limite est devenue plus stricte depuis.
    func isOpen(profile: String, limit now: Int?) -> Bool {
        guard profile == self.profile, let now else { return false }
        return now == limit || !ParentalRules.loosens(from: now, to: limit)
    }
}

/// Téléchargements : HLS par le système, fichier simple par une session d'arrière-plan.
@Observable
final class DownloadStore: NSObject {
    static let shared = DownloadStore()

    private(set) var items: [Download] = []
    /// À appeler quand le système a réveillé l'appli pour un téléchargement fini.
    @ObservationIgnored var onEventsHandled: [String: () -> Void] = [:]
    @ObservationIgnored private var streams: AVAssetDownloadURLSession?
    @ObservationIgnored private var files: URLSession?
    /// Progression écrite sur le disque au plus une fois par pour cent.
    @ObservationIgnored private var savedRatio: [String: Double] = [:]

    static let streamsId = "movix.downloads.hls", filesId = "movix.downloads.files"

    private static var folder: URL {
        var url = URL.applicationSupportDirectory.appending(path: "Downloads", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        // Trop gros pour la sauvegarde iCloud.
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
        return url
    }

    private static var index: URL { folder.appending(path: "index.json") }

    /// Au lancement de l'appli : reprend la liste et les téléchargements en cours.
    func start() {
        guard files == nil else { return }
        items = (try? Data(contentsOf: Self.index)).flatMap { try? JSONDecoder().decode([Download].self, from: $0) } ?? []
        let fileConfig = URLSessionConfiguration.background(withIdentifier: Self.filesId)
        fileConfig.sessionSendsLaunchEvents = true
        let files = URLSession(configuration: fileConfig, delegate: self, delegateQueue: .main)
        let streams = AVAssetDownloadURLSession(configuration: .background(withIdentifier: Self.streamsId), assetDownloadDelegate: self, delegateQueue: .main)
        (self.files, self.streams) = (files, streams)
        Task {
            // Annoncé en cours, mais inconnu du système : il n'arrivera jamais.
            let running = Set(await files.allTasks.compactMap(\.taskDescription) + streams.allTasks.compactMap(\.taskDescription))
            for item in items where item.state == .loading && !running.contains(item.id) { change(item.id) { $0.state = .failed } }
        }
    }

    static func key(_ target: PlayTarget, profile: String) -> String { target.progressKey + (target.request.isAnimeMode ? "|anime" : "") + (target.request.version.map { "|" + $0.key } ?? "") + "|" + profile }

    func item(_ target: PlayTarget, profile: String) -> Download? {
        let key = Self.key(target, profile: profile)
        return items.first { $0.key == key }
    }

    /// Garde la source choisie ; par défaut, celle en cours de lecture.
    func keep(_ controller: PlayerController, source chosen: PlaybackSource? = nil) async {
        let target = controller.target, model = controller.model
        // Le profil ou sa limite peuvent avoir changé depuis l'ouverture de la page.
        guard (try? await model.catalog.access(type: target.request.type, id: target.request.tmdbId)) == .allowed,
              let limit = model.accounts.ageLimit else { return }
        let profile = model.downloadProfile
        let old = self.item(target, profile: profile)
        guard let source = chosen ?? controller.current, old?.state != .loading else { return }
        if let old { remove(old.id) }
        let request = target.request
        var item = Download(key: Self.key(target, profile: profile), type: request.type, tmdbId: request.tmdbId, season: request.season, episode: request.episode, anime: request.anime,
                            title: target.title, episodeTitle: target.episodeTitle, backdropPath: target.backdropPath,
                            source: [source.langLabel, source.quality].compactMap(\.self).joined(separator: " · "), profile: profile, limit: limit)
        // Un fichier simple part avec ses en-têtes, sans passer par le relais : il continue appli fermée.
        let direct = source.kind == .file && !source.onDemand && source.provider != .vodix ? source.streamUrl.flatMap(URL.init(string:)) : nil
        var address = direct
        if address == nil { address = await controller.streamURL(for: source) }
        guard let url = address else {
            item.state = .failed
            items.insert(item, at: 0)
            return save()
        }
        item.needsApp = url.host() == "127.0.0.1"
        let task: URLSessionTask?
        if source.kind == .file {
            var call = URLRequest(url: url)
            if direct != nil { source.headers.forEach { call.setValue($1, forHTTPHeaderField: $0) } }
            task = files?.downloadTask(with: call)
        } else {
            task = streams?.makeAssetDownloadTask(downloadConfiguration: AVAssetDownloadConfiguration(asset: AVURLAsset(url: url), title: target.title))
        }
        if task == nil { item.state = .failed }
        task?.taskDescription = item.id
        items.insert(item, at: 0)
        save()
        task?.resume()
    }

    func remove(_ id: String) {
        guard let item = items.first(where: { $0.id == id }) else { return }
        items.removeAll { $0.id == id }
        save()
        if let url = Self.file(item) { try? FileManager.default.removeItem(at: url) }
        let sessions = [files, streams].compactMap(\.self)
        Task { for session in sessions { for task in await session.allTasks where task.taskDescription == id { task.cancel() } } }
    }

    static func file(_ item: Download) -> URL? {
        guard let place = item.place else { return nil }
        var stale = false
        return try? URL(resolvingBookmarkData: place, bookmarkDataIsStale: &stale)
    }

    private func change(_ id: String, _ edit: (inout Download) -> Void) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        edit(&items[index])
        save()
    }

    private func progress(_ id: String?, _ ratio: Double) {
        guard let id, ratio.isFinite, ratio - (savedRatio[id] ?? 0) >= 0.01 || ratio < (savedRatio[id] ?? 0) else { return }
        savedRatio[id] = ratio
        change(id) { $0.ratio = min(max(ratio, 0), 1) }
    }

    private func save() { try? JSONEncoder().encode(items).write(to: Self.index, options: .atomic) }
}

// Les deux sessions appellent sur la file principale.
extension DownloadStore: @preconcurrency AVAssetDownloadDelegate, @preconcurrency URLSessionDownloadDelegate {
    func urlSession(_ session: URLSession, assetDownloadTask: AVAssetDownloadTask, didLoad timeRange: CMTimeRange,
                    totalTimeRangesLoaded loaded: [NSValue], timeRangeExpectedToLoad expected: CMTimeRange) {
        progress(assetDownloadTask.taskDescription, loaded.reduce(0) { $0 + $1.timeRangeValue.duration.seconds } / expected.duration.seconds)
    }

    func urlSession(_ session: URLSession, assetDownloadTask: AVAssetDownloadTask, didFinishDownloadingTo location: URL) {
        keep(assetDownloadTask.taskDescription, location)
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard totalBytesExpectedToWrite > 0 else { return }
        progress(downloadTask.taskDescription, Double(totalBytesWritten) / Double(totalBytesExpectedToWrite))
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        // Le fichier provisoire disparaît au retour de cette fonction. Une page d'erreur n'est pas un film.
        guard let id = downloadTask.taskDescription, items.contains(where: { $0.id == id }), let answer = downloadTask.response as? HTTPURLResponse,
              (200..<300).contains(answer.statusCode), answer.mimeType?.hasPrefix("text/") != true else { return }
        let ending = downloadTask.originalRequest?.url?.pathExtension.lowercased() ?? ""
        let kept = Self.folder.appending(path: UUID().uuidString + "." + (["mp4", "m4v", "mov"].contains(ending) ? ending : "mp4"))
        do {
            try FileManager.default.moveItem(at: location, to: kept)
            keep(id, kept)
        } catch { change(id) { $0.state = .failed } }
    }

    private func keep(_ id: String?, _ location: URL) {
        guard let id, items.contains(where: { $0.id == id }) else {
            try? FileManager.default.removeItem(at: location)
            return
        }
        change(id) { $0.place = try? location.bookmarkData() }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        guard let id = task.taskDescription, let item = items.first(where: { $0.id == id }) else { return }
        let done = error == nil && item.place != nil
        if !done, let url = Self.file(item) { try? FileManager.default.removeItem(at: url) }
        change(id) {
            $0.state = done ? .ready : .failed
            if done { $0.ratio = 1 } else { $0.place = nil }
        }
    }

    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        guard let id = session.configuration.identifier else { return }
        onEventsHandled.removeValue(forKey: id)?()
    }
}
