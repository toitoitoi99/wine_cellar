import SwiftUI

struct BarcodeReview: View {
    struct Scan: Identifiable { let id: String }
    let scan: Scan
    let labelName: String
    let labelProducer: String
    @Binding var lastBarcode: String?
    let confirm: (BarcodeProduct?, Bool) -> Void
    @State private var typedCode = ""
    @State private var verified = false
    private var barcode: String { scan.id.isEmpty ? typedCode : scan.id }
    @Environment(\.dismiss) private var dismiss
    @State private var requested = false
    @State private var product: BarcodeProduct?
    @State private var message: String?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if scan.id.isEmpty && product == nil {
                        TextField("EAN or UPC number", text: $typedCode)
                            .accessibilityIdentifier("barcode.number")
                            .keyboardType(.numberPad)
                            .disabled(requested)
                            .onChange(of: typedCode) { message = nil }
                        if !typedCode.isEmpty && WineBarcode.validated(typedCode) == nil {
                            Text("Enter all 8, 12 or 13 digits, including any leading zeros.").font(.footnote)
                        }
                    } else {
                        Label(barcode, systemImage: "barcode").monospacedDigit()
                    }
                    if let product {
                        Text(product.name.isEmpty ? product.producer : product.name).font(.headline)
                        Text([product.producer, product.quantity ?? ""].filter { !$0.isEmpty }.joined(separator: " · "))
                        Link(product.source.rawValue, destination: product.url)
                        if product.conflicts(name: labelName, producer: labelProducer) {
                            Text("The barcode and bottle details don’t agree. Check the label before combining them.")
                                .foregroundStyle(.orange)
                            Toggle("I’ve checked this is the same wine", isOn: $verified)
                        }
                        Text("A barcode can cover several vintages. Only blank fields will be filled.")
                            .font(.footnote).foregroundStyle(.secondary)
                        Group {
                            Button("Use details and search Vinmonopolet") { confirm(product, true); dismiss() }
                                .accessibilityIdentifier("barcode.retail")
                            Button("Use details only") { confirm(product, false); dismiss() }
                                .accessibilityIdentifier("barcode.apply")
                        }
                        .disabled(!verified && product.conflicts(name: labelName, producer: labelProducer))
                    } else if requested {
                        ProgressView("Checking barcode databases…")
                    } else {
                        if let message { Text(message) }
                        Button("Look up barcode") { requested = true }.accessibilityIdentifier("barcode.search")
                            .disabled(WineBarcode.validated(barcode) == nil)
                    }
                } footer: {
                    Text("Only the code goes to Open Food Facts (Open Database License), then UPCitemdb if needed. Photos stay private.")
                }
                if !labelName.isEmpty || !labelProducer.isEmpty {
                    Section("From your bottle") {
                        Text([labelProducer, labelName].filter { !$0.isEmpty }.joined(separator: " · "))
                        Button("Search Vinmonopolet with label only") { confirm(nil, true); dismiss() }
                            .disabled(requested)
                    }
                } else if message != nil && product == nil {
                    Button("Return to scan the front label") { dismiss() }
                }
            }
            .navigationTitle("Identify bottle")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Close") { dismiss() } }
        }
        .task(id: requested) {
            guard requested else { return }
            lastBarcode = barcode
            do {
                let result = try await BarcodeProduct.lookup(barcode)
                guard !Task.isCancelled else { return }
                product = result
                if product == nil { message = "Neither database identified this code. Try the wine name or scan the front label." }
            } catch {
                message = "Couldn’t complete the barcode search. Try again later or use the label."
            }
            requested = false
        }
    }
}

struct DrinkingGuidance: View {
    let plan: DrinkingPlan
    let retailerAdvice: String?
    let vintage: String

    private var icon: String {
        switch plan.status {
        case .ready: "checkmark.circle.fill"
        case .later: "hourglass"
        case .past: "clock.arrow.circlepath"
        case .unknown: "questionmark.circle"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Label {
                Text(plan.readiness)
            } icon: {
                Image(systemName: icon).foregroundStyle(plan.status == .ready ? Color.green : Color.cellarAccent)
            }
            .font(.headline)
            .accessibilityIdentifier("drinking.readiness")
            if let window = plan.window {
                Text(window)
                    .font(.system(.title2, design: .rounded, weight: .semibold))
                    .monospacedDigit()
                    .accessibilityIdentifier("drinking.years")
                if let estimate = plan.estimate {
                    Text("Estimated window · Wine Cellar")
                        .font(.subheadline.weight(.medium))
                    Text(estimate.reason + " Assumes good storage.")
                        .font(.footnote).foregroundStyle(.secondary)
                } else {
                    Text("Saved drinking window").font(.subheadline).foregroundStyle(.secondary)
                }
            } else {
                Text(vintage.isEmpty ? "Add a vintage to estimate the drinking years." :
                     "No reliable range yet. Check the vintage window or enter the years on the bottle.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            if plan.status == .past {
                Text("It may still be enjoyable. Check the bottle rather than aging it longer.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            if let retailerAdvice, plan.adviceStatus != nil {
                Text("Vinmonopolet: \(retailerAdvice)").font(.footnote).foregroundStyle(.secondary)
            } else if plan.adviceStatus != nil {
                Text("Readiness from your drinking note.").font(.footnote).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }
}

struct VintageReview: View {
    let search: WineSearch
    let guide: RegionalGuide?
    let fallback: DrinkingPlan
    let retailerAdvice: String?
    let accept: (WindowSuggestion) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var window: WindowSuggestion?
    @State private var message: String?
    @State private var attempt = 0

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if let window {
                        Text("\(search.identity) · \(search.vintage)").font(.headline)
                        let years = window.years
                        let plan = DrinkingPlan(from: String(years.start), through: String(years.end), note: "",
                                                estimate: nil, year: DrinkingEstimate.currentYear)
                        LabeledContent(plan.readiness, value: plan.window ?? "")
                            .accessibilityIdentifier("window.years")
                        switch window {
                        case .wine(let wine):
                            Link("Sommelier’s Window · \(wine.name)", destination: wine.url)
                            Text("AI estimate for this wine and vintage. Assumes proper storage. Check the match before saving.")
                                .font(.footnote).foregroundStyle(.secondary)
                            Button("Use this window") { accept(window); dismiss() }.accessibilityIdentifier("window.accept")
                        case .regional(let chart, _, _):
                            Link("Caviste · \(chart.rawValue) · \(search.vintage)", destination: chart.url)
                            Text("Regional estimate, not a forecast for this producer. No exact window was available from Sommelier’s Window. Assumes good storage.")
                                .font(.footnote).foregroundStyle(.secondary)
                            Button("Use regional estimate") { accept(window); dismiss() }
                                .accessibilityIdentifier("window.acceptRegional")
                        }
                    } else if let message {
                        Text(message)
                        if fallback.estimate != nil || fallback.adviceStatus != nil {
                            DrinkingGuidance(plan: fallback, retailerAdvice: retailerAdvice, vintage: search.vintage)
                        }
                        Button("Try again") { attempt += 1 }
                    } else {
                        ProgressView("Checking \(search.identity) · \(search.vintage)…")
                    }
                }
            }
            .navigationTitle("Vintage guidance")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Close") { dismiss() } }
        }
        .task(id: attempt) {
            message = nil
            do {
                window = try await WindowSuggestion.lookup(search, guide: guide)
                if window == nil { message = "No matching published window for \(search.identity) · \(search.vintage). Check the name, region and vintage." }
            } catch {
                message = "Couldn’t check all sources. Your dates are unchanged."
            }
        }
    }
}
