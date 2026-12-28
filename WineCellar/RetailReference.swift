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
    mutating func useLabelVintage(_ year: String) {
        vintage = year
        guard let previous = retailReference, previous.vintage != year else { return }
        // A store snapshot belongs to one vintage. Never move it to a corrected year.
        retailReference = nil
        if drinkingNote == previous.advice {
            drinkingNote = ""
            let (start, end) = previous.drinkingYears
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
        Text("Saved listing. Vinmonopolet or its partners handle orders, purchases and collection.")
            .font(.footnote).foregroundStyle(.secondary)
    }
}
