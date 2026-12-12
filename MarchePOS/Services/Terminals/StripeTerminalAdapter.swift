import Foundation
#if canImport(StripeTerminal)
@preconcurrency import StripeTerminal
#endif

/// Native adapter for Stripe Terminal (`https://github.com/stripe/stripe-terminal-ios-spm`)
/// supporting **Tap to Pay on iPhone** (zero hardware!) and Bluetooth readers (M2 / WisePad 3).
/// Uses your lightweight backend URL (see `backend/stripe-terminal/worker.js`) for connection tokens.
final class StripeTerminalAdapter: NSObject, CardTerminalAdapter {
    let kind: TerminalProviderKind = .stripeTapToPay
    private let backendURLProvider: () -> String
    private let locationIDProvider: () -> String
    private let useSimulatedReaderProvider: () -> Bool

    init(
        backendURLProvider: @escaping () -> String,
        locationIDProvider: @escaping () -> String,
        useSimulatedReaderProvider: @escaping () -> Bool
    ) {
        self.backendURLProvider = backendURLProvider
        self.locationIDProvider = locationIDProvider
        self.useSimulatedReaderProvider = useSimulatedReaderProvider
    }

    var isSDKLinked: Bool {
        #if canImport(StripeTerminal)
        return true
        #else
        return false
        #endif
    }

    var isConfigured: Bool {
        URL(string: backendURLProvider().trimmingCharacters(in: .whitespacesAndNewlines)) != nil &&
        !locationIDProvider().trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var isConnected: Bool {
        #if canImport(StripeTerminal)
        return Terminal.isInitialized() && Terminal.shared.connectedReader != nil
        #else
        return false
        #endif
    }

    @MainActor
    func connect() async -> Result<Void, Error> {
        #if canImport(StripeTerminal)
        guard isConfigured else {
            return .failure(TerminalError(message: String(localized: "terminal.error.missingStripeConfig")))
        }
        if !Terminal.isInitialized() {
            Terminal.initWithTokenProvider(self)
        }
        if Terminal.shared.connectedReader != nil {
            return .success(())
        }
        do {
            let config = try TapToPayDiscoveryConfigurationBuilder()
                .setSimulated(useSimulatedReaderProvider())
                .build()
            let reader = try await discoverFirstReader(config: config)
            let connConfig = try TapToPayConnectionConfigurationBuilder(
                delegate: self,
                locationId: locationIDProvider().trimmingCharacters(in: .whitespacesAndNewlines)
            ).build()
            _ = try await Terminal.shared.connectReader(reader, connectionConfig: connConfig)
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
        #if canImport(StripeTerminal)
        if Terminal.isInitialized(), Terminal.shared.connectedReader != nil {
            try? await Terminal.shared.disconnectReader()
        }
        #endif
    }

    @MainActor
    func openReaderSettings() async {
        _ = await connect()
    }

    @MainActor
    func prepareForCheckout() async {
        if isConfigured && !isConnected {
            _ = await connect()
        }
    }

    @MainActor
    func checkout(amount: Double, currencyCode: String, title: String) async -> CardPaymentStatus {
        guard amount > 0 else {
            return .failed(message: String(localized: "terminal.error.invalidAmount"))
        }
        #if canImport(StripeTerminal)
        if !isConnected {
            if case .failure(let err) = await connect() {
                return .failed(message: err.localizedDescription)
            }
        }
        do {
            let amountInCents = UInt((amount * 100).rounded())
            let params = try PaymentIntentParametersBuilder(
                amount: amountInCents,
                currency: currencyCode.lowercased()
            )
            .setStatementDescriptorSuffix(String(title.prefix(22)))
            .build()

            let intent = try await Terminal.shared.createPaymentIntent(params)
            let collected = try await Terminal.shared.collectPaymentMethod(intent)
            let confirmed = try await Terminal.shared.confirmPaymentIntent(collected)
            return .succeeded(transactionCode: confirmed.stripeId ?? "STRIPE-OK")
        } catch let error as NSError {
            if error.code == ErrorCode.canceled.rawValue {
                return .cancelled
            }
            return .failed(message: error.localizedDescription)
        }
        #else
        return .failed(message: String(localized: "terminal.error.sdkNotLinked"))
        #endif
    }

    #if canImport(StripeTerminal)
    private var discoveryContinuation: CheckedContinuation<Reader, Error>?
    private var discoveryCancelable: Cancelable?

    @MainActor
    private func discoverFirstReader(config: DiscoveryConfiguration) async throws -> Reader {
        try await withCheckedThrowingContinuation { continuation in
            self.discoveryContinuation = continuation
            self.discoveryCancelable = Terminal.shared.discoverReaders(config, delegate: self) { [weak self] error in
                // Discovery ended. If no reader was reported, fail rather than leave the
                // caller (and the checkout spinner) waiting forever.
                guard let pending = self?.discoveryContinuation else { return }
                self?.discoveryContinuation = nil
                pending.resume(
                    throwing: error ?? TerminalError(message: String(localized: "terminal.notConnectedHint"))
                )
            }
        }
    }
    #endif
}

#if canImport(StripeTerminal)
extension StripeTerminalAdapter: ConnectionTokenProvider {
    func fetchConnectionToken(_ completion: @escaping ConnectionTokenCompletionBlock) {
        let base = backendURLProvider().trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let url = URL(string: "\(base)/connection_token") else {
            completion(nil, TerminalError(message: String(localized: "terminal.error.missingStripeConfig")))
            return
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        URLSession.shared.dataTask(with: request) { data, _, error in
            if let error {
                completion(nil, error)
                return
            }
            guard let data,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let secret = json["secret"] as? String else {
                completion(nil, TerminalError(message: "Invalid connection_token response from backend"))
                return
            }
            completion(secret, nil)
        }.resume()
    }
}

extension StripeTerminalAdapter: DiscoveryDelegate, TapToPayReaderDelegate {
    func terminal(_ terminal: Terminal, didUpdateDiscoveredReaders readers: [Reader]) {
        guard let first = readers.first, let pending = discoveryContinuation else { return }
        discoveryContinuation = nil
        discoveryCancelable?.cancel { _ in }
        pending.resume(returning: first)
    }

    func reader(_ reader: Reader, didStartInstallingUpdate update: ReaderSoftwareUpdate, cancelable: Cancelable?) {}
    func reader(_ reader: Reader, didReportReaderSoftwareUpdateProgress progress: Float) {}
    func reader(_ reader: Reader, didFinishInstallingUpdate update: ReaderSoftwareUpdate?, error: Error?) {}
    func reader(_ reader: Reader, didRequestReaderInput inputOptions: ReaderInputOptions) {}
    func reader(_ reader: Reader, didRequestReaderDisplayMessage displayMessage: ReaderDisplayMessage) {}
}
#endif
