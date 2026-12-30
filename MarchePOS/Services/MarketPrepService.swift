import Foundation

enum StockAdviceKind: Equatable {
    case increase
    case reduce
    case balanced
}

struct StockSuggestion: Identifiable, Equatable {
    let id: UUID
    let productId: UUID
    let productName: String
    let currentDefaultQty: Int
    let suggestedQty: Int
    let averageSellThrough: Double // 0...1 (meaningful when hasTrackedStock == true)
    let averageUnitsSold: Double
    let hasTrackedStock: Bool
    let marketsAnalyzed: Int
    let kind: StockAdviceKind
}

enum MarketPrepService {
    /// Analyzes past market stock entries (or sales volume) to recommend smarter quantities
    /// for the next market.
    static func buildStockSuggestions(
        products: [Product],
        sessions: [MarketSession]
    ) -> [StockSuggestion] {
        let recentSessions = sessions
            .filter { !$0.isOpen || $0.salesCount >= 5 }
            .sorted { $0.date > $1.date }
            .prefix(5)

        var suggestions: [StockSuggestion] = []

        for product in products where product.isPermanent && product.isActive {
            let entries = recentSessions.compactMap { $0.stockEntry(for: product.id) }.filter { $0.broughtQuantity > 0 }

            if !entries.isEmpty {
                let totalBrought = entries.reduce(0) { $0 + $1.broughtQuantity }
                let totalSold = entries.reduce(0) { $0 + $1.soldQuantity }
                let avgSellThrough = totalBrought > 0 ? Double(totalSold) / Double(totalBrought) : 0
                let avgBrought = Double(totalBrought) / Double(entries.count)
                let avgSold = Double(totalSold) / Double(entries.count)
                let baseQty = product.defaultStockQuantity > 0 ? product.defaultStockQuantity : Int(avgBrought.rounded())

                if avgSellThrough >= 0.85 {
                    let boost = max(2, Int((Double(baseQty) * 0.25).rounded()))
                    suggestions.append(
                        StockSuggestion(
                            id: product.id,
                            productId: product.id,
                            productName: product.name,
                            currentDefaultQty: baseQty,
                            suggestedQty: baseQty + boost,
                            averageSellThrough: avgSellThrough,
                            averageUnitsSold: avgSold,
                            hasTrackedStock: true,
                            marketsAnalyzed: entries.count,
                            kind: .increase
                        )
                    )
                } else if avgSellThrough <= 0.55 && baseQty >= 4 {
                    let reduced = max(2, Int((Double(baseQty) * 0.75).rounded()))
                    if reduced < baseQty {
                        suggestions.append(
                            StockSuggestion(
                                id: product.id,
                                productId: product.id,
                                productName: product.name,
                                currentDefaultQty: baseQty,
                                suggestedQty: reduced,
                                averageSellThrough: avgSellThrough,
                                averageUnitsSold: avgSold,
                                hasTrackedStock: true,
                                marketsAnalyzed: entries.count,
                                kind: .reduce
                            )
                        )
                    }
                }
            } else {
                // Fallback: look at average units sold across recent closed markets (no fabricated sell-through %)
                var soldCounts: [Int] = []
                for session in recentSessions {
                    let qty = session.activeSales
                        .flatMap(\.safeLines)
                        .filter { $0.productId == product.id }
                        .reduce(0) { $0 + $1.quantity }
                    if qty > 0 { soldCounts.append(qty) }
                }
                guard !soldCounts.isEmpty else { continue }
                let avgSold = Double(soldCounts.reduce(0, +)) / Double(soldCounts.count)
                let recommended = max(2, Int((avgSold * 1.2).rounded(.up)))
                if product.defaultStockQuantity == 0 || recommended > product.defaultStockQuantity + 2 {
                    suggestions.append(
                        StockSuggestion(
                            id: product.id,
                            productId: product.id,
                            productName: product.name,
                            currentDefaultQty: product.defaultStockQuantity,
                            suggestedQty: recommended,
                            averageSellThrough: 0,
                            averageUnitsSold: avgSold,
                            hasTrackedStock: false,
                            marketsAnalyzed: soldCounts.count,
                            kind: .increase
                        )
                    )
                }
            }
        }

        return suggestions.sorted {
            if $0.kind != $1.kind {
                return $0.kind == .increase
            }
            if $0.hasTrackedStock != $1.hasTrackedStock {
                return $0.hasTrackedStock
            }
            return $0.averageSellThrough > $1.averageSellThrough
        }
    }
}
