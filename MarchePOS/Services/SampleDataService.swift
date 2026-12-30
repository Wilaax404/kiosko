import Foundation
import SwiftData

enum SampleDataService {
    /// Seeds realistic sample data localized in French or English.
    /// Creates 2 markets (1 recent closed + 1 open today) so demo data stays within
    /// free-tier expectations, and records the seeded market IDs in `settings.demoMarketIDs`
    /// so they never block real market creation or trigger the App Store review prompt.
    @MainActor
    static func seedDemoData(
        in context: ModelContext,
        clearExisting: Bool = false,
        settings: AppSettings? = nil,
        locale: Locale = .current
    ) {
        if clearExisting {
            try? context.delete(model: SaleLine.self)
            try? context.delete(model: Sale.self)
            try? context.delete(model: MarketStockEntry.self)
            try? context.delete(model: MarketSession.self)
            try? context.delete(model: Product.self)
            try? context.delete(model: ProductCategory.self)
            try? context.delete(model: CustomerOrder.self)
            settings?.demoMarketIDs = []
            settings?.demoProductIDs = []
            settings?.demoCategoryIDs = []
        }

        let isFrench = locale.language.languageCode?.identifier == "fr"

        let catPastry = ProductCategory(name: isFrench ? "Pâtisseries" : "Pastries", iconName: "birthday.cake.fill", colorHex: "#CE654A", sortOrder: 0)
        let catCookies = ProductCategory(name: isFrench ? "Cookies & Biscuits" : "Cookies & Treats", iconName: "sparkles", colorHex: "#D98A2B", sortOrder: 1)
        let catDrinks = ProductCategory(name: isFrench ? "Boissons" : "Drinks", iconName: "cup.and.saucer.fill", colorHex: "#4C8565", sortOrder: 2)
        let catGifts = ProductCategory(name: isFrench ? "Coffrets" : "Gift Boxes", iconName: "gift.fill", colorHex: "#7C5CE6", sortOrder: 3)

        [catPastry, catCookies, catDrinks, catGifts].forEach { context.insert($0) }

        let products: [Product] = [
            Product(name: isFrench ? "Tartelette framboise" : "Raspberry Tart", price: 4.50, costPrice: 1.40, category: catPastry, defaultStockQuantity: 18, colorHex: "#C93B72", emoji: "🍓", sortOrder: 0),
            Product(name: isFrench ? "Flan vanille" : "Vanilla Custard", price: 3.80, costPrice: 1.10, category: catPastry, defaultStockQuantity: 14, colorHex: "#D98A2B", emoji: "🍮", sortOrder: 1),
            Product(name: isFrench ? "Financier pistache" : "Pistachio Cake", price: 2.50, costPrice: 0.70, bundleQuantity: 6, bundlePrice: 12.00, category: catPastry, defaultStockQuantity: 24, colorHex: "#4C8565", emoji: "🧁", sortOrder: 2),
            Product(name: isFrench ? "Cookie choco-noisette" : "Hazelnut Cookie", price: 3.00, costPrice: 0.85, bundleQuantity: 4, bundlePrice: 10.00, category: catCookies, defaultStockQuantity: 28, colorHex: "#CE654A", emoji: "🍪", sortOrder: 3),
            Product(name: isFrench ? "Sablé citron" : "Lemon Shortbread", price: 2.20, costPrice: 0.55, category: catCookies, defaultStockQuantity: 20, colorHex: "#D98A2B", emoji: "🍋", sortOrder: 4),
            Product(name: isFrench ? "Chocolat chaud maison" : "Homemade Hot Cocoa", price: 3.50, costPrice: 0.90, category: catDrinks, defaultStockQuantity: 30, colorHex: "#3C4B5E", emoji: "☕️", sortOrder: 5),
            Product(name: isFrench ? "Coffret 6 douceurs" : "6-Piece Gift Box", price: 18.00, costPrice: 5.50, category: catGifts, defaultStockQuantity: 8, colorHex: "#7C5CE6", emoji: "🎁", sortOrder: 6),
            Product(name: isFrench ? "Brioche feuilletée" : "Flaky Brioche", price: 5.50, costPrice: 1.80, category: catPastry, defaultStockQuantity: 10, colorHex: "#CE654A", emoji: "🥐", sortOrder: 7)
        ]
        products.forEach { context.insert($0) }

        let calendar = Calendar.current
        let now = Date()
        var seededMarketIDs: Set<UUID> = []

        // 1. Recent Closed Market (7 days ago) with rich stock history for Prep & Stats
        if let pastDate = calendar.date(byAdding: .day, value: -7, to: now) {
            let start = calendar.date(bySettingHour: 8, minute: 30, second: 0, of: pastDate) ?? pastDate
            let end = calendar.date(bySettingHour: 13, minute: 45, second: 0, of: pastDate) ?? pastDate
            let pastMarket = MarketSession(
                name: isFrench ? "Marché des Créateurs" : "Makers Craft Fair",
                location: isFrench ? "Halle Couverte" : "Downtown Pavilion",
                date: start,
                closedAt: end,
                status: .closed,
                boothFee: 55,
                extraExpenses: 15,
                startingCash: 70,
                revenueGoal: 300,
                weatherNote: isFrench ? "Grand soleil ☀️" : "Sunny & busy ☀️"
            )
            context.insert(pastMarket)
            seededMarketIDs.insert(pastMarket.id)
            populateSampleSales(session: pastMarket, products: products, start: start, count: 24, context: context)

            let e1 = MarketStockEntry(session: pastMarket, productId: products[0].id, productName: products[0].name, broughtQuantity: 18, soldQuantity: 17)
            let e2 = MarketStockEntry(session: pastMarket, productId: products[7].id, productName: products[7].name, broughtQuantity: 10, soldQuantity: 10)
            let e3 = MarketStockEntry(session: pastMarket, productId: products[4].id, productName: products[4].name, broughtQuantity: 20, soldQuantity: 8, wastedQuantity: 4)
            [e1, e2, e3].forEach { context.insert($0) }
        }

        // 2. Current Open Market (today)
        let todayStart = calendar.date(bySettingHour: 8, minute: 30, second: 0, of: now) ?? now
        let openMarket = MarketSession(
            name: isFrench ? "Marché du Dimanche" : "Sunday Farmers Market",
            location: isFrench ? "Cours Mirabeau" : "Main Street Plaza",
            date: todayStart,
            status: .open,
            boothFee: 25,
            extraExpenses: 8,
            startingCash: 60,
            revenueGoal: 220,
            weatherNote: isFrench ? "Beau temps 🌤️" : "Mild & sunny 🌤️"
        )
        context.insert(openMarket)
        seededMarketIDs.insert(openMarket.id)

        var stockByProductId: [UUID: MarketStockEntry] = [:]
        for product in products {
            let entry = MarketStockEntry(
                session: openMarket,
                productId: product.id,
                productName: product.name,
                broughtQuantity: product.defaultStockQuantity
            )
            context.insert(entry)
            stockByProductId[product.id] = entry
        }

        populateSampleSales(
            session: openMarket,
            products: products,
            start: todayStart,
            count: 14,
            context: context,
            stockMap: stockByProductId
        )

        // Make one item nearly sold out (2 left) and one sold out so badges shine in the Register!
        if let tartEntry = stockByProductId[products[0].id] {
            tartEntry.soldQuantity = max(tartEntry.soldQuantity, tartEntry.broughtQuantity - 2)
        }
        if let briocheEntry = stockByProductId[products[7].id] {
            briocheEntry.soldQuantity = briocheEntry.broughtQuantity
        }

        if let settings {
            settings.demoMarketIDs.formUnion(seededMarketIDs)
            settings.demoProductIDs.formUnion(products.map(\.id))
            settings.demoCategoryIDs.formUnion([catPastry.id, catCookies.id, catDrinks.id, catGifts.id])
        }

        try? context.save()
    }

    /// Removes ONLY explicitly tracked demo records (markets, products, categories).
    /// Never deletes merchant-created products, categories, markets, or customer orders,
    /// and aborts cleanly if fetching or saving fails.
    @MainActor
    static func clearDemoData(in context: ModelContext, settings: AppSettings) {
        let demoMarketIDs = settings.demoMarketIDs
        let demoProductIDs = settings.demoProductIDs
        let demoCategoryIDs = settings.demoCategoryIDs

        do {
            if !demoMarketIDs.isEmpty {
                let sessions = try context.fetch(FetchDescriptor<MarketSession>())
                for session in sessions where demoMarketIDs.contains(session.id) {
                    context.delete(session)
                }
            }
            if !demoProductIDs.isEmpty {
                let products = try context.fetch(FetchDescriptor<Product>())
                for product in products where demoProductIDs.contains(product.id) {
                    context.delete(product)
                }
            }
            if !demoCategoryIDs.isEmpty {
                let categories = try context.fetch(FetchDescriptor<ProductCategory>())
                for category in categories where demoCategoryIDs.contains(category.id) {
                    context.delete(category)
                }
            }
            try context.save()
            settings.demoMarketIDs = []
            settings.demoProductIDs = []
            settings.demoCategoryIDs = []
        } catch {
            // Preserve state and demo IDs if persistence fails so nothing is lost silently.
            context.rollback()
        }
    }

    private static func populateSampleSales(
        session: MarketSession,
        products: [Product],
        start: Date,
        count: Int,
        context: ModelContext,
        stockMap: [UUID: MarketStockEntry]? = nil
    ) {
        let methods: [PaymentMethod] = [.card, .cash, .card, .cash, .mixed, .card, .check]
        // Realistic peak curve: heavier traffic between 10h and 12h
        let minuteOffsets = [15, 28, 45, 65, 80, 95, 108, 118, 127, 136, 145, 152, 160, 170, 180, 192, 205, 218, 232, 248, 260, 272, 284, 296, 305, 312, 320, 330, 340, 350, 360]

        for idx in 0..<count {
            let minutes = minuteOffsets[idx % minuteOffsets.count]
            let saleTime = start.addingTimeInterval(TimeInterval(minutes * 60))
            let p1 = products[idx % products.count]
            let p2 = products[(idx + 3) % products.count]
            let qty1 = (idx % 3) + 1
            let qty2 = idx % 2 == 0 ? 1 : 0

            let sub = (p1.price * Double(qty1) + (qty2 > 0 ? p2.price * Double(qty2) : 0)).roundedToCents()
            let method = methods[idx % methods.count]
            let cashAmt = method == .cash ? sub : (method == .mixed ? (sub / 2).roundedToCents() : 0)
            let cardAmt = method == .card ? sub : (method == .mixed ? (sub - cashAmt).roundedToCents() : 0)
            let cashReceived: Double? = method == .cash ? ceil(sub / 5.0) * 5.0 : nil
            let changeGiven: Double? = cashReceived.map { CartManager.calculateChange(total: sub, cashReceived: $0) }

            let sale = Sale(
                receiptNumber: "M-DEMO-\(String(format: "%03d", idx + 1))",
                session: session,
                timestamp: saleTime,
                subtotal: sub,
                total: sub,
                paymentMethod: method,
                cashAmount: cashAmt,
                cardAmount: cardAmt,
                cashReceived: cashReceived,
                changeGiven: changeGiven
            )
            context.insert(sale)

            let line1 = SaleLine(sale: sale, productId: p1.id, productName: p1.name, unitPrice: p1.price, unitCost: p1.costPrice, quantity: qty1)
            context.insert(line1)

            if let entry = stockMap?[p1.id] {
                entry.soldQuantity = min(entry.broughtQuantity, entry.soldQuantity + qty1)
            }

            if qty2 > 0 {
                let line2 = SaleLine(sale: sale, productId: p2.id, productName: p2.name, unitPrice: p2.price, unitCost: p2.costPrice, quantity: qty2)
                context.insert(line2)
                if let entry = stockMap?[p2.id] {
                    entry.soldQuantity = min(entry.broughtQuantity, entry.soldQuantity + qty2)
                }
            }
        }
    }
}
