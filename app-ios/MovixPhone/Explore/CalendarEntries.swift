import SwiftUI

/// Date personnelle du calendrier, au format du site (`movixCalendarEntries`) : elle suit le compte.
nonisolated struct CalendarEntry: Codable, Sendable, Identifiable, Equatable {
    struct Link: Codable, Sendable, Equatable {
        var mediaType: String
        var tmdbId: Int
        var posterPath: String?
    }

    enum Category: String, CaseIterable, Sendable { case movie, tv, anime, documentary, other }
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

extension CalendarEntry.Category {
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

extension CalendarEntry.Recurrence {
    var label: LocalizedStringKey {
        switch self {
        case .none: "Aucune"
        case .weekly: "Chaque semaine"
        case .monthly: "Chaque mois"
        case .yearly: "Chaque année"
        }
    }
}

extension AppModel {
    var calendarEntries: [CalendarEntry] { CalendarEntry.read(store[CalendarEntry.key]) }

    func save(_ entry: CalendarEntry) {
        var all = calendarEntries
        if let index = all.firstIndex(where: { $0.id == entry.id }) { all[index] = entry } else { all.append(entry) }
        store.set(CalendarEntry.key, CalendarEntry.write(all))
    }

    func remove(_ entry: CalendarEntry) {
        store.set(CalendarEntry.key, CalendarEntry.write(calendarEntries.filter { $0.id != entry.id }))
    }
}

/// « Nouvelle entrée », ou modification d'une date existante.
struct CalendarEntrySheet: View {
    @State var entry: CalendarEntry
    let isNew: Bool
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var day: Date
    @State private var timed: Bool
    @State private var until: Date
    @State private var ends: Bool
    /// Fiches proposées pour le titre tapé.
    @State private var suggestions: [MediaItem] = []

    init(entry: CalendarEntry, isNew: Bool) {
        _entry = State(initialValue: entry)
        self.isNew = isNew
        let calendar = Calendar(identifier: .gregorian)
        func date(_ day: String, _ time: String?) -> Date? {
            let d = day.split(separator: "-").compactMap { Int($0) }, t = (time ?? "20:00").split(separator: ":").compactMap { Int($0) }
            guard d.count == 3, t.count == 2 else { return nil }
            return calendar.date(from: DateComponents(year: d[0], month: d[1], day: d[2], hour: t[0], minute: t[1]))
        }
        let start = date(entry.date, entry.time) ?? .now
        _day = State(initialValue: start)
        _timed = State(initialValue: entry.time != nil)
        _until = State(initialValue: entry.recurrenceUntil.flatMap { date($0, nil) } ?? start)
        _ends = State(initialValue: entry.recurrenceUntil != nil)
    }

    var body: some View {
        NavigationStack {
            Form {
                SwiftUI.Section {
                    TextField("Titre", text: $entry.title)
                    if let link = entry.link {
                        HStack(spacing: 12) {
                            poster(link.posterPath)
                            Text("Lié à sa fiche").foregroundStyle(Ink.muted)
                            Spacer()
                            Button("Détacher") { entry.link = nil }.buttonStyle(.borderless)
                        }
                    } else {
                        ForEach(suggestions, id: \.key) { item in
                            Button { choose(item) } label: {
                                HStack(spacing: 12) {
                                    poster(item.posterPath)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(verbatim: item.title).foregroundStyle(.white).lineLimit(2)
                                        HStack(spacing: 6) {
                                            Text(item.type == .tv ? "Série" : "Film")
                                            if let year = item.year { Text(verbatim: year) }
                                        }
                                        .font(.footnote).foregroundStyle(Ink.muted)
                                    }
                                }
                                .contentShape(.rect)
                            }
                        }
                    }
                    DatePicker("Date", selection: $day, displayedComponents: .date)
                    Toggle("Journée entière", isOn: Binding(get: { !timed }, set: { timed = !$0 }))
                    if timed { DatePicker("Heure", selection: $day, displayedComponents: .hourAndMinute) }
                }
                SwiftUI.Section {
                    Picker("Catégorie", selection: Binding(get: { entry.kind }, set: { entry.category = $0.rawValue })) {
                        ForEach(CalendarEntry.Category.allCases, id: \.self) { Text($0.label).tag($0) }
                    }
                    if entry.kind == .other { TextField("Nom de la catégorie", text: optional($entry.customCategory)) }
                    Picker("Répétition", selection: Binding(get: { entry.rhythm }, set: { entry.recurrence = $0.rawValue })) {
                        ForEach(CalendarEntry.Recurrence.allCases, id: \.self) { Text($0.label).tag($0) }
                    }
                    if entry.rhythm != .none {
                        Toggle("Date de fin", isOn: $ends)
                        if ends { DatePicker("Jusqu'au", selection: $until, in: day..., displayedComponents: .date) }
                    }
                }
                SwiftUI.Section { TextField("Note", text: optional($entry.note), axis: .vertical).lineLimit(2...5) }
                if !isNew {
                    Button("Supprimer", role: .destructive) {
                        model.remove(entry)
                        dismiss()
                    }
                }
            }
            .tint(Theme.accent)
            .task(id: entry.title) { await suggest() }
            .navigationTitle(Text(isNew ? "Nouvelle entrée" : "Modifier l'entrée"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isNew ? "Ajouter" : "Enregistrer") { save() }.disabled(entry.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func optional(_ value: Binding<String?>) -> Binding<String> {
        Binding(get: { value.wrappedValue ?? "" }, set: { value.wrappedValue = $0.isEmpty ? nil : $0 })
    }

    private func poster(_ path: String?) -> some View {
        RemoteImage(url: TmdbImage.poster(path), maxPixel: 342, placeholder: Ink.waiting).frame(width: 36, height: 54).clipShape(RoundedRectangle(cornerRadius: 6)).accessibilityHidden(true)
    }

    /// Mêmes règles que le champ du site : deux lettres, six fiches, rien une fois le choix fait.
    private func suggest() async {
        let text = entry.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard entry.link == nil, text.count >= 2 else { return suggestions = [] }
        try? await Task.sleep(for: .milliseconds(350))
        guard !Task.isCancelled else { return }
        let found = (try? await model.catalog.searchResults(text))?.items ?? []
        guard !Task.isCancelled, entry.link == nil else { return }
        suggestions = Array(found.prefix(6))
    }

    private func choose(_ item: MediaItem) {
        entry.title = item.title
        entry.link = CalendarEntry.Link(mediaType: item.type.path, tmdbId: item.id, posterPath: item.posterPath)
        entry.category = (item.type == .tv ? CalendarEntry.Category.tv : .movie).rawValue
        suggestions = []
    }

    private func save() {
        var saved = entry
        saved.title = entry.title.trimmingCharacters(in: .whitespacesAndNewlines)
        saved.date = RowSpec.isoDay(day)
        let clock = Calendar(identifier: .gregorian).dateComponents([.hour, .minute], from: day)
        saved.time = timed ? String(format: "%02d:%02d", clock.hour ?? 0, clock.minute ?? 0) : nil
        // Longueur que le site accepte à la relecture.
        saved.customCategory = entry.kind == .other ? entry.customCategory.map { String($0.prefix(24)) } : nil
        saved.recurrenceUntil = ends && entry.rhythm != .none ? RowSpec.isoDay(max(until, day)) : nil
        model.save(saved)
        dismiss()
    }
}
