import Foundation
import SwiftData

@Model
final class ProductCategory {
    var id: UUID = UUID()
    var name: String = ""
    var iconName: String = "tag.fill"
    var colorHex: String = "#CE654A"
    var sortOrder: Int = 0
    var createdAt: Date = Date()

    @Relationship(deleteRule: .nullify, inverse: \Product.category)
    var products: [Product]? = nil

    init(
        id: UUID = UUID(),
        name: String,
        iconName: String = "tag.fill",
        colorHex: String = "#CE654A",
        sortOrder: Int = 0,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.iconName = iconName
        self.colorHex = colorHex
        self.sortOrder = sortOrder
        self.createdAt = createdAt
    }

    var safeProducts: [Product] {
        products ?? []
    }
}
