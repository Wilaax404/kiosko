import Foundation
import SwiftData

enum SampleDataService {
    static func seedDemoData(in context: ModelContext, clearExisting: Bool = false) {
        if clearExisting {
            try? context.delete(model: SaleLine.self)
            try? context.delete(model: Sale.self)
            try? context.delete(model: MarketStockEntry.self)
            try? context.delete(model: MarketSession.self)
            try? context.delete(model: Product.self)
            try? context.delete(model: ProductCategory.self)
        }

        let catPastry = ProductCategory(name: "Pâtisseries", iconName: "birthday.cake.fill", colorHex: "#CE654A", sortOrder: 0)
        let catCookies = ProductCategory(name: "Cookies & Biscuits", iconName: "sparkles", colorHex: "#D98A2B", sortOrder: 1)
        let catDrinks = ProductCategory(name: "Boissons", iconName: "cup.and.saucer.fill", colorHex: "#4C8565", sortOrder: 2)
        let catGifts = ProductCategory(name: "Coffrets", iconName: "gift.fill", colorHex: "#7C5CE6", sortOrder: 3)

        [catPastry, catCookies, catDrinks, catGifts].forEach { context.insert($0) }

        let products: [Product] = [
            Product(name: "Tartelette framboise", price: 4.50, costPrice: 1.40, category: catPastry, defaultStockQuantity: 18, colorHex: "#C93B72", emoji: "🍓", sortOrder: 0),
            Product(name: "Flan vanille", price: 3.80, costPrice: 1.10, category: catPastry, defaultStockQuantity: 14, colorHex: "#D98A2B", emoji: "🍮", sortOrder: 1),
            Product(name: "Financier pistache", price: 2.50, costPrice: 0.70, bundleQuantity: 6, bundlePrice: 12.00, category: catPastry, defaultStockQuantity: 24, colorHex: "#4C8565", emoji: "🧁", sortOrder: 2),
            Product(name: "Cookie choco-noisette", price: 3.00, costPrice: 0.85, bundleQuantity: 4, bundlePrice: 10.00, category: catCookies, defaultStockQuantity: 28, colorHex: "#CE654A", emoji: "🍪", sortOrder: 3),
            Product(name: "Sablé citron", price: 2.20, costPrice: 0.55, category: catCookies, defaultStockQuantity: 20, colorHex: "#D98A2B", emoji: "🍋", sortOrder: 4),
            Product(name: "Chocolat chaud maison", price: 3.50, costPrice: 0.90, category: catDrinks, defaultStockQuantity: 30, colorHex: "#3C4B5E", emoji: "☕️", sortOrder: 5),
            Product(name: "Coffret 6 douceurs", price: 18.00, costPrice: 5.50, category: catGifts, defaultStockQuantity: 8, colorHex: "#7C5CE6", emoji: "🎁", sortOrder: 6),
            Product(name: "Brioche feuilletée", price: 5.50, costPrice: 1.80, category: catPastry, defaultStockQuantity: 10, colorHex: "#CE654A", emoji: "🥐", sortOrder: 7)
        ]
        products.forEach { context.insert($0) }

        let calendar = Calendar.current
        let now = Date()

        let pastMarketSpecs: [(daysAgo: Int, name: String, location: String, booth: Double, extra: Double, cash: Double, weather: String, count: Int)] = [
            (28, "Marché de l'Automne", "Place Saint-Pierre", 30, 10, 50, "Nuageux ⛅️", 14),
            (21, "Marché des Producteurs", "Esplanade du Port", 40, 15, 60, "Grand soleil ☀️", 22),
            (14, "Marché des Créateurs", "Place de la Mairie", 35, 12, 50, "Doux et ensoleillé 🌤️", 19),
            (7, "Marché de Noël Artisanal", "Halle Couverte", 65, 18, 80, "Forte affluence 🎄", 31)
        ]

        for spec in pastMarketSpecs {
            if let pastDate = calendar.date(byAdding: .day, value: -spec.daysAgo, to: now) {
                let start = calendar.date(bySettingHour: 8, minute: 30, second: 0, of: pastDate) ?? pastDate
                let end = calendar.date(bySettingHour: 13, minute: 45, second: 0, of: pastDate) ?? pastDate
                let market = MarketSession(
                    name: spec.name,
                    location: spec.location,
                    date: start,
                    closedAt: end,
                    status: .closed,
                    boothFee: spec.booth,
                    extraExpenses: spec.extra,
                    startingCash: spec.cash,
                    revenueGoal: 300,
                    weatherNote: spec.weather
                )
                context.insert(market)
                populateSampleSales(session: market, products: products, start: start, count: spec.count, context: context)
                // Add realistic stock history on the recent Christmas market for Prep insights
                if spec.daysAgo == 7 {
                    let e1 = MarketStockEntry(session: market, productId: products[0].id, productName: products[0].name, broughtQuantity: 18, soldQuantity: 17)
                    let e2 = MarketStockEntry(session: market, productId: products[7].id, productName: products[7].name, broughtQuantity: 10, soldQuantity: 10)
                    let e3 = MarketStockEntry(session: market, productId: products[4].id, productName: products[4].name, broughtQuantity: 20, soldQuantity: 8, wastedQuantity: 4)
                    [e1, e2, e3].forEach { context.insert($0) }
                }
            }
        }

        // Current Open Market (today)
        let todayStart = calendar.date(bySettingHour: 8, minute: 30, second: 0, of: now) ?? now
        let openMarket = MarketSession(
            name: "Marché du Dimanche",
            location: "Cours Mirabeau",
            date: todayStart,
            status: .open,
            boothFee: 25,
            extraExpenses: 8,
            startingCash: 60,
            revenueGoal: 220,
            weatherNote: "Beau temps 🌤️"
        )
        context.insert(openMarket)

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

        try? context.save()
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
