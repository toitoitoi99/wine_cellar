import SwiftUI

struct CellarRow: View {
    let bottle: Bottle
    var readyCount: Int?
    @Environment(\.displayScale) private var scale
    @State private var thumbnail: UIImage?

    var body: some View {
        HStack(spacing: 14) {
            let photo = bottle.labelImage
            RoundedRectangle(cornerRadius: 9)
                .fill(Color.cellarAccent.opacity(0.09))
                .frame(width: 54, height: 70)
                .overlay {
                    if let thumbnail {
                        Image(uiImage: thumbnail).resizable().scaledToFill()
                    } else {
                        Image(systemName: "wineglass").font(.title2).foregroundStyle(Color.cellarAccent)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 9))
                .accessibilityHidden(true)
                .task(id: photo) {
                    thumbnail = nil
                    guard let photo else { return }
                    let image = await LabelImageProcessor.shared.thumbnail(photo, maxDimension: Int(70 * scale))
                    if !Task.isCancelled { thumbnail = image }
                }
            VStack(alignment: .leading, spacing: 5) {
                Text(bottle.name).font(.headline)
                let subtitle = [bottle.producer, bottle.vintage, bottle.region].filter { !$0.isEmpty }.joined(separator: " · ")
                if !subtitle.isEmpty { Text(subtitle).foregroundStyle(.secondary).font(.subheadline) }
                if let date = bottle.drunkOn {
                    HStack {
                        Text(date, format: .dateTime.day().month().year())
                        if let rating = bottle.rating {
                            Label("\(rating)/5", systemImage: "star.fill")
                        }
                    }
                    .font(.caption).foregroundStyle(Color.cellarAccent)
                } else if let readyCount, readyCount > 0 {
                    Text("\(readyCount) ready to drink").font(.caption).foregroundStyle(Color.cellarAccent)
                } else if let window = bottle.drinkingWindow {
                    Text("Drink: \(window)").font(.caption).foregroundStyle(Color.cellarAccent)
                } else if !bottle.drinkingNote.isEmpty {
                    Text(bottle.drinkingNote).lineLimit(2).font(.caption).foregroundStyle(Color.cellarAccent)
                }
            }
        }
        .padding(.vertical, 4)
    }
}
