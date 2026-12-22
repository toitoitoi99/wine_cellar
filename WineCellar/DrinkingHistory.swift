import SwiftData
import SwiftUI

struct DrinkingHistory: View {
    @Query(filter: #Predicate<Bottle> { $0.drunkOn != nil }, sort: \Bottle.drunkOn, order: .reverse)
    private var bottles: [Bottle]

    var body: some View {
        Group {
            if bottles.isEmpty {
                ContentUnavailableView("No tastings yet", systemImage: "wineglass", description: Text("Open a bottle in your cellar and choose Mark as drunk to record a tasting."))
            } else {
                List {
                    Section("\(bottles.count) \(bottles.count == 1 ? "bottle" : "bottles")") {
                        ForEach(bottles) { bottle in
                            NavigationLink(value: bottle) { CellarRow(bottle: bottle) }
                        }
                    }
                }
            }
        }
        .navigationTitle("Drinking history")
    }
}
