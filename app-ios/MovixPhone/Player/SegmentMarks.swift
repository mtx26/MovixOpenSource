import SwiftUI

/// Passage en couleur sur la barre de lecture, comme sur le site.
nonisolated struct SegmentMark: Equatable, Sendable {
    /// Bords, en part de la durée.
    var start: Double
    var width: Double
    var color: UInt32

    /// Plus étroit, un passage court ne se verrait pas.
    private static let narrowest = 0.004
    private static let colors: [SegmentKind: UInt32] = [.intro: 0xFBBF24, .recap: 0x38BDF8, .outro: 0xA78BFA, .credits: 0xE879F9, .preview: 0x34D399]

    static func marks(_ segments: [MediaSegment], duration: Double, stored: String?) -> [SegmentMark] {
        guard duration > 0, shown(stored) else { return [] }
        return segments.map { segment in
            let start = min(max(segment.start / duration, 0), 1)
            return SegmentMark(start: start, width: min(max((segment.end - segment.start) / duration, narrowest), 1 - start),
                               color: color(segment.kind, stored: stored))
        }
    }

    /// Couleur choisie sur le site, sinon celle d'origine.
    static func color(_ kind: SegmentKind, stored: String?) -> UInt32 {
        ((object(stored)["colors"] as? [String: Any])?[kind.rawValue] as? String).flatMap(hex) ?? colors[kind]!
    }

    /// Montrés, sauf si la personne les a masqués.
    static func shown(_ stored: String?) -> Bool { object(stored)["showMarkers"] as? Bool ?? true }

    /// Réglage du site avec ce seul choix changé.
    static func changing(_ stored: String?, shown: Bool) -> String { Library.text(object(stored).merging(["showMarkers": shown]) { $1 }) }

    private static func object(_ stored: String?) -> [String: Any] { Library.json(stored) as? [String: Any] ?? [:] }

    /// « #38bdf8 » ou « #3bf ».
    private static func hex(_ raw: String) -> UInt32? {
        guard raw.hasPrefix("#") else { return nil }
        let digits = raw.dropFirst()
        return switch digits.count {
        case 6: UInt32(digits, radix: 16)
        case 3: UInt32(digits.map { "\($0)\($0)" }.joined(), radix: 16)
        default: nil
        }
    }
}
