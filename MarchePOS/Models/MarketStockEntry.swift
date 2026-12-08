import Foundation
import SwiftData

@Model
final class MarketStockEntry {
    var id: UUID = UUID()
    var productId: UUID = UUID()
    var productName: String = ""
    var broughtQuantity: Int = 0
    var soldQuantity: Int = 0
    var wastedQuantity: Int = 0

    var session: MarketSession? = nil

    init(
        id: UUID = UUID(),
        session: MarketSession? = nil,
        productId: UUID,
        productName: String,
        broughtQuantity: Int,
        soldQuantity: Int = 0,
        wastedQuantity: Int = 0
    ) {
        self.id = id
        self.session = session
        self.productId = productId
        self.productName = productName
        self.broughtQuantity = broughtQuantity
        self.soldQuantity = soldQuantity
        self.wastedQuantity = wastedQuantity
    }

    var remainingQuantity: Int {
        max(0, broughtQuantity - soldQuantity - wastedQuantity)
    }

    var isSoldOut: Bool {
        broughtQuantity > 0 && remainingQuantity == 0
    }

    var sellThroughRate: Double {
        guard broughtQuantity > 0 else { return 0 }
        return min(1.0, Double(soldQuantity) / Double(broughtQuantity))
    }
}
