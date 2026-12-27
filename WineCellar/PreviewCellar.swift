#if CELLAR_DEV
import SwiftData
import UIKit

@MainActor
enum PreviewCellar {
    static let enabled = ProcessInfo.processInfo.environment["CELLAR_PREVIEW"] == "1"

    static func make() throws -> ModelContainer {
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let container = try ModelContainer(for: Bottle.self, configurations: configuration)
        let context = container.mainContext
        let year = Calendar(identifier: .gregorian).component(.year, from: .now)

        func add(_ name: String, _ producer: String, _ region: String, _ vintage: Int,
                 _ window: ClosedRange<Int>?, _ color: UIColor?, gift: Bool = false, count: Int = 1) {
            var draft = BottleDraft()
            draft.name = name
            draft.producer = producer
            draft.region = region
            draft.vintage = String(vintage)
            if let window {
                draft.drinkFrom = String(window.lowerBound)
                draft.drinkThrough = String(window.upperBound)
            }
            if gift {
                draft.acquisition = .gift
                draft.giver = "Alex"
            }
            if let color { draft.labelImage = label(vintage, color) }
            for _ in 0..<count { context.insert(Bottle(draft)) }
        }

        add("Rosé de la Plage", "Les Embruns", "Provence", 2021, nil, nil)
        add("Riserva del Colle", "Casa Selva", "Tuscany", 2014, (year - 5)...(year - 1), .systemBrown)
        add("Barolo Vigna Alta", "Cascina Blu", "Piedmont", 2020, (year + 2)...(year + 8), .systemIndigo)
        add("Riesling Trocken", "Sonnenhang", "Mosel", 2022, year...(year + 3), .systemTeal, gift: true)
        add("Côte des Pins", "Maison Roux", "Rhône", 2019, (year - 1)...(year + 4), .systemRed, count: 3)

        var draft = BottleDraft()
        draft.name = "Domaine du Lac"
        draft.vintage = "2017"
        let tasted = Bottle(draft)
        tasted.drunkOn = .now
        tasted.rating = 4
        tasted.tastingNotes = "Black cherries and a hint of spice."
        context.insert(tasted)
        try context.save()
        return container
    }

    private static func label(_ vintage: Int, _ color: UIColor) -> Data {
        let bounds = CGRect(x: 0, y: 0, width: 150, height: 200)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(bounds: bounds, format: format).jpegData(withCompressionQuality: 0.9) { renderer in
            UIColor(white: 0.97, alpha: 1).setFill()
            renderer.fill(bounds)
            color.setFill()
            renderer.fill(CGRect(x: 0, y: 160, width: 150, height: 40))
            renderer.cgContext.fillEllipse(in: CGRect(x: 45, y: 28, width: 60, height: 60))
            let text = String(vintage) as NSString
            text.draw(at: CGPoint(x: 28, y: 99), withAttributes: [.font: UIFont.boldSystemFont(ofSize: 36), .foregroundColor: color])
        }
    }
}
#endif
