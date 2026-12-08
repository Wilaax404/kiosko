import Foundation
import SwiftData

@Model
final class Sale {
    var id: UUID = UUID()
    var receiptNumber: String = ""
    var timestamp: Date = Date()
    var subtotal: Double = 0
    var discountAmount: Double = 0
    var total: Double = 0
    var paymentMethodRaw: String = PaymentMethod.cash.rawValue
    var cashAmount: Double = 0
    var cardAmount: Double = 0
    var cashReceived: Double? = nil
    var changeGiven: Double? = nil
    var terminalTransactionCode: String? = nil
    var note: String = ""

    // Traced cancellation (accounting integrity: sales are cancelled rather than silently deleted)
    var isCancelled: Bool = false
    var cancelledAt: Date? = nil
    var cancelReason: String = ""

    var session: MarketSession? = nil

    @Relationship(deleteRule: .cascade, inverse: \SaleLine.sale)
    var lines: [SaleLine]? = nil

    init(
        id: UUID = UUID(),
        receiptNumber: String = "",
        session: MarketSession? = nil,
        timestamp: Date = Date(),
        subtotal: Double,
        discountAmount: Double = 0,
        total: Double,
        paymentMethod: PaymentMethod,
        cashAmount: Double = 0,
        cardAmount: Double = 0,
        cashReceived: Double? = nil,
        changeGiven: Double? = nil,
        terminalTransactionCode: String? = nil,
        note: String = ""
    ) {
        self.id = id
        self.receiptNumber = receiptNumber
        self.session = session
        self.timestamp = timestamp
        self.subtotal = subtotal
        self.discountAmount = discountAmount
        self.total = total
        self.paymentMethodRaw = paymentMethod.rawValue
        self.cashAmount = cashAmount
        self.cardAmount = cardAmount
        self.cashReceived = cashReceived
        self.changeGiven = changeGiven
        self.terminalTransactionCode = terminalTransactionCode
        self.note = note
    }

    var paymentMethod: PaymentMethod {
        get { PaymentMethod(rawValue: paymentMethodRaw) ?? .cash }
        set { paymentMethodRaw = newValue.rawValue }
    }

    var safeLines: [SaleLine] {
        lines ?? []
    }

    var itemCount: Int {
        safeLines.reduce(0) { $0 + $1.quantity }
    }

    var totalCost: Double {
        safeLines.reduce(0) { $0 + $1.lineCost }
    }

    var effectiveCashAmount: Double {
        switch paymentMethod {
        case .cash: return total
        case .mixed: return cashAmount
        default: return 0
        }
    }

    var effectiveCardAmount: Double {
        switch paymentMethod {
        case .card: return total
        case .mixed: return cardAmount
        default: return 0
        }
    }

    var summaryText: String {
        safeLines
            .map { "\($0.quantity)× \($0.productName)" }
            .joined(separator: ", ")
    }
}
