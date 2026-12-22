import CloudKit
import SwiftUI

struct CloudAccountView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @State private var account: CKAccountStatus?

    var body: some View {
        NavigationStack {
            List {
                Section("iCloud account") {
                    switch account {
                    case nil:
                        ProgressView("Checking iCloud…")
                    case .available:
                        Label("iCloud is available", systemImage: "icloud")
                    case .noAccount:
                        Label("Sign in to iCloud in Settings to sync your cellar.", systemImage: "icloud.slash")
                    case .restricted:
                        Label("iCloud access is restricted on this device.", systemImage: "icloud.slash")
                    default:
                        Label("Can’t check iCloud right now. Try again later.", systemImage: "exclamationmark.icloud")
                    }
                }
                Section("What syncs") {
                    Text("Your bottles, label photos and notes sync privately between devices using the same Apple Account with iCloud enabled for Wine Cellar.")
                    Text("You can keep using your cellar offline. Changes may take time to appear on other devices. Sync is not a separate backup.")
                }
            }
            .navigationTitle("iCloud sync")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
            .task(id: phase) {
                guard phase == .active else { return }
                let status = try? await CKContainer(identifier: WineCellarApp.cloudID).accountStatus()
                if !Task.isCancelled { account = status ?? .couldNotDetermine }
            }
        }
    }
}
