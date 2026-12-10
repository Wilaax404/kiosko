import SwiftData
import SwiftUI

@main
struct MarchePOSApp: App {
    @State private var settings: AppSettings
    @State private var cart = CartManager()
    @State private var terminal = CardTerminalManager()
    @State private var subscriptions = SubscriptionManager()

    private let modelContainer: ModelContainer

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

        // Try CloudKit-backed SwiftData first; fall back cleanly to local storage
        // when running unsigned in Simulator or without an active iCloud account.
        let cloudConfig = ModelConfiguration(
            "MarchePOS",
            schema: schema,
            isStoredInMemoryOnly: false,
            cloudKitDatabase: .automatic
        )

        if let container = try? ModelContainer(for: schema, configurations: [cloudConfig]) {
            self.modelContainer = container
            initialSettings.isCloudSyncEnabled = FileManager.default.ubiquityIdentityToken != nil
        } else {
            let localConfig = ModelConfiguration(
                "MarchePOSLocal",
                schema: schema,
                isStoredInMemoryOnly: false,
                cloudKitDatabase: .none
            )
            do {
                self.modelContainer = try ModelContainer(for: schema, configurations: [localConfig])
            } catch {
                fatalError("Could not initialize SwiftData ModelContainer: \(error)")
            }
            initialSettings.isCloudSyncEnabled = false
        }

        _settings = State(initialValue: initialSettings)
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(settings)
                .environment(cart)
                .environment(terminal)
                .environment(subscriptions)
        }
        .modelContainer(modelContainer)
    }
}
