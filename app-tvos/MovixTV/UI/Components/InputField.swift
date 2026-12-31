import SwiftUI
import UIKit

/// Champ de texte des trois télés : contour, et « OK pour modifier » quand il est
/// choisi. Le champ d'Apple ne sert que pour la recherche.
struct InputField: UIViewRepresentable {
    let label: String
    @Binding var text: String
    var capitals: UITextAutocapitalizationType = .sentences

    func makeCoordinator() -> Coordinator { Coordinator(text: $text) }

    func makeUIView(context: Context) -> InputBox {
        let box = InputBox(label: label)
        box.input.autocapitalizationType = capitals
        box.input.addTarget(context.coordinator, action: #selector(Coordinator.changed), for: [.editingChanged, .editingDidEnd])
        return box
    }

    func updateUIView(_ box: InputBox, context: Context) {
        context.coordinator.text = $text
        box.show(text)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: InputBox, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? 520, height: 92)
    }

    @MainActor
    final class Coordinator: NSObject {
        var text: Binding<String>
        init(text: Binding<String>) { self.text = text }
        @objc func changed(_ field: UITextField) { text.wrappedValue = field.text ?? "" }
    }
}

/// Le champ d'Apple, une fois choisi, impose son cadre gris et assombrit son texte : il reste caché
/// et ne sert qu'à ouvrir le clavier. Ce qui se voit et prend le focus est dessiné ici.
final class InputBox: UIControl {
    private static let line = UIColor(Color(hex: 0x2A2A2A))

    /// Hors du parcours du focus, que seule la boîte reçoit.
    private final class Hidden: UITextField {
        override var canBecomeFocused: Bool { false }
    }

    let input: UITextField = Hidden()
    private let content = UILabel()
    private let hint = UILabel()
    private let label: String

    init(label: String) {
        self.label = label
        super.init(frame: .zero)
        backgroundColor = UIColor(Color(hex: 0x151515))
        layer.cornerRadius = 20
        layer.borderWidth = 4
        layer.borderColor = Self.line.cgColor

        input.placeholder = label
        input.autocorrectionType = .no
        input.alpha = 0
        content.font = UIFont(name: Theme.FontName.bodySemiBold, size: 30)
        hint.text = String(localized: "OK pour modifier", bundle: L10n.bundle)
        hint.font = UIFont(name: Theme.FontName.bodyMedium, size: 25)
        hint.textColor = UIColor(Theme.textMuted)
        hint.isHidden = true
        for view in [input, content, hint] { addSubview(view) }

        isAccessibilityElement = true
        accessibilityLabel = label
        accessibilityTraits = .button
        show("")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:)") }

    func show(_ text: String) {
        if input.text != text { input.text = text }
        content.text = text.isEmpty ? label : text
        content.textColor = UIColor(text.isEmpty ? Theme.textMuted : Theme.text)
        accessibilityValue = text
    }

    override var canBecomeFocused: Bool { isEnabled && isUserInteractionEnabled }

    override func layoutSubviews() {
        super.layoutSubviews()
        let inside = bounds.insetBy(dx: 28, dy: 4)
        let size = hint.intrinsicContentSize
        hint.frame = CGRect(x: inside.maxX - size.width, y: bounds.midY - size.height / 2, width: size.width, height: size.height)
        content.frame = inside
        if !hint.isHidden { content.frame.size.width = max(0, inside.width - size.width - 16) }
        input.frame = bounds
    }

    override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        super.didUpdateFocus(in: context, with: coordinator)
        layer.borderColor = (isFocused ? UIColor(Theme.text) : Self.line).cgColor
        hint.isHidden = !isFocused
        setNeedsLayout()
    }

    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        guard presses.contains(where: { $0.type == .select }) else { return super.pressesEnded(presses, with: event) }
        input.becomeFirstResponder()
    }

    override func accessibilityActivate() -> Bool { input.becomeFirstResponder() }
}
