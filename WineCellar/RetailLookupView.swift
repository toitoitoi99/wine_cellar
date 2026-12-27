import SwiftUI

struct RetailLookupView: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var browser: RetailBrowser
    @State private var confirming = false
    @State private var useListingName = false
    @State private var verifiedVintage = false
    @State private var showAlternatives = false
    @State private var query: String
    @FocusState private var editingQuery: Bool
    let onFindWindow: (() -> Void)?
    let onAccept: (RetailProduct, RetailImport) -> Void

    init(search: WineSearch, onFindWindow: (() -> Void)?, onAccept: @escaping (RetailProduct, RetailImport) -> Void) {
        self.onFindWindow = onFindWindow
        self.onAccept = onAccept
        _query = State(initialValue: search.query)
        _browser = StateObject(wrappedValue: RetailBrowser(search: search))
    }

    var body: some View {
        NavigationStack {
            RetailWebPage(webView: browser.webView)
                .safeAreaInset(edge: .top, spacing: 0) { searchBar }
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    if !editingQuery {
                        VStack(alignment: .leading, spacing: 8) {
                            status
                            if let onFindWindow, offersWindow {
                                Divider()
                                Button("Find vintage window", systemImage: "calendar.badge.clock") {
                                    onFindWindow()
                                    dismiss()
                                }
                                .accessibilityIdentifier("lookup.window")
                                .disabled(confirming)
                                Text("Checks your bottle’s name and producer at Sommelier’s Window, then a regional chart at Caviste if needed.")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .padding(12).frame(maxWidth: .infinity).background(.regularMaterial)
                    }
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

    private func resultCard(_ card: WineCard, year: String) -> some View {
        Button { browser.open(card) } label: {
            HStack {
                AsyncImage(url: card.image) { image in
                    image.resizable().scaledToFit()
                } placeholder: {
                    Image(systemName: "wineglass").foregroundStyle(.secondary)
                }
                .frame(width: 38, height: 76)
                VStack(alignment: .leading, spacing: 4) {
                    Text(card.name).lineLimit(3)
                    if !year.isEmpty && !card.matchesVintage {
                        Text("Not verified for \(year)").foregroundStyle(.secondary)
                    } else if let price = card.price {
                        Text(price).bold().foregroundStyle(Color.cellarAccent)
                    }
                }.frame(width: 156, alignment: .leading)
            }
            .padding(8)
            .background(.background, in: RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("lookup.card.\(card.id)")
    }

    private var searchBar: some View {
        HStack(spacing: 10) {
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Wine or producer", text: $query)
                    .accessibilityIdentifier("lookup.query")
                    .focused($editingQuery)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                    .onSubmit { submit(query) }
                if editingQuery && !query.isEmpty {
                    Button("Clear search", systemImage: "xmark.circle.fill") { query = "" }
                        .labelStyle(.iconOnly).foregroundStyle(.secondary)
                        .accessibilityIdentifier("lookup.clear")
                }
            }
            .padding(10).background(.quaternary, in: RoundedRectangle(cornerRadius: 12))
            if editingQuery {
                Button("Search") { submit(query) }
                    .disabled(RetailMatch.words(query).isEmpty)
                    .accessibilityIdentifier("lookup.submit")
            } else {
                Menu("Other searches", systemImage: "list.bullet") {
                    ForEach(browser.original.terms, id: \.self) { term in
                        Button(term) { submit(term) }
                    }
                }.labelStyle(.iconOnly)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 6).background(.regularMaterial)
        .onChange(of: editingQuery) {
            if editingQuery { browser.pauseSuggestions() }
            else { query = browser.search.query }
        }
        .onChange(of: browser.search.query) {
            showAlternatives = false
            if !editingQuery { query = browser.search.query }
        }
    }

    private func submit(_ value: String) {
        guard !RetailMatch.words(value).isEmpty else { return }
        browser.chooseQuery(value)
        editingQuery = false
    }

    private var offersWindow: Bool {
        switch browser.stage {
        case .loading: false
        case .product(let preview):
            preview.product.drinkFrom == nil || preview.product.drinkThrough == nil ||
                RetailMatch.review(name: browser.original.identity, vintage: browser.original.vintage,
                                   listingName: preview.product.name, listingVintage: preview.product.vintage) != .matchingVintage
        default: true
        }
    }

    private var keepBottle: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("No matching wine in these results").font(.headline)
            Text([browser.original.name, browser.original.vintage].filter { !$0.isEmpty }.joined(separator: " "))
                .font(.subheadline)
            Text("The grape or reserve designation differs. No store details will be copied.")
                .font(.footnote).foregroundStyle(.secondary)
            Button("Keep my bottle") { dismiss() }
                .accessibilityIdentifier("lookup.keepBottle")
        }
    }

    @ViewBuilder private var status: some View {
        switch browser.stage {
        case .loading:
            ProgressView("Reading listing…")
        case .message(let message):
            Text(message).font(.subheadline)
        case .results(let count, let cards):
            let year = browser.search.vintage
            let sameYear = year.isEmpty ? cards : cards.filter(\.matchesVintage)
            let alternatives = sameYear.count != cards.count
            let displayed = showAlternatives ? cards.filter { !$0.matchesVintage } : sameYear
            VStack(alignment: .leading, spacing: 6) {
                if count == 0 {
                    Text("No matches. Edit the search above or try just the producer and wine name.")
                } else if cards.isEmpty {
                    Text("Open a matching bottle to check its price and vintage.")
                } else {
                    if year.isEmpty {
                        Text("Check the vintage on your bottle").fontWeight(.semibold)
                    } else if sameYear.isEmpty {
                        Text("No \(year) vintage shown. Your bottle stays \(year).")
                            .fontWeight(.semibold).accessibilityIdentifier("lookup.noVintage")
                    } else if !showAlternatives {
                        Text("Possible matches · \(year)").fontWeight(.semibold)
                    }
                    if alternatives {
                        Button(showAlternatives ? "Hide other vintages" : "Show other or unverified vintages") {
                            showAlternatives.toggle()
                        }
                        .accessibilityIdentifier("lookup.alternatives")
                    }
                    if !displayed.isEmpty {
                        ScrollView(.horizontal) {
                            HStack {
                                ForEach(displayed.prefix(8)) { card in
                                    resultCard(card, year: year)
                                }
                            }
                        }.scrollIndicators(.hidden)
                    }
                }
            }.font(.subheadline)
        case .differentStyle:
            keepBottle
        case .product(let preview):
            let wine = preview.product
            let search = browser.search
            let match = RetailMatch.review(name: search.identity, vintage: search.vintage, listingName: wine.name, listingVintage: wine.vintage)
            let checkVintage = match.mayConfirm && search.vintage.isEmpty && wine.vintage != nil
            let includeOffer = match.mayConfirm && (!checkVintage || verifiedVintage)
            VStack(alignment: .leading, spacing: 6) {
                Text(wine.name).font(.headline)
                if let producer = wine.producer { Text(producer).font(.subheadline) }
                Text([wine.region, wine.volume, includeOffer ? wine.priceNOK.map { "NOK \($0)" } : nil].compactMap { $0 }.joined(separator: " · "))
                    .font(.subheadline.bold())
                if wine.nameWithoutVintage != browser.original.name {
                    Toggle("Replace name with listing name", isOn: $useListingName).font(.subheadline)
                }
                if checkVintage, let year = wine.vintage {
                    Toggle("My bottle is the \(year) vintage", isOn: $verifiedVintage).font(.subheadline)
                }
                if includeOffer {
                    Text(wine.advice ?? "No drinking advice listed.").font(.subheadline)
                    Text("Check the wine, vintage and size before confirming.")
                        .font(.footnote).foregroundStyle(.secondary)
                } else {
                    if match == .differentVintage, let listed = wine.vintage {
                        Text("Your bottle: \(search.vintage) · Store: \(listed)").bold()
                            .accessibilityIdentifier("lookup.vintageMismatch")
                    } else if match == .unverifiedVintage {
                        Text("Store vintage unverified").bold()
                    } else if match == .differentName {
                        Text("Different wine name").bold()
                    }
                    Text("Only the wine identity can be used. The store’s vintage, price and drinking advice won’t be copied.")
                        .font(.subheadline)
                }
                Button {
                    confirming = true
                    Task {
                        defer { confirming = false }
                        let mode: RetailImport = includeOffer ? (useListingName ? .replaceName : .fillBlanks)
                                                            : (useListingName ? .replaceIdentity : .identityOnly)
                        guard let confirmed = await browser.confirmedProduct(preview, mode: mode) else { return }
                        onAccept(confirmed, mode)
                        dismiss()
                    }
                } label: {
                    Text(includeOffer ? "Confirm this bottle" : "Use wine identity only").frame(maxWidth: .infinity)
                }
                .accessibilityIdentifier(includeOffer ? "lookup.apply" : "lookup.nameOnly")
                .buttonStyle(.borderedProminent)
                .disabled(confirming)
            }
            .onChange(of: preview.id, initial: true) { useListingName = false; verifiedVintage = false }
        }
    }
}
