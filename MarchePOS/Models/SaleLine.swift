import Foundation
import SwiftData

@Model
final class SaleLine {
    var id: UUID = UUID()
    var productId: UUID? = nil
    var productName: String = ""
    var unitPrice: Double = 0
    var unitCost: Double? = nil
    var quantity: Int = 1

    var sale: Sale? = nil

    init(
        id: UUID = UUID(),
        sale: Sale? = nil,
        productId: UUID? = nil,
        productName: String,
        unitPrice: Double,
        unitCost: Double? = nil,
        quantity: Int
    ) {
        self.id = id
        self.sale = sale
        self.productId = productId
        self.productName = productName
        self.unitPrice = unitPrice
        self.unitCost = unitCost
        self.quantity = quantity
    }

    var subtotal: Double {
        (unitPrice * Double(quantity)).roundedToCents()
    }

    var lineCost: Double {
        (unitCost ?? 0) * Double(quantity)
    }
}
