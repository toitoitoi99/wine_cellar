import Foundation

/// A catalogue describes a wine, not the vintage, price or condition of this bottle.
struct CatalogueWine: Identifiable, Equatable, Sendable {
    let name: String
    let producer: String
    let region: String
    let country: String
    let lwins: [String]
    let elid: String?

    init(name: String, producer: String, region: String, country: String, lwins: [String], elid: String? = nil) {
        self.name = name
        self.producer = producer
        self.region = region
        self.country = country
        self.lwins = lwins
        self.elid = elid
    }

    var id: String { elid ?? lwins[0] }
    var place: String { [region, country].filter { !$0.isEmpty }.joined(separator: ", ") }

    /// Keep the more complete local record when ELID returns its LWIN or a historical alias.
    /// Two wines with the same printed name can still have different identities.
    static func additionalMatches(_ online: [Self], beyond local: [Self]) -> [Self] {
        var identifiers = Set(local.flatMap(\.lwins))
        var seen = Set(local.map(\.id))
        return online.filter { wine in
            let newIdentity = identifiers.isDisjoint(with: wine.lwins) && !seen.contains(wine.id)
            identifiers.formUnion(wine.lwins)
            seen.insert(wine.id)
            return newIdentity
        }
    }
}

extension BottleDraft {
    /// Use the same proposed draft for the preview and confirmation. A linked retailer
    /// snapshot must never silently migrate to a different wine.
    mutating func applyCatalogueWine(_ wine: CatalogueWine, replaceName: Bool, replaceProducer: Bool, replaceRegion: Bool) {
        func use(_ current: String, _ candidate: String, replace: Bool) -> String {
            guard !candidate.isEmpty, current.isEmpty || (replace && retailReference == nil) else { return current }
            return candidate
        }
        name = use(name, wine.name, replace: replaceName)
        producer = use(producer, wine.producer, replace: replaceProducer)
        region = use(region, wine.place, replace: replaceRegion)
    }
}
