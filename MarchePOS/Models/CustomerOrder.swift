import Foundation
import SwiftData

enum OrderStatus: String, CaseIterable, Identifiable {
    case pending
    case ready
    case delivered

    var id: String { rawValue }

    var localizedTitle: String {
        switch self {
        case .pending: return String(localized: "orders.status.pending")
        case .ready: return String(localized: "orders.status.ready")
        case .delivered: return String(localized: "orders.status.delivered")
        }
    }

    var nextStatus: OrderStatus {
        switch self {
        case .pending: return .ready
        case .ready: return .delivered
        case .delivered: return .pending
        }
    }
}

@Model
final class CustomerOrder {
    var id: UUID = UUID()
    var createdAt: Date = Date()
    var customerName: String = ""
    var contactInfo: String = ""
    var itemSummary: String = ""
    var totalAmount: Double = 0
    var depositPaid: Double = 0
    var marketName: String = ""
    var notes: String = ""
    var statusRaw: String = OrderStatus.pending.rawValue

    init(
        customerName: String = "",
        contactInfo: String = "",
        itemSummary: String = "",
        totalAmount: Double = 0,
        depositPaid: Double = 0,
        marketName: String = "",
        notes: String = "",
        status: OrderStatus = .pending
    ) {
        self.id = UUID()
        self.createdAt = Date()
        self.customerName = customerName
        self.contactInfo = contactInfo
        self.itemSummary = itemSummary
        self.totalAmount = totalAmount.roundedToCents()
        self.depositPaid = min(max(0, depositPaid), max(0, totalAmount)).roundedToCents()
        self.marketName = marketName
        self.notes = notes
        self.statusRaw = status.rawValue
    }

    var status: OrderStatus {
        get { OrderStatus(rawValue: statusRaw) ?? .pending }
        set { statusRaw = newValue.rawValue }
    }

    var remainingDue: Double {
        max(0, totalAmount - depositPaid).roundedToCents()
    }

    var isFullyPaid: Bool {
        totalAmount > 0 && remainingDue <= 0.009
    }
}
