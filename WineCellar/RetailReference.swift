import Foundation
import SwiftUI

/// A dated snapshot, separate from the cellar owner's editable price and notes.
struct RetailReference: Codable, Equatable {
    let productID: String
    let name: String
    let vintage: String?
    let volume: String?
    let priceNOK: String?
    let advice: String?
    let checkedOn: Date

    var url: URL { URL(string: "https://www.vinmonopolet.no")!.appending(path: "p").appending(component: productID) }
}

enum RetailImport {
    case fillBlanks, replaceName, identityOnly, replaceIdentity

    var includesOffer: Bool { self == .fillBlanks || self == .replaceName }
}

extension BottleDraft {
    mutating func useLabelVintage(_ year: String) {
        vintage = year
        guard let previous = retailReference, previous.vintage != year else { return }
        // A store snapshot belongs to one vintage. Never move it to a corrected year.
        retailReference = nil
        if drinkingNote == previous.advice {
            drinkingNote = ""
            let (start, end) = RetailPage.drinkingYears(in: previous.advice)
            if drinkFrom == (start ?? ""), drinkThrough == (end ?? "") {
                drinkFrom = ""
                drinkThrough = ""
            }
        }
        if currency == "NOK", priceLow == priceHigh, let price = previous.priceNOK,
           let recorded = Decimal(string: priceLow), recorded == Decimal(string: price) {
            priceLow = ""
            priceHigh = ""
        }
    }

    mutating func applyRetailSuggestion(_ product: RetailProduct, mode: RetailImport = .fillBlanks, checkedOn: Date = .now) {
        guard !WineStyle(name).conflicts(with: product.name) else { return }
        let year = vintage.trimmingCharacters(in: .whitespacesAndNewlines)
        if mode == .replaceName || mode == .replaceIdentity || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            name = product.nameWithoutVintage
        }
        if region.isEmpty, let place = product.region { region = place }
        if producer.isEmpty, let maker = product.producer { producer = maker }
        guard mode.includesOffer, year.isEmpty || year == product.vintage else { return }
        if let titleYear = RetailMatch.titleYear(product.name), titleYear != product.vintage { return }
        if year.isEmpty, let listed = product.vintage { vintage = listed }
        retailReference = RetailReference(productID: product.id, name: product.name, vintage: product.vintage,
                                          volume: product.volume, priceNOK: product.priceNOK, advice: product.advice,
                                          checkedOn: checkedOn)
        if let amount = product.priceNOK, priceLow.isEmpty, priceHigh.isEmpty {
            // One retailer's bottle price, not a market range or a price per litre.
            priceLow = amount
            priceHigh = amount
            currency = "NOK"
        }
        if drinkingNote.isEmpty { drinkingNote = product.advice ?? "" }
        if drinkFrom.isEmpty && drinkThrough.isEmpty {
            drinkFrom = product.drinkFrom ?? ""
            drinkThrough = product.drinkThrough ?? ""
        }
    }
}

struct RetailReferenceRows: View {
    let reference: RetailReference

    var body: some View {
        Link(destination: reference.url) {
            Label(reference.name, systemImage: "arrow.up.right.square")
        }
        if let volume = reference.volume { LabeledContent("Listed size", value: volume) }
        if let vintage = reference.vintage { LabeledContent("Listed vintage", value: vintage) }
        if let price = reference.priceNOK { LabeledContent("Listed bottle price", value: "NOK \(price)") }
        if let advice = reference.advice { Text(advice) }
        LabeledContent("Checked", value: reference.checkedOn.formatted(date: .abbreviated, time: .omitted))
    }
}
