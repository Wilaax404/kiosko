import Foundation
import SwiftData

@Model
final class MarketSession {
    var id: UUID = UUID()
    var name: String = ""
    var location: String = ""
    var date: Date = Date()
    var closedAt: Date? = nil
    var statusRaw: String = MarketStatus.open.rawValue
    var boothFee: Double = 0
    var extraExpenses: Double = 0
    var startingCash: Double = 0
    var revenueGoal: Double = 0
    var weatherNote: String = ""
    var notes: String = ""
    var createdAt: Date = Date()

    @Relationship(deleteRule: .cascade, inverse: \Sale.session)
    var sales: [Sale]? = nil

    @Relationship(deleteRule: .cascade, inverse: \MarketStockEntry.session)
    var stockEntries: [MarketStockEntry]? = nil

    init(
        id: UUID = UUID(),
        name: String,
        location: String,
        date: Date = Date(),
        closedAt: Date? = nil,
        status: MarketStatus = .open,
        boothFee: Double = 0,
        extraExpenses: Double = 0,
        startingCash: Double = 0,
        revenueGoal: Double = 0,
        weatherNote: String = "",
        notes: String = "",
        createdAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.location = location
        self.date = date
        self.closedAt = closedAt
        self.statusRaw = status.rawValue
        self.boothFee = boothFee
        self.extraExpenses = extraExpenses
        self.startingCash = startingCash
        self.revenueGoal = revenueGoal
        self.weatherNote = weatherNote
        self.notes = notes
        self.createdAt = createdAt
    }

    var status: MarketStatus {
        get { MarketStatus(rawValue: statusRaw) ?? .open }
        set { statusRaw = newValue.rawValue }
    }

    var isOpen: Bool { status == .open }

    var safeSales: [Sale] {
        (sales ?? []).sorted { $0.timestamp > $1.timestamp }
    }

    var activeSales: [Sale] {
        safeSales.filter { !$0.isCancelled }
    }

    var safeStockEntries: [MarketStockEntry] {
        (stockEntries ?? []).sorted { $0.productName.localizedCaseInsensitiveCompare($1.productName) == .orderedAscending }
    }

    var grossRevenue: Double {
        activeSales.reduce(0) { $0 + $1.total }
    }

    var salesCount: Int {
        activeSales.count
    }

    var averageBasket: Double {
        guard salesCount > 0 else { return 0 }
        return grossRevenue / Double(salesCount)
    }

    var totalCostOfGoods: Double {
        activeSales.reduce(0) { $0 + $1.totalCost }
    }

    var totalDiscounts: Double {
        activeSales.reduce(0) { $0 + $1.discountAmount }.roundedToCents()
    }

    var totalExpenses: Double {
        boothFee + extraExpenses
    }

    /// Real net profit = Gross revenue - Booth & extra expenses - Cost of goods sold.
    var netProfit: Double {
        grossRevenue - totalExpenses - totalCostOfGoods
    }

    /// True once booth + extra expenses are fully covered by gross margin.
    var isBreakEvenReached: Bool {
        totalExpenses > 0 && netProfit >= 0
    }

    /// Progress (0...1) toward covering booth + extra expenses.
    var breakEvenProgress: Double {
        guard totalExpenses > 0 else { return grossRevenue > 0 ? 1.0 : 0.0 }
        let marginAfterCOGS = max(0, grossRevenue - totalCostOfGoods)
        return min(1.0, marginAfterCOGS / totalExpenses)
    }

    /// Remaining amount needed to cover booth + extra expenses.
    var remainingToBreakEven: Double {
        max(0, (totalExpenses - (grossRevenue - totalCostOfGoods)).roundedToCents())
    }

    /// Progress (0...1) toward the user's revenue goal.
    var goalProgress: Double {
        guard revenueGoal > 0 else { return 0 }
        return min(1.0, grossRevenue / revenueGoal)
    }

    var isGoalReached: Bool {
        revenueGoal > 0 && grossRevenue >= revenueGoal
    }

    var cashTotal: Double {
        activeSales.reduce(0) { $0 + $1.effectiveCashAmount }
    }

    var cardTotal: Double {
        activeSales.reduce(0) { $0 + $1.effectiveCardAmount }
    }

    var checkTotal: Double {
        activeSales
            .filter { $0.paymentMethod == .check }
            .reduce(0) { $0 + $1.total }
    }

    var transferTotal: Double {
        activeSales
            .filter { $0.paymentMethod == .transfer }
            .reduce(0) { $0 + $1.total }
    }

    var expectedCashInDrawer: Double {
        startingCash + cashTotal
    }

    var durationFormatted: String {
        let end = closedAt ?? Date()
        let seconds = max(0, Int(end.timeIntervalSince(date)))
        let hours = seconds / 3600
        let minutes = (seconds % 3600) / 60
        if hours > 0 {
            return "\(hours)h \(String(format: "%02d", minutes))m"
        }
        return "\(minutes) min"
    }

    /// Aggregated sales breakdown per product for this market.
    func productBreakdown() -> [(name: String, quantity: Int, revenue: Double, cost: Double)] {
        var bucket: [String: (quantity: Int, revenue: Double, cost: Double)] = [:]
        for sale in activeSales {
            for line in sale.safeLines {
                let current = bucket[line.productName] ?? (0, 0, 0)
                bucket[line.productName] = (
                    current.quantity + line.quantity,
                    current.revenue + line.subtotal,
                    current.cost + line.lineCost
                )
            }
        }
        return bucket
            .map { (name: $0.key, quantity: $0.value.quantity, revenue: $0.value.revenue, cost: $0.value.cost) }
            .sorted { $0.revenue > $1.revenue }
    }

    func stockEntry(for productID: UUID) -> MarketStockEntry? {
        (stockEntries ?? []).first { $0.productId == productID }
    }
}
