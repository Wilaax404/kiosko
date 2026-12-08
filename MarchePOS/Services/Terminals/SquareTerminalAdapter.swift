import Foundation
#if canImport(SquareMobilePaymentsSDK)
import SquareMobilePaymentsSDK
#endif

/// Native adapter for Square Mobile Payments SDK (`https://github.com/square/mobile-payments-sdk-ios`).
/// Activates automatically once `SquareMobilePaymentsSDK` is linked via SPM
/// and merchant OAuth access token + location ID are configured.
final class SquareTerminalAdapter: CardTerminalAdapter {
    let kind: TerminalProviderKind = .square
    private let accessTokenProvider: () -> String
    private let locationIDProvider: () -> String

    init(accessTokenProvider: @escaping () -> String, locationIDProvider: @escaping () -> String) {
        self.accessTokenProvider = accessTokenProvider
        self.locationIDProvider = locationIDProvider
    }

    var isSDKLinked: Bool {
        #if canImport(SquareMobilePaymentsSDK)
        return true
        #else
        return false
        #endif
    }

    var isConfigured: Bool {
        !accessTokenProvider().trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !locationIDProvider().trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var isConnected: Bool {
        #if canImport(SquareMobilePaymentsSDK)
        return MobilePaymentsSDK.shared.authorizationManager.state == .authorized
        #else
        return false
        #endif
    }

    @MainActor
    func connect() async -> Result<Void, Error> {
        #if canImport(SquareMobilePaymentsSDK)
        let token = accessTokenProvider().trimmingCharacters(in: .whitespacesAndNewlines)
        let location = locationIDProvider().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty, !location.isEmpty else {
            return .failure(TerminalError(message: String(localized: "terminal.error.missingSquareConfig")))
        }
        return await withCheckedContinuation { continuation in
            MobilePaymentsSDK.shared.authorizationManager.authorize(withAccessToken: token, locationID: location) { error in
                if let error {
                    continuation.resume(returning: .failure(error))
                } else {
                    continuation.resume(returning: .success(()))
                }
            }
        }
        #else
        return .failure(TerminalError(message: String(localized: "terminal.error.sdkNotLinked")))
        #endif
    }

    @MainActor
    func disconnect() async {
        #if canImport(SquareMobilePaymentsSDK)
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            MobilePaymentsSDK.shared.authorizationManager.deauthorize {
                continuation.resume()
            }
        }
        #endif
    }

    @MainActor
    func openReaderSettings() async {
        #if canImport(SquareMobilePaymentsSDK)
        guard let presenter = TopViewControllerFinder.topViewController() else { return }
        MobilePaymentsSDK.shared.settingsManager.presentSettings(with: presenter) { _ in }
        #endif
    }

    @MainActor
    func prepareForCheckout() async {}

    @MainActor
    func checkout(amount: Double, currencyCode: String, title: String) async -> CardPaymentStatus {
        guard amount > 0 else {
            return .failed(message: String(localized: "terminal.error.invalidAmount"))
        }
        #if canImport(SquareMobilePaymentsSDK)
        if !isConnected {
            if case .failure(let err) = await connect() {
                return .failed(message: err.localizedDescription)
            }
        }
        guard let presenter = TopViewControllerFinder.topViewController() else {
            return .failed(message: String(localized: "terminal.error.noPresenter"))
        }
        let cents = UInt((amount * 100).rounded())
        let currency = Currency(isoCurrencyCode: currencyCode)
        let money = Money(amount: cents, currency: currency)
        let params = PaymentParameters(idempotencyKey: UUID().uuidString, amountMoney: money)
        params.note = title

        return await withCheckedContinuation { continuation in
            let delegate = SquarePaymentClosureDelegate { status in
                continuation.resume(returning: status)
            }
            _ = MobilePaymentsSDK.shared.paymentManager.startPayment(params, theme: Theme(), from: presenter, delegate: delegate)
        }
        #else
        return .failed(message: String(localized: "terminal.error.sdkNotLinked"))
        #endif
    }
}

#if canImport(SquareMobilePaymentsSDK)
private final class SquarePaymentClosureDelegate: NSObject, PaymentManagerDelegate {
    private let completion: (CardPaymentStatus) -> Void
    private var retainedSelf: SquarePaymentClosureDelegate?

    init(completion: @escaping (CardPaymentStatus) -> Void) {
        self.completion = completion
        super.init()
        self.retainedSelf = self
    }

    func paymentManager(_ paymentManager: PaymentManager, didFinish payment: Payment) {
        completion(.succeeded(transactionCode: payment.id))
        retainedSelf = nil
    }

    func paymentManager(_ paymentManager: PaymentManager, didFail payment: Payment, withError error: Error) {
        completion(.failed(message: error.localizedDescription))
        retainedSelf = nil
    }

    func paymentManager(_ paymentManager: PaymentManager, didCancel payment: Payment) {
        completion(.cancelled)
        retainedSelf = nil
    }
}
#endif
