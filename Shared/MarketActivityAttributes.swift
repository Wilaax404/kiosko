import ActivityKit
import Foundation

struct MarketActivityAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
        var grossRevenue: Double
        var netProfit: Double
        var salesCount: Int
        var revenueGoal: Double
        var goalProgress: Double
        var isBreakEvenReached: Bool
        var currencyCode: String
    }

    var marketName: String
    var shopName: String
    var accentHex: String
}
