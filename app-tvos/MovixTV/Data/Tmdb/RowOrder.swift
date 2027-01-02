import Foundation

extension CatalogRow {
    /// Rangées dans l'ordre de l'accueil ; les sagas chargent elles-mêmes leurs cartes.
    nonisolated static func arrange(_ specs: [RowSpec], _ loaded: [CatalogRow], providers: [StreamingProvider] = [],
                                    personal: [String: [CatalogRow]] = [:]) -> [CatalogRow] {
        let byId = Dictionary(loaded.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return specs.flatMap { spec -> [CatalogRow] in
            switch spec.source {
            case .tmdb, .animeCatalogue: byId[spec.id].map { [$0] } ?? []
            case .providers: providers.isEmpty ? [] : [CatalogRow(spec: spec, items: [], providers: providers)]
            case .sagas: [CatalogRow(spec: spec, items: [])]
            case .because, .genres, .also: personal[spec.id] ?? []
            }
        }
    }
}
