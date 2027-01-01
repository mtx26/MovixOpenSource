import SwiftUI

extension SubtitleStyle {
    static func colorName(_ id: String) -> LocalizedStringKey {
        switch id {
        case "yellow": "Jaune"
        case "cyan": "Cyan"
        case "green": "Vert"
        case "white": "Blanc"
        default: "Autre"
        }
    }

    static func fontName(_ id: String) -> LocalizedStringKey {
        switch id {
        case "atkinson": "Atkinson Hyperlegible"
        case "lexend": "Lexend"
        case "opendyslexic": "OpenDyslexic"
        case "system": "Système"
        case "serif": "Serif"
        case "monospace": "Chasse fixe"
        default: "Standard"
        }
    }
}
