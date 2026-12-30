import Foundation
import Observation
import StoreKit

enum ProProductID: String, CaseIterable {
    case monthly = "com.wilfriedvallet.kiosko.pro.monthly"
    case seasonal = "com.wilfriedvallet.kiosko.pro.seasonal"
    case annual = "com.wilfriedvallet.kiosko.pro.annual"
}

enum FreeTierLimits {
    static let maxProducts = 20
    static let maxMarkets = 2
}

@MainActor
@Observable
final class SubscriptionManager {
    private(set) var products: [StoreKit.Product] = []
    private(set) var isPro: Bool = false
    private(set) var isLoading: Bool = false
    private(set) var isEligibleForIntroOffer: Bool = false
    private(set) var errorMessage: String? = nil
    private(set) var infoMessage: String? = nil

    /// Debug override for testing Pro features in Xcode previews / simulator without purchasing.
    #if DEBUG
    var debugProOverride: Bool = false {
        didSet { updateEffectiveStatus() }
    }
    #endif

    private var hasActiveStoreEntitlement: Bool = false
    @ObservationIgnored private nonisolated(unsafe) var updatesTask: Task<Void, Never>? = nil

    init() {
        updatesTask = listenForTransactions()
        // CRITICAL for offline POS usage: read local cached entitlements immediately
        // without blocking behind the network StoreKit catalog fetch.
        Task { await refreshEntitlements() }
        Task { await loadProducts() }
    }

    deinit {
        updatesTask?.cancel()
    }

    var monthlyProduct: StoreKit.Product? {
        products.first { $0.id == ProProductID.monthly.rawValue }
    }

    var seasonalProduct: StoreKit.Product? {
        products.first { $0.id == ProProductID.seasonal.rawValue }
    }

    var annualProduct: StoreKit.Product? {
        products.first { $0.id == ProProductID.annual.rawValue }
    }

    func product(for id: ProProductID) -> StoreKit.Product? {
        products.first { $0.id == id.rawValue }
    }

    /// Returns the free-trial duration in days ONLY when the product has a free-trial intro offer
    /// AND the current App Store account is eligible for it (Guideline 3.1.2).
    func eligibleFreeTrialDays(for id: ProProductID) -> Int? {
        guard isEligibleForIntroOffer,
              let product = product(for: id),
              let offer = product.subscription?.introductoryOffer,
              offer.paymentMode == .freeTrial else {
            return nil
        }
        let unitDays: Int
        switch offer.period.unit {
        case .day: unitDays = 1
        case .week: unitDays = 7
        case .month: unitDays = 30
        case .year: unitDays = 365
        @unknown default: unitDays = 1
        }
        return offer.period.value * offer.periodCount * unitDays
    }

    func annualSavingsPercent() -> Int? {
        guard let monthly = monthlyProduct, let annual = annualProduct, monthly.price > 0 else {
            return nil
        }
        let yearlyMonthlyCost = monthly.price * 12
        guard yearlyMonthlyCost > annual.price else { return nil }
        let ratio = NSDecimalNumber(decimal: (yearlyMonthlyCost - annual.price) / yearlyMonthlyCost).doubleValue
        let pct = Int((ratio * 100).rounded())
        return pct > 0 ? pct : nil
    }

    func canCreateProduct(currentPermanentCount: Int) -> Bool {
        isPro || currentPermanentCount < FreeTierLimits.maxProducts
    }

    func canCreateMarket(currentMarketCount: Int) -> Bool {
        isPro || currentMarketCount < FreeTierLimits.maxMarkets
    }

    func loadProducts() async {
        isLoading = true
        defer { isLoading = false }
        do {
            let ids = ProProductID.allCases.map(\.rawValue)
            let fetched = try await StoreKit.Product.products(for: ids)
            products = fetched.sorted { $0.price < $1.price }
            if products.isEmpty {
                errorMessage = String(localized: "pro.error.unavailable")
                isEligibleForIntroOffer = false
            } else {
                errorMessage = nil
                await refreshIntroOfferEligibility()
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func refreshIntroOfferEligibility() async {
        if let groupID = products.compactMap({ $0.subscription?.subscriptionGroupID }).first {
            isEligibleForIntroOffer = await StoreKit.Product.SubscriptionInfo.isEligibleForIntroOffer(for: groupID)
        } else if let sub = annualProduct?.subscription ?? monthlyProduct?.subscription {
            isEligibleForIntroOffer = await sub.isEligibleForIntroOffer
        } else {
            isEligibleForIntroOffer = false
        }
    }

    func purchase(_ product: StoreKit.Product) async -> Bool {
        isLoading = true
        errorMessage = nil
        infoMessage = nil
        defer { isLoading = false }
        do {
            let result = try await product.purchase()
            switch result {
            case .success(let verification):
                let transaction = try verify(verification)
                await transaction.finish()
                await refreshEntitlements()
                await refreshIntroOfferEligibility()
                return isPro
            case .userCancelled:
                return false
            case .pending:
                infoMessage = String(localized: "pro.status.pending")
                return false
            @unknown default:
                return false
            }
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    @discardableResult
    func restorePurchases() async -> Bool {
        isLoading = true
        errorMessage = nil
        infoMessage = nil
        defer { isLoading = false }
        do {
            try await AppStore.sync()
            await refreshEntitlements()
            await refreshIntroOfferEligibility()
            if !isPro {
                infoMessage = String(localized: "pro.status.nothingToRestore")
            }
            return isPro
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func refreshEntitlements() async {
        var active = false
        let expectedBundleID = Bundle.main.bundleIdentifier
        // Rely on StoreKit 2's Transaction.currentEntitlements for expiration semantics so
        // Apple Billing Grace Period subscriptions remain active as documented by Apple.
        for await result in Transaction.currentEntitlements {
            if case .verified(let transaction) = result,
               transaction.revocationDate == nil,
               !transaction.isUpgraded,
               (expectedBundleID == nil || transaction.appBundleID == expectedBundleID),
               ProProductID(rawValue: transaction.productID) != nil {
                active = true
            }
        }
        hasActiveStoreEntitlement = active
        updateEffectiveStatus()
    }

    private func listenForTransactions() -> Task<Void, Never> {
        Task.detached { [weak self] in
            for await result in Transaction.updates {
                guard let self else { return }
                if case .verified(let transaction) = result {
                    await transaction.finish()
                    await self.refreshEntitlements()
                }
            }
        }
    }

    private nonisolated func verify<T>(_ result: VerificationResult<T>) throws -> T {
        switch result {
        case .unverified:
            throw StoreError.failedVerification
        case .verified(let safe):
            return safe
        }
    }

    private func updateEffectiveStatus() {
        #if DEBUG
        isPro = hasActiveStoreEntitlement || debugProOverride
        #else
        isPro = hasActiveStoreEntitlement
        #endif
    }

    enum StoreError: LocalizedError {
        case failedVerification
        var errorDescription: String? {
            String(localized: "pro.error.verification")
        }
    }
}
