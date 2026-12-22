import SwiftData
import SwiftUI

struct CellarView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Bottle.createdAt, order: .reverse) private var bottles: [Bottle]
    @State private var adding = false
    @State private var showingCloudAccount = false
    @Environment(\.scenePhase) private var phase
    @State private var selection = CellarSelection()
    @State private var year = Self.currentYear

    private static var currentYear: Int { Calendar(identifier: .gregorian).component(.year, from: .now) }

    var body: some View {
        NavigationStack {
            Group {
                if bottles.isEmpty {
                    ContentUnavailableView {
                        Label("Your first bottle", systemImage: "wineglass")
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
            .navigationTitle("Wine Cellar")
            .navigationDestination(for: Bottle.self) { bottle in BottleDetail(bottle: bottle) }
            .onChange(of: phase) { _, phase in
                if phase == .active { year = Self.currentYear }
            }
            .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
                year = Self.currentYear
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("iCloud sync", systemImage: "icloud") { showingCloudAccount = true }
                        .accessibilityIdentifier("cellar.icloud")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Add bottle", systemImage: "plus") { adding = true }
                        .accessibilityIdentifier("cellar.add")
                }
            }
            .sheet(isPresented: $showingCloudAccount) { CloudAccountView() }
            .sheet(isPresented: $adding) {
                BottleEditor(draft: BottleDraft(), isEditing: false) { draft in
                    context.insert(Bottle(draft))
                    do { try context.save() } catch { context.rollback(); throw error }
                }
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
                    section("Ready to drink", bottles: results.ready)
                }
                if !results.remaining.isEmpty {
                    section(selection.status?.rawValue ?? (results.ready.isEmpty ? "Bottles" : "Other bottles"),
                            bottles: results.remaining)
                }
            }
        }
        .searchable(text: $selection.search, placement: .navigationBarDrawer(displayMode: .always),
                    prompt: "Wine, producer, region or vintage")
    }

    private func section(_ title: String, bottles: [Bottle]) -> some View {
        Section {
            ForEach(bottles) { bottle in
                NavigationLink(value: bottle) { CellarRow(bottle: bottle) }
            }
        } header: {
            Text("\(title) · \(bottles.count)")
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
            Section("How it arrived") {
                LabeledContent("Acquisition", value: bottle.acquisition.rawValue)
                if !bottle.source.isEmpty { LabeledContent("Source", value: bottle.source) }
                if bottle.acquisition == .gift, !bottle.giver.isEmpty { LabeledContent("Given by", value: bottle.giver) }
                LabeledContent(bottle.acquisition == .purchase ? "Purchased" : "Received", value: bottle.acquiredOn.formatted(date: .abbreviated, time: .omitted))
            }
            Section("Cellar notes") {
                LabeledContent("Price range", value: bottle.priceRange ?? "Not recorded")
                LabeledContent("Drink", value: bottle.drinkingWindow ?? "Not recorded")
                if !bottle.drinkingNote.isEmpty { LabeledContent("Drinking advice", value: bottle.drinkingNote) }
            }
            if let reference = bottle.retailReference {
                Section("Vinmonopolet listing") { RetailReferenceRows(reference: reference) }
            }
            if !bottle.recognizedText.isEmpty {
                Section("On the label") { Text(bottle.recognizedText).textSelection(.enabled) }
            }
        }
        .navigationTitle("Bottle details")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button("Edit") { editing = true }.accessibilityIdentifier("bottle.edit")
        }
        .sheet(isPresented: $editing) {
            BottleEditor(draft: BottleDraft(bottle), isEditing: true) { draft in
                bottle.apply(draft)
                do { try context.save() } catch { context.rollback(); throw error }
            }
        }
    }
}
