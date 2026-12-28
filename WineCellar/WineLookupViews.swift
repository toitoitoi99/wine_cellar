import SwiftUI

struct BarcodeReview: View {
    struct Scan: Identifiable { let id: String }
    let scan: Scan
    let labelName: String
    let labelProducer: String
    @Binding var lastBarcode: String?
    let confirm: (BarcodeProduct) -> Void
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
                        Link("Open Food Facts · Open Database License", destination: product.url)
                        if product.conflicts(name: labelName, producer: labelProducer) {
                            Text("The barcode and bottle details don’t agree. Check the label before combining them.")
                                .foregroundStyle(.orange)
                            Toggle("I’ve checked this is the same wine", isOn: $verified)
                        }
                        Text("A barcode can cover several vintages. Only blank fields will be filled.")
                            .font(.footnote).foregroundStyle(.secondary)
                        Button("Use details") { confirm(product); dismiss() }
                            .accessibilityIdentifier("barcode.apply")
                            .disabled(!verified && product.conflicts(name: labelName, producer: labelProducer))
                    } else if requested {
                        ProgressView("Checking Open Food Facts…")
                    } else {
                        if let message { Text(message) }
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Open Food Facts receives the code and your IP address and may keep request logs for security and statistics. No photos or notes are sent. Close to skip.")
                                .foregroundStyle(.secondary)
                            Link("Open Food Facts privacy policy", destination: URL(string: "https://api-docs.openfoodfacts.org/privacy")!)
                                .buttonStyle(.borderless)
                        }
                        .font(.footnote)
                        Button("Send barcode to Open Food Facts") { requested = true }.accessibilityIdentifier("barcode.search")
                            .disabled(WineBarcode.validated(barcode) == nil)
                    }
                }
                if let code = WineBarcode.validated(barcode), !requested {
                    Section {
                        Link("Check on UPCitemdb ↗", destination: URL(string: "https://www.upcitemdb.com/upc/\(code)")!)
                    } footer: {
                        Text("Opens this barcode in your browser. No results are imported.")
                    }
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
                if product == nil { message = "No match in Open Food Facts. Check the code or enter the wine by hand." }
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
                     "No reliable range yet. Check a vintage chart or enter the years on the bottle.")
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
