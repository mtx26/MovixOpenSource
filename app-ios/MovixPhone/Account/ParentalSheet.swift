import SwiftUI

/// Demande du code parental : `verify` avant une action protégée, `create` pour en choisir un
/// (`current` : celui qu'il remplace). `action` part une fois la feuille refermée, avec le code donné.
struct ParentalRequest: Identifiable {
    enum Kind { case verify, create }

    let id = UUID()
    let kind: Kind
    var current: String?
    /// Serveur muet : le dernier code donné sur l'appareil suffit.
    var trustingCopy = false
    /// Pour passer sur un profil moins limité : la feuille le dit.
    var lessLimited = false
    let action: (String) -> Void
}

extension View {
    func parentalGate(_ request: Binding<ParentalRequest?>) -> some View { modifier(ParentalGate(request: request)) }
}

private struct ParentalGate: ViewModifier {
    @Binding var request: ParentalRequest?
    @State private var approved: (() -> Void)?

    func body(content: Content) -> some View {
        content.sheet(item: $request, onDismiss: {
            let action = approved
            approved = nil
            action?()
        }) { request in
            ParentalSheet(request: request) { code in approved = { request.action(code) } }
                .presentationDetents([.large])
                .preferredColorScheme(.dark)
        }
    }
}

/// Pavé de chiffres : le code part tout seul au quatrième.
private struct ParentalSheet: View {
    let request: ParentalRequest
    let onApproved: (String) -> Void

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var typed = ""
    /// Premier code saisi, à confirmer (`create`).
    @State private var first: String?
    @State private var problem: LocalizedStringKey?

    private var lock: ParentalLock { model.accounts.parental }

    var body: some View {
        VStack(spacing: 22) {
            HStack { Spacer(); RoundButton(title: "Fermer", icon: "xmark") { dismiss() } }
            Spacer(minLength: 0)
            title.font(.title2.bold())
            if request.kind == .verify {
                Text(request.lessLimited ? "Ce profil est moins limité. Demande le code à un parent." : "Entre le code parental pour continuer.")
                    .font(.subheadline).foregroundStyle(Ink.muted)
            }
            HStack(spacing: 12) {
                ForEach(0..<ParentalRules.length, id: \.self) { index in
                    RoundedRectangle(cornerRadius: 8).fill(.white.opacity(0.05))
                        .stroke(index == typed.count ? .white : Ink.line, lineWidth: index == typed.count ? 2 : 1)
                        .overlay { if index < typed.count { Circle().fill(.white).frame(width: 12, height: 12) } }
                        .frame(width: 48, height: 56)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("\(typed.count) chiffres sur \(ParentalRules.length)"))
            (problem.map { Text($0) } ?? Text(verbatim: " ")).font(.subheadline).foregroundStyle(Theme.error)
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(82), spacing: 18), count: 3), spacing: 14) {
                ForEach(1..<10, id: \.self, content: digit)
                Color.clear
                digit(0)
                Button { if typed.count < ParentalRules.length { typed = String(typed.dropLast()) } } label: {
                    Image(systemName: "delete.left").font(.title2).frame(width: 74, height: 74).contentShape(.rect)
                }
                .accessibilityLabel(Text("Effacer"))
            }
            if request.kind == .verify, lock.ofAccount {
                Text("Code oublié ? Choisis-en un nouveau sur le site Movix, dans « Gérer les profils ».").font(.footnote).foregroundStyle(Ink.muted)
            }
            Spacer(minLength: 0)
        }
        .multilineTextAlignment(.center)
        .foregroundStyle(.white)
        .padding(Ink.side)
        .frame(maxWidth: .infinity)
        .background(Ink.background)
        .sensoryFeedback(.error, trigger: problem != nil) { _, wrong in wrong }
    }

    @ViewBuilder
    private var title: some View {
        switch request.kind {
        case .verify: Text("Code parental")
        case .create: first == nil ? Text("Choisis un code à 4 chiffres") : Text("Confirme le code")
        }
    }

    private func digit(_ value: Int) -> some View {
        Button { type(value) } label: {
            Text(verbatim: "\(value)").font(.title.weight(.medium)).frame(width: 74, height: 74).background(Ink.card, in: Circle())
        }
        .buttonStyle(PressStyle())
    }

    private func type(_ value: Int) {
        guard typed.count < ParentalRules.length else { return }
        problem = nil
        typed += "\(value)"
        guard typed.count == ParentalRules.length else { return }
        let code = typed
        Task {
            // Le dernier point se voit avant la réponse ; points pleins jusque-là : un second code ne part pas.
            try? await Task.sleep(for: .milliseconds(150))
            await submit(code)
            typed = ""
        }
    }

    private func submit(_ code: String) async {
        let outcome: ParentalLock.Outcome
        switch request.kind {
        case .verify: outcome = await lock.check(code, trustingCopy: request.trustingCopy)
        case .create:
            guard let first else { return first = code }
            guard first == code else {
                self.first = nil
                return problem = "Les deux codes sont différents. Recommence."
            }
            outcome = await lock.set(code, replacing: request.current)
        }
        first = nil
        if case .ok = outcome {
            onApproved(code)
            dismiss()
        } else {
            problem = outcome.problem
        }
    }
}

extension ParentalLock.Outcome {
    /// Pourquoi le code n'a pas été pris ou retiré.
    var problem: LocalizedStringKey? {
        switch self {
        case .ok: nil
        case .wrong: "Ce n'est pas le bon code."
        case .wait: "Trop d'essais : attends une minute."
        case .offline: "Le serveur Movix ne répond pas. Rien n'a changé : réessaie dans un instant."
        }
    }
}
