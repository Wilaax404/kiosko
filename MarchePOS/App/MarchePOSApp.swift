import SwiftData
import SwiftUI

@main
struct MarchePOSApp: App {
    @State private var settings: AppSettings
    @State private var cart = CartManager()
    @State private var terminal = CardTerminalManager()
    @State private var subscriptions = SubscriptionManager()

    private let modelContainer: ModelContainer?
    private let storageErrorMessage: String?

    init() {
        let initialSettings = AppSettings()
        let schema = Schema([
            ProductCategory.self,
            Product.self,
            MarketSession.self,
            MarketStockEntry.self,
            Sale.self,
            SaleLine.self,
            CustomerOrder.self
        ])

        let cloudConfig = ModelConfiguration(
            "MarchePOS",
            schema: schema,
            isStoredInMemoryOnly: false,
            cloudKitDatabase: .automatic
        )

        var resolvedContainer: ModelContainer? = nil
        var resolvedError: String? = nil

        do {
            resolvedContainer = try ModelContainer(for: schema, configurations: [cloudConfig])
            initialSettings.isCloudSyncEnabled = FileManager.default.ubiquityIdentityToken != nil
        } catch let cloudError {
            // Never silently open a separate empty store ("MarchePOSLocal") on a real device,
            // as a failed migration would look like total data loss and fork the user's records.
            // Only open the *same* "MarchePOS" store without CloudKit when running in Simulator
            // or when no iCloud account is signed in on the device.
            #if targetEnvironment(simulator)
            let allowLocalSameStoreFallback = true
            #else
            let allowLocalSameStoreFallback = (FileManager.default.ubiquityIdentityToken == nil)
            #endif

            if allowLocalSameStoreFallback {
                let localSameStoreConfig = ModelConfiguration(
                    "MarchePOS",
                    schema: schema,
                    isStoredInMemoryOnly: false,
                    cloudKitDatabase: .none
                )
                do {
                    resolvedContainer = try ModelContainer(for: schema, configurations: [localSameStoreConfig])
                    initialSettings.isCloudSyncEnabled = false
                } catch {
                    resolvedError = error.localizedDescription
                    initialSettings.isCloudSyncEnabled = false
                }
            } else {
                resolvedError = cloudError.localizedDescription
                initialSettings.isCloudSyncEnabled = false
            }
        }

        self.modelContainer = resolvedContainer
        self.storageErrorMessage = resolvedError
        _settings = State(initialValue: initialSettings)
    }

    var body: some Scene {
        WindowGroup {
            if let modelContainer {
                ContentView()
                    .environment(settings)
                    .environment(cart)
                    .environment(terminal)
                    .environment(subscriptions)
                    .modelContainer(modelContainer)
            } else {
                StorageErrorRecoveryView(errorDetail: storageErrorMessage ?? "")
            }
        }
    }
}

private struct StorageErrorRecoveryView: View {
    let errorDetail: String

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "externaldrive.badge.exclamationmark")
                .font(.system(size: 52))
                .foregroundStyle(.orange)
            Text("storage.error.title")
                .font(.title2.weight(.bold))
                .multilineTextAlignment(.center)
            Text("storage.error.message")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            if !errorDetail.isEmpty {
                Text(errorDetail)
                    .font(.caption.monospaced())
                    .foregroundStyle(.tertiary)
                    .padding(12)
                    .frame(maxWidth: .infinity)
                    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
            }
            Link(String(localized: "legal.support"), destination: AppLinks.support)
                .buttonStyle(.borderedProminent)
        }
        .padding(28)
    }
}
