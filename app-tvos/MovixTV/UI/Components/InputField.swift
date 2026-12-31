import SwiftUI
import UIKit

/// Champ de texte des trois télés : contour, et « OK pour modifier » quand il est
/// choisi. Le champ d'Apple ne sert que pour la recherche.
struct InputField: UIViewRepresentable {
    let label: String
    @Binding var text: String
    var capitals: UITextAutocapitalizationType = .sentences

    func makeCoordinator() -> Coordinator { Coordinator(text: $text) }

    func makeUIView(context: Context) -> UITextField {
        let field = Field()
        field.font = UIFont(name: Theme.FontName.bodySemiBold, size: 30)
        field.attributedPlaceholder = NSAttributedString(string: label, attributes: [.foregroundColor: UIColor(Theme.textMuted)])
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

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UITextField, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? 520, height: 92)
    }

    @MainActor
    final class Coordinator: NSObject {
        var text: Binding<String>
        init(text: Binding<String>) { self.text = text }
        @objc func changed(_ field: UITextField) { text.wrappedValue = field.text ?? "" }
    }

    private final class Field: UITextField {
        private static let line = UIColor(Color(hex: 0x2A2A2A))
        private let hint = UILabel()

        override init(frame: CGRect) {
            super.init(frame: frame)
            borderStyle = .none
            backgroundColor = UIColor(Color(hex: 0x151515))
            layer.cornerRadius = 20
            layer.borderWidth = 4
            layer.borderColor = Self.line.cgColor
            hint.text = String(localized: "OK pour modifier", bundle: L10n.bundle)
            hint.font = UIFont(name: Theme.FontName.bodyMedium, size: 25)
            hint.textColor = UIColor(Theme.textMuted)
            hint.isAccessibilityElement = false
            rightView = hint
            rightViewMode = .never
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("init(coder:)") }

        override func textRect(forBounds bounds: CGRect) -> CGRect { inside(bounds) }
        override func editingRect(forBounds bounds: CGRect) -> CGRect { inside(bounds) }
        override func placeholderRect(forBounds bounds: CGRect) -> CGRect { inside(bounds) }

        override func rightViewRect(forBounds bounds: CGRect) -> CGRect {
            let size = hint.intrinsicContentSize
            return CGRect(x: bounds.maxX - 28 - size.width, y: bounds.midY - size.height / 2, width: size.width, height: size.height)
        }

        private func inside(_ bounds: CGRect) -> CGRect {
            var rect = bounds.insetBy(dx: 28, dy: 4)
            if rightViewMode == .always { rect.size.width -= hint.intrinsicContentSize.width + 16 }
            return rect
        }

        override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
            super.didUpdateFocus(in: context, with: coordinator)
            layer.borderColor = (isFocused ? UIColor(Theme.text) : Self.line).cgColor
            rightViewMode = isFocused ? .always : .never
        }
    }
}
