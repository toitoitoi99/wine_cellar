import Foundation
import SwiftData
import SwiftUI

struct BottleEditor: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(\.modelContext) private var context
    @State private var quantity = 1
    @State private var draft: BottleDraft
    @State private var saveError: String?
    @State private var processingLabel = false
    private enum ScanLookup: String { case ask, automatic, manual }
    @AppStorage("vinmonopoletScanLookup") private var scanLookup = ScanLookup.ask
    @State private var askToSearch = false
    @State private var lookup: Lookup?
    @FocusState private var typing: Bool

    private let action: BottleAction

    private struct Lookup: Identifiable {
        let id = UUID()
        let url: URL
        let name: String
        let vintage: String
    }

    init(action: BottleAction) {
        self.action = action
        _draft = State(initialValue: action.draft)
    }

    var body: some View {
        NavigationStack {
            Form {
                if action.addsBottles {
                    Section {
                        Stepper("Quantity: \(quantity)", value: $quantity, in: 1...999)
                            .accessibilityIdentifier("editor.quantity")
                        HStack {
                            Text("Quick pick").foregroundStyle(.secondary)
                            Spacer()
                            ForEach([1, 6, 12], id: \.self) { count in
                                Button("\(count)") { quantity = count }
                                    .buttonStyle(.bordered)
                                    .accessibilityLabel("Set quantity to \(count)")
                                    .accessibilityIdentifier("editor.quantity.\(count)")
                            }
                        }
                    } footer: {
                        Text("Each bottle gets its own record. Enter the price per bottle.")
                    }
                }
                LabelCaptureView(draft: $draft, isProcessing: $processingLabel) { scanned in
                    guard RetailPage.searchURL(name: scanned.name, producer: scanned.producer, vintage: scanned.vintage) != nil else { return }
                    switch scanLookup {
                    case .automatic: openLookup(for: scanned)
                    case .ask:
                        scanLookup = .manual
                        askToSearch = true
                    case .manual: break
                    }
                }
                Section {
                    textRow("Wine name", text: $draft.name, id: "name")
                    textRow("Producer", text: $draft.producer, id: "producer")
                    textRow("Vintage", text: $draft.vintage, id: "vintage")
                    textRow("Wine region", text: $draft.region, id: "region")
                } header: {
                    Text("Wine")
                } footer: {
                    Text("Check the label details or enter them by hand. Only the wine name is required.")
                }
                Section {
                    Toggle("Look up after scanning", isOn: Binding(
                        get: { scanLookup == .automatic },
                        set: { scanLookup = $0 ? .automatic : .manual }
                    ))
                        .accessibilityIdentifier("retail.automatic")
                    Button("Look up at Vinmonopolet", systemImage: "magnifyingglass") {
                        openLookup(for: draft)
                    }
                    .disabled(processingLabel || RetailPage.searchURL(name: draft.name, producer: draft.producer, vintage: draft.vintage) == nil)
                    .accessibilityIdentifier("retail.search")
                } header: {
                    Text("Norwegian wine lookup")
                } footer: {
                    Text("Search Vinmonopolet using the wine details, never your photo or personal notes. Confirm the bottle and size to fill empty fields.")
                }
                if let reference = draft.retailReference {
                    Section("Vinmonopolet listing") { RetailReferenceRows(reference: reference) }
                }
                provenance
                price
                Section {
                    textRow("From year", text: $draft.drinkFrom, id: "drinkFrom", keyboard: .numberPad)
                    textRow("Through year", text: $draft.drinkThrough, id: "drinkThrough", keyboard: .numberPad)
                    textRow("Drinking advice", text: $draft.drinkingNote, id: "drinkingNote")
                } header: {
                    Text("Drinking window")
                } footer: {
                    Text("Use years when the source gives them. Advice such as “ready now” does not imply a last drinking year.")
                }
            }
            .navigationTitle(action.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .accessibilityIdentifier("editor.cancel")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(quantity == 1 ? "Save" : "Save \(quantity)", action: save)
                        .disabled(processingLabel)
                        .accessibilityIdentifier("editor.save")
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { typing = false }
                }
            }
            .sheet(item: $lookup) { request in
                RetailLookupView(searchURL: request.url, name: request.name, vintage: request.vintage) { product in
                    draft.applyRetailSuggestion(product)
                }
            }
            .confirmationDialog("Look up this wine at Vinmonopolet?", isPresented: $askToSearch, titleVisibility: .visible) {
                Button("Look up this bottle") { openLookup(for: draft) }
                Button("Always look up after scanning") {
                    scanLookup = .automatic
                    openLookup(for: draft)
                }
                Button("Skip automatic lookups", role: .cancel) {}
            } message: {
                Text("The search uses the wine name and producer. Vinmonopolet never receives your photo or cellar notes. Saved bottles can sync privately through iCloud.")
            }
            .alert("Couldn’t save bottle", isPresented: Binding(
                get: { saveError != nil },
                set: { if !$0 { saveError = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(saveError ?? "")
            }
        }
    }

    private var provenance: some View {
        Section("Acquisition") {
            Picker("Acquisition type", selection: $draft.acquisition) {
                Text("Gift").tag(Acquisition.gift)
                Text("Purchase").tag(Acquisition.purchase)
                Text("Other").tag(Acquisition.other)
            }
            .accessibilityIdentifier("editor.acquisition")
            switch draft.acquisition {
            case .gift:
                textRow("Gift origin", text: $draft.source, id: "source")
                textRow("Given by", text: $draft.giver, id: "giver")
            case .purchase:
                textRow("Shop or location", text: $draft.source, id: "source")
            case .other:
                textRow("Acquired from", text: $draft.source, id: "source")
            }
            DatePicker(acquisitionDateLabel, selection: $draft.acquiredOn, displayedComponents: .date)
                .accessibilityIdentifier("editor.acquiredOn")
        }
    }

    private var acquisitionDateLabel: LocalizedStringKey {
        switch draft.acquisition {
        case .gift: "Date received"
        case .purchase: "Date purchased"
        case .other: "Date acquired"
        }
    }

    private var price: some View {
        Section {
            textRow("Lower price", text: $draft.priceLow, id: "priceLow", keyboard: .decimalPad)
            textRow("Upper price", text: $draft.priceHigh, id: "priceHigh", keyboard: .decimalPad)
            textRow("Currency", text: $draft.currency, id: "currency", keyboard: .asciiCapable)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
        } header: {
            Text("Price range")
        } footer: {
            Text("Enter a known lower or upper price, or both. Use a three-letter currency code such as USD or EUR. Leave unknown prices blank.")
        }
    }

    private func textRow(_ title: LocalizedStringKey, text: Binding<String>, id: String,
                         keyboard: UIKeyboardType = .default) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.secondary).accessibilityHidden(true)
            TextField(title, text: text, prompt: Text("Not entered"))
                .keyboardType(keyboard)
                .focused($typing)
                .accessibilityLabel(Text(title))
                .accessibilityIdentifier("editor.\(id)")
        }
    }

    private func openLookup(for bottle: BottleDraft) {
        guard let url = RetailPage.searchURL(name: bottle.name, producer: bottle.producer, vintage: bottle.vintage) else { return }
        typing = false
        lookup = Lookup(url: url, name: bottle.name.isEmpty ? bottle.producer : bottle.name, vintage: bottle.vintage)
    }

    private func save() {
        typing = false
        do {
            try action.save(BottleEntry.validated(draft, locale: locale), quantity: quantity, in: context)
            dismiss()
        } catch {
            saveError = error.localizedDescription
        }
    }
}

/// Transforms a copy only: an invalid range or a persistence error never changes the form.
enum BottleEntry {
    enum Issue: LocalizedError, Equatable {
        case missingName, lowerPrice, upperPrice, priceOrder, currency, startYear, endYear, yearOrder

        var errorDescription: String? {
            switch self {
            case .missingName: "Enter the wine name."
            case .lowerPrice: "Enter a nonnegative lower price without a currency symbol or thousands separators."
            case .upperPrice: "Enter a nonnegative upper price without a currency symbol or thousands separators."
            case .priceOrder: "The upper price must be at least the lower price."
            case .currency: "Enter a three-letter ISO currency code, such as USD or EUR."
            case .startYear: "Enter a four-digit starting year or leave it blank."
            case .endYear: "Enter a four-digit ending year or leave it blank."
            case .yearOrder: "The drinking window cannot end before it begins."
            }
        }
    }

    static func validated(_ input: BottleDraft, locale: Locale = .current) throws -> BottleDraft {
        var result = input
        result.name = trim(input.name)
        guard !result.name.isEmpty else { throw Issue.missingName }
        result.producer = trim(input.producer)
        result.vintage = trim(input.vintage)
        result.region = trim(input.region)
        result.source = trim(input.source)
        result.giver = input.acquisition == .gift ? trim(input.giver) : ""

        let lower = try amount(input.priceLow, locale: locale, issue: .lowerPrice)
        let upper = try amount(input.priceHigh, locale: locale, issue: .upperPrice)
        if let lower, let upper, lower > upper { throw Issue.priceOrder }
        result.priceLow = lower.map { NSDecimalNumber(decimal: $0).stringValue } ?? ""
        result.priceHigh = upper.map { NSDecimalNumber(decimal: $0).stringValue } ?? ""
        result.currency = trim(input.currency).uppercased()
        if lower != nil || upper != nil || !result.currency.isEmpty {
            guard result.currency.utf8.count == 3,
                  Locale.Currency.isoCurrencies.contains(Locale.Currency(result.currency)) else { throw Issue.currency }
        }

        result.drinkFrom = try year(input.drinkFrom, issue: .startYear)
        result.drinkThrough = try year(input.drinkThrough, issue: .endYear)
        if !result.drinkFrom.isEmpty, !result.drinkThrough.isEmpty, result.drinkFrom > result.drinkThrough {
            throw Issue.yearOrder
        }
        return result
    }

    private static func trim(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func digit(_ character: Character) -> Int? {
        guard character.unicodeScalars.count == 1,
              character.unicodeScalars.first?.properties.numericType == .decimal else { return nil }
        return character.wholeNumberValue
    }

    private static func year(_ value: String, issue: Issue) throws -> String {
        let text = trim(value)
        guard !text.isEmpty else { return "" }
        guard text.count == 4 else { throw issue }
        var ascii = ""
        for character in text {
            guard let number = digit(character) else { throw issue }
            ascii += String(number)
        }
        guard ascii.first != "0" else { throw issue }
        return ascii
    }

    private static func amount(_ value: String, locale: Locale, issue: Issue) throws -> Decimal? {
        let text = trim(value)
        guard !text.isEmpty else { return nil }
        let separator = locale.decimalSeparator?.first
        var whole = "", fraction = "", passedSeparator = false
        for character in text {
            if character == "." || character == separator {
                guard !passedSeparator else { throw issue }
                passedSeparator = true
            } else if let number = digit(character) {
                if passedSeparator { fraction += String(number) } else { whole += String(number) }
            } else {
                throw issue
            }
        }
        guard !whole.isEmpty || !fraction.isEmpty else { throw issue }
        let integral = whole.drop(while: { $0 == "0" })
        while fraction.last == "0" { fraction.removeLast() }
        var canonical = integral.isEmpty ? "0" : String(integral)
        if !fraction.isEmpty { canonical += "." + fraction }
        // Decimal(string:) can accept a prefix or round an oversized amount. Never save a different price.
        guard let decimal = Decimal(string: canonical, locale: Locale(identifier: "en_US_POSIX")),
              NSDecimalNumber(decimal: decimal).stringValue == canonical else { throw issue }
        return decimal
    }
}
