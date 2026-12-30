import Foundation
import Observation
import SwiftUI

@Observable
final class AppSettings {
    private let defaults = UserDefaults.standard

    var hasCompletedOnboarding: Bool {
        didSet { defaults.set(hasCompletedOnboarding, forKey: Keys.onboardingDone) }
    }

    var hasDismissedQuickStartGuide: Bool {
        didSet { defaults.set(hasDismissedQuickStartGuide, forKey: Keys.quickStartDismissed) }
    }

    var shopName: String {
        didSet { defaults.set(shopName, forKey: Keys.shopName) }
    }

    var ownerName: String {
        didSet { defaults.set(ownerName, forKey: Keys.ownerName) }
    }

    var siretOrBusinessID: String {
        didSet { defaults.set(siretOrBusinessID, forKey: Keys.siret) }
    }

    var currencyCode: String {
        didSet { defaults.set(currencyCode, forKey: Keys.currencyCode) }
    }

    var accentPalette: AccentPalette {
        didSet { defaults.set(accentPalette.rawValue, forKey: Keys.accentPalette) }
    }

    var showVatExemptionMention: Bool {
        didSet { defaults.set(showVatExemptionMention, forKey: Keys.showVatExemption) }
    }

    var hapticsEnabled: Bool {
        didSet { defaults.set(hapticsEnabled, forKey: Keys.hapticsEnabled) }
    }

    var posterQRLink: String {
        didSet { defaults.set(posterQRLink, forKey: Keys.posterQRLink) }
    }

    var posterQRLabel: String {
        didSet { defaults.set(posterQRLabel, forKey: Keys.posterQRLabel) }
    }

    var defaultUrssafRate: Double {
        didSet { defaults.set(defaultUrssafRate, forKey: Keys.urssafRate) }
    }

    var shopLogoData: Data? {
        didSet { saveLogo(shopLogoData) }
    }

    /// Tracked IDs of sample/demo records seeded during onboarding so demo markets do not eat
    /// the user's free market quota, do not trigger the App Store review prompt, and cleanup
    /// deletes ONLY seeded demo records without ever touching genuine merchant items.
    var demoMarketIDs: Set<UUID> {
        didSet {
            defaults.set(demoMarketIDs.map(\.uuidString), forKey: Keys.demoMarketIDs)
        }
    }

    var demoProductIDs: Set<UUID> {
        didSet {
            defaults.set(demoProductIDs.map(\.uuidString), forKey: Keys.demoProductIDs)
        }
    }

    var demoCategoryIDs: Set<UUID> {
        didSet {
            defaults.set(demoCategoryIDs.map(\.uuidString), forKey: Keys.demoCategoryIDs)
        }
    }

    var hasDemoData: Bool {
        !demoMarketIDs.isEmpty || !demoProductIDs.isEmpty || !demoCategoryIDs.isEmpty
    }

    func isDemoMarket(_ id: UUID) -> Bool {
        demoMarketIDs.contains(id)
    }

    func realMarketCount(in sessions: [MarketSession]) -> Int {
        sessions.filter { !demoMarketIDs.contains($0.id) }.count
    }

    var isCloudSyncEnabled: Bool = false

    static let supportedCurrencies: [String] = ["EUR", "USD", "CAD", "GBP", "CHF"]

    init() {
        self.hasCompletedOnboarding = defaults.bool(forKey: Keys.onboardingDone)
        self.hasDismissedQuickStartGuide = defaults.bool(forKey: Keys.quickStartDismissed)
        self.shopName = defaults.string(forKey: Keys.shopName) ?? ""
        self.ownerName = defaults.string(forKey: Keys.ownerName) ?? ""
        self.siretOrBusinessID = defaults.string(forKey: Keys.siret) ?? ""
        let defaultCurrency = Locale.current.currency?.identifier ?? "EUR"
        let initialCurrency = defaults.string(forKey: Keys.currencyCode)
            ?? (Self.supportedCurrencies.contains(defaultCurrency) ? defaultCurrency : "EUR")
        self.currencyCode = initialCurrency
        let savedPalette = defaults.string(forKey: Keys.accentPalette) ?? AccentPalette.terracotta.rawValue
        self.accentPalette = AccentPalette(rawValue: savedPalette) ?? .terracotta
        // French VAT exemption (art. 293 B CGI) defaults to ON only for France / FR-EUR locales
        let isFrenchFiscalLocale = (Locale.current.region?.identifier == "FR")
            || (Locale.current.language.languageCode?.identifier == "fr" && initialCurrency == "EUR")
        self.showVatExemptionMention = defaults.object(forKey: Keys.showVatExemption) as? Bool ?? isFrenchFiscalLocale
        self.hapticsEnabled = defaults.object(forKey: Keys.hapticsEnabled) as? Bool ?? true
        self.posterQRLink = defaults.string(forKey: Keys.posterQRLink) ?? ""
        self.posterQRLabel = defaults.string(forKey: Keys.posterQRLabel) ?? ""
        self.defaultUrssafRate = defaults.object(forKey: Keys.urssafRate) as? Double ?? 12.3
        let rawDemoIDs = defaults.stringArray(forKey: Keys.demoMarketIDs) ?? []
        self.demoMarketIDs = Set(rawDemoIDs.compactMap(UUID.init(uuidString:)))
        let rawDemoProductIDs = defaults.stringArray(forKey: Keys.demoProductIDs) ?? []
        self.demoProductIDs = Set(rawDemoProductIDs.compactMap(UUID.init(uuidString:)))
        let rawDemoCategoryIDs = defaults.stringArray(forKey: Keys.demoCategoryIDs) ?? []
        self.demoCategoryIDs = Set(rawDemoCategoryIDs.compactMap(UUID.init(uuidString:)))
        self.shopLogoData = Self.loadLogo()
    }

    func formatCurrency(_ amount: Double) -> String {
        amount.formatted(.currency(code: currencyCode))
    }

    /// SF Symbol matching the user's selected currency (avoids showing € for USD/GBP/CHF/CAD).
    var currencyCircleSymbol: String {
        switch currencyCode {
        case "USD", "CAD": return "dollarsign.circle"
        case "GBP": return "sterlingsign.circle"
        case "CHF": return "francsign.circle"
        default: return "eurosign.circle"
        }
    }

    var currencyGaugeSymbol: String {
        switch currencyCode {
        case "USD", "CAD": return "dollarsign.gauge.chart.lefthalf.righthalf"
        case "GBP": return "sterlingsign.gauge.chart.lefthalf.righthalf"
        case "CHF": return "francsign.gauge.chart.lefthalf.righthalf"
        default: return "eurosign.gauge.chart.lefthalf.righthalf"
        }
    }

    var displayShopName: String {
        shopName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? String(localized: "settings.defaultShopName")
            : shopName
    }

    // MARK: - Logo Storage

    private static var logoURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("shop_logo.jpg")
    }

    private func saveLogo(_ data: Data?) {
        if let data {
            try? data.write(to: Self.logoURL, options: .atomic)
        } else {
            try? FileManager.default.removeItem(at: Self.logoURL)
        }
    }

    private static func loadLogo() -> Data? {
        try? Data(contentsOf: logoURL)
    }

    private enum Keys {
        static let onboardingDone = "marchepos.onboardingDone"
        static let quickStartDismissed = "marchepos.quickStartDismissed"
        static let shopName = "marchepos.shopName"
        static let ownerName = "marchepos.ownerName"
        static let siret = "marchepos.siret"
        static let currencyCode = "marchepos.currencyCode"
        static let accentPalette = "marchepos.accentPalette"
        static let showVatExemption = "marchepos.showVatExemption"
        static let hapticsEnabled = "marchepos.hapticsEnabled"
        static let posterQRLink = "marchepos.posterQRLink"
        static let posterQRLabel = "marchepos.posterQRLabel"
        static let urssafRate = "marchepos.urssafRate"
        static let demoMarketIDs = "marchepos.demoMarketIDs"
        static let demoProductIDs = "marchepos.demoProductIDs"
        static let demoCategoryIDs = "marchepos.demoCategoryIDs"
    }
}
