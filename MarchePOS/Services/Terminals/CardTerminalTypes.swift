import Foundation
import UIKit

enum TerminalProviderKind: String, CaseIterable, Identifiable {
    case manual
    case sumup
    case zettle
    case stripeTapToPay
    case square

    var id: String { rawValue }

    var localizedTitle: String {
        switch self {
        case .manual: return String(localized: "terminal.provider.manual")
        case .sumup: return "SumUp"
        case .zettle: return "Zettle by PayPal"
        case .stripeTapToPay: return "Stripe Terminal (Tap to Pay)"
        case .square: return "Square"
        }
    }

    var localizedSubtitle: String {
        switch self {
        case .manual: return String(localized: "terminal.provider.manualSub")
        case .sumup: return String(localized: "terminal.provider.sumupSub")
        case .zettle: return String(localized: "terminal.provider.zettleSub")
        case .stripeTapToPay: return String(localized: "terminal.provider.stripeSub")
        case .square: return String(localized: "terminal.provider.squareSub")
        }
    }

    var systemImage: String {
        switch self {
        case .manual: return "creditcard"
        case .sumup: return "wave.3.right.circle.fill"
        case .zettle: return "p.circle.fill"
        case .stripeTapToPay: return "iphone.radiowaves.left.and.right"
        case .square: return "square.dashed.inset.filled"
        }
    }

    var requiresBackend: Bool {
        switch self {
        case .manual, .sumup, .zettle: return false
        case .stripeTapToPay, .square: return true
        }
    }

    var supportsTapToPay: Bool {
        switch self {
        case .stripeTapToPay, .square, .sumup: return true
        case .manual, .zettle: return false
        }
    }

    var supportsBluetoothReader: Bool {
        switch self {
        case .sumup, .zettle, .stripeTapToPay, .square: return true
        case .manual: return false
        }
    }
}

enum CardPaymentStatus: Equatable {
    case succeeded(transactionCode: String)
    case cancelled
    case failed(message: String)
}

protocol CardTerminalAdapter {
    var kind: TerminalProviderKind { get }
    var isSDKLinked: Bool { get }
    var isConfigured: Bool { get }
    var isConnected: Bool { get }

    @MainActor func connect() async -> Result<Void, Error>
    @MainActor func disconnect() async
    @MainActor func openReaderSettings() async
    @MainActor func prepareForCheckout() async
    @MainActor func checkout(amount: Double, currencyCode: String, title: String) async -> CardPaymentStatus
}

struct TerminalError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

enum TopViewControllerFinder {
    @MainActor
    static func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let keyWindow = scenes.flatMap(\.windows).first { $0.isKeyWindow } ?? scenes.first?.windows.first
        var top = keyWindow?.rootViewController
        while let presented = top?.presentedViewController {
            top = presented
        }
        return top
    }
}
