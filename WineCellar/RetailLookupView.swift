import SwiftUI

struct RetailLookupView: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var browser: RetailBrowser
    @State private var confirming = false
    let name: String
    let vintage: String
    let onAccept: (RetailProduct) -> Void

    init(searchURL: URL, name: String, vintage: String, onAccept: @escaping (RetailProduct) -> Void) {
        self.name = name
        self.vintage = vintage
        self.onAccept = onAccept
        _browser = StateObject(wrappedValue: RetailBrowser(searchURL: searchURL, name: name, vintage: vintage))
    }

    var body: some View {
        NavigationStack {
            RetailWebPage(webView: browser.webView)
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    status.padding().frame(maxWidth: .infinity).background(.regularMaterial)
                }
                .navigationTitle("Vinmonopolet")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close") { dismiss() }.accessibilityIdentifier("lookup.close")
                    }
                    ToolbarItemGroup(placement: .topBarTrailing) {
                        Button("Back", systemImage: "chevron.backward", action: browser.back)
                            .disabled(!browser.canGoBack)
                        Button("Reload", systemImage: "arrow.clockwise", action: browser.retry)
                    }
                }
        }
        .onAppear { browser.start() }
        .onDisappear { browser.stop() }
    }

    @ViewBuilder private var status: some View {
        switch browser.stage {
        case .loading:
            ProgressView("Reading listing…")
        case .message(let message):
            Text(message).font(.subheadline)
        case .results(0):
            Text("No matching products. Try a shorter name or search by producer.").font(.subheadline)
        case .results:
            Text("Open the matching bottle to check its price and drinking advice.").font(.subheadline)
        case .product(let preview):
            let wine = preview.product
            let match = RetailMatch.review(name: name, vintage: vintage, listingName: wine.name, listingVintage: wine.vintage)
            VStack(alignment: .leading, spacing: 6) {
                Text(wine.name).font(.headline)
                Text([wine.vintage, wine.volume, wine.priceNOK.map { "NOK \($0)" }].compactMap { $0 }.joined(separator: " · "))
                    .font(.subheadline.bold())
                Text(wine.advice ?? "No drinking advice listed.").font(.subheadline)
                switch match {
                case .differentVintage:
                    Text("Your bottle is from \(vintage). Choose the same vintage to import details.")
                case .unverifiedVintage:
                    Text("This listing doesn’t confirm the \(vintage) vintage. Choose another listing.")
                case .differentName:
                    Text("The name doesn’t match. Check the label or search again.")
                case .matchingVintage, .needsReview:
                    Text(match == .needsReview ? "Not an exact match. Check the wine, vintage and size before confirming." : "Check the bottle size. Only empty fields will be filled.")
                        .font(.footnote).foregroundStyle(.secondary)
                    Button {
                        confirming = true
                        Task {
                            defer { confirming = false }
                            guard let confirmed = await browser.confirmedProduct(preview) else { return }
                            onAccept(confirmed)
                            dismiss()
                        }
                    } label: {
                        Text("Confirm this bottle").frame(maxWidth: .infinity)
                    }
                    .accessibilityIdentifier("lookup.apply")
                    .buttonStyle(.borderedProminent)
                    .disabled(confirming)
                }
            }
        }
    }
}
