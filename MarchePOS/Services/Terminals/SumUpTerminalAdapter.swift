import Foundation
#if canImport(SumUpSDK)
@preconcurrency import SumUpSDK
#endif

final class SumUpTerminalAdapter: CardTerminalAdapter {
    let kind: TerminalProviderKind = .sumup
    private let affiliateKeyProvider: () -> String
    private var initializedKey: String = ""

    init(affiliateKeyProvider: @escaping () -> String) {
        self.affiliateKeyProvider = affiliateKeyProvider
    }

    var isSDKLinked: Bool {
        #if canImport(SumUpSDK)
        return true
        #else
        return false
        #endif
    }

    var isConfigured: Bool {
        !affiliateKeyProvider().trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var isConnected: Bool {
        #if canImport(SumUpSDK)
        return SumUpSDK.isLoggedIn
        #else
        return false
        #endif
    }

    @MainActor
    private func ensureSetup() -> Bool {
        let key = affiliateKeyProvider().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return false }
        #if canImport(SumUpSDK)
        if initializedKey != key {
            let ok = SumUpSDK.setup(affiliateKey: key)
            if ok { initializedKey = key }
            return ok
        }
        return true
        #else
        return false
        #endif
    }

    @MainActor
    func connect() async -> Result<Void, Error> {
        #if canImport(SumUpSDK)
        guard ensureSetup() else {
            return .failure(TerminalError(message: String(localized: "terminal.error.missingKey")))
        }
        if SumUpSDK.isLoggedIn {
            SumUpSDK.prepareForCheckout()
            return .success(())
        }
        guard let presenter = TopViewControllerFinder.topViewController() else {
            return .failure(TerminalError(message: String(localized: "terminal.error.noPresenter")))
        }
        return await withCheckedContinuation { continuation in
            SumUpSDK.presentLogin(from: presenter, animated: true) { success, error in
                if let error {
                    continuation.resume(returning: .failure(error))
                } else if success {
                    SumUpSDK.prepareForCheckout()
                    continuation.resume(returning: .success(()))
                } else {
                    continuation.resume(returning: .failure(TerminalError(message: String(localized: "terminal.error.cancelled"))))
                }
            }
        }
        #else
        return .failure(TerminalError(message: String(localized: "terminal.error.sdkNotLinked")))
        #endif
    }

    @MainActor
    func disconnect() async {
        #if canImport(SumUpSDK)
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            SumUpSDK.logout { _, _ in
                continuation.resume()
            }
        }
        #endif
    }

    @MainActor
    func openReaderSettings() async {
        #if canImport(SumUpSDK)
        guard ensureSetup(), SumUpSDK.isLoggedIn,
              let presenter = TopViewControllerFinder.topViewController() else { return }
        _ = try? await SumUpSDK.presentCardReaderSettings(from: presenter, animated: true)
        #endif
    }

    @MainActor
    func prepareForCheckout() async {
        #if canImport(SumUpSDK)
        if ensureSetup(), SumUpSDK.isLoggedIn {
            SumUpSDK.prepareForCheckout()
        }
        #endif
    }

    @MainActor
    func checkout(amount: Double, currencyCode: String, title: String) async -> CardPaymentStatus {
        guard amount > 0 else {
            return .failed(message: String(localized: "terminal.error.invalidAmount"))
        }
        #if canImport(SumUpSDK)
        guard ensureSetup() else {
            return .failed(message: String(localized: "terminal.error.missingKey"))
        }
        guard SumUpSDK.isLoggedIn else {
            return .failed(message: String(localized: "terminal.error.notLoggedIn"))
        }
        guard let presenter = TopViewControllerFinder.topViewController() else {
            return .failed(message: String(localized: "terminal.error.noPresenter"))
        }

        let posix = Locale(identifier: "en_US_POSIX")
        let decimalAmount = NSDecimalNumber(string: String(format: "%.2f", locale: posix, amount), locale: posix)
        let effectiveCurrency = SumUpSDK.currentMerchant?.currencyCode ?? currencyCode
        let foreignID = "kiosko-\(UUID().uuidString)"
        let request = CheckoutRequest(total: decimalAmount, title: title, currencyCode: effectiveCurrency)
        request.foreignTransactionID = foreignID
        request.skipScreenOptions = [.success]

        return await withCheckedContinuation { continuation in
            SumUpSDK.checkout(with: request, from: presenter) { result, error in
                if let error {
                    let nsError = error as NSError
                    if nsError.code == SumUpSDKError.accountNotLoggedIn.rawValue {
                        continuation.resume(returning: .failed(message: String(localized: "terminal.error.notLoggedIn")))
                    } else {
                        continuation.resume(returning: .failed(message: error.localizedDescription))
                    }
                    return
                }
                guard let result else {
                    continuation.resume(returning: .cancelled)
                    return
                }
                if result.success {
                    let code = result.transactionCode ?? foreignID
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
