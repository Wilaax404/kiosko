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

@Observable
final class SubscriptionManager {
    private(set) var products: [StoreKit.Product] = []
    private(set) var isPro: Bool = false
    private(set) var isLoading: Bool = false
    private(set) var errorMessage: String? = nil

    /// Debug override for testing Pro features in Xcode previews / simulator without purchasing.
    #if DEBUG
    var debugProOverride: Bool = false {
        didSet { updateEffectiveStatus() }
    }
    #endif

    private var hasActiveStoreEntitlement: Bool = false
    private var updatesTask: Task<Void, Never>? = nil

    init() {
        updatesTask = listenForTransactions()
        Task {
            await loadProducts()
            await refreshEntitlements()
        }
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

    func canCreateProduct(currentPermanentCount: Int) -> Bool {
        isPro || currentPermanentCount < FreeTierLimits.maxProducts
    }

    func canCreateMarket(currentMarketCount: Int) -> Bool {
        isPro || currentMarketCount < FreeTierLimits.maxMarkets
    }

    @MainActor
    func loadProducts() async {
        isLoading = true
        defer { isLoading = false }
        do {
            let ids = ProProductID.allCases.map(\.rawValue)
            let fetched = try await StoreKit.Product.products(for: ids)
            products = fetched.sorted { $0.price < $1.price }
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    @MainActor
    func purchase(_ product: StoreKit.Product) async -> Bool {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            let result = try await product.purchase()
            switch result {
            case .success(let verification):
                let transaction = try verify(verification)
                await transaction.finish()
                await refreshEntitlements()
                return true
            case .userCancelled:
                return false
            case .pending:
                return false
            @unknown default:
                return false
            }
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    @MainActor
    func restorePurchases() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            try await AppStore.sync()
            await refreshEntitlements()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    @MainActor
    func refreshEntitlements() async {
        var active = false
        for await result in Transaction.currentEntitlements {
            if case .verified(let transaction) = result,
               transaction.revocationDate == nil,
               ProProductID(rawValue: transaction.productID) != nil {
                active = true
            }
        }
        hasActiveStoreEntitlement = active
        updateEffectiveStatus()
    }

    private func updateEffectiveStatus() {
        #if DEBUG
        isPro = hasActiveStoreEntitlement || debugProOverride
        #else
        isPro = hasActiveStoreEntitlement
        #endif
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

    private func verify<T>(_ result: VerificationResult<T>) throws -> T {
        switch result {
        case .verified(let safe):
            return safe
        case .unverified(_, let error):
            throw error
        }
    }
}
