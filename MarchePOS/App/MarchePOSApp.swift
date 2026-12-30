import SwiftData
import SwiftUI

@main
struct MarchePOSApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @State private var settings: AppSettings
    @State private var cart = CartManager()
    @State private var terminal = CardTerminalManager()
    @State private var subscriptions = SubscriptionManager()

    @State private var modelContainer: ModelContainer?
    @State private var storageErrorMessage: String?

    private static let appSchema = Schema([
        ProductCategory.self,
        Product.self,
        MarketSession.self,
        MarketStockEntry.self,
        Sale.self,
        SaleLine.self,
        CustomerOrder.self
    ])

    init() {
        let initialSettings = AppSettings()
        let (container, error) = Self.openContainer(
            settings: initialSettings,
            forceLocalOnly: false
        )
        _modelContainer = State(initialValue: container)
        _storageErrorMessage = State(initialValue: error)
        _settings = State(initialValue: initialSettings)
    }

    private static func openContainer(
        settings: AppSettings,
        forceLocalOnly: Bool
    ) -> (ModelContainer?, String?) {
        if !forceLocalOnly {
            let cloudConfig = ModelConfiguration(
                "MarchePOS",
                schema: appSchema,
                isStoredInMemoryOnly: false,
                cloudKitDatabase: .automatic
            )
            do {
                let container = try ModelContainer(for: appSchema, configurations: [cloudConfig])
                settings.isCloudSyncEnabled = FileManager.default.ubiquityIdentityToken != nil
                return (container, nil)
            } catch let cloudError {
                // On Simulator or when no iCloud account is signed in, fall back automatically
                // to the *same* "MarchePOS" local store without CloudKit.
                #if targetEnvironment(simulator)
                let allowAutomaticLocalFallback = true
                #else
                let allowAutomaticLocalFallback = (FileManager.default.ubiquityIdentityToken == nil)
                #endif

                if !allowAutomaticLocalFallback {
                    settings.isCloudSyncEnabled = false
                    return (nil, cloudError.localizedDescription)
                }
            }
        }

        let localSameStoreConfig = ModelConfiguration(
            "MarchePOS",
            schema: appSchema,
            isStoredInMemoryOnly: false,
            cloudKitDatabase: .none
        )
        do {
            let container = try ModelContainer(for: appSchema, configurations: [localSameStoreConfig])
            settings.isCloudSyncEnabled = false
            return (container, nil)
        } catch {
            settings.isCloudSyncEnabled = false
            return (nil, error.localizedDescription)
        }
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
                    .onChange(of: scenePhase) { _, newPhase in
                        if newPhase == .active {
                            Task { await subscriptions.refreshEntitlements() }
                        }
                    }
            } else {
                StorageErrorRecoveryView(
                    errorDetail: storageErrorMessage ?? "",
                    onRetry: {
                        let (container, error) = Self.openContainer(settings: settings, forceLocalOnly: false)
                        modelContainer = container
                        storageErrorMessage = error
                    },
                    onContinueLocally: {
                        let (container, error) = Self.openContainer(settings: settings, forceLocalOnly: true)
                        modelContainer = container
                        storageErrorMessage = error
                    }
                )
            }
        }
    }
}

private struct StorageErrorRecoveryView: View {
    let errorDetail: String
    let onRetry: () -> Void
    let onContinueLocally: () -> Void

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
            VStack(spacing: 10) {
                Button("storage.error.retry", action: onRetry)
                    .buttonStyle(.borderedProminent)
                    .frame(maxWidth: .infinity)
                Button("storage.error.continueLocally", action: onContinueLocally)
                    .buttonStyle(.bordered)
                    .frame(maxWidth: .infinity)
                Link(String(localized: "legal.support"), destination: AppLinks.support)
                    .font(.footnote.weight(.medium))
                    .padding(.top, 4)
            }
        }
        .frame(maxWidth: 460)
        .padding(28)
    }
}
