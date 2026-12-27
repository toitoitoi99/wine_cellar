import SwiftUI

struct WineInventoryRow: View {
    let group: CellarSelection.WineGroup
    let year: Int
    let restock: (Bottle) -> Void

    var body: some View {
        let representative = group.bottles[0]
        if group.bottles.count == 1 {
            NavigationLink(value: representative) {
                CellarRow(bottle: representative, drinkingSummary: group.displaySummary)
            }
        } else {
            DisclosureGroup {
                Button("Add more bottles", systemImage: "plus.circle") { restock(representative) }
                    .accessibilityIdentifier("inventory.addMore")
                ForEach(group.bottles) { bottle in
                    NavigationLink(value: bottle) {
                        VStack(alignment: .leading, spacing: 4) {
                            let origin = bottle.acquisition == .gift && !bottle.giver.isEmpty ? "Gift from \(bottle.giver)" : bottle.acquisition.rawValue
                            Text([origin, bottle.source].filter { !$0.isEmpty }.joined(separator: " · "))
                                .font(.subheadline.weight(.medium))
                            let date = bottle.acquiredOn.formatted(date: .abbreviated, time: .omitted)
                            Text([date, bottle.priceRange].compactMap { $0 }.joined(separator: " · "))
                                .font(.caption).foregroundStyle(.secondary)
                            if group.hasDifferentWindows {
                                Text(bottle.drinkingPlan(year: year).summary ?? DrinkingStatus.unknown.rawValue)
                                    .font(.caption).foregroundStyle(Color.cellarAccent)
                            }
                        }
                        .padding(.vertical, 3)
                    }
                    .accessibilityIdentifier("inventory.bottle")
                }
            } label: {
                HStack {
                    CellarRow(bottle: representative, drinkingSummary: group.displaySummary)
                    Spacer(minLength: 4)
                    Text("×\(group.bottles.count)")
                        .font(.subheadline.bold().monospacedDigit())
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .foregroundStyle(Color.cellarAccent)
                        .background(Color.cellarAccent.opacity(0.1), in: Capsule())
                        .accessibilityLabel("\(group.bottles.count) bottles")
                }
            }
        }
    }
}
