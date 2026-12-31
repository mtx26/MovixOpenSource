import SwiftUI

/// Onglet de la colonne de gauche : repère rouge devant la section ouverte.
/// Mesures de `.tab` (LG), les mêmes que sur Android TV.
struct SettingsTabStyle: ButtonStyle {
    let selected: Bool

    func makeBody(configuration: Configuration) -> some View {
        TabBody(configuration: configuration, selected: selected)
    }

    private struct TabBody: View {
        let configuration: ButtonStyleConfiguration
        let selected: Bool
        @Environment(\.isFocused) private var focused

        var body: some View {
            configuration.label
                .font(Theme.body(27, weight: .semibold))
                .foregroundStyle(focused ? Theme.background : (selected ? Theme.text : Theme.textMuted))
                .padding(.horizontal, 28)
                .frame(minHeight: 70)
                .background(RoundedRectangle(cornerRadius: 20).fill(focused ? Theme.text : (selected ? Theme.chip : .clear)))
                .overlay(alignment: .leading) {
                    if selected {
                        RoundedRectangle(cornerRadius: 3)
                            .fill(Theme.accent)
                            .frame(width: 6, height: 32)
                            .offset(x: -20)
                    }
                }
                .accessibilityAddTraits(selected ? .isSelected : [])
                .animation(.easeOut(duration: 0.15), value: focused)
        }
    }
}

/// Réglage oui / non : toute la ligne est le bouton, l'interrupteur montre l'état.
struct SettingsToggle: View {
    let title: LocalizedStringKey
    var detail: LocalizedStringKey?
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 0) {
                Text(title).font(Theme.body(27, weight: .semibold))
                if let detail {
                    Text(detail).font(Theme.body(25, weight: .medium)).modifier(SecondaryText())
                }
            }
        }
        .buttonStyle(ToggleStyle(isOn: isOn))
        .accessibilityValue(isOn ? Text("Oui") : Text("Non"))
    }

    private struct SecondaryText: ViewModifier {
        @Environment(\.isFocused) private var focused

        func body(content: Content) -> some View {
            content.foregroundStyle(focused ? Theme.background.opacity(0.7) : Theme.textMuted)
        }
    }

    private struct ToggleStyle: ButtonStyle {
        let isOn: Bool

        func makeBody(configuration: Configuration) -> some View {
            ToggleBody(configuration: configuration, isOn: isOn)
        }
    }

    private struct ToggleBody: View {
        let configuration: ButtonStyleConfiguration
        let isOn: Bool
        @Environment(\.isFocused) private var focused

        private var track: Color {
            if isOn { return Theme.accent }
            return Color(hex: focused ? 0x6B6B6B : 0x2A2A2A)
        }

        var body: some View {
            HStack(spacing: 24) {
                configuration.label
                    .foregroundStyle(focused ? Theme.background : Theme.text)
                Spacer(minLength: 0)
                Capsule()
                    .fill(track)
                    .frame(width: 80, height: 46)
                    .overlay(alignment: isOn ? .trailing : .leading) {
                        Circle().fill(.white).frame(width: 34, height: 34).padding(6)
                    }
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 20)
            .frame(width: 1000)
            .frame(minHeight: 86)
            .background(RoundedRectangle(cornerRadius: 24).fill(focused ? Theme.text : Theme.surface))
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.15), value: focused)
            .animation(.easeOut(duration: 0.15), value: isOn)
        }
    }
}
