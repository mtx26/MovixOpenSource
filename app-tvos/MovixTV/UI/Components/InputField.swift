import SwiftUI
import UIKit

/// Champ de saisie dont le texte reste centré en hauteur : une fois rempli, le
/// `TextField` de SwiftUI écrit le sien plus haut que son texte d'aide.
struct InputField: UIViewRepresentable {
    let label: String
    @Binding var text: String
    var capitals: UITextAutocapitalizationType = .sentences

    func makeCoordinator() -> Coordinator { Coordinator(text: $text) }

    func makeUIView(context: Context) -> UITextField {
        let field = Field()
        field.font = UIFont(name: Theme.FontName.bodyRegular, size: 28)
        field.placeholder = label
        field.accessibilityLabel = label
        field.autocapitalizationType = capitals
        field.autocorrectionType = .no
        field.textColor = UIColor(Theme.text)
        field.addTarget(context.coordinator, action: #selector(Coordinator.changed), for: [.editingChanged, .editingDidEnd])
        return field
    }

    func updateUIView(_ field: UITextField, context: Context) {
        context.coordinator.text = $text
        if field.text != text { field.text = text }
    }

    @MainActor
    final class Coordinator: NSObject {
        var text: Binding<String>
        init(text: Binding<String>) { self.text = text }
        @objc func changed(_ field: UITextField) { text.wrappedValue = field.text ?? "" }
    }

    /// tvOS éclaire le champ choisi : son texte passe en noir.
    private final class Field: UITextField {
        override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
            super.didUpdateFocus(in: context, with: coordinator)
            textColor = isFocused ? .black : UIColor(Theme.text)
        }
    }
}
