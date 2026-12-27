import SwiftData
import SwiftUI

@main
struct WineCellarApp: App {
    #if !CELLAR_DEV
    static let cloudID = "iCloud.com.toitoitoi99.winecellar"
    #endif

    private let store = Result {
        #if CELLAR_DEV
        if PreviewCellar.enabled {
            return try PreviewCellar.make()
        }
        let configuration = ModelConfiguration("Development", cloudKitDatabase: .none)
        #else
        #if DEBUG
        if let id = ProcessInfo.processInfo.environment["CELLAR_TEST_STORE"].flatMap(UUID.init(uuidString:)) {
            let url = FileManager.default.temporaryDirectory.appending(path: "\(id.uuidString).store")
            return try ModelContainer(for: Bottle.self, configurations: ModelConfiguration(url: url, cloudKitDatabase: .none))
        }
        #endif
        // Keep the unnamed default.store so existing cellars sync in place.
        let configuration = ModelConfiguration(cloudKitDatabase: .private(WineCellarApp.cloudID))
        #endif
        return try ModelContainer(for: Bottle.self, configurations: configuration)
    }

    var body: some Scene {
        WindowGroup {
            switch store {
            case .success(let container):
                CellarView()
                    .modelContainer(container)
                    .tint(.cellarAccent)
            case .failure(let error):
                ContentUnavailableView("Cellar unavailable", systemImage: "externaldrive.badge.exclamationmark", description: Text(error.localizedDescription))
            }
        }
    }
}

extension Color {
    static let cellarAccent = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.96, green: 0.62, blue: 0.68, alpha: 1)
            : UIColor(red: 0.49, green: 0.14, blue: 0.25, alpha: 1)
    })
}
