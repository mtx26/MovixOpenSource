#if DEBUG
import Foundation

/// Développement seulement : `SIMCTL_CHILD_MOVIX_FAKE_ACCOUNT=1` remplace la
/// Main API par un faux compte à trois profils, pour voir la liaison, « Qui
/// regarde ? », la gestion des profils et la synchro sans toucher au vrai
/// serveur. La liaison est acceptée au troisième appel de `/poll`. Les profils
/// créés, modifiés ou supprimés le restent jusqu'à la fin du lancement ; un nom
/// « refus » est refusé (400), pour voir l'erreur.
nonisolated final class DebugFakeAccount: URLProtocol, @unchecked Sendable {
    static let host = "api.movix.fake"

    static var enabled: Bool { ProcessInfo.processInfo.environment["MOVIX_FAKE_ACCOUNT"] == "1" }

    /// Jour de l'accueil ; `MOVIX_FAKE_DAY=2026-12-15` montre la carte du Wrapped hors décembre.
    static var today: Date {
        ProcessInfo.processInfo.environment["MOVIX_FAKE_DAY"].flatMap { try? Date($0, strategy: .iso8601.year().month().day()) } ?? .now
    }

    /// À appeler dans la configuration de la session de l'appli.
    static func install(into config: URLSessionConfiguration) {
        guard enabled else { return }
        config.protocolClasses = [DebugFakeAccount.self] + (config.protocolClasses ?? [])
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var polls = 0

    override class func canInit(with request: URLRequest) -> Bool {
        request.url?.host()?.hasSuffix(".movix.fake") == true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let url = request.url!
        let (code, body) = Self.response(method: request.httpMethod ?? "GET", path: url.path(), body: Self.body(of: request))
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: code, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!,
                            cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}

    /// Profils du faux compte, modifiables.
    nonisolated(unsafe) private static var profiles: [[String: Any]] = [
        ["id": "p1", "name": "Camille", "avatar": "/avatars/pixar/pixar_avatar_1.png"],
        ["id": "p2", "name": "Léa", "avatar": "/avatars/mickey/mickey_avatar_1.png", "ageRestriction": 12],
        ["id": "p3", "name": "Invité", "avatar": "/avatars/pixar/pixar_avatar_2.png", "ageRestriction": 7],
    ]
    nonisolated(unsafe) private static var created = 0
    /// Code parental du compte (`utils/parentalCode.js`).
    nonisolated(unsafe) private static var parentalCode: String?

    /// Ce que dirait la connexion d'un salon ouvert ici : une amie est là et a écrit.
    static let partyEvents = [
        ("room:participants", #"[{"id":"me","nickname":"Camille"},{"id":"lea","nickname":"Léa"}]"#),
        ("room:chat", #"{"id":"1","senderId":"lea","senderNickname":"Léa","text":"Me voilà !","type":"chat","timestamp":1}"#),
    ]

    private static func json(_ value: Any) -> String {
        String(decoding: (try? JSONSerialization.data(withJSONObject: value)) ?? Data("{}".utf8), as: UTF8.self)
    }

    /// URLSession remet souvent le corps en flux au protocole.
    private static func body(of request: URLRequest) -> [String: Any] {
        var data = request.httpBody ?? Data()
        if data.isEmpty, let stream = request.httpBodyStream {
            stream.open()
            defer { stream.close() }
            var buffer = [UInt8](repeating: 0, count: 4096)
            while stream.hasBytesAvailable {
                let read = stream.read(&buffer, maxLength: buffer.count)
                guard read > 0 else { break }
                data.append(buffer, count: read)
            }
        }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
    }

    /// Création, modification et suppression, aux règles du serveur
    /// (`routes/profiles.js`) : nom de 1 à 32 caractères, avatar `/avatars/…`,
    /// cinq profils au plus, âges 0, 7, 12, 16 et 18.
    private static func profileRoute(method: String, id: String?, body: [String: Any]) -> (Int, String) {
        lock.withLock {
            func age(_ raw: Any?) -> Int {
                let value = (raw as? NSNumber)?.intValue ?? 0
                return [0, 7, 12, 16, 18].contains(value) ? value : 0
            }
            func validName(_ raw: Any?) -> String? {
                guard let name = (raw as? String)?.trimmingCharacters(in: .whitespaces),
                      (1...32).contains(name.utf16.count), name != "refus" else { return nil }
                return name
            }
            /// Refus du serveur si le compte a un code et que ce n'est pas celui donné.
            func refusal() -> (Int, String)? {
                guard let code = parentalCode, body["parentalCode"] as? String != code else { return nil }
                return (403, #"{"success":false,"code":"\#(body["parentalCode"] == nil ? "PARENTAL_CODE_REQUIRED" : "PARENTAL_CODE_WRONG")"}"#)
            }
            func loosens(_ id: String) -> Bool {
                guard body.keys.contains("ageRestriction") else { return false }
                return ParentalRules.loosens(from: age(profiles.first { $0["id"] as? String == id }?["ageRestriction"]), to: age(body["ageRestriction"]))
            }
            let guarded = switch (method, id) {
            case ("GET", _): false
            case ("PUT", let id?) where id != "parental": loosens(id)
            default: true
            }
            if guarded, let refusal = refusal() { return refusal }
            switch (method, id) {
            case ("PUT", "parental"?):
                parentalCode = body["code"] as? String
                return (200, #"{"success":true}"#)
            case ("DELETE", "parental"?):
                parentalCode = nil
                return (200, #"{"success":true}"#)
            case ("POST", "parental/check"?):
                return (200, #"{"success":true}"#)
            case ("GET", nil):
                return (200, json(["success": true, "profiles": profiles, "parentalCode": parentalCode != nil]))
            case ("POST", nil):
                guard let name = validName(body["name"]), let avatar = body["avatar"] as? String, avatar.hasPrefix("/avatars/") else {
                    return (400, #"{"error":"Invalid profile"}"#)
                }
                guard profiles.count < 5 else { return (400, #"{"error":"Maximum 5 profiles allowed"}"#) }
                created += 1
                let profile: [String: Any] = ["id": "new\(created)", "name": name, "avatar": avatar, "ageRestriction": age(body["ageRestriction"])]
                profiles.append(profile)
                return (200, json(["success": true, "profile": profile]))
            case ("PUT", let id?):
                guard let index = profiles.firstIndex(where: { $0["id"] as? String == id }) else { return (404, #"{"error":"Profile not found"}"#) }
                if body["name"] != nil {
                    guard let name = validName(body["name"]) else { return (400, #"{"error":"Invalid name"}"#) }
                    profiles[index]["name"] = name
                }
                if let avatar = body["avatar"] as? String {
                    guard avatar.hasPrefix("/avatars/") else { return (400, #"{"error":"Invalid avatar URL"}"#) }
                    profiles[index]["avatar"] = avatar
                }
                if body.keys.contains("ageRestriction") { profiles[index]["ageRestriction"] = age(body["ageRestriction"]) }
                return (200, json(["success": true, "profile": profiles[index]]))
            case ("DELETE", let id?):
                guard profiles.contains(where: { $0["id"] as? String == id }) else { return (404, #"{"error":"Profile not found"}"#) }
                profiles.removeAll { $0["id"] as? String == id }
                return (200, #"{"success":true,"newDefaultProfile":null}"#)
            default:
                return (404, #"{"error":"not_found"}"#)
            }
        }
    }

    /// Demandes de titres : une seule.
    private static var requests: [[String: Any]] { [
        ["id": 1, "tmdb_id": 693134, "media_type": "movie", "status": "added", "vote_count": 8221, "has_voted": true,
         "notes": [["id": 1, "note": "Disponible en VF et en VOSTFR."]],
         "statusHistory": [["status": "pending", "changed_at": "2026-02-24T22:10:31.000Z"], ["status": "searching", "changed_at": "2026-03-11T18:29:29.000Z"],
                           ["status": "added", "reason": "Dispo !", "changed_at": "2026-03-11T18:42:00.000Z"]]],
    ] }

    /// Faux JWT : seule la charge utile (avec `sessionId`) compte pour l'appli.
    private static var token: String {
        let payload = Data(#"{"sessionId":"fake-session","userId":"42"}"#.utf8).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
        return "eyJhbGciOiJIUzI1NiJ9.\(payload).signature"
    }

    private static func response(method: String, path: String, body: [String: Any]) -> (Int, String) {
        switch path {
        case "/api/tv/link/start":
            lock.withLock { polls = 0 }
            return (200, #"{"deviceCode":"\#(String(repeating: "a", count: 43))","userCode":"K7M2Q","verificationUrl":"https://movix.fake/tv?code=K7M2Q","expiresIn":600,"interval":3}"#)
        case "/api/tv/link/poll":
            let count = lock.withLock { polls += 1; return polls }
            guard count > 2 else { return (200, #"{"status":"pending"}"#) }
            return (200, #"{"status":"approved","token":"\#(token)","userType":"oauth","userId":"42","profileId":"p1","profile":{"id":"p1","name":"Camille","avatar":"/avatars/pixar/pixar_avatar_1.png"}}"#)
        case "/api/shared-lists/share/status":
            return (200, #"{"shared":{}}"#)
        case "/api/shared-lists/share":
            if method == "DELETE" { return (200, #"{"success":true}"#) }
            return (200, json(["shareCode": "K7MP2Q", "alreadyShared": false, "isPublicInCatalog": body["publishToCatalog"] ?? false]))
        case "/api/shared-lists/catalog":
            let films = [(693134, "Dune : Deuxième partie", "/1pdfLvkbY9ohJlCjQH2CZjjYVvJ.jpg"), (872585, "Oppenheimer", "/8Gxv8gSFCU0XGDykEGv7zR1n2ua.jpg")]
            let items = films.map { ["id": $0.0, "type": "movie", "title": $0.1, "poster_path": $0.2] as [String: Any] }
            return (200, json(["lists": [("AAAA1111", "Soirée ciné", "Léa"), ("BBBB2222", "À rattraper", "Camille")].map {
                ["shareCode": $0.0, "listName": $0.1, "username": $0.2, "likesCount": 3, "items": items] as [String: Any]
            }]))
        case let path where path.hasPrefix("/api/wrapped/generate/"):
            let year = Int(path.split(separator: "/").last ?? "") ?? 0
            guard year > 2024 else { return (200, #"{"success":true,"wrapped":null,"progress":{"completionPercent":35}}"#) }
            let titles = [(94997, "House of the Dragon", "tv", 1260, "/lP73xk4HGJ9CPxDWouzKzK6j82o.jpg"), (693134, "Dune : Deuxième partie", "movie", 498, "/1pdfLvkbY9ohJlCjQH2CZjjYVvJ.jpg"), (209867, "Frieren", "anime", 420, "/j8K7vgF3Kp5T6EwJvez9B4it6CB.jpg"), (872585, "Oppenheimer", "movie", 181, "/8Gxv8gSFCU0XGDykEGv7zR1n2ua.jpg"), (155, "The Dark Knight", "movie", 152, "/pyNXnq8QBWoK3b37RS6C3axwUOy.jpg")]
            let months = [310, 120, 640, 90, 0, 220, 410, 530, 180, 260, 720, 940]
            return (200, json(["success": true, "wrapped": [
                "year": year, "stats": ["totalMinutes": months.reduce(0, +), "uniqueTitles": 64, "totalActiveDays": 121, "longestStreak": 9, "percentile": 82],
                "persona": ["title": "Le Voyageur", "emoji": "🚀", "subtitle": "Tu vis mieux dans d'autres mondes"],
                "topContent": titles.map { ["tmdbId": $0.0, "title": $0.1, "type": $0.2, "minutes": $0.3, "poster_path": $0.4] as [String: Any] },
                "listeningClock": (0..<24).map { ["hour": $0, "minutes": (19...22).contains($0) ? 700 : 80] },
                "weekday": (1...7).map { ["dow": $0, "minutes": $0 == 1 ? 1400 : 500] },
                "recordDay": ["date": "2026-11-14", "minutes": 412],
                "story": [
                    "race": ["items": titles.prefix(3).map { ["tmdbId": $0.0, "title": $0.1, "type": $0.2, "minutes": $0.3, "poster_path": $0.4] as [String: Any] },
                             "months": (1...12).map { ["month": $0, "minutes": [$0 > 8 ? 315 : 0, $0 < 4 ? 166 : 0, 35]] as [String: Any] }],
                    "eras": [["fromMonth": 1, "toMonth": 3, "kind": "genre", "label": "Drame", "share": 52, "coverage": 90],
                             ["fromMonth": 9, "toMonth": 12, "kind": "genre", "label": "Science-Fiction", "share": 64, "coverage": 95]],
                ] as [String: Any],
                "topGenres": [["name": "Science-Fiction", "percent": 41], ["name": "Drame", "percent": 27], ["name": "Animation", "percent": 12]],
                "monthlyGraph": months.enumerated().map { ["month": $0.offset + 1, "minutes": $0.element] },
            ] as [String: Any]]))
        case let path where path.hasPrefix("/api/likes/"):
            return (200, #"{"likes":103,"dislikes":3,"userVote":null}"#)
        case "/api/likes" where body["contentType"] as? String == "shared-list":
            return (200, #"{"likes":104,"dislikes":3,"userVote":"like"}"#)
        case "/api/comments/notifications":
            let notices: [[String: Any]] = [
                ["id": 1, "notification_type": "reply", "from_username": "Léa", "comment_preview": "Pareil !", "content_type": "movie", "content_id": "693134", "created_at": 1_798_700_000_000, "is_read": 0],
                ["id": 2, "notification_type": "like", "from_username": "Camille", "comment_preview": "La fin m'a scotché.", "content_type": "movie", "content_id": "693134", "created_at": 1_798_600_000_000, "is_read": 1],
            ]
            return (200, json(["notifications": notices, "hasMore": false]))
        case "/api/sessions":
            let sessions = [("fake-session", "Safari", "iOS", "mobile"), ("other-session", "Chrome", "Windows", "desktop")].map {
                ["id": $0.0, "deviceInfo": ["browser": $0.1, "operatingSystem": $0.2, "deviceType": $0.3], "createdAt": "2026-12-01T10:00:00.000Z", "accessedAt": "2026-12-31T10:00:00.000Z"] as [String: Any]
            }
            return (200, json(["success": true, "data": ["items": sessions]]))
        case "/api/auth/links":
            return (200, #"{"account":{"provider":"google"},"links":{"google":{"linked":true},"discord":{"linked":true},"bip39":{"linked":false}}}"#)
        case "/api/referral/me":
            return (200, #"{"success":true,"enabled":true,"code":"K7MP2QXA","codeActiveAt":null,"rewardDays":2,"requiredMinutes":60,"requiredDays":2,"stats":{"invited":3,"pending":2,"rewarded":1,"daysEarned":2},"referee":null,"canEnterCode":true,"claimDeadline":"2027-01-20T10:00:00.000Z","rewards":[]}"#)
        case "/api/comments/limits":
            return (200, #"{"movieCount":1,"hourCount":1,"movieLimit":3,"hourLimit":10,"isAdmin":false}"#)
        case let path where path.hasPrefix("/api/comments/subscriptions/"):
            return (200, #"{"subscribed":false}"#)
        // Sans jeton anti-robot, refusé comme par le serveur.
        case let path where method == "POST" && (path == "/api/comments" || path.hasSuffix("/replies")):
            guard body["turnstileToken"] is String else { return (400, #"{"error":"Vérification de sécurité requise"}"#) }
            return (201, json(["id": path == "/api/comments" ? 9 : 10, "username": "Camille", "profile_id": body["profileId"] ?? "", "content": body["content"] ?? "",
                               "reply_to_username": body["replyToUsername"] ?? NSNull(), "is_spoiler": body["isSpoiler"] as? Bool == true ? 1 : 0,
                               "created_at": Int(Date().timeIntervalSince1970 * 1000)]))
        case let path where path.hasPrefix("/api/comments/"):
            let message: [String: Any] = ["id": 7, "username": "Léa", "content": "La fin m'a scotché.", "created_at": 1_771_615_839_615, "reactions": 8]
            guard path.hasSuffix("/replies") else { return (200, json(["comments": [message.merging(["repliesCount": 1]) { $1 }], "total": 1, "hasMore": false])) }
            return (200, json(["replies": [message.merging(["id": 8, "username": "Camille", "content": "Pareil !"]) { $1 }], "total": 1, "hasMore": false]))
        // `MOVIX_FAKE_VIDEO=http://…/master.m3u8` : seule source de tous les films.
        case let path where path.hasPrefix("/api/links/movie/"):
            guard let video = ProcessInfo.processInfo.environment["MOVIX_FAKE_VIDEO"] else { return (404, #"{"error":"not_found"}"#) }
            let page = "https://lecteur.movix.fake/e/1"
            return (200, json(["data": ["links": [page]], "m3u8ByPlayer": [page: video]]))
        case let path where path.hasPrefix("/api/top10/"):
            let titles = path.hasSuffix("/movies")
                ? [(693134, "Dune : Deuxième partie", "/1pdfLvkbY9ohJlCjQH2CZjjYVvJ.jpg"), (872585, "Oppenheimer", "/8Gxv8gSFCU0XGDykEGv7zR1n2ua.jpg")]
                : [(94997, "House of the Dragon", "/7QMsOTMUswlwxJP0rTTZfmz2tX2.jpg"), (209867, "Frieren", "/dqZENchTd7lp5zht7BdlqM7RBhD.jpg")]
            return (200, json(["top10": titles.map { ["contentId": String($0.0), "title": $0.1, "posterPath": $0.2, "voteAverage": 8.1] as [String: Any] }]))
        // Direct : mêmes chaînes dans chaque liste, lues avec `MOVIX_FAKE_VIDEO`.
        case "/api/livetv/manifest":
            return (200, json(["catalogs": [["id": "vavoo_france", "name": "France"], ["id": "vavoo_italy", "name": "Italy"]]]))
        case let path where path.hasPrefix("/api/livetv/catalog/"):
            let channels = [("Chaîne Une FHD (1)", "General"), ("Chaîne Une HD (2)", "General"), ("Chaîne Sport HD", "Sport"), ("Chaîne Info", "News")]
            return (200, json(["metas": channels.enumerated().map { ["id": "fake\($0.offset)", "name": $0.element.0, "description": $0.element.1] }]))
        case let path where path.hasPrefix("/api/livetv/stream/"):
            return (200, json(["streams": ProcessInfo.processInfo.environment["MOVIX_FAKE_VIDEO"].map { [["title": "Direct", "url": $0]] } ?? []]))
        case "/api/vodix/4k":
            let titles = [["kind": "movie", "tmdb": 693134, "title": "Dune : Deuxième partie", "poster": "/1pdfLvkbY9ohJlCjQH2CZjjYVvJ.jpg", "year": "2024"],
                          ["kind": "movie", "tmdb": 872585, "title": "Oppenheimer", "poster": "/8Gxv8gSFCU0XGDykEGv7zR1n2ua.jpg", "year": "2023"]] as [[String: Any]]
            let soon: [String: Any] = ["kind": "tv", "tmdb": 209867, "title": "Frieren", "poster": "/dqZENchTd7lp5zht7BdlqM7RBhD.jpg", "download": 100, "encoding": 40]
            return (200, json(["quality": "4k", "qualities": ["all", "4k", "1080p"], "available": titles, "upcoming": [soon]]))
        // Oppenheimer est déjà demandé : le refus se voit aussi.
        case "/api/wishboard" where method == "POST":
            return body["tmdb_id"] as? Int == 872585 ? (409, #"{"error":"Cette demande existe déjà"}"#) : (201, #"{"id":2}"#)
        case "/api/wishboard/1/vote", "/api/comments/report":
            return (200, #"{"success":true}"#)
        case let path where path.hasPrefix("/api/segments/community/"):
            return (200, "{}")
        // `MOVIX_FAKE_VOTE` : un membre a proposé le début comme intro.
        case let path where path.hasPrefix("/api/segments/"):
            let proposal: [String: Any] = ["id": "1", "type": "intro", "startMs": 2000, "endMs": 90_000, "adopted": false, "isMine": false, "myVote": 0]
            return (200, json(["segments": [] as [Any], "canContribute": true, "community": ProcessInfo.processInfo.environment["MOVIX_FAKE_VOTE"] == nil ? [] : [proposal]]))
        case "/api/wishboard/limits":
            return (200, #"{"count":0,"limit":1,"remaining":1,"isVip":false}"#)
        case "/api/wishboard", "/api/wishboard/user/requests", "/api/wishboard/user/votes":
            return (200, json(["requests": requests, "has_more": false, "stats": ["total": 318, "pending": "42", "added_this_month": "7", "movies": "190", "tv": "128"]]))
        case "/api/profiles":
            return profileRoute(method: method, id: nil, body: body)
        case "/api/watchparty/create":
            return (200, json(["roomId": "fake", "roomCode": "K7MPQA", "token": "fake", "nickname": body["nickname"] ?? "Camille"]))
        case "/api/watchparty/room/fake":
            return (200, json(["room": ["id": "fake", "code": "K7MPQA", "hostId": "me", "isPublic": false, "syncMode": "pro", "maxParticipants": 10, "media": ["title": "Film"]]]))
        case "/api/watchparty/public":
            return (200, json(["success": true, "rooms": [
                ["id": "r1", "code": "AB2CD3", "title": "Dune : Deuxième partie", "poster": "/8b8R8l88Qje9dn9OE8PY05Nxl1X.jpg", "participantCount": 3, "maxParticipants": 10],
                ["id": "r2", "code": "EF4GH5", "title": "Frieren", "participantCount": 2, "maxParticipants": 2, "seasonNumber": 1, "episodeNumber": 4],
            ]]))
        // `MOVIX_FAKE_ESTIMATE` : titre commencé sur un lecteur web du site.
        case "/api/history/title" where ProcessInfo.processInfo.environment["MOVIX_FAKE_ESTIMATE"] != nil:
            return (200, #"{"title":{"status":"in_progress","estimated":true,"position":3600,"duration":9000}}"#)
        case "/api/sync", "/api/sessions/delete":
            return (200, #"{"success":true}"#)
        default:
            if path.hasPrefix("/api/profiles/"), path.hasSuffix("/data") {
                // Ma liste au format du site : une chaîne JSON par clé.
                let watchlist = #"[{"addedAt":"2026-12-20T10:00:00.000Z","id":693134,"poster_path":"/1pdfLvkbY9ohJlCjQH2CZjjYVvJ.jpg","title":"Dune : Deuxième partie","type":"movie"},{"addedAt":"2026-12-18T21:30:00.000Z","id":872585,"poster_path":"/8Gxv8gSFCU0XGDykEGv7zR1n2ua.jpg","title":"Oppenheimer","type":"movie"}]"#
                var data = ["watchlist_movie": watchlist]
                // Un film commencé, pour voir « Reprendre ».
                if ProcessInfo.processInfo.environment["MOVIX_FAKE_VIDEO"] != nil {
                    data["progress_693134"] = #"{"position":4200,"duration":9960,"timestamp":"2026-12-28T20:00:00.000Z"}"#
                }
                return (200, json(["success": true, "data": data]))
            }
            if path.hasPrefix("/api/profiles/") {
                let id = String(path.dropFirst("/api/profiles/".count))
                if !id.isEmpty, !id.contains("/") || id == "parental/check" { return profileRoute(method: method, id: id.removingPercentEncoding ?? id, body: body) }
            }
            return (404, #"{"error":"not_found"}"#)
        }
    }
}
#endif
