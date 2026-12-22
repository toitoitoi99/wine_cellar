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

extension BottleDraft {
    mutating func applyRetailSuggestion(_ product: RetailProduct, checkedOn: Date = .now) {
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
