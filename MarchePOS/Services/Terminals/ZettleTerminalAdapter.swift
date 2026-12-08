import Foundation
#if canImport(iZettleSDK)
import iZettleSDK
#endif

/// Native adapter for Zettle by PayPal (`https://github.com/iZettle/sdk-ios`).
/// Activates automatically as soon as `iZettleSDK` is added via Swift Package Manager
/// and a Zettle Client ID + Callback URL are configured in Settings.
final class ZettleTerminalAdapter: CardTerminalAdapter {
    let kind: TerminalProviderKind = .zettle
    private let clientIDProvider: () -> String
    private let callbackURLProvider: () -> String
    private var isStarted = false

    init(clientIDProvider: @escaping () -> String, callbackURLProvider: @escaping () -> String) {
        self.clientIDProvider = clientIDProvider
        self.callbackURLProvider = callbackURLProvider
    }

    var isSDKLinked: Bool {
        #if canImport(iZettleSDK)
        return true
        #else
        return false
        #endif
    }

    var isConfigured: Bool {
        !clientIDProvider().trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        URL(string: callbackURLProvider().trimmingCharacters(in: .whitespacesAndNewlines)) != nil
    }

    var isConnected: Bool {
        isSDKLinked && isStarted
    }

    @MainActor
    func connect() async -> Result<Void, Error> {
        #if canImport(iZettleSDK)
        let clientID = clientIDProvider().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clientID.isEmpty,
              let callback = URL(string: callbackURLProvider().trimmingCharacters(in: .whitespacesAndNewlines)) else {
            return .failure(TerminalError(message: String(localized: "terminal.error.missingZettleConfig")))
        }
        do {
            let authProvider = try iZettleSDKAuthorization(clientID: clientID, callbackURL: callback)
            iZettleSDK.shared().start(with: authProvider)
            isStarted = true
            return .success(())
        } catch {
            return .failure(error)
        }
        #else
        return .failure(TerminalError(message: String(localized: "terminal.error.sdkNotLinked")))
        #endif
    }

    @MainActor
    func disconnect() async {
        #if canImport(iZettleSDK)
        iZettleSDK.shared().logout()
        #endif
        isStarted = false
    }

    @MainActor
    func openReaderSettings() async {
        #if canImport(iZettleSDK)
        guard isStarted, let presenter = TopViewControllerFinder.topViewController() else { return }
        iZettleSDK.shared().presentSettings(from: presenter)
        #endif
    }

    @MainActor
    func prepareForCheckout() async {}

    @MainActor
    func checkout(amount: Double, currencyCode: String, title: String) async -> CardPaymentStatus {
        guard amount > 0 else {
            return .failed(message: String(localized: "terminal.error.invalidAmount"))
        }
        #if canImport(iZettleSDK)
        if !isStarted {
            if case .failure(let err) = await connect() {
                return .failed(message: err.localizedDescription)
            }
        }
        guard let presenter = TopViewControllerFinder.topViewController() else {
            return .failed(message: String(localized: "terminal.error.noPresenter"))
        }
        let decimalAmount = NSDecimalNumber(string: String(format: "%.2f", amount))
        let reference = "kiosko-\(UUID().uuidString)"
        let tipping = IZSDKTippingConfiguration(zettleReaderTippingStyle: .none, paypalReaderTippingStyle: .none)

        return await withCheckedContinuation { continuation in
            iZettleSDK.shared().charge(
                decimalAmount,
                tippingConfiguration: tipping,
                reference: reference,
                payPalPartnerPayeePricingTierId: nil,
                presentFrom: presenter
            ) { paymentInfo, error in
                if let error {
                    let nsError = error as NSError
                    if nsError.code == -1 {
                        continuation.resume(returning: .cancelled)
                    } else {
                        continuation.resume(returning: .failed(message: error.localizedDescription))
                    }
                    return
                }
                if let paymentInfo {
                    let code = paymentInfo.referenceNumber ?? reference
                    continuation.resume(returning: .succeeded(transactionCode: code))
                } else {
                    continuation.resume(returning: .cancelled)
                }
            }
        }
        #else
        return .failed(message: String(localized: "terminal.error.sdkNotLinked"))
        #endif
    }
}
