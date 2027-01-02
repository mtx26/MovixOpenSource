import Foundation

extension PlaybackPrefs {
    /// Français, anglais, et la langue retenue si c'en est une autre (choisie dans le lecteur).
    static func languages(including current: String?) -> [String] {
        var list = ["fr", "en"]
        if let current, current != PlaybackPrefs.off, !list.contains(current) { list.append(current) }
        return list
    }

    static func languageName(_ code: String) -> String {
        L10n.locale.localizedString(forLanguageCode: code)?.capitalized(with: L10n.locale) ?? code.uppercased()
    }
}
