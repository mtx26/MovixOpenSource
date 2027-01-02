import SwiftUI

enum ToolPage: Hashable {
    case uhd, suggestions, debrid, help, addresses
    case guide(String)
    case newRequest

    /// Les demandes sont fermées à un profil limité, comme sur le site.
    var closedUnderLimit: Bool { self == .newRequest }
}

struct ToolDestination: View {
    let page: ToolPage

    var body: some View {
        switch page {
        case .uhd: UhdScreen()
        case .suggestions: SuggestionsScreen()
        case .newRequest: NewRequestScreen()
        case .debrid: DebridScreen()
        case .help: HelpScreen()
        case .guide(let slug): GuideScreen(slug: slug)
        case .addresses: AddressesScreen()
        }
    }
}

/// Rappel doré des pages réservées au VIP.
struct VipNotice: View {
    let detail: LocalizedStringKey
    @Environment(Router.self) private var router

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "crown.fill").foregroundStyle(Ink.vip)
            VStack(alignment: .leading, spacing: 2) {
                Text("VIP requis").font(.subheadline.weight(.semibold))
                Text(detail).font(.footnote).foregroundStyle(Ink.soft)
            }
            Spacer(minLength: 0)
            Button { router.push(.settings(.vip)) } label: { Text("Clé VIP").font(.subheadline.weight(.semibold)).frame(minHeight: 44).contentShape(.rect) }
                .foregroundStyle(Ink.vip)
        }
        .foregroundStyle(.white).padding(14)
        .background(Ink.vip.opacity(0.1), in: RoundedRectangle(cornerRadius: Ink.corner))
        .overlay(RoundedRectangle(cornerRadius: Ink.corner).stroke(Ink.vip.opacity(0.35)))
        .padding(.horizontal, Ink.side)
    }
}

// MARK: Débrideur

nonisolated enum DebridService: String, Codable, CaseIterable, Sendable {
    case deepbrid, realdebrid, debridr

    var name: String {
        switch self {
        case .deepbrid: "Deepbrid"
        case .realdebrid: "Real-Debrid"
        case .debridr: "DebridR"
        }
    }
}

/// Lien débridé, gardé sur cet iPhone comme le site le garde dans son navigateur.
nonisolated struct DebridItem: Codable, Sendable, Identifiable, Equatable {
    var source: String
    var link: String
    var filename: String
    var size: Double
    var service: DebridService
    var date = Date()

    var id: String { "\(service.rawValue)|\(source)" }

    private static let prefix = "debrid_history|"
    private static let limit = 50

    static func read(profile: String, _ defaults: UserDefaults = .standard) -> [DebridItem] {
        defaults.data(forKey: prefix + profile).flatMap { try? JSONDecoder().decode([DebridItem].self, from: $0) } ?? []
    }

    static func write(_ items: [DebridItem], profile: String, _ defaults: UserDefaults = .standard) {
        defaults.set(try? JSONEncoder().encode(Array(items.prefix(limit))), forKey: prefix + profile)
    }

    /// Compte quitté : aucun lien ne reste sur l'iPhone.
    static func forgetAll(_ defaults: UserDefaults = .standard) {
        for key in defaults.dictionaryRepresentation().keys where key.hasPrefix(prefix) { defaults.removeObject(forKey: key) }
    }
}

private nonisolated struct DebridServices: Decodable, Sendable { var providers: [String] }
private nonisolated struct DebridAnswer: Decodable, Sendable {
    struct Link: Decodable, Sendable { var link: String; var filename: String?; var filesize: Double? }
    var data: Link?
    var error: String?
}

struct DebridScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    @State private var input = ""
    @State private var services: [DebridService] = []
    @State private var service = DebridService.deepbrid
    @State private var loading = true
    @State private var busy = false
    @State private var problem: Text?
    @State private var offline = false
    @State private var history: [DebridItem] = []
    @State private var copied: String?

    private var link: String { input.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        Page(title: "Débrideur", subtitle: Text("Transforme un lien 1fichier en téléchargement direct.")) {
            if let key = model.vip.activeKey {
                VStack(alignment: .leading, spacing: 14) {
                    TextField("Coller un lien à débrider", text: $input, prompt: Text(verbatim: "https://1fichier.com/…"))
                        .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled().submitLabel(.go)
                        .onSubmit { Task { await unlock(key) } }
                        .fieldBox()
                    if loading { ProgressView() } else if offline {
                        HStack {
                            Text("Le serveur Movix ne répond pas. Vérifie ta connexion, puis réessaie.").font(.footnote).foregroundStyle(Theme.error)
                            Spacer(minLength: 8)
                            Chip(label: Text("Réessayer")) { Task { await loadServices(key) } }
                        }
                    } else if services.isEmpty {
                        Text("Aucun débrideur n'est disponible pour le moment.").font(.footnote).foregroundStyle(Ink.muted)
                    } else {
                        HStack(spacing: 8) {
                            ForEach(services, id: \.self) { one in Chip(label: Text(verbatim: one.name), selected: service == one) { service = one } }
                        }
                    }
                    Button { Task { await unlock(key) } } label: { if busy { ProgressView() } else { Text("Débrider") } }
                        .buttonStyle(WideButtonStyle()).disabled(busy || link.isEmpty || !services.contains(service))
                    if let problem { problem.font(.footnote).foregroundStyle(Theme.error) }
                }
                .foregroundStyle(.white).padding(.horizontal, Ink.side)
                .task(id: key) { await loadServices(key) }
            } else {
                VipNotice(detail: "Le débrideur est réservé au VIP.")
            }
            if model.vip.activeKey != nil { past }
        }
        .sensoryFeedback(.success, trigger: copied) { _, new in new != nil }
        .onChange(of: model.downloadProfile, initial: true) { history = DebridItem.read(profile: model.downloadProfile) }
    }

    private var past: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                BlockTitle("Historique")
                Spacer()
                if !history.isEmpty { Button("Tout effacer") { save([]) }.foregroundStyle(Theme.accent).frame(minHeight: 44) }
            }
            if history.isEmpty { Text("Tes liens débridés s'affichent ici.").font(.subheadline).foregroundStyle(Ink.muted) }
            ForEach(history) { row($0) }
        }
        .padding(.horizontal, Ink.side)
    }

    private func row(_ item: DebridItem) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(verbatim: item.filename.isEmpty ? item.source : item.filename).font(.subheadline.weight(.semibold)).lineLimit(2)
            HStack(spacing: 6) {
                Text(verbatim: item.service.name)
                if item.size > 0 { Text(verbatim: Int64(item.size).formatted(.byteCount(style: .file).locale(model.language.locale))) }
            }
            .font(.footnote).foregroundStyle(Ink.muted)
            HStack(spacing: 10) {
                Button { if let url = URL(string: item.link) { openURL(url) } } label: { Text("Télécharger") }.buttonStyle(WideButtonStyle())
                Button {
                    UIPasteboard.general.string = item.link
                    copied = item.id
                } label: { Text(copied == item.id ? "Copié" : "Copier le lien") }.buttonStyle(WideButtonStyle(primary: false))
            }
        }
        .foregroundStyle(.white).padding(14).background(Ink.card, in: RoundedRectangle(cornerRadius: Ink.corner))
        .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: Ink.corner))
        .contextMenu { Button("Supprimer", systemImage: "trash", role: .destructive) { save(history.filter { $0.id != item.id }) } }
    }

    private func save(_ items: [DebridItem]) {
        DebridItem.write(items, profile: model.downloadProfile)
        history = DebridItem.read(profile: model.downloadProfile)
    }

    private func loadServices(_ key: String) async {
        loading = true
        let answer = try? await model.sources.api.json(DebridServices.self, "GET", "api/media/debrid/providers", headers: ["x-access-key": key])
        guard !Task.isCancelled else { return }
        offline = answer == nil
        services = DebridService.allCases.filter { answer?.providers.contains($0.rawValue) == true }
        if let first = services.first, !services.contains(service) { service = first }
        loading = false
    }

    private func unlock(_ key: String) async {
        guard !busy, !link.isEmpty, services.contains(service) else { return }
        let source = link, service = service, profile = model.downloadProfile
        (busy, problem) = (true, nil)
        defer { busy = false }
        let body = try? JSONEncoder().encode(["link": source, "provider": service.rawValue])
        // Le message du serveur accompagne un refus : le corps se lit dans tous les cas.
        let reply = try? await model.sources.api.request("POST", "api/media/debrid/unlock", headers: ["x-access-key": key], json: body, timeout: 60)
        let answer = reply.flatMap { try? JSONDecoder().decode(DebridAnswer.self, from: $0.0) }
        guard let code = reply?.1, (200..<300).contains(code), let found = answer?.data, var address = URLComponents(string: found.link.trimmingCharacters(in: .whitespacesAndNewlines)),
              address.scheme == "http" || address.scheme == "https" else {
            return problem = answer?.error.map { Text(verbatim: $0) } ?? Text("Le lien n'a pas pu être débridé. Réessaie.")
        }
        // Profil changé pendant l'attente : ce lien n'est pas le sien.
        guard profile == model.downloadProfile else { return }
        if service == .realdebrid { address.scheme = "https" }
        let item = DebridItem(source: source, link: address.string ?? found.link, filename: found.filename ?? "", size: found.filesize ?? 0, service: service)
        save([item] + history.filter { $0.id != item.id })
        input = ""
    }
}
