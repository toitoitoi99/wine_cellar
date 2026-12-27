import SwiftUI

enum LabelDestination {
    case vinmonopolet, international

    var site: String {
        switch self {
        case .vinmonopolet: "Vinmonopolet"
        case .international: "Vivino"
        }
    }

    func url(for query: String) -> URL? {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return nil }
        switch self {
        case .vinmonopolet:
            return WineSearch.url(for: term)
        case .international:
            var url = URLComponents(string: "https://www.vivino.com/en/explore")!
            url.queryItems = [URLQueryItem(name: "search_term", value: term)]
            url.percentEncodedQuery = url.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
            return url.url
        }
    }
}

struct LabelDestinationPicker: View {
    @Binding var destination: LabelDestination

    var body: some View {
        Picker("Where to search", selection: $destination) {
            Text("Vinmonopolet").tag(LabelDestination.vinmonopolet)
            Text("International").tag(LabelDestination.international)
        }
        .pickerStyle(.segmented)
    }
}

struct LabelSearchView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Binding var destination: LabelDestination
    @State private var retailQuery: String
    @State private var internationalQuery: String
    @FocusState private var editing: Bool

    init(destination: Binding<LabelDestination>, search: WineSearch?) {
        _destination = destination
        _retailQuery = State(initialValue: search?.query ?? "")
        _internationalQuery = State(initialValue: search?.identity ?? "")
    }

    // Corrections stay local to each website and never change the bottle.
    private var query: Binding<String> {
        destination == .vinmonopolet ? $retailQuery : $internationalQuery
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabelDestinationPicker(destination: $destination)
                        .accessibilityIdentifier("search.destination")
                    HStack {
                        TextField("Wine or producer", text: query, axis: .vertical)
                            .focused($editing)
                            .autocorrectionDisabled()
                            .accessibilityIdentifier("search.query")
                        if !query.wrappedValue.isEmpty {
                            Button("Clear search", systemImage: "xmark.circle.fill") {
                                query.wrappedValue = ""
                                editing = true
                            }
                            .labelStyle(.iconOnly).buttonStyle(.borderless).foregroundStyle(.secondary)
                        }
                    }
                    let url = destination.url(for: query.wrappedValue)
                    Button("Search \(destination.site)", systemImage: "arrow.up.right.square") {
                        if let url { editing = false; openURL(url) }
                    }
                    .disabled(url == nil)
                    .accessibilityIdentifier("search.open")
                } footer: {
                    Text("Only the search text goes to \(destination.site), not your photo or notes. Enter details by hand when you return. The site or its partners handle orders, purchases and collection.")
                }
                if destination == .international {
                    Label("If Vivino shows only bottles for sale, choose “Show all wines” to see other matches.", systemImage: "info.circle")
                        .font(.subheadline)
                }
            }
            .navigationTitle("Search for wine")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Close") { dismiss() } }
        }
    }
}
