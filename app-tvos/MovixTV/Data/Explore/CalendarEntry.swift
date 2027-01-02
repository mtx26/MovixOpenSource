import SwiftUI

/// Date personnelle du calendrier, au format du site (`movixCalendarEntries`) : elle suit le compte.
nonisolated struct CalendarEntry: Codable, Sendable, Identifiable, Equatable {
    struct Link: Codable, Sendable, Equatable {
        var mediaType: String
        var tmdbId: Int
        var posterPath: String?
    }

    typealias Category = CalendarCategory
    enum Recurrence: String, CaseIterable, Sendable { case none, weekly, monthly, yearly }

    var id = UUID().uuidString.lowercased()
    var title = ""
    /// `AAAA-MM-JJ`, première date.
    var date: String
    /// `HH:MM` ; absente : journée entière.
    var time: String?
    var category: String? = Category.other.rawValue
    var customCategory: String?
    var note: String?
    var recurrence: String? = Recurrence.none.rawValue
    var recurrenceUntil: String?
    var link: Link?
    var createdAt: String? = Date().ISO8601Format()

    static let key = "movixCalendarEntries"

    var kind: Category { category.flatMap(Category.init(rawValue:)) ?? .other }
    var rhythm: Recurrence { recurrence.flatMap(Recurrence.init(rawValue:)) ?? .none }

    /// Une entrée illisible n'efface pas les autres.
    static func read(_ raw: String?) -> [CalendarEntry] {
        guard let raw, let all = try? JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [Any] else { return [] }
        return all.compactMap { one in
            guard JSONSerialization.isValidJSONObject(one), let data = try? JSONSerialization.data(withJSONObject: one),
                  let entry = try? JSONDecoder().decode(CalendarEntry.self, from: data),
                  !entry.id.isEmpty, !entry.title.trimmingCharacters(in: .whitespaces).isEmpty, parts(entry.date) != nil else { return nil }
            return entry
        }
    }

    static func write(_ entries: [CalendarEntry]) -> String? {
        (try? JSONEncoder().encode(entries)).map { String(decoding: $0, as: UTF8.self) }
    }

    /// La date tombe-t-elle ce jour-là ? Un 31 saute les mois courts, comme sur le site.
    func falls(on day: String) -> Bool {
        guard day >= date, recurrenceUntil.map({ parts($0) == nil || day <= $0 }) ?? true else { return false }
        switch rhythm {
        case .none: return day == date
        case .weekly:
            guard let first = Self.parts(date), let this = Self.parts(day) else { return false }
            return Self.utc.dateComponents([.day], from: first, to: this).day.map { $0 % 7 == 0 } ?? false
        case .monthly: return day.suffix(2) == date.suffix(2)
        case .yearly: return day.suffix(5) == date.suffix(5)
        }
    }

    private func parts(_ day: String) -> Date? { Self.parts(day) }

    /// Sans changement d'heure : sept jours font toujours une semaine.
    private static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()

    private static func parts(_ day: String) -> Date? {
        let numbers = day.split(separator: "-").compactMap { Int($0) }
        guard day.count == 10, numbers.count == 3 else { return nil }
        let wanted = DateComponents(year: numbers[0], month: numbers[1], day: numbers[2])
        // Le 31 février n'existe pas.
        guard wanted.isValidDate(in: utc) else { return nil }
        return utc.date(from: wanted)
    }
}

extension CalendarCategory {
    var label: LocalizedStringKey {
        switch self {
        case .movie: "Film"
        case .tv: "Série"
        case .anime: "Animé"
        case .documentary: "Documentaire"
        case .other: "Autre"
        }
    }
}

nonisolated extension CalendarEntry {
    /// Ses jours de `from` à `to`. `id` 0 : pas de fiche liée, rien à ouvrir.
    func events(from: String, to: String) -> [CalendarEvent] {
        guard var day = Self.parts(from), let last = Self.parts(to) else { return [] }
        let type = link.flatMap { $0.tmdbId > 0 ? MediaType(rawValue: $0.mediaType) : nil }
        let item = MediaItem(id: type == nil ? 0 : link?.tmdbId ?? 0, type: type ?? .movie, title: title.trimmingCharacters(in: .whitespacesAndNewlines),
                             posterPath: type == nil ? nil : link?.posterPath, backdropPath: nil, overview: "", rating: nil, year: nil)
        let clock = time.flatMap { $0.wholeMatch(of: /([01][0-9]|2[0-3]):[0-5][0-9]/) == nil ? nil : $0 }
        let custom = kind == .other ? customCategory?.trimmingCharacters(in: .whitespacesAndNewlines) : nil
        var events: [CalendarEvent] = []
        while day <= last {
            let key = day.formatted(.iso8601.year().month().day())
            if falls(on: key) {
                events.append(CalendarEvent(day: key, item: item, kind: .own(id: id, time: clock, custom: custom?.isEmpty == false ? custom : nil), mine: true, genre: kind))
            }
            day = day.addingTimeInterval(86_400)
        }
        return events
    }
}
