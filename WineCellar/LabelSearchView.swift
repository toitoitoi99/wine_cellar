import SwiftUI

enum LabelDestination {
    case vinmonopolet, international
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
    @Binding var destination: LabelDestination
    let bottle: BottleDraft
    let accept: (BottleDraft) -> Void
    @State private var retailQuery: String
    @State private var internationalQuery: String
    @FocusState private var editing: Bool

    init(destination: Binding<LabelDestination>, bottle: BottleDraft, accept: @escaping (BottleDraft) -> Void) {
        _destination = destination
        self.bottle = bottle
        self.accept = accept
        let search = WineSearch(bottle)
        _retailQuery = State(initialValue: search?.query ?? "")
        _internationalQuery = State(initialValue: search?.identity ?? "")
    }

    private var query: Binding<String> {
        destination == .vinmonopolet ? $retailQuery : $internationalQuery
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    LabelDestinationPicker(destination: $destination)
                        .accessibilityIdentifier("search.destination")
                    HStack {
                        Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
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
                    if destination == .vinmonopolet {
                        let term = retailQuery.trimmingCharacters(in: .whitespacesAndNewlines)
                        Link(destination: WineSearch.url(for: term)) {
                            Label("Search Vinmonopolet", systemImage: "arrow.up.right.square")
                        }
                        .disabled(term.isEmpty)
                        .accessibilityIdentifier("search.open")
                    }
                } footer: {
                    if destination == .vinmonopolet {
                        Text("Only the search text goes to Vinmonopolet, not your photo or notes. Enter details by hand when you return. The site or its partners handle orders, purchases and collection.")
                    } else {
                        Text("Searches on this device. Check the producer and cuvée before using a match. Your bottle’s vintage won’t change.")
                    }
                }
                if destination == .international {
                    let term = internationalQuery.trimmingCharacters(in: .whitespacesAndNewlines)
                    CatalogueResults(term: term, bottle: bottle) { updated in
                        if updated.name != bottle.name || updated.producer != bottle.producer || updated.region != bottle.region {
                            accept(updated)
                        }
                        dismiss()
                    }
                    // Changing the text discards results and consent for the previous search.
                    .id(term)
                }
            }
            .scrollDismissesKeyboard(.immediately)
            .navigationTitle("Search for wine")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Close") { dismiss() }
                }
                if editing {
                    ToolbarItemGroup(placement: .keyboard) {
                        Spacer()
                        Button("Done") { editing = false }
                    }
                }
            }
        }
    }
}

private struct CatalogueResults: View {
    let term: String
    let bottle: BottleDraft
    let accept: (BottleDraft) -> Void
    @State private var local: [CatalogueWine]?
    @State private var localError = false
    @State private var online: [CatalogueWine] = []
    @State private var message: String?
    @State private var confirm = false
    @State private var request: Task<Void, Never>?

    var body: some View {
        if term.count < 2 || !term.contains(where: \.isLetter) {
            Text("Enter a wine or producer name to see matches.").foregroundStyle(.secondary)
        } else if let local {
            Section {
                if let request {
                    ProgressView("Checking ELID.wine…")
                        .onDisappear { request.cancel(); self.request = nil }
                } else {
                    Button("Search ELID.wine online", systemImage: "globe") { confirm = true }
                        .accessibilityIdentifier("search.elid")
                        .disabled(term.unicodeScalars.count > 500 || term.contains(where: \.isNewline))
                        .alert("Send this search to ELID.wine?", isPresented: $confirm) {
                            Button("Send search") {
                                message = nil
                                request = Task { await searchOnline(beyond: local) }
                            }
                            Button("Cancel", role: .cancel) {}
                        } message: {
                            Text("“\(term)”\n\nELID.wine logs requests to improve matching and sees your IP address. Opening an online match requests its wine ID. No photo or cellar notes are sent.")
                        }
                }
                if term.unicodeScalars.count > 500 || term.contains(where: \.isNewline) {
                    Text("Use one line of up to 500 characters for ELID.wine.")
                }
                if let message { Text(message).font(.subheadline).foregroundStyle(.secondary) }
                matches(online)
            } footer: {
                Text("[Wine data powered by ELID.wine](https://elid.wine/) · [API and logging](https://elid.wine/api)")
            }
            Section {
                if localError {
                    Text("Couldn’t open the offline catalogue. You can still search online or enter details by hand.")
                } else if local.isEmpty {
                    Text("No matches on this device. Try just the producer or a shorter wine name.")
                } else {
                    matches(local)
                }
            } header: {
                Text("On this device · Possible matches")
            } footer: {
                Text("[Liv-ex LWIN](https://www.liv-ex.com/lwin/) · 27 Dec 2026. Wine entries selected, reformatted and indexed. LWIN and ELID core data: [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/).")
            }
        } else {
            ProgressView("Searching on this device…")
                .task {
                    do {
                        try await Task.sleep(for: .milliseconds(200))
                        let found = try await LocalCatalogue.shared.search(term)
                        if !Task.isCancelled { local = found }
                    } catch {
                        guard !Task.isCancelled else { return }
                        localError = true
                        local = []
                    }
                }
        }
    }

    private func matches(_ wines: [CatalogueWine]) -> some View {
        ForEach(wines) { wine in
            NavigationLink {
                CatalogueReview(candidate: wine, bottle: bottle, accept: accept)
            } label: {
                VStack(alignment: .leading, spacing: 4) {
                    Text(wine.name).font(.headline)
                    if !wine.producer.isEmpty { Text(wine.producer).font(.subheadline) }
                    if !wine.place.isEmpty { Text(wine.place).font(.footnote).foregroundStyle(.secondary) }
                }
            }
            .accessibilityIdentifier("search.match.\(wine.id)")
        }
    }

    private func searchOnline(beyond local: [CatalogueWine]) async {
        do {
            let matches = try await ELIDCatalogue.search(term)
            guard !Task.isCancelled else { return }
            online = CatalogueWine.additionalMatches(matches, beyond: local)
            if matches.isEmpty { message = "No matches on ELID.wine. Try a shorter search." }
            else if online.isEmpty { message = "All ELID.wine matches are already listed below." }
        } catch {
            guard !Task.isCancelled else { return }
            message = error.localizedDescription
        }
        request = nil
    }
}
