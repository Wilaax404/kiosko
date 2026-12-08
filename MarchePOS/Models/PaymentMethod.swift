import Foundation

enum PaymentMethod: String, CaseIterable, Codable, Identifiable {
    case cash
    case card
    case check
    case transfer
    case mixed

    var id: String { rawValue }

    var localizedTitle: String {
        switch self {
        case .cash: return String(localized: "payment.cash")
        case .card: return String(localized: "payment.card")
        case .check: return String(localized: "payment.check")
        case .transfer: return String(localized: "payment.transfer")
        case .mixed: return String(localized: "payment.mixed")
        }
    }

    var systemImage: String {
        switch self {
        case .cash: return "banknote"
        case .card: return "creditcard"
        case .check: return "doc.text"
        case .transfer: return "arrow.left.arrow.right"
        case .mixed: return "square.split.2x1"
        }
    }
}

enum MarketStatus: String, Codable {
    case open
    case closed
}
