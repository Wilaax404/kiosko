import Foundation
import Observation
import SwiftData

struct CartItem: Identifiable, Equatable {
    let id: UUID
    let productId: UUID?
    let name: String
    let unitPrice: Double
    let unitCost: Double?
    let bundleQuantity: Int
    let bundlePrice: Double
    var quantity: Int

    var hasBundleDeal: Bool {
        bundleQuantity >= 2 && bundlePrice > 0 && bundlePrice < unitPrice * Double(bundleQuantity)
    }

    var regularSubtotal: Double {
        (unitPrice * Double(quantity)).roundedToCents()
    }

    var subtotal: Double {
        guard hasBundleDeal, quantity >= bundleQuantity else {
            return regularSubtotal
        }
        let bundles = quantity / bundleQuantity
        let remainder = quantity % bundleQuantity
        return (Double(bundles) * bundlePrice + Double(remainder) * unitPrice).roundedToCents()
    }

    var bundleSavings: Double {
        max(0, (regularSubtotal - subtotal).roundedToCents())
    }

    /// Effective unit price stored on SaleLine so its subtotal matches bundle pricing.
    /// Deliberately not rounded: "3 for 10 €" gives 3.333…, and rounding it to 3.33
    /// would make the line read 9.99 € on the receipt next to a 10.00 € total.
    var effectiveUnitPrice: Double {
        guard quantity > 0 else { return unitPrice }
        return subtotal / Double(quantity)
    }
}

enum DiscountKind: Equatable {
    case none
    case fixed(Double)
    case percent(Double)
}

@Observable
final class CartManager {
    private(set) var items: [CartItem] = []
    var discount: DiscountKind = .none

    var isEmpty: Bool { items.isEmpty }

    var itemCount: Int {
        items.reduce(0) { $0 + $1.quantity }
    }

    var subtotal: Double {
        items.reduce(0) { $0 + $1.subtotal }
    }

    var discountAmount: Double {
        switch discount {
        case .none:
            return 0
        case .fixed(let value):
            return min(subtotal, max(0, value))
        case .percent(let pct):
            let clamped = min(100, max(0, pct))
            return (subtotal * clamped / 100.0).roundedToCents()
        }
    }

    var total: Double {
        max(0, (subtotal - discountAmount).roundedToCents())
    }

    func quantity(for productId: UUID) -> Int {
        items.first(where: { $0.productId == productId })?.quantity ?? 0
    }

    func addProduct(_ product: Product) {
        if let index = items.firstIndex(where: { $0.productId == product.id }) {
            items[index].quantity += 1
        } else {
            items.append(
                CartItem(
                    id: UUID(),
                    productId: product.id,
                    name: product.name,
                    unitPrice: product.price,
                    unitCost: product.costPrice,
                    bundleQuantity: product.bundleQuantity,
                    bundlePrice: product.bundlePrice,
                    quantity: 1
                )
            )
        }
    }

    func addCustomItem(name: String, price: Double, quantity: Int = 1) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, price > 0, quantity > 0 else { return }
        items.append(
            CartItem(
                id: UUID(),
                productId: nil,
                name: trimmed,
                unitPrice: price.roundedToCents(),
                unitCost: nil,
                bundleQuantity: 0,
                bundlePrice: 0,
                quantity: quantity
            )
        )
    }

    func increment(_ itemId: UUID) {
        guard let idx = items.firstIndex(where: { $0.id == itemId }) else { return }
        items[idx].quantity += 1
    }

    func decrement(_ itemId: UUID) {
        guard let idx = items.firstIndex(where: { $0.id == itemId }) else { return }
        if items[idx].quantity > 1 {
            items[idx].quantity -= 1
        } else {
            items.remove(at: idx)
        }
        if items.isEmpty {
            discount = .none
        }
    }

    func remove(_ itemId: UUID) {
        items.removeAll { $0.id == itemId }
        if items.isEmpty {
            discount = .none
        }
    }

    func removeProduct(_ productId: UUID) {
        items.removeAll { $0.productId == productId }
        if items.isEmpty {
            discount = .none
        }
    }

    /// Synchronizes any active cart line with an edited product (or removes it if hidden).
    func syncProduct(_ product: Product) {
        if !product.isActive {
            removeProduct(product.id)
            return
        }
        guard let idx = items.firstIndex(where: { $0.productId == product.id }) else { return }
        let existing = items[idx]
        items[idx] = CartItem(
            id: existing.id,
            productId: product.id,
            name: product.name,
            unitPrice: product.price,
            unitCost: product.costPrice,
            bundleQuantity: product.bundleQuantity,
            bundlePrice: product.bundlePrice,
            quantity: existing.quantity
        )
    }

    func clear() {
        items.removeAll()
        discount = .none
    }

    /// Calculates change to return to the customer for a cash payment.
    static func calculateChange(total: Double, cashReceived: Double) -> Double {
        max(0, (cashReceived - total).roundedToCents())
    }

    /// Commits the current cart into a persisted Sale and updates market stock entries.
    @discardableResult
    func commitSale(
        in session: MarketSession,
        context: ModelContext,
        paymentMethod: PaymentMethod,
        cashAmount: Double = 0,
        cardAmount: Double = 0,
        cashReceived: Double? = nil,
        terminalTransactionCode: String? = nil,
        note: String = ""
    ) -> Sale {
        let currentSubtotal = subtotal
        let currentDiscount = discountAmount
        let currentTotal = total

        let effectiveCash: Double
        let effectiveCard: Double
        switch paymentMethod {
        case .cash:
            effectiveCash = currentTotal
            effectiveCard = 0
        case .card:
            effectiveCash = 0
            effectiveCard = currentTotal
        case .mixed:
            effectiveCash = cashAmount.roundedToCents()
            effectiveCard = cardAmount.roundedToCents()
        case .check, .transfer:
            effectiveCash = 0
            effectiveCard = 0
        }

        let change: Double? = if let received = cashReceived, received >= effectiveCash, effectiveCash > 0 {
            Self.calculateChange(total: effectiveCash, cashReceived: received)
        } else {
            nil
        }

        let now = Date()
        let sequenceNumber = Self.nextReceiptSequence(on: now, session: session, context: context)
        let receiptCode = Self.makeReceiptNumber(date: now, sequence: sequenceNumber)

        let sale = Sale(
            receiptNumber: receiptCode,
            session: session,
            timestamp: now,
            subtotal: currentSubtotal,
            discountAmount: currentDiscount,
            total: currentTotal,
            paymentMethod: paymentMethod,
            cashAmount: effectiveCash,
            cardAmount: effectiveCard,
            cashReceived: cashReceived,
            changeGiven: change,
            terminalTransactionCode: terminalTransactionCode,
            note: note
        )

        context.insert(sale)

        for item in items {
            let line = SaleLine(
                sale: sale,
                productId: item.productId,
                productName: item.name,
                unitPrice: item.bundleSavings > 0 ? item.effectiveUnitPrice : item.unitPrice,
                unitCost: item.unitCost,
                quantity: item.quantity
            )
            context.insert(line)

            if let productId = item.productId,
               let stockEntry = session.stockEntry(for: productId) {
                stockEntry.soldQuantity += item.quantity
            }
        }

        try? context.save()
        clear()
        return sale
    }

    /// Durable committing variant that throws and rolls back if SwiftData fails to persist,
    /// preserving the merchant's cart rather than falsely reporting success.
    @discardableResult
    func commitSaleVerified(
        in session: MarketSession,
        context: ModelContext,
        paymentMethod: PaymentMethod,
        cashAmount: Double = 0,
        cardAmount: Double = 0,
        cashReceived: Double? = nil,
        terminalTransactionCode: String? = nil,
        note: String = ""
    ) throws -> Sale {
        let currentSubtotal = subtotal
        let currentDiscount = discountAmount
        let currentTotal = total

        let effectiveCash: Double
        let effectiveCard: Double
        switch paymentMethod {
        case .cash:
            effectiveCash = currentTotal
            effectiveCard = 0
        case .card:
            effectiveCash = 0
            effectiveCard = currentTotal
        case .mixed:
            effectiveCash = cashAmount.roundedToCents()
            effectiveCard = cardAmount.roundedToCents()
        case .check, .transfer:
            effectiveCash = 0
            effectiveCard = 0
        }

        let change: Double? = if let received = cashReceived, received >= effectiveCash, effectiveCash > 0 {
            Self.calculateChange(total: effectiveCash, cashReceived: received)
        } else {
            nil
        }

        let now = Date()
        let sequenceNumber = Self.nextReceiptSequence(on: now, session: session, context: context)
        let receiptCode = Self.makeReceiptNumber(date: now, sequence: sequenceNumber)

        let sale = Sale(
            receiptNumber: receiptCode,
            session: session,
            timestamp: now,
            subtotal: currentSubtotal,
            discountAmount: currentDiscount,
            total: currentTotal,
            paymentMethod: paymentMethod,
            cashAmount: effectiveCash,
            cardAmount: effectiveCard,
            cashReceived: cashReceived,
            changeGiven: change,
            terminalTransactionCode: terminalTransactionCode,
            note: note
        )

        context.insert(sale)

        var insertedLines: [SaleLine] = []
        var adjustedStock: [(MarketStockEntry, Int)] = []

        for item in items {
            let line = SaleLine(
                sale: sale,
                productId: item.productId,
                productName: item.name,
                unitPrice: item.bundleSavings > 0 ? item.effectiveUnitPrice : item.unitPrice,
                unitCost: item.unitCost,
                quantity: item.quantity
            )
            context.insert(line)
            insertedLines.append(line)

            if let productId = item.productId,
               let stockEntry = session.stockEntry(for: productId) {
                stockEntry.soldQuantity += item.quantity
                adjustedStock.append((stockEntry, item.quantity))
            }
        }

        do {
            try context.save()
        } catch {
            // Undo pending changes and keep the cart intact so the merchant can retry safely.
            for (entry, qty) in adjustedStock {
                entry.soldQuantity = max(0, entry.soldQuantity - qty)
            }
            for line in insertedLines {
                context.delete(line)
            }
            context.delete(sale)
            throw error
        }

        clear()
        return sale
    }

    /// Traced cancellation: marks the sale cancelled and restores sold stock quantities.
    static func cancelSale(_ sale: Sale, reason: String) {
        guard !sale.isCancelled else { return }
        sale.isCancelled = true
        sale.cancelledAt = Date()
        sale.cancelReason = reason.trimmingCharacters(in: .whitespacesAndNewlines)

        if let session = sale.session {
            for line in sale.safeLines {
                if let productId = line.productId,
                   let stockEntry = session.stockEntry(for: productId) {
                    stockEntry.soldQuantity = max(0, stockEntry.soldQuantity - line.quantity)
                }
            }
        }
        try? sale.modelContext?.save()
    }

    /// Receipt numbers carry the day, so the sequence must run across every market held
    /// that day: counting per market would give two markets on the same date the same
    /// "M-yyyyMMdd-001" in the revenue ledger.
    private static func nextReceiptSequence(on date: Date, session: MarketSession, context: ModelContext) -> Int {
        let sessionCount = session.sales?.count ?? 0
        let calendar = Calendar.current
        let dayStart = calendar.startOfDay(for: date)
        guard let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) else {
            return sessionCount + 1
        }
        let descriptor = FetchDescriptor<Sale>(
            predicate: #Predicate { $0.timestamp >= dayStart && $0.timestamp < dayEnd }
        )
        let dayCount = (try? context.fetch(descriptor).count) ?? 0
        return max(dayCount, sessionCount) + 1
    }

    private static func makeReceiptNumber(date: Date, sequence: Int) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd"
        return "M-\(formatter.string(from: date))-\(String(format: "%03d", sequence))"
    }
}

extension Double {
    func roundedToCents() -> Double {
        (self * 100).rounded() / 100
    }
}
