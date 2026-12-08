import Foundation
import SwiftData

@Model
final class Product {
    var id: UUID = UUID()
    var name: String = ""
    var price: Double = 0
    var costPrice: Double? = nil
    var bundleQuantity: Int = 0
    var bundlePrice: Double = 0
    var isPermanent: Bool = true
    var isActive: Bool = true
    var defaultStockQuantity: Int = 0
    var colorHex: String = "#CE654A"
    var emoji: String = ""
    var sortOrder: Int = 0
    var createdAt: Date = Date()

    @Attribute(.externalStorage)
    var imageData: Data? = nil

    var category: ProductCategory? = nil

    init(
        id: UUID = UUID(),
        name: String,
        price: Double,
        costPrice: Double? = nil,
        bundleQuantity: Int = 0,
        bundlePrice: Double = 0,
        category: ProductCategory? = nil,
        isPermanent: Bool = true,
        isActive: Bool = true,
        defaultStockQuantity: Int = 0,
        colorHex: String = "#CE654A",
        emoji: String = "",
        imageData: Data? = nil,
        sortOrder: Int = 0,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.price = price
        self.costPrice = costPrice
        self.bundleQuantity = bundleQuantity
        self.bundlePrice = bundlePrice
        self.category = category
        self.isPermanent = isPermanent
        self.isActive = isActive
        self.defaultStockQuantity = defaultStockQuantity
        self.colorHex = colorHex
        self.emoji = emoji
        self.imageData = imageData
        self.sortOrder = sortOrder
        self.createdAt = createdAt
    }

    var hasBundleDeal: Bool {
        bundleQuantity >= 2 && bundlePrice > 0 && bundlePrice < price * Double(bundleQuantity)
    }

    /// Computes optimal line total applying bundle deals automatically.
    func totalPrice(for quantity: Int) -> Double {
        guard quantity > 0 else { return 0 }
        guard hasBundleDeal else {
            return (price * Double(quantity)).roundedToCents()
        }
        let bundles = quantity / bundleQuantity
        let remainder = quantity % bundleQuantity
        return (Double(bundles) * bundlePrice + Double(remainder) * price).roundedToCents()
    }

    /// Unit margin when costPrice is configured.
    var unitMargin: Double? {
        guard let costPrice else { return nil }
        return price - costPrice
    }

    /// Margin rate in percentage (0–100).
    var marginPercent: Double? {
        guard let margin = unitMargin, price > 0 else { return nil }
        return (margin / price) * 100
    }
}
