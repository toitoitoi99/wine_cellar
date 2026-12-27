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
    @State private var lookup: WineSearch?
    @State private var vintageLookup: WineSearch?
    @State private var windowAfterRetail = false
    @State private var barcode: BarcodeReview.Scan?
    @State private var searchAfterBarcode = false
    @State private var barcodeProduct: BarcodeProduct?
    @State private var lastBarcode: String?
    @State private var scannedTitle: String?
    @State private var labelYears: [String] = []
    @State private var chooseVintage = false
    @FocusState private var typing: Bool

    private let action: BottleAction

    private var canSearch: Bool {
        draft.name.contains(where: \.isLetter) || draft.producer.contains(where: \.isLetter)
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
                LabelCaptureView(draft: $draft, isProcessing: $processingLabel, barcodeProduct: barcodeProduct,
                                 onBarcode: showBarcode) { scanned, suggestions in
                    scannedTitle = suggestions.name
                    labelYears = suggestions.vintageCandidates
                    if labelYears.count > 1 || (!labelYears.isEmpty && !labelYears.contains(scanned.vintage)) {
                        typing = false
                        chooseVintage = true
                    } else {
                        afterLabel(scanned)
                    }
                }
                Section {
                    textRow("Wine name", text: $draft.name, id: "name")
                    textRow("Producer", text: $draft.producer, id: "producer")
                    textRow("Vintage", text: $draft.vintage, id: "vintage")
                    if !draft.recognizedText.isEmpty {
                        ForEach(labelYears.filter { $0 != draft.vintage }, id: \.self) { year in
                            Button("Use label vintage \(year)") {
                                draft.useLabelVintage(year)
                            }
                            .accessibilityIdentifier("editor.labelYear.\(year)")
                        }
                    }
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
                    .disabled(processingLabel || !canSearch)
                    .accessibilityIdentifier("retail.search")
                    if let product = barcodeProduct {
                        LabeledContent(product.source.rawValue, value: product.name.isEmpty ? product.producer : product.name)
                        Button("Stop using barcode for searches") { barcodeProduct = nil }
                    } else {
                        if let code = lastBarcode ?? LabelSuggestions.barcode(in: draft.recognizedText) {
                            Button("Check barcode \(code)", systemImage: "barcode") { showBarcode(code) }
                                .disabled(processingLabel)
                        }
                        Button("Enter barcode", systemImage: "barcode") { showBarcode("") }
                            .accessibilityIdentifier("barcode.manual")
                            .disabled(processingLabel)
                    }
                } header: {
                    Text("Norwegian wine lookup")
                } footer: {
                    Text("Search by wine name and vintage first. If needed, Wine Cellar tries without the year or adds the producer. You can edit the search at the top of Vinmonopolet.")
                }
                if let reference = draft.retailReference {
                    Section("Vinmonopolet listing") { RetailReferenceRows(reference: reference) }
                }
                Section {
                    DrinkingGuidance(plan: draft.drinkingPlan(year: DrinkingEstimate.currentYear),
                                     retailerAdvice: draft.listedAdvice, vintage: draft.vintage)
                    Button("Find vintage window", systemImage: "calendar.badge.clock") {
                        typing = false
                        vintageLookup = WineSearch(draft)
                    }
                    .accessibilityIdentifier("window.search")
                    .disabled(!canSearch || processingLabel || !draft.canCheckWindow)
                } header: {
                    Text("When to drink")
                } footer: {
                    Text("Sends the wine name and producer to Sommelier’s Window. If needed, checks a regional chart at Caviste. The vintage is matched on this device. Clear saved dates first to use a new window.")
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
                    Text("Dates you enter replace the estimate. Leave both years blank to use Wine Cellar’s estimate when available.")
                }
            }
            .navigationTitle(action.title)
            .onAppear {
                if !draft.recognizedText.isEmpty && labelYears.isEmpty {
                    labelYears = LabelVintage(text: draft.recognizedText).candidates
                }
            }
            .confirmationDialog("Which vintage is on this bottle?", isPresented: $chooseVintage, titleVisibility: .visible) {
                ForEach(labelYears, id: \.self) { year in
                    Button("Use \(year) from the label") {
                        draft.useLabelVintage(year)
                        afterLabel(draft)
                    }
                }
                if !draft.vintage.isEmpty && !labelYears.contains(draft.vintage) {
                    Button("Keep \(draft.vintage)") { afterLabel(draft) }
                }
                Button("Check manually", role: .cancel) {}
            } message: {
                Text("Check the harvest year before searching. A store may sell a different vintage.")
            }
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
            .sheet(item: $lookup, onDismiss: {
                if windowAfterRetail {
                    windowAfterRetail = false
                    vintageLookup = WineSearch(draft)
                }
            }) { search in
                RetailLookupView(search: search, onFindWindow: draft.canCheckWindow && canSearch ? {
                    windowAfterRetail = true
                } : nil) { product, mode in
                    draft.applyRetailSuggestion(product, mode: mode)
                }
            }
            .sheet(item: $vintageLookup) { search in
                VintageReview(search: search, guide: RegionalGuide.match(draft),
                              fallback: draft.drinkingPlan(year: DrinkingEstimate.currentYear),
                              retailerAdvice: draft.listedAdvice) { draft.applyWindow($0) }
            }
            .sheet(item: $barcode, onDismiss: {
                if searchAfterBarcode {
                    searchAfterBarcode = false
                    openLookup(for: draft)
                }
            }) { scan in
                BarcodeReview(scan: scan, labelName: draft.name, labelProducer: draft.producer,
                              lastBarcode: $lastBarcode) { product, shouldSearch in
                    barcodeProduct = product
                    if let product { draft.fillFromBarcode(product) }
                    searchAfterBarcode = shouldSearch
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
                Text("Vinmonopolet receives search terms from the wine name, vintage and producer, never your photo or cellar notes. Saved bottles can sync privately through iCloud.")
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

    private func afterLabel(_ scanned: BottleDraft) {
        if (scanned.name.isEmpty || scanned.producer.isEmpty),
           let code = LabelSuggestions.barcode(in: scanned.recognizedText), code != barcodeProduct?.code {
            showBarcode(code)
            return
        }
        guard WineSearch(scanned) != nil else { return }
        switch scanLookup {
        case .automatic: openLookup(for: scanned)
        case .ask:
            scanLookup = .manual
            askToSearch = true
        case .manual: break
        }
    }

    private func showBarcode(_ code: String) {
        typing = false
        if !code.isEmpty { lastBarcode = code }
        barcode = BarcodeReview.Scan(id: code)
    }

    private func openLookup(for bottle: BottleDraft) {
        typing = false
        lookup = WineSearch(bottle, barcode: barcodeProduct, labelTitle: bottle.labelImage == nil ? nil : scannedTitle)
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
