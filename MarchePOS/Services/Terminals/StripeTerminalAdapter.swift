import AuthenticationServices
import Foundation
import Security
import UIKit
#if canImport(StripeTerminal)
@preconcurrency import StripeTerminal
#endif

/// Keychain-backed merchant session issued by the Kiosko Stripe Connect Cloudflare Worker.
struct StripeConnectSession: Codable, Equatable {
    let token: String
    let accountID: String
    let locationID: String
}

enum StripeConnectSessionStore {
    private static let service = "com.wilfriedvallet.kiosko.stripe-connect"
    private static let account = "merchant-session"

    static func load() -> StripeConnectSession? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else { return nil }
        return try? JSONDecoder().decode(StripeConnectSession.self, from: data)
    }

    static func save(_ session: StripeConnectSession) {
        guard let data = try? JSONEncoder().encode(session) else { return }
        delete()
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        SecItemAdd(query as CFDictionary, nil)
    }

    static func delete() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }
}

/// Native adapter for Stripe Terminal (`https://github.com/stripe/stripe-terminal-ios`)
/// supporting **Tap to Pay on iPhone** (zero hardware!) via multi-merchant Stripe Connect OAuth
/// and Bluetooth readers.
final class StripeTerminalAdapter: NSObject, CardTerminalAdapter {
    let kind: TerminalProviderKind = .stripeTapToPay
    private let backendURLProvider: () -> String
    private let locationIDProvider: () -> String
    private let useSimulatedReaderProvider: () -> Bool
    private var authSession: ASWebAuthenticationSession?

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

    /// Configured when a valid HTTPS backend URL is provided (multi-merchant Stripe Connect
    /// provisions each artisan's own Terminal Location ID dynamically during OAuth).
    var isConfigured: Bool {
        guard let url = normalizedBackendURL else { return false }
        return url.scheme == "https" || url.scheme == "http"
    }

    var isConnected: Bool {
        #if canImport(StripeTerminal)
        return Terminal.isInitialized() && Terminal.shared.connectedReader != nil
        #else
        return false
        #endif
    }

    var connectedAccountID: String? {
        StripeConnectSessionStore.load()?.accountID
    }

    private var normalizedBackendURL: URL? {
        let raw = backendURLProvider()
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard !raw.isEmpty, let url = URL(string: raw), url.host != nil else { return nil }
        return url
    }

    /// Sanitizes any merchant/market title into a Stripe-compliant ASCII statement descriptor suffix
    /// (max 22 ASCII printable chars, excluding `< > \ ' " *`).
    static func sanitizedStatementDescriptorSuffix(_ raw: String) -> String {
        let folded = raw.folding(options: .diacriticInsensitive, locale: Locale(identifier: "en_US_POSIX"))
        let forbidden: Set<Character> = ["<", ">", "\\", "'", "\"", "*"]
        let filteredScalars = folded.unicodeScalars.filter { scalar in
            scalar.value >= 32 && scalar.value <= 126 && !forbidden.contains(Character(scalar))
        }
        let cleaned = String(String.UnicodeScalarView(filteredScalars))
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        let trimmed = String(cleaned.prefix(22)).trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? "KIOSKO" : trimmed
    }

    @MainActor
    func connect() async -> Result<Void, Error> {
        #if canImport(StripeTerminal)
        guard let backendURL = normalizedBackendURL else {
            return .failure(TerminalError(message: String(localized: "terminal.error.missingStripeConfig")))
        }

        // 1. Resolve merchant session (either saved Stripe Connect session, debug single-tenant
        //    location override, or interactive 1-tap Stripe Connect OAuth in ASWebAuthenticationSession).
        let fallbackLocation = locationIDProvider().trimmingCharacters(in: .whitespacesAndNewlines)
        var activeLocationID: String

        if let existing = StripeConnectSessionStore.load() {
            activeLocationID = existing.locationID
        } else if !fallbackLocation.isEmpty {
            activeLocationID = fallbackLocation
        } else {
            do {
                let session = try await authenticateMerchantWithStripeConnect(backendURL: backendURL)
                StripeConnectSessionStore.save(session)
                activeLocationID = session.locationID
            } catch {
                return .failure(error)
            }
        }

        guard !activeLocationID.isEmpty else {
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
                locationId: activeLocationID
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

        // Revoke Stripe Connect session on backend (best effort) and clear local Keychain
        if let session = StripeConnectSessionStore.load(),
           let backendURL = normalizedBackendURL,
           let url = URL(string: "\(backendURL.absoluteString)/disconnect") {
            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.setValue("Bearer \(session.token)", forHTTPHeaderField: "Authorization")
            _ = try? await URLSession.shared.data(for: request)
        }
        StripeConnectSessionStore.delete()
    }

    @MainActor
    func openReaderSettings() async {
        _ = await connect()
    }

    @MainActor
    func prepareForCheckout() async {
        if isConfigured && !isConnected && (StripeConnectSessionStore.load() != nil || !locationIDProvider().isEmpty) {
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
            let safeSuffix = Self.sanitizedStatementDescriptorSuffix(title)
            let params = try PaymentIntentParametersBuilder(
                amount: amountInCents,
                currency: currencyCode.lowercased()
            )
            .setStatementDescriptorSuffix(safeSuffix)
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

    // MARK: - Stripe Connect OAuth

    @MainActor
    private func authenticateMerchantWithStripeConnect(backendURL: URL) async throws -> StripeConnectSession {
        var components = URLComponents(url: backendURL.appendingPathComponent("connect/start"), resolvingAgainstBaseURL: false)
        let country = Locale.current.region?.identifier ?? "FR"
        let shopName = UserDefaults.standard.string(forKey: "marchepos.shopName") ?? "Kiosko Stand"
        components?.queryItems = [
            URLQueryItem(name: "display_name", value: shopName.isEmpty ? "Kiosko Stand" : shopName),
            URLQueryItem(name: "country", value: country)
        ]
        guard let startURL = components?.url else {
            throw TerminalError(message: String(localized: "terminal.error.missingStripeConfig"))
        }

        return try await withCheckedThrowingContinuation { continuation in
            let session = ASWebAuthenticationSession(url: startURL, callbackURLScheme: "kiosko") { [weak self] callbackURL, error in
                Task { @MainActor in
                    self?.authSession = nil
                    if let error {
                        let nsError = error as NSError
                        if nsError.domain == ASWebAuthenticationSessionErrorDomain &&
                            nsError.code == ASWebAuthenticationSessionError.canceledLogin.rawValue {
                            continuation.resume(throwing: TerminalError(message: String(localized: "terminal.error.cancelled")))
                        } else {
                            continuation.resume(throwing: error)
                        }
                        return
                    }
                    guard let callbackURL,
                          let comps = URLComponents(url: callbackURL, resolvingAgainstBaseURL: false) else {
                        continuation.resume(throwing: TerminalError(message: String(localized: "terminal.error.missingStripeConfig")))
                        return
                    }
                    let items = Dictionary(uniqueKeysWithValues: (comps.queryItems ?? []).map { ($0.name, $0.value ?? "") })
                    if let errText = items["error"], !errText.isEmpty {
                        continuation.resume(throwing: TerminalError(message: errText))
                        return
                    }
                    guard let token = items["token"], !token.isEmpty,
                          let account = items["account"], !account.isEmpty,
                          let location = items["location"], !location.isEmpty else {
                        continuation.resume(throwing: TerminalError(message: "Incomplete Stripe Connect callback"))
                        return
                    }
                    continuation.resume(returning: StripeConnectSession(token: token, accountID: account, locationID: location))
                }
            }
            session.presentationContextProvider = self
            session.prefersEphemeralWebBrowserSession = false
            self.authSession = session
            if !session.start() {
                self.authSession = nil
                continuation.resume(throwing: TerminalError(message: String(localized: "terminal.error.noPresenter")))
            }
        }
    }

    #if canImport(StripeTerminal)
    @MainActor private var discoveryContinuation: CheckedContinuation<Reader, Error>?
    @MainActor private var discoveryCancelable: Cancelable?

    @MainActor
    private func discoverFirstReader(config: DiscoveryConfiguration) async throws -> Reader {
        try await withCheckedThrowingContinuation { continuation in
            self.discoveryContinuation = continuation
            self.discoveryCancelable = Terminal.shared.discoverReaders(config, delegate: self) { [weak self] error in
                Task { @MainActor in
                    guard let self, let pending = self.discoveryContinuation else { return }
                    self.discoveryContinuation = nil
                    self.discoveryCancelable = nil
                    pending.resume(
                        throwing: error ?? TerminalError(message: String(localized: "terminal.notConnectedHint"))
                    )
                }
            }
        }
    }
    #endif
}

extension StripeTerminalAdapter: ASWebAuthenticationPresentationContextProviding {
    @MainActor
    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.flatMap(\.windows).first { $0.isKeyWindow }
            ?? scenes.first?.windows.first
            ?? ASPresentationAnchor()
    }
}

#if canImport(StripeTerminal)
extension StripeTerminalAdapter: ConnectionTokenProvider {
    func fetchConnectionToken(_ completion: @escaping ConnectionTokenCompletionBlock) {
        guard let backendURL = normalizedBackendURL,
              let url = URL(string: "\(backendURL.absoluteString)/connection_token") else {
            completion(nil, TerminalError(message: String(localized: "terminal.error.missingStripeConfig")))
            return
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 15
        if let session = StripeConnectSessionStore.load() {
            request.setValue("Bearer \(session.token)", forHTTPHeaderField: "Authorization")
        }

        URLSession.shared.dataTask(with: request) { data, response, error in
            if let error {
                completion(nil, error)
                return
            }
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                if http.statusCode == 401 {
                    StripeConnectSessionStore.delete()
                }
                let serverMsg: String
                if let data,
                   let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let errStr = json["error"] as? String {
                    serverMsg = errStr
                } else {
                    serverMsg = "Stripe backend returned HTTP \(http.statusCode)"
                }
                completion(nil, TerminalError(message: serverMsg))
                return
            }
            guard let data,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let secret = json["secret"] as? String,
                  !secret.isEmpty else {
                completion(nil, TerminalError(message: "Invalid connection_token response from backend"))
                return
            }
            completion(secret, nil)
        }.resume()
    }
}

extension StripeTerminalAdapter: DiscoveryDelegate, TapToPayReaderDelegate {
    func terminal(_ terminal: Terminal, didUpdateDiscoveredReaders readers: [Reader]) {
        guard let first = readers.first else { return }
        Task { @MainActor in
            guard let pending = self.discoveryContinuation else { return }
            self.discoveryContinuation = nil
            let cancelable = self.discoveryCancelable
            self.discoveryCancelable = nil
            pending.resume(returning: first)
            try? await cancelable?.cancel()
        }
    }

    func reader(_ reader: Reader, didStartInstallingUpdate update: ReaderSoftwareUpdate, cancelable: Cancelable?) {}
    func reader(_ reader: Reader, didReportReaderSoftwareUpdateProgress progress: Float) {}
    func reader(_ reader: Reader, didFinishInstallingUpdate update: ReaderSoftwareUpdate?, error: Error?) {}
    func reader(_ reader: Reader, didRequestReaderInput inputOptions: ReaderInputOptions) {}
    func reader(_ reader: Reader, didRequestReaderDisplayMessage displayMessage: ReaderDisplayMessage) {}
}
#endif
