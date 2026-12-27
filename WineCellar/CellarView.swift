import SwiftData
import SwiftUI

struct CellarView: View {
    @State private var restocking: Bottle?
    @Query(filter: #Predicate<Bottle> { $0.drunkOn == nil }, sort: \Bottle.createdAt, order: .reverse)
    private var bottles: [Bottle]
    private enum Destination: Hashable { case history }
    @State private var adding = false
    #if !CELLAR_DEV
    @State private var showingCloudAccount = false
    #endif
    @Environment(\.scenePhase) private var phase
    @State private var selection = CellarSelection()
    @State private var year = Self.currentYear

    private static var currentYear: Int { Calendar(identifier: .gregorian).component(.year, from: .now) }

    var body: some View {
        NavigationStack {
            Group {
                if bottles.isEmpty {
                    ContentUnavailableView {
                        Label("Your cellar is empty", systemImage: "wineglass")
                    } description: {
                        Text("Scan the label, note where the bottle came from, and choose when to open it.")
                    } actions: {
                        Button("Add a bottle") { adding = true }
                            .buttonStyle(.borderedProminent)
                            .accessibilityIdentifier("cellar.firstBottle")
                    }
                } else {
                    cellarList
                }
            }
            #if CELLAR_DEV
            .navigationTitle(PreviewCellar.enabled ? "Sample Cellar" : "Local Cellar")
            #else
            .navigationTitle("Wine Cellar")
            #endif
            .navigationDestination(for: Bottle.self) { bottle in BottleDetail(bottle: bottle) }
            .navigationDestination(for: Destination.self) { _ in DrinkingHistory() }
            .onChange(of: phase) { _, phase in
                if phase == .active { year = Self.currentYear }
            }
            .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
                year = Self.currentYear
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    #if CELLAR_DEV
                    Text("DEV")
                        .font(.caption.bold())
                        .foregroundStyle(.primary)
                        .accessibilityLabel("Development build")
                        .accessibilityIdentifier("cellar.dev")
                    #else
                    Button("iCloud sync", systemImage: "icloud") { showingCloudAccount = true }
                        .accessibilityIdentifier("cellar.icloud")
                    #endif
                }
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink(value: Destination.history) {
                        Label("Drinking history", systemImage: "clock.arrow.circlepath")
                    }
                    .accessibilityIdentifier("cellar.history")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Add bottle", systemImage: "plus") { adding = true }
                        .accessibilityIdentifier("cellar.add")
                }
            }
            #if !CELLAR_DEV
            .sheet(isPresented: $showingCloudAccount) { CloudAccountView() }
            #endif
            .sheet(item: $restocking) { bottle in
                BottleEditor(action: .restock(bottle))
            }
            .sheet(isPresented: $adding) {
                BottleEditor(action: .add)
            }
        }
    }

    private var cellarList: some View {
        let results = selection.results(in: bottles, year: year)
        let total = "\(bottles.count) \(bottles.count == 1 ? "bottle" : "bottles")"
        return List {
            HStack {
                Text(results.count == bottles.count ? total : "\(results.count) of \(total)")
                    .font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                Spacer()
                filterMenu
            }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
            if results.count == 0 {
                ContentUnavailableView {
                    Label("No matching bottles", systemImage: "magnifyingglass")
                } description: {
                    Text("Try a different search or clear your filters.")
                } actions: {
                    Button("Show all bottles") { selection = CellarSelection() }
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier("cellar.reset")
                }
                .listRowBackground(Color.clear)
            } else {
                if !results.ready.isEmpty {
                    section("Ready to drink", groups: results.ready, count: results.readyCount)
                }
                if !results.remaining.isEmpty {
                    section(selection.status?.rawValue ?? (results.ready.isEmpty ? "Bottles" : "Other bottles"),
                            groups: results.remaining, count: results.remainingCount)
                }
            }
        }
        .searchable(text: $selection.search, placement: .navigationBarDrawer(displayMode: .always),
                    prompt: "Wine, producer, region or vintage")
    }

    private func section(_ title: String, groups: [CellarSelection.WineGroup], count: Int) -> some View {
        Section {
            ForEach(groups) { group in
                WineInventoryRow(group: group, year: year) { restocking = $0 }
            }
        } header: {
            Text("\(title) · \(count)")
                .font(.headline).foregroundStyle(.primary).textCase(nil)
        }
    }

    private var filterMenu: some View {
        Menu {
            Picker("Drinking status", selection: $selection.status) {
                Text("All drinking windows").tag(nil as DrinkingStatus?)
                ForEach(DrinkingStatus.allCases, id: \.self) { status in
                    Text(status.rawValue).tag(Optional(status))
                }
            }
            Picker("Acquisition", selection: $selection.acquisition) {
                Text("All sources").tag(nil as Acquisition?)
                ForEach(Acquisition.allCases) { source in
                    Text(source.rawValue).tag(Optional(source))
                }
            }
            if selection.hasFilters {
                Button("Clear filters") {
                    selection.status = nil
                    selection.acquisition = nil
                }
            }
        } label: {
            let labels = [selection.status?.rawValue, selection.acquisition?.rawValue].compactMap { $0 }
            Label(labels.isEmpty ? "Filters" : labels.joined(separator: " · "),
                  systemImage: selection.hasFilters ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                .font(.subheadline.weight(.semibold))
        }
        .accessibilityIdentifier("cellar.filters")
    }
}

private struct BottleDetail: View {
    @Environment(\.modelContext) private var context
    let bottle: Bottle
    @State private var editing = false
    @State private var restocking = false
    @Environment(\.dismiss) private var dismiss
    @State private var showingTasting = false
    @State private var recorded = false
    @State private var confirmingDelete = false
    @State private var confirmingReturn = false
    @State private var actionError: String?

    var body: some View {
        List {
            Section {
                if let data = bottle.labelImage, let image = UIImage(data: data) {
                    Image(uiImage: image).resizable().scaledToFit()
                        .frame(maxWidth: .infinity, maxHeight: 320)
                        .accessibilityLabel("Saved wine label")
                }
                Text(bottle.name).font(.system(.title, design: .serif)).bold()
                if !bottle.producer.isEmpty { LabeledContent("Producer", value: bottle.producer) }
                if !bottle.vintage.isEmpty { LabeledContent("Vintage", value: bottle.vintage) }
                if !bottle.region.isEmpty { LabeledContent("Wine origin", value: bottle.region) }
            }
            if bottle.drunkOn == nil {
                Section("When to drink") {
                    DrinkingGuidance(plan: bottle.drinkingPlan(year: DrinkingEstimate.currentYear),
                                     retailerAdvice: bottle.listedAdvice, vintage: bottle.vintage)
                    if !bottle.drinkingNote.isEmpty && bottle.listedAdvice == nil {
                        LabeledContent("Drinking advice", value: bottle.drinkingNote)
                    }
                }
            }
            if let date = bottle.drunkOn {
                Section("Tasting") {
                    LabeledContent("Date drunk", value: date.formatted(date: .abbreviated, time: .omitted))
                    if let rating = bottle.rating { LabeledContent("Rating", value: "\(rating)/5") }
                    if !bottle.sharedWith.isEmpty { LabeledContent("Shared with", value: bottle.sharedWith) }
                    if !bottle.tastingNotes.isEmpty { Text(bottle.tastingNotes).textSelection(.enabled) }
                    Button("Edit tasting") { showingTasting = true }.accessibilityIdentifier("bottle.editTasting")
                    Button("Return to cellar") { confirmingReturn = true }.accessibilityIdentifier("bottle.restore")
                }
            } else {
                Section {
                    Button("Mark as drunk", systemImage: "wineglass") { showingTasting = true }
                        .accessibilityIdentifier("bottle.drink")
                }
            }
            Section {
                Button("Add more bottles", systemImage: "plus.circle") { restocking = true }
                    .accessibilityIdentifier("bottle.addMore")
            }
            Section("How it arrived") {
                LabeledContent("Acquisition", value: bottle.acquisition.rawValue)
                if !bottle.source.isEmpty { LabeledContent("Source", value: bottle.source) }
                if bottle.acquisition == .gift, !bottle.giver.isEmpty { LabeledContent("Given by", value: bottle.giver) }
                LabeledContent(bottle.acquisition == .purchase ? "Purchased" : "Received", value: bottle.acquiredOn.formatted(date: .abbreviated, time: .omitted))
            }
            Section("Cellar notes") {
                LabeledContent("Price range", value: bottle.priceRange ?? "Not recorded")
                if bottle.drunkOn != nil {
                    if let window = bottle.drinkingWindow { LabeledContent("Drink", value: window) }
                    if !bottle.drinkingNote.isEmpty { LabeledContent("Drinking advice", value: bottle.drinkingNote) }
                }
            }
            if let reference = bottle.retailReference {
                Section("Vinmonopolet listing") { RetailReferenceRows(reference: reference) }
            }
            if !bottle.recognizedText.isEmpty {
                Section("On the label") { Text(bottle.recognizedText).textSelection(.enabled) }
            }
            Section {
                Button("Delete permanently", role: .destructive) { confirmingDelete = true }
                    .accessibilityIdentifier("bottle.delete")
            }
        }
        .navigationTitle("Bottle details")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button("Edit") { editing = true }.accessibilityIdentifier("bottle.edit")
        }
        .sheet(isPresented: $showingTasting, onDismiss: {
            if recorded { dismiss() }
        }) {
            TastingEditor(bottle: bottle) { recorded = true }
        }
        .alert("Return to cellar?", isPresented: $confirmingReturn) {
            Button("Cancel", role: .cancel) {}
            Button("Return to cellar") { perform { bottle.returnToCellar() } }
        } message: {
            Text("This will undo the tasting and remove its date, rating, notes and companions. The original bottle details will be kept.")
        }
        .alert("Delete this bottle permanently?", isPresented: $confirmingDelete) {
            Button("Cancel", role: .cancel) {}
            Button("Delete permanently", role: .destructive) { perform { context.delete(bottle) } }
        } message: {
            #if CELLAR_DEV
            Text("“\(bottle.name)” and its label photo and tasting details will be removed from this development cellar. This cannot be undone.")
            #else
            Text("“\(bottle.name)” and its label photo and tasting details will be removed from this device and synced devices. This cannot be undone.")
            #endif
        }
        .alert("Couldn’t update bottle", isPresented: Binding(get: { actionError != nil }, set: { if !$0 { actionError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(actionError ?? "") }
        .sheet(isPresented: $editing) { BottleEditor(action: .edit(bottle)) }
        .sheet(isPresented: $restocking) { BottleEditor(action: .restock(bottle)) }
    }

    private func perform(_ change: () -> Void) {
        change()
        do {
            try context.save()
            dismiss()
        } catch {
            context.rollback()
            actionError = error.localizedDescription
        }
    }
}
