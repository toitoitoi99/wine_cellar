import SwiftData
import SwiftUI

struct CellarView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Bottle.createdAt, order: .reverse) private var bottles: [Bottle]
    @State private var adding = false
    @State private var showingCloudAccount = false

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
                    List {
                        Section("\(bottles.count) \(bottles.count == 1 ? "bottle" : "bottles")") {
                            ForEach(bottles) { bottle in
                                NavigationLink {
                                    BottleDetail(bottle: bottle)
                                } label: {
                                    VStack(alignment: .leading, spacing: 5) {
                                        Text(bottle.name).font(.headline)
                                        let subtitle = [bottle.producer, bottle.vintage, bottle.region].filter { !$0.isEmpty }.joined(separator: " · ")
                                        if !subtitle.isEmpty { Text(subtitle).foregroundStyle(.secondary).font(.subheadline) }
                                        if let window = bottle.drinkingWindow {
                                            Label(window, systemImage: "wineglass").font(.caption).foregroundStyle(Color.cellarAccent)
                                        }
                                    }
                                    .padding(.vertical, 4)
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Wine Cellar")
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
