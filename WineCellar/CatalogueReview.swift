import SwiftUI

struct CatalogueReview: View {
    let candidate: CatalogueWine
    let bottle: BottleDraft
    let accept: (BottleDraft) -> Void
    @State private var details: CatalogueWine?
    @State private var detailError: String?
    @State private var replaceName = false
    @State private var replaceProducer = false
    @State private var replaceRegion = false

    init(candidate: CatalogueWine, bottle: BottleDraft, accept: @escaping (BottleDraft) -> Void) {
        self.candidate = candidate
        self.bottle = bottle
        self.accept = accept
        // OCR can put the entire heading in both fields. Offer the split only if
        // it preserves every word, including any grade or reserve designation.
        let split = bottle.retailReference == nil && bottle.name == bottle.producer &&
            !candidate.producer.isEmpty &&
            RetailMatch.words(bottle.name) == RetailMatch.words(candidate.producer + " " + candidate.name)
        _replaceName = State(initialValue: split)
        _replaceProducer = State(initialValue: split)
    }

    private var wine: CatalogueWine { details ?? candidate }
    private var loading: Bool { candidate.elid != nil && details == nil && detailError == nil }

    var body: some View {
        let draft = proposal
        let changed = draft.name != bottle.name || draft.producer != bottle.producer || draft.region != bottle.region
        List {
            Section {
                Text(wine.name).font(.headline)
                if !wine.producer.isEmpty { Text(wine.producer) }
                if !wine.place.isEmpty { Text(wine.place) }
                if loading { ProgressView("Checking region on ELID.wine…") }
                if let detailError { Text(detailError).font(.footnote).foregroundStyle(.secondary) }
            } header: {
                Text(wine.elid == nil ? "Liv-ex LWIN · Possible match" : "ELID.wine · Possible match")
            } footer: {
                Text("Check the grape and reserve designation on your label. This entry doesn’t confirm a specific vintage.")
            }
            Section {
                field("Wine name", current: bottle.name, suggested: wine.name, replace: $replaceName)
                field("Producer", current: bottle.producer, suggested: wine.producer, replace: $replaceProducer)
                field("Region", current: bottle.region, suggested: wine.place, replace: $replaceRegion)
                LabeledContent("Vintage", value: bottle.vintage.isEmpty ? "Not entered" : bottle.vintage)
            } header: {
                Text("Your bottle after applying")
            } footer: {
                if bottle.retailReference != nil {
                    Text("This bottle has a Vinmonopolet listing. Only blank fields can be filled.")
                } else {
                    Text("Blank fields are filled in. Choose which existing details to replace. Your dates, price and notes stay unchanged.")
                }
            }
            Section {
                Button(changed ? "Use these details" : "Keep my bottle") { accept(draft) }
                    .disabled(loading)
                    .accessibilityIdentifier("search.apply")
            }
            let plan = draft.drinkingPlan(year: DrinkingEstimate.currentYear)
            if plan.window != nil {
                Section("When to drink") {
                    DrinkingGuidance(plan: plan, retailerAdvice: draft.listedAdvice, vintage: draft.vintage)
                }
            }
        }
        .navigationTitle("Review match")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            guard loading else { return }
            do {
                let result = try await ELIDCatalogue.details(candidate)
                if !Task.isCancelled { details = result }
            } catch {
                if !Task.isCancelled { detailError = "Region unavailable. \(error.localizedDescription)" }
            }
        }
    }

    private var proposal: BottleDraft {
        var result = bottle
        result.applyCatalogueWine(wine, replaceName: replaceName, replaceProducer: replaceProducer, replaceRegion: replaceRegion)
        return result
    }

    @ViewBuilder private func field(_ title: String, current: String, suggested: String, replace: Binding<Bool>) -> some View {
        if !current.isEmpty && !suggested.isEmpty && current != suggested && bottle.retailReference == nil {
            Toggle(isOn: replace) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Replace \(title.lowercased())")
                    Text(replace.wrappedValue ? suggested : current).font(.subheadline).foregroundStyle(.secondary)
                }
            }
        } else {
            let value = current.isEmpty ? suggested : current
            LabeledContent(title, value: value.isEmpty ? "Not entered" : value)
        }
    }
}
