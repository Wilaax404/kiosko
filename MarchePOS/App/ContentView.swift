import SwiftData
import SwiftUI

enum AppTab: Int, Hashable {
    case home
    case register
    case markets
    case catalog
    case stats
}

struct ContentView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(AppSettings.self) private var settings
    @State private var selectedTab: AppTab = .home
    @State private var didProcessLaunchArgs = false
    #if DEBUG
    @State private var screenshotSheet: String? = nil
    #endif

    var body: some View {
        Group {
            if settings.hasCompletedOnboarding {
                mainTabView
            } else {
                OnboardingView()
            }
        }
        .tint(settings.accentPalette.primaryColor)
        .onAppear {
            guard !didProcessLaunchArgs else { return }
            didProcessLaunchArgs = true
            ExportService.cleanupTemporaryExports()
            ProductImageService.migrateOversizedPhotosIfNeeded(in: modelContext, settings: settings)
            // Debug only: seeding replaces every product, market and sale, and the
            // deletion would then spread to the merchant's other devices via iCloud.
            #if DEBUG
            let args = CommandLine.arguments
            if args.contains("--seed-demo") {
                let isFrench = Locale.current.language.languageCode?.identifier == "fr"
                settings.shopName = isFrench ? "Atelier Douceurs" : "Sweet Craft Bakery"
                settings.ownerName = isFrench ? "Camille" : "Emma"
                settings.currencyCode = isFrench ? "EUR" : "USD"
                settings.hasCompletedOnboarding = true
                SampleDataService.seedDemoData(in: modelContext, clearExisting: true, settings: settings)
            }
            if let idx = args.firstIndex(of: "--tab"), idx + 1 < args.count {
                switch args[idx + 1] {
                case "home": selectedTab = .home
                case "register": selectedTab = .register
                case "markets": selectedTab = .markets
                case "catalog": selectedTab = .catalog
                case "stats": selectedTab = .stats
                default: break
                }
            }
            if let idx = args.firstIndex(of: "--sheet"), idx + 1 < args.count {
                screenshotSheet = args[idx + 1]
            }
            #endif
        }
        #if DEBUG
        .sheet(isPresented: Binding(
            get: { screenshotSheet != nil },
            set: { if !$0 { screenshotSheet = nil } }
        )) {
            if screenshotSheet == "prep" {
                MarketPrepSheet()
            } else if screenshotSheet == "story" {
                ScreenshotStoryWrapper()
            }
        }
        #endif
    }

    private var mainTabView: some View {
        TabView(selection: $selectedTab) {
            HomeView(
                onGoToRegister: { selectedTab = .register },
                onGoToMarkets: { selectedTab = .markets },
                onGoToCatalog: { selectedTab = .catalog }
            )
            .tabItem {
                Label("tab.home", systemImage: "house.fill")
            }
            .tag(AppTab.home)

            RegisterView(
                onOpenMarketTab: { selectedTab = .markets },
                onOpenCatalogTab: { selectedTab = .catalog }
            )
            .tabItem {
                Label("tab.register", systemImage: "cart.fill")
            }
            .tag(AppTab.register)

            MarketsListView(
                onSwitchToRegister: { selectedTab = .register }
            )
            .tabItem {
                Label("tab.markets", systemImage: "storefront.fill")
            }
            .tag(AppTab.markets)

            CatalogView()
                .tabItem {
                    Label("tab.catalog", systemImage: "bag.fill")
                }
                .tag(AppTab.catalog)

            StatsView()
                .tabItem {
                    Label("tab.stats", systemImage: "chart.bar.fill")
                }
                .tag(AppTab.stats)
        }
    }
}

#if DEBUG
private struct ScreenshotStoryWrapper: View {
    @Query(sort: [SortDescriptor(\MarketSession.date, order: .reverse)])
    private var sessions: [MarketSession]

    var body: some View {
        if let first = sessions.first {
            StoryCardSheet(session: first)
        }
    }
}
#endif
