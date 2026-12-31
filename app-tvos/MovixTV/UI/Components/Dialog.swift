import SwiftUI

/// Réponse proposée par une question.
struct DialogAction {
    let label: LocalizedStringKey
    var action: () -> Void = {}
}

extension View {
    /// Question dans une boîte au centre de l'écran, la même que sur Android TV et LG. Le premier
    /// bouton a le focus : y mettre la réponse sans risque. Menu ferme sans rien
    /// faire, sauf si une réponse est obligatoire (`dismissible: false`).
    func dialog(_ title: LocalizedStringKey, message: LocalizedStringKey, isPresented: Binding<Bool>,
                dismissible: Bool = true, actions: [DialogAction]) -> some View {
        modifier(DialogModifier(title: title, message: message, isPresented: isPresented,
                                dismissible: dismissible, actions: actions))
    }
}

private struct DialogModifier: ViewModifier {
    let title: LocalizedStringKey
    let message: LocalizedStringKey
    @Binding var isPresented: Bool
    let dismissible: Bool
    let actions: [DialogAction]
    @State private var chosen: (() -> Void)?

    func body(content: Content) -> some View {
        // L'action part une fois la question refermée : elle peut ouvrir un autre écran.
        content.fullScreenCover(isPresented: $isPresented, onDismiss: {
            let action = chosen
            chosen = nil
            action?()
        }) {
            DialogScreen(title: title, message: message, actions: actions) { action in
                chosen = action
                isPresented = false
            }
            .onExitCommand { if dismissible { isPresented = false } }
            .presentationBackground(Theme.background.opacity(0.8))
        }
    }
}

private struct DialogScreen: View {
    let title: LocalizedStringKey
    let message: LocalizedStringKey
    let actions: [DialogAction]
    let onChoose: (@escaping () -> Void) -> Void
    @FocusState private var focused: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title)
                .font(Theme.display(44))
                .foregroundStyle(Theme.text)
            Text(message)
                .font(Theme.body(27))
                .lineSpacing(8)
                .foregroundStyle(Color(hex: 0xD2D2CE))
                .padding(.top, 32)
            HStack(spacing: 20) {
                ForEach(actions.indices, id: \.self) { index in
                    Button { onChoose(actions[index].action) } label: { Text(actions[index].label) }
                        .buttonStyle(PillButtonStyle())
                        .focused($focused, equals: index)
                }
            }
            .padding(.top, 36)
        }
        .padding(56)
        .frame(width: 1040, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 28).fill(Theme.surface))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea()
        .defaultFocus($focused, 0)
    }
}
