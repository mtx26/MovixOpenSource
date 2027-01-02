import SwiftUI

/// Tutos du site, copiés par `app-ios/scripts/build-help.py`.
nonisolated struct HelpGuide: Decodable, Sendable, Identifiable {
    struct Part: Decodable, Sendable {
        enum Kind: String, Decodable, Sendable { case title, text, step, row, link }

        var kind: Kind
        var text: String
        var more: String?
        var url: String?
    }

    var slug: String
    var title: String
    var detail: String
    var parts: [Part]

    var id: String { slug }

    /// Titre ou texte qui contient ces mots.
    func matches(_ query: String) -> Bool {
        ([title, detail] + parts.flatMap { [$0.text, $0.more ?? ""] }).contains { $0.localizedStandardContains(query) }
    }

    static func all(english: Bool, bundle: Bundle = .main) -> [HelpGuide] {
        guard let url = bundle.url(forResource: "Help", withExtension: "json"), let data = try? Data(contentsOf: url),
              let all = try? JSONDecoder().decode([String: [HelpGuide]].self, from: data) else { return [] }
        return all[english ? "en" : "fr"] ?? []
    }
}

struct HelpScreen: View {
    @Environment(Router.self) private var router
    @State private var query = ""
    @State private var guides: [HelpGuide] = []

    var body: some View {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let shown = text.isEmpty ? guides : guides.filter { $0.matches(text) }
        Page(title: "Tutos") {
            if shown.isEmpty, !text.isEmpty { StateView(icon: "magnifyingglass", title: "Aucun tuto ne correspond à ta recherche") }
            LazyVStack(spacing: 0) {
                ForEach(shown) { guide in
                    Button { router.push(.tool(.guide(guide.slug))) } label: {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(verbatim: guide.title).font(.headline)
                                Text(verbatim: guide.detail).font(.footnote).foregroundStyle(Ink.muted)
                            }
                            .multilineTextAlignment(.leading)
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Ink.muted)
                        }
                        .foregroundStyle(.white).padding(.vertical, 14).contentShape(.rect)
                    }
                    .buttonStyle(PressStyle())
                    Ink.line.frame(height: 0.5)
                }
            }
            .padding(.horizontal, Ink.side)
        }
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: Text("Rechercher un tuto"))
        .onAppear { if guides.isEmpty { guides = HelpGuide.all(english: L10n.language == .en) } }
    }
}

struct GuideScreen: View {
    let slug: String
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    @State private var guide: HelpGuide?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let guide {
                    Text(verbatim: guide.title).font(.title.bold()).accessibilityAddTraits(.isHeader)
                    Text(verbatim: guide.detail).font(.subheadline).foregroundStyle(Ink.muted)
                    ForEach(guide.parts.indices, id: \.self) { part(guide.parts, $0) }
                }
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Ink.side).padding(.top, 8).padding(.bottom, Ink.tabBar + 24)
        }
        .background(Ink.background)
        .navigationBarTitleDisplayMode(.inline)
        .tint(Theme.accent)
        .onAppear { guide = HelpGuide.all(english: L10n.language == .en).first { $0.slug == slug } }
    }

    @ViewBuilder
    private func part(_ parts: [HelpGuide.Part], _ index: Int) -> some View {
        let one = parts[index]
        switch one.kind {
        case .title: BlockTitle(verbatim: one.text).padding(.top, 12)
        case .text: text(one.text)
        case .step:
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                // Rang dans la suite d'étapes qui contient celle-ci.
                let number = parts[...index].reversed().prefix { $0.kind == .step }.count
                Text(verbatim: "\(number)").font(.subheadline.bold()).foregroundStyle(Theme.accent).frame(width: 28, height: 28).background(Ink.card, in: Circle())
                text(one.text)
            }
        case .row:
            HStack(alignment: .top, spacing: 12) {
                text(one.text).fontWeight(.semibold).frame(maxWidth: .infinity, alignment: .leading)
                text(one.more ?? "").frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(12).background(Ink.card, in: RoundedRectangle(cornerRadius: 10))
        case .link:
            Button { open(one.url ?? "") } label: { Text(verbatim: one.text) }.buttonStyle(WideButtonStyle(primary: false))
        }
    }

    private func text(_ raw: String) -> Text {
        let site = SiteLink.page("", host: model.accounts.siteHost).host() ?? ""
        let full = raw.replacingOccurrences(of: "{{currentDomain}}", with: site)
        let rich = try? AttributedString(markdown: full, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))
        return Text(rich ?? AttributedString(full)).font(.body).foregroundStyle(Ink.soft)
    }

    /// Une adresse courte (`/help/dns`) est une page du site.
    private func open(_ raw: String) {
        if raw.hasPrefix("/") { openURL(URL(string: raw, relativeTo: SiteLink.page("", host: model.accounts.siteHost))?.absoluteURL ?? SiteLink.page("", host: nil)) }
        else if let url = URL(string: raw) { openURL(url) }
    }
}

/// « Adresses officielles » : celles que l'appli connaît déjà, et le site qui les tient à jour.
struct AddressesScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    @State private var hosts: [String] = []

    var body: some View {
        Page(title: "Adresses officielles", subtitle: Text("Si une adresse est bloquée, essaie la suivante.")) {
            VStack(spacing: 0) {
                ForEach(hosts, id: \.self) { host in
                    Button { openURL(SiteLink.page("", host: host)) } label: {
                        HStack {
                            Text(verbatim: host).font(.headline)
                            Spacer()
                            if host == model.accounts.siteHost { Text("Utilisée").font(.footnote).foregroundStyle(Ink.muted) }
                            Image(systemName: "arrow.up.right").font(.footnote.weight(.semibold)).foregroundStyle(Ink.muted)
                        }
                        .foregroundStyle(.white).padding(.horizontal, 16).frame(minHeight: 52).contentShape(.rect)
                    }
                    .buttonStyle(PressStyle())
                    .accessibilityHint(Text("Ouvre Safari"))
                    if host != hosts.last { Ink.line.frame(height: 0.5) }
                }
            }
            .background(Ink.card, in: RoundedRectangle(cornerRadius: Ink.corner))
            .padding(.horizontal, Ink.side)
            if hosts.isEmpty { ProgressView().frame(maxWidth: .infinity) }
            Button { openURL(URL(string: "https://movix.online")!) } label: { Text("Voir la liste à jour") }
                .buttonStyle(WideButtonStyle(primary: false)).padding(.horizontal, Ink.side)
        }
        .task { hosts = await model.accounts.api.hosts.addresses() }
    }
}
