import Foundation
import Observation

final class ManualTerminalAdapter: CardTerminalAdapter {
    let kind: TerminalProviderKind = .manual
    var isSDKLinked: Bool { true }
    var isConfigured: Bool { true }
    var isConnected: Bool { true }

    @MainActor func connect() async -> Result<Void, Error> { .success(()) }
    @MainActor func disconnect() async {}
    @MainActor func openReaderSettings() async {}
    @MainActor func prepareForCheckout() async {}

    @MainActor
    func checkout(amount: Double, currencyCode: String, title: String) async -> CardPaymentStatus {
        guard amount > 0 else {
            return .failed(message: String(localized: "terminal.error.invalidAmount"))
        }
        return .succeeded(transactionCode: "MANUAL-\(Int(Date().timeIntervalSince1970))")
    }
}

/// Central multi-terminal orchestrator for Kiosko.
/// Reads developer keys from `TerminalBuildConfig` (build-time config) so merchants only
/// tap "Connect my account" and never see technical API keys or backend URLs.
@Observable
final class CardTerminalManager {
    private let defaults = UserDefaults.standard

    var selectedProvider: TerminalProviderKind {
        didSet { defaults.set(selectedProvider.rawValue, forKey: Keys.selectedProvider) }
    }

    // Debug-only overrides so you can test keys live on your iPhone without rebuilding.
    var debugSumUpAffiliateKey: String {
        didSet { defaults.set(debugSumUpAffiliateKey, forKey: Keys.sumUpKey) }
    }

    var debugStripeBackendURL: String {
        didSet { defaults.set(debugStripeBackendURL, forKey: Keys.stripeBackendURL) }
    }

    var debugStripeLocationID: String {
        didSet { defaults.set(debugStripeLocationID, forKey: Keys.stripeLocationID) }
    }

    var debugStripeSimulatedReader: Bool {
        didSet { defaults.set(debugStripeSimulatedReader, forKey: Keys.stripeSimulated) }
    }

    var isCheckoutInProgress: Bool = false
    var lastStatusMessage: String? = nil

    private var adapters: [TerminalProviderKind: CardTerminalAdapter] = [:]

    var effectiveSumUpAffiliateKey: String {
        #if DEBUG
        let override = debugSumUpAffiliateKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if !override.isEmpty { return override }
        #endif
        return TerminalBuildConfig.sumUpAffiliateKey
    }

    var effectiveStripeBackendURL: String {
        #if DEBUG
        let override = debugStripeBackendURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if !override.isEmpty { return override }
        #endif
        return TerminalBuildConfig.stripeBackendURL
    }

    var effectiveStripeLocationID: String {
        #if DEBUG
        let override = debugStripeLocationID.trimmingCharacters(in: .whitespacesAndNewlines)
        if !override.isEmpty { return override }
        #endif
        return TerminalBuildConfig.stripeDefaultLocationID
    }

    init() {
        let savedKind = defaults.string(forKey: Keys.selectedProvider) ?? TerminalProviderKind.manual.rawValue
        let initialKind = TerminalProviderKind(rawValue: savedKind) ?? .manual
        self.selectedProvider = initialKind

        self.debugSumUpAffiliateKey = defaults.string(forKey: Keys.sumUpKey) ?? ""
        self.debugStripeBackendURL = defaults.string(forKey: Keys.stripeBackendURL) ?? ""
        self.debugStripeLocationID = defaults.string(forKey: Keys.stripeLocationID) ?? ""
        self.debugStripeSimulatedReader = defaults.bool(forKey: Keys.stripeSimulated)

        let manual = ManualTerminalAdapter()
        let sumup = SumUpTerminalAdapter(affiliateKeyProvider: { [weak self] in self?.effectiveSumUpAffiliateKey ?? "" })
        let zettle = ZettleTerminalAdapter(
            clientIDProvider: { TerminalBuildConfig.zettleClientID },
            callbackURLProvider: { TerminalBuildConfig.zettleCallbackURL }
        )
        let stripe = StripeTerminalAdapter(
            backendURLProvider: { [weak self] in self?.effectiveStripeBackendURL ?? "" },
            locationIDProvider: { [weak self] in self?.effectiveStripeLocationID ?? "" },
            useSimulatedReaderProvider: { [weak self] in
                #if DEBUG
                return self?.debugStripeSimulatedReader ?? false
                #else
                return false
                #endif
            }
        )
        let square = SquareTerminalAdapter(
            accessTokenProvider: { "" },
            locationIDProvider: { "" }
        )

        adapters = [
            .manual: manual,
            .sumup: sumup,
            .zettle: zettle,
            .stripeTapToPay: stripe,
            .square: square
        ]

        // Always fall back cleanly if a saved provider is not ready in this build.
        if !isReadyForEndUsers(selectedProvider) {
            selectedProvider = .manual
        }
    }

    func adapter(for kind: TerminalProviderKind) -> CardTerminalAdapter {
        adapters[kind] ?? ManualTerminalAdapter()
    }

    /// True when the SDK is linked AND developer credentials are configured (so a merchant can connect in 1 tap).
    func isReadyForEndUsers(_ kind: TerminalProviderKind) -> Bool {
        if kind == .manual { return true }
        let a = adapter(for: kind)
        return a.isSDKLinked && a.isConfigured
    }

    var activeAdapter: CardTerminalAdapter {
        adapter(for: selectedProvider)
    }

    var isExternalTerminalActive: Bool {
        selectedProvider != .manual && isReadyForEndUsers(selectedProvider)
    }

    var isActiveConnected: Bool {
        activeAdapter.isConnected
    }

    @MainActor
    func connectActive() async -> Bool {
        lastStatusMessage = nil
        let result = await activeAdapter.connect()
        switch result {
        case .success:
            return true
        case .failure(let error):
            lastStatusMessage = error.localizedDescription
            return false
        }
    }

    @MainActor
    func disconnectActive() async {
        await activeAdapter.disconnect()
        lastStatusMessage = nil
    }

    @MainActor
    func openActiveReaderSettings() async {
        await activeAdapter.openReaderSettings()
    }

    @MainActor
    func prepareActiveForCheckout() async {
        await activeAdapter.prepareForCheckout()
    }

    @MainActor
    func checkout(amount: Double, currencyCode: String, title: String) async -> CardPaymentStatus {
        guard amount > 0 else {
            return .failed(message: String(localized: "terminal.error.invalidAmount"))
        }
        isCheckoutInProgress = true
        defer { isCheckoutInProgress = false }
        return await activeAdapter.checkout(amount: amount, currencyCode: currencyCode, title: title)
    }

    private enum Keys {
        static let selectedProvider = "kiosko.terminal.selectedProvider"
        static let sumUpKey = "kiosko.terminal.sumupKey"
        static let stripeBackendURL = "kiosko.terminal.stripeBackendURL"
        static let stripeLocationID = "kiosko.terminal.stripeLocationID"
        static let stripeSimulated = "kiosko.terminal.stripeSimulated"
    }
}
