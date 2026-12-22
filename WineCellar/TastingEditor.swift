import SwiftData
import SwiftUI

struct TastingEditor: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    let bottle: Bottle
    let onRecorded: () -> Void
    @State private var date: Date
    @State private var rating: Int?
    @State private var notes: String
    @State private var companions: String
    @State private var saveError: String?
    private let editing: Bool

    init(bottle: Bottle, onRecorded: @escaping () -> Void) {
        self.bottle = bottle
        self.onRecorded = onRecorded
        editing = bottle.drunkOn != nil
        _date = State(initialValue: bottle.drunkOn ?? .now)
        _rating = State(initialValue: bottle.rating)
        _notes = State(initialValue: bottle.tastingNotes)
        _companions = State(initialValue: bottle.sharedWith)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(bottle.name).font(.headline)
                    DatePicker("Date drunk", selection: $date, in: ...Date.now, displayedComponents: .date)
                        .accessibilityIdentifier("tasting.date")
                } footer: {
                    if !editing { Text("This bottle will move from your cellar to Drinking history. You can return it later.") }
                }
                Section("Tasting · optional") {
                    Picker("Rating", selection: $rating) {
                        Text("Not rated").tag(nil as Int?)
                        ForEach(1...5, id: \.self) { score in
                            Text("\(score) out of 5").tag(Optional(score))
                        }
                    }
                    .accessibilityIdentifier("tasting.rating")
                    TextField("Shared with", text: $companions)
                        .accessibilityIdentifier("tasting.companions")
                    TextField("Tasting notes", text: $notes, axis: .vertical)
                        .lineLimit(3...8)
                        .accessibilityIdentifier("tasting.notes")
                }
            }
            .navigationTitle(editing ? "Edit tasting" : "Mark as drunk")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save).accessibilityIdentifier("tasting.save")
                }
            }
            .alert("Couldn’t save tasting", isPresented: Binding(get: { saveError != nil }, set: { if !$0 { saveError = nil } })) {
                Button("OK", role: .cancel) {}
            } message: { Text(saveError ?? "") }
        }
    }

    private func save() {
        bottle.drunkOn = date
        bottle.rating = rating
        bottle.tastingNotes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        bottle.sharedWith = companions.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            try context.save()
            if !editing { onRecorded() }
            dismiss()
        } catch {
            context.rollback()
            saveError = error.localizedDescription
        }
    }
}
