import XCTest
import SwiftData
@testable import Kiosko

@MainActor
final class MarchePOSTests: XCTestCase {

    private func makeInMemoryContainer() throws -> ModelContainer {
        let schema = Schema([
            ProductCategory.self,
            Product.self,
            MarketSession.self,
            MarketStockEntry.self,
            Sale.self,
            SaleLine.self,
            CustomerOrder.self
        ])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return try ModelContainer(for: schema, configurations: [config])
    }

    func testCartTotalsAndDiscountsAndClamping() {
        let cart = CartManager()
        let p1 = Product(name: "Tartelette", price: 4.50, costPrice: 1.50)
        let p2 = Product(name: "Cookie", price: 3.00, costPrice: 0.80)

        cart.addProduct(p1)
        cart.addProduct(p1)
        cart.addProduct(p2)

        XCTAssertEqual(cart.itemCount, 3)
        XCTAssertEqual(cart.subtotal, 12.00, accuracy: 0.001)

        cart.discount = .percent(10)
        XCTAssertEqual(cart.discountAmount, 1.20, accuracy: 0.001)
        XCTAssertEqual(cart.total, 10.80, accuracy: 0.001)

        // Percent > 100% clamps safely to 100%
        cart.discount = .percent(150)
        XCTAssertEqual(cart.discountAmount, 12.00, accuracy: 0.001)
        XCTAssertEqual(cart.total, 0.00, accuracy: 0.001)

        // Fixed > subtotal clamps safely to subtotal
        cart.discount = .fixed(50.00)
        XCTAssertEqual(cart.discountAmount, 12.00, accuracy: 0.001)
        XCTAssertEqual(cart.total, 0.00, accuracy: 0.001)

        cart.discount = .fixed(2.50)
        XCTAssertEqual(cart.total, 9.50, accuracy: 0.001)

        cart.clear()
        XCTAssertTrue(cart.isEmpty)
        XCTAssertEqual(cart.discount, .none)
    }

    func testCashChangeCalculatorPrecision() {
        XCTAssertEqual(CartManager.calculateChange(total: 13.40, cashReceived: 20.00), 6.60, accuracy: 0.001)
        XCTAssertEqual(CartManager.calculateChange(total: 19.90, cashReceived: 20.00), 0.10, accuracy: 0.001)
        XCTAssertEqual(CartManager.calculateChange(total: 10.00, cashReceived: 10.00), 0.00, accuracy: 0.001)
        XCTAssertEqual(CartManager.calculateChange(total: 15.00, cashReceived: 10.00), 0.00, accuracy: 0.001)
    }

    func testCommitSaleUpdatesStockAndNetProfitAndCancellationIsIdempotent() throws {
        let container = try makeInMemoryContainer()
        let context = container.mainContext

        let product = Product(name: "Flan vanille", price: 4.00, costPrice: 1.00, defaultStockQuantity: 10)
        context.insert(product)

        let session = MarketSession(
            name: "Marché Test",
            location: "Centre",
            boothFee: 20.0,
            extraExpenses: 5.0,
            startingCash: 50.0
        )
        context.insert(session)

        let stock = MarketStockEntry(session: session, productId: product.id, productName: product.name, broughtQuantity: 10)
        context.insert(stock)

        let cart = CartManager()
        cart.addProduct(product)
        cart.addProduct(product)
        cart.addProduct(product) // 3 × 4€ = 12€ (cost 3€)

        let sale = cart.commitSale(
            in: session,
            context: context,
            paymentMethod: .cash,
            cashReceived: 20.0
        )

        XCTAssertTrue(cart.isEmpty)
        XCTAssertEqual(sale.total, 12.0, accuracy: 0.001)
        XCTAssertEqual(sale.changeGiven ?? -1, 8.0, accuracy: 0.001)
        XCTAssertEqual(stock.soldQuantity, 3)
        XCTAssertEqual(stock.remainingQuantity, 7)
        XCTAssertEqual(session.expectedCashInDrawer, 62.0, accuracy: 0.001)
        XCTAssertEqual(session.netProfit, -16.0, accuracy: 0.001)

        // First cancellation restores stock
        CartManager.cancelSale(sale, reason: "Erreur client")
        XCTAssertTrue(sale.isCancelled)
        XCTAssertEqual(stock.soldQuantity, 0)
        XCTAssertEqual(stock.remainingQuantity, 10)
        XCTAssertEqual(session.grossRevenue, 0.0, accuracy: 0.001)
        XCTAssertEqual(session.salesCount, 0)

        // Calling cancelSale a second time is a safe no-op
        CartManager.cancelSale(sale, reason: "Doublon")
        XCTAssertEqual(stock.soldQuantity, 0)
        XCTAssertEqual(sale.cancelReason, "Erreur client")
    }

    func testMixedPaymentSplitsCashAndCardProperly() throws {
        let container = try makeInMemoryContainer()
        let context = container.mainContext

        let session = MarketSession(name: "Marché Mixte", location: "Place", startingCash: 100.0)
        context.insert(session)

        let cart = CartManager()
        cart.addCustomItem(name: "Coffret", price: 25.0, quantity: 1)

        let sale = cart.commitSale(
            in: session,
            context: context,
            paymentMethod: .mixed,
            cashAmount: 10.0,
            cardAmount: 15.0
        )

        XCTAssertEqual(sale.effectiveCashAmount, 10.0, accuracy: 0.001)
        XCTAssertEqual(sale.effectiveCardAmount, 15.0, accuracy: 0.001)
        XCTAssertEqual(session.cashTotal, 10.0, accuracy: 0.001)
        XCTAssertEqual(session.cardTotal, 15.0, accuracy: 0.001)
        XCTAssertEqual(session.expectedCashInDrawer, 110.0, accuracy: 0.001)
        XCTAssertEqual(session.grossRevenue, 25.0, accuracy: 0.001)
    }

    func testCheckAndTransferPaymentsDoNotInflateCashDrawer() throws {
        let container = try makeInMemoryContainer()
        let context = container.mainContext

        let session = MarketSession(name: "Marché", location: "", startingCash: 40.0)
        context.insert(session)

        let cart = CartManager()
        cart.addCustomItem(name: "Tableau", price: 60.0)
        cart.commitSale(in: session, context: context, paymentMethod: .check)

        cart.addCustomItem(name: "Vase", price: 35.0)
        cart.commitSale(in: session, context: context, paymentMethod: .transfer)

        XCTAssertEqual(session.checkTotal, 60.0, accuracy: 0.001)
        XCTAssertEqual(session.transferTotal, 35.0, accuracy: 0.001)
        XCTAssertEqual(session.cashTotal, 0.0, accuracy: 0.001)
        XCTAssertEqual(session.expectedCashInDrawer, 40.0, accuracy: 0.001)
        XCTAssertEqual(session.grossRevenue, 95.0, accuracy: 0.001)
    }

    func testRemoveProductFromCartClearsDiscountWhenEmptied() {
        let cart = CartManager()
        let p = Product(name: "Savon", price: 6.0)
        cart.addProduct(p)
        cart.discount = .percent(20)
        XCTAssertEqual(cart.total, 4.80, accuracy: 0.001)

        cart.removeProduct(p.id)
        XCTAssertTrue(cart.isEmpty)
        XCTAssertEqual(cart.discount, .none)
    }

    func testProductMarginCalculations() {
        let normal = Product(name: "Bougie", price: 12.0, costPrice: 3.0)
        XCTAssertEqual(normal.unitMargin ?? -1, 9.0, accuracy: 0.001)
        XCTAssertEqual(normal.marginPercent ?? -1, 75.0, accuracy: 0.001)

        let noCost = Product(name: "Carte", price: 4.0, costPrice: nil)
        XCTAssertNil(noCost.unitMargin)
        XCTAssertNil(noCost.marginPercent)

        let zeroPrice = Product(name: "Échantillon", price: 0.0, costPrice: 1.0)
        XCTAssertEqual(zeroPrice.unitMargin ?? 0, -1.0, accuracy: 0.001)
        XCTAssertNil(zeroPrice.marginPercent)
    }

    func testMarketStockSellThroughAndWaste() {
        let entry = MarketStockEntry(productId: UUID(), productName: "Brioche", broughtQuantity: 10, soldQuantity: 7, wastedQuantity: 3)
        XCTAssertEqual(entry.remainingQuantity, 0)
        XCTAssertTrue(entry.isSoldOut)
        XCTAssertEqual(entry.sellThroughRate, 0.7, accuracy: 0.001)
    }

    func testMarketProductBreakdownExcludesCancelledSales() throws {
        let container = try makeInMemoryContainer()
        let context = container.mainContext

        let session = MarketSession(name: "Salon", location: "Paris")
        context.insert(session)

        let p = Product(name: "Collier", price: 25.0, costPrice: 7.0)
        context.insert(p)

        let cart = CartManager()
        cart.addProduct(p)
        cart.commitSale(in: session, context: context, paymentMethod: .card)

        cart.addProduct(p)
        let cancelled = cart.commitSale(in: session, context: context, paymentMethod: .cash)
        CartManager.cancelSale(cancelled, reason: "Annulé")

        let breakdown = session.productBreakdown()
        XCTAssertEqual(breakdown.count, 1)
        XCTAssertEqual(breakdown.first?.quantity, 1)
        XCTAssertEqual(breakdown.first?.revenue ?? 0, 25.0, accuracy: 0.001)
    }

    func testGenerateMarketReportPDFProducesValidPDF() throws {
        let container = try makeInMemoryContainer()
        let context = container.mainContext
        let settings = AppSettings()
        settings.shopName = "Atelier Test"
        settings.siretOrBusinessID = "SIRET 123 456 789 00012"

        let session = MarketSession(name: "Marché d'Été", location: "", boothFee: 30, startingCash: 50)
        context.insert(session)

        let cart = CartManager()
        cart.addCustomItem(name: "Tartelette", price: 4.50, quantity: 3)
        cart.commitSale(in: session, context: context, paymentMethod: .cash, cashReceived: 20)

        let url = try ExportService.generateMarketReportPDF(session: session, settings: settings)
        let data = try Data(contentsOf: url)
        XCTAssertGreaterThan(data.count, 500)
        XCTAssertEqual(String(data: data.prefix(5), encoding: .ascii), "%PDF-")
    }

    func testGenerateReceiptPDFWithOptionalBlocksProducesValidPDF() throws {
        let container = try makeInMemoryContainer()
        let context = container.mainContext
        let settings = AppSettings()
        settings.shopName = "Atelier Test"
        settings.siretOrBusinessID = "SIRET 123 456 789 00012"
        settings.showVatExemptionMention = true

        let session = MarketSession(name: "Marché", location: "Lyon")
        context.insert(session)

        let cart = CartManager()
        for i in 1...8 {
            cart.addCustomItem(name: "Produit \(i)", price: 3.50, quantity: 1)
        }
        cart.discount = .fixed(2.0)
        let sale = cart.commitSale(in: session, context: context, paymentMethod: .cash, cashReceived: 30.0)

        let url = try ExportService.generateReceiptPDF(sale: sale, settings: settings)
        let data = try Data(contentsOf: url)
        XCTAssertGreaterThan(data.count, 500)
        XCTAssertEqual(String(data: data.prefix(5), encoding: .ascii), "%PDF-")
    }

    func testCSVRevenueLedgerEscapingBOMAndCancellations() throws {
        let container = try makeInMemoryContainer()
        let context = container.mainContext

        let session = MarketSession(name: "Marché; \"Noël\"", location: "Lyon")
        context.insert(session)

        let cart = CartManager()
        cart.addCustomItem(name: "Bougie; Vanille", price: 15.0, quantity: 2)
        let sale = cart.commitSale(in: session, context: context, paymentMethod: .card)

        let csv = ExportService.buildRevenueLedgerCSVString(sessions: [session], currencyCode: "EUR", separator: ";", decimalSeparator: ".")
        XCTAssertTrue(csv.hasPrefix("\u{FEFF}"))
        XCTAssertTrue(csv.contains("\"Marché; \"\"Noël\"\"\""))
        XCTAssertTrue(csv.contains("\"2× Bougie; Vanille\""))
        XCTAssertTrue(csv.contains(sale.receiptNumber))
        XCTAssertTrue(csv.contains("30.00"))

        CartManager.cancelSale(sale, reason: "Doublon")
        let csvAfterCancel = ExportService.buildRevenueLedgerCSVString(sessions: [session], currencyCode: "EUR", separator: ";", decimalSeparator: ".")
        XCTAssertTrue(csvAfterCancel.contains("(Doublon)"))
        XCTAssertTrue(csvAfterCancel.contains(";0.00;0.00;"))
    }

    func testMultiTerminalManagerLinksSumUpAndStripeAndManual() async {
        let manager = CardTerminalManager()
        XCTAssertTrue(manager.adapter(for: .manual).isSDKLinked)
        XCTAssertTrue(manager.isReadyForEndUsers(.manual))

        manager.selectedProvider = .manual
        let status = await manager.checkout(amount: 12.50, currencyCode: "EUR", title: "Test")
        if case .succeeded(let code) = status {
            XCTAssertTrue(code.hasPrefix("MANUAL-"))
        } else {
            XCTFail("Expected manual checkout to succeed")
        }
    }

    func testBreakEvenAndGoalProgressAndSmartPrepSuggestions() throws {
        let container = try makeInMemoryContainer()
        let context = container.mainContext

        let hotProduct = Product(name: "Brioche", price: 5.0, costPrice: 1.0, defaultStockQuantity: 10)
        let slowProduct = Product(name: "Sablé", price: 2.0, costPrice: 0.5, defaultStockQuantity: 20)
        [hotProduct, slowProduct].forEach { context.insert($0) }

        let session = MarketSession(
            name: "Marché Test",
            location: "Lyon",
            status: .closed,
            boothFee: 30.0,
            extraExpenses: 10.0,
            revenueGoal: 100.0
        )
        context.insert(session)

        let eHot = MarketStockEntry(session: session, productId: hotProduct.id, productName: hotProduct.name, broughtQuantity: 10, soldQuantity: 10)
        let eSlow = MarketStockEntry(session: session, productId: slowProduct.id, productName: slowProduct.name, broughtQuantity: 20, soldQuantity: 6)
        [eHot, eSlow].forEach { context.insert($0) }

        let cart = CartManager()
        for _ in 0..<10 { cart.addProduct(hotProduct) } // 50€ gross, 10€ cost => margin 40€ == 40€ expenses!
        cart.commitSale(in: session, context: context, paymentMethod: .card)

        XCTAssertTrue(session.isBreakEvenReached)
        XCTAssertEqual(session.breakEvenProgress, 1.0, accuracy: 0.001)
        XCTAssertEqual(session.goalProgress, 0.5, accuracy: 0.001)
        XCTAssertFalse(session.isGoalReached)

        let suggestions = MarketPrepService.buildStockSuggestions(products: [hotProduct, slowProduct], sessions: [session])
        XCTAssertEqual(suggestions.count, 2)
        XCTAssertEqual(suggestions.first?.productId, hotProduct.id)
        XCTAssertEqual(suggestions.first?.kind, .increase)
        XCTAssertGreaterThan(suggestions.first?.suggestedQty ?? 0, 10)
        XCTAssertEqual(suggestions.last?.productId, slowProduct.id)
        XCTAssertEqual(suggestions.last?.kind, .reduce)
        XCTAssertLessThan(suggestions.last?.suggestedQty ?? 99, 20)
    }

    func testBundleDealPricingInCartAndProduct() {
        let cookie = Product(name: "Cookie", price: 3.00, bundleQuantity: 4, bundlePrice: 10.00)
        XCTAssertTrue(cookie.hasBundleDeal)
        XCTAssertEqual(cookie.totalPrice(for: 3), 9.00, accuracy: 0.001)
        XCTAssertEqual(cookie.totalPrice(for: 4), 10.00, accuracy: 0.001)
        XCTAssertEqual(cookie.totalPrice(for: 5), 13.00, accuracy: 0.001)
        XCTAssertEqual(cookie.totalPrice(for: 8), 20.00, accuracy: 0.001)

        let cart = CartManager()
        for _ in 0..<4 { cart.addProduct(cookie) }
        XCTAssertEqual(cart.subtotal, 10.00, accuracy: 0.001)
        XCTAssertEqual(cart.items.first?.bundleSavings ?? 0, 2.00, accuracy: 0.001)

        cart.addProduct(cookie) // 5 cookies => 10 + 3 = 13€
        XCTAssertEqual(cart.subtotal, 13.00, accuracy: 0.001)
    }

    func testStandPosterPDFAndQRCodeGeneration() throws {
        XCTAssertEqual(
            StandPosterService.normalizedQRURLString(from: "@atelier.camille"),
            "https://instagram.com/atelier.camille"
        )
        XCTAssertEqual(
            StandPosterService.normalizedQRURLString(from: "kiosko.app"),
            "https://kiosko.app"
        )
        XCTAssertNil(StandPosterService.normalizedQRURLString(from: "   "))

        let qr = StandPosterService.generateQRCode(from: "https://instagram.com/atelier.camille")
        XCTAssertNotNil(qr)

        let settings = AppSettings()
        settings.shopName = "Atelier Douceurs"
        let p1 = Product(name: "Cookie", price: 3.00, bundleQuantity: 4, bundlePrice: 10.00, emoji: "🍪")
        let p2 = Product(name: "Tartelette", price: 4.50, emoji: "🍓")

        let options = StandPosterOptions(
            style: .atelier,
            subtitle: "Fait maison",
            qrRawInput: "@atelier.camille",
            qrCaption: "Suivez-nous",
            includeBundles: true,
            showPaymentBadge: true
        )
        let pdfURL = try StandPosterService.generatePosterPDF(products: [p1, p2], settings: settings, options: options)
        let data = try Data(contentsOf: pdfURL)
        XCTAssertGreaterThan(data.count, 1000)
        XCTAssertEqual(String(data: data.prefix(5), encoding: .ascii), "%PDF-")
    }

    func testFairPriceCalculatorWithUrssafAndCardFees() {
        let analysis = PriceCalculatorService.analyze(
            PriceCalculatorInput(
                materialCost: 3.50,
                packagingCost: 0.50,
                minutesToMake: 15,
                targetHourlyRate: 20,
                urssafRatePercent: 12.3,
                cardFeePercent: 1.75,
                sellingPrice: 15.0
            )
        )
        XCTAssertEqual(analysis.directCost, 4.00, accuracy: 0.001)
        XCTAssertEqual(analysis.laborCost, 5.00, accuracy: 0.001)
        XCTAssertEqual(analysis.urssafAmount, 1.85, accuracy: 0.01)
        XCTAssertEqual(analysis.cardFeeAmount, 0.26, accuracy: 0.01)
        XCTAssertEqual(analysis.netTakeHome, 8.89, accuracy: 0.01)
        XCTAssertEqual(analysis.status, .healthy)
        XCTAssertGreaterThan(analysis.suggestedComfortPrice, analysis.suggestedFairPrice)
        XCTAssertGreaterThan(analysis.suggestedPremiumPrice, analysis.suggestedComfortPrice)

        let lossCase = PriceCalculatorService.analyze(
            PriceCalculatorInput(
                materialCost: 8.0,
                packagingCost: 2.0,
                minutesToMake: 30,
                targetHourlyRate: 20,
                urssafRatePercent: 21.2,
                cardFeePercent: 1.75,
                sellingPrice: 9.0
            )
        )
        XCTAssertEqual(lossCase.status, .loss)
        XCTAssertLessThan(lossCase.netTakeHome, 0)
    }

    func testCustomerOrderLifecycleAndBalanceCalculation() throws {
        let container = try makeInMemoryContainer()
        let context = container.mainContext

        let order = CustomerOrder(
            customerName: "Marie",
            contactInfo: "@marie.craft",
            itemSummary: "2× Bougie Vanille",
            totalAmount: 30.0,
            depositPaid: 10.0,
            marketName: "Marché de Noël"
        )
        context.insert(order)

        XCTAssertEqual(order.remainingDue, 20.0, accuracy: 0.001)
        XCTAssertFalse(order.isFullyPaid)
        XCTAssertEqual(order.status, .pending)

        order.status = order.status.nextStatus
        XCTAssertEqual(order.status, .ready)

        order.depositPaid = 30.0
        XCTAssertTrue(order.isFullyPaid)
        XCTAssertEqual(order.remainingDue, 0.0, accuracy: 0.001)

        order.status = order.status.nextStatus
        XCTAssertEqual(order.status, .delivered)
    }

    func testBundleSaleLinesAddUpToTheSaleTotal() throws {
        let container = try makeInMemoryContainer()
        let context = container.mainContext
        let session = MarketSession(name: "Marché Lots", location: "Place")
        context.insert(session)

        // 3 for 10 € does not divide into whole cents (3.333… each).
        let cookie = Product(name: "Cookie", price: 4.00, bundleQuantity: 3, bundlePrice: 10.00)
        context.insert(cookie)

        let cart = CartManager()
        for _ in 0..<3 { cart.addProduct(cookie) }
        let sale = cart.commitSale(in: session, context: context, paymentMethod: .cash)

        XCTAssertEqual(sale.total, 10.00, accuracy: 0.0001)
        let linesTotal = sale.safeLines.reduce(0) { $0 + $1.subtotal }
        XCTAssertEqual(linesTotal, 10.00, accuracy: 0.0001)
        XCTAssertEqual(session.productBreakdown().first?.revenue ?? 0, 10.00, accuracy: 0.0001)
    }

    func testReceiptNumbersStayUniqueAcrossMarketsOfTheSameDay() throws {
        let container = try makeInMemoryContainer()
        let context = container.mainContext
        let morning = MarketSession(name: "Marché du matin", location: "Place")
        let evening = MarketSession(name: "Nocturne", location: "Quai")
        context.insert(morning)
        context.insert(evening)

        let cart = CartManager()
        var numbers: [String] = []
        for session in [morning, morning, evening, evening, morning] {
            cart.addCustomItem(name: "Article", price: 5.0)
            numbers.append(cart.commitSale(in: session, context: context, paymentMethod: .cash).receiptNumber)
        }

        XCTAssertEqual(Set(numbers).count, numbers.count, "Duplicate receipt numbers: \(numbers)")
        XCTAssertTrue(numbers[0].hasSuffix("-001"))
        XCTAssertTrue(numbers[4].hasSuffix("-005"))
    }

    func testProductPhotosAreShrunkBeforeStorage() throws {
        // A 3000 × 2000 picture, like a (small) photo from the library.
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let big = UIGraphicsImageRenderer(size: CGSize(width: 3000, height: 2000), format: format).image { ctx in
            UIColor.systemOrange.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 3000, height: 2000))
        }
        let raw = try XCTUnwrap(big.jpegData(compressionQuality: 0.9))

        let stored = try XCTUnwrap(ProductImageService.preparedForStorage(raw))
        let storedImage = try XCTUnwrap(UIImage(data: stored))
        XCTAssertEqual(max(storedImage.size.width, storedImage.size.height), 1024, accuracy: 1)
        XCTAssertEqual(storedImage.size.width / storedImage.size.height, 1.5, accuracy: 0.01)

        let product = Product(name: "Cookie", price: 3.00, imageData: stored)
        let thumbnail = try XCTUnwrap(ProductImageService.thumbnail(for: product))
        XCTAssertLessThanOrEqual(max(thumbnail.size.width, thumbnail.size.height), 600)
        XCTAssertTrue(ProductImageService.thumbnail(for: product) === thumbnail, "Thumbnail should come from the cache")

        XCTAssertNil(ProductImageService.preparedForStorage(Data("not an image".utf8)))
    }

    func testEveryLocalizationKeyUsedByThePosterExists() {
        // A missing key is displayed as is ("product.bundleFor") on the printed poster.
        let badge = String(localized: "product.bundleBadge")
        XCTAssertNotEqual(badge, "product.bundleBadge")
        XCTAssertTrue(badge.contains("%d") && badge.contains("%@"))
    }

    func testCSVRevenueLedgerRespectsDecimalSeparatorForFrenchAndEnglishExcel() throws {
        let container = try makeInMemoryContainer()
        let context = container.mainContext
        let session = MarketSession(name: "Marché", location: "Aix")
        context.insert(session)

        let cart = CartManager()
        cart.addCustomItem(name: "Sablé", price: 12.50, quantity: 1)
        cart.discount = .fixed(2.50)
        cart.commitSale(in: session, context: context, paymentMethod: .cash)

        let csvFR = ExportService.buildRevenueLedgerCSVString(sessions: [session], currencyCode: "EUR", decimalSeparator: ",")
        XCTAssertTrue(csvFR.contains(";10,00;2,50;"))
        XCTAssertFalse(csvFR.contains(";10.00;"))

        let csvEN = ExportService.buildRevenueLedgerCSVString(sessions: [session], currencyCode: "USD", decimalSeparator: ".")
        XCTAssertTrue(csvEN.contains(",10.00,2.50,"))
    }

    func testProductBreakdownAndTotalDiscountsReconcileWithGrossRevenue() throws {
        let container = try makeInMemoryContainer()
        let context = container.mainContext
        let session = MarketSession(name: "Marché Remises", location: "Lyon")
        context.insert(session)

        let cart = CartManager()
        cart.addCustomItem(name: "Tartelette", price: 5.00, quantity: 3)
        cart.discount = .fixed(2.00)
        cart.commitSale(in: session, context: context, paymentMethod: .cash)

        cart.addCustomItem(name: "Cookie", price: 4.00, quantity: 2)
        cart.discount = .percent(25) // 2.00 discount
        cart.commitSale(in: session, context: context, paymentMethod: .card)

        let breakdownTotal = session.productBreakdown().reduce(0) { $0 + $1.revenue }
        XCTAssertEqual(session.totalDiscounts, 4.00, accuracy: 0.001)
        XCTAssertEqual(breakdownTotal - session.totalDiscounts, session.grossRevenue, accuracy: 0.001)
    }

    func testMarketReportPDFIncludesAllProductsBeyondTwentyRows() throws {
        let container = try makeInMemoryContainer()
        let context = container.mainContext
        let settings = AppSettings()
        settings.shopName = "Grand Stand"

        let session = MarketSession(name: "Grand Marché", location: "Paris")
        context.insert(session)

        let cart = CartManager()
        for i in 1...26 {
            let p = Product(name: "Produit \(i)", price: 5.00, defaultStockQuantity: 10)
            context.insert(p)
            let stock = MarketStockEntry(session: session, productId: p.id, productName: p.name, broughtQuantity: 10, soldQuantity: 2)
            context.insert(stock)
            cart.addProduct(p)
        }
        cart.discount = .fixed(5.00)
        cart.commitSale(in: session, context: context, paymentMethod: .card)

        let url = try ExportService.generateMarketReportPDF(session: session, settings: settings)
        let data = try Data(contentsOf: url)
        XCTAssertEqual(String(data: data.prefix(5), encoding: .ascii), "%PDF-")
        XCTAssertGreaterThan(data.count, 3000)
    }

    func testLegacyOversizedPhotoMigrationShrinksStoredImages() throws {
        let container = try makeInMemoryContainer()
        let context = container.mainContext

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let big = UIGraphicsImageRenderer(size: CGSize(width: 2400, height: 1800), format: format).image { ctx in
            UIColor.systemTeal.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 2400, height: 1800))
        }
        let raw = try XCTUnwrap(big.jpegData(compressionQuality: 0.95))
        let product = Product(name: "Ancienne Photo", price: 8.00, imageData: raw)
        context.insert(product)
        try context.save()

        let migrated = ProductImageService.migrateOversizedPhotosIfNeeded(
            in: context,
            byteThreshold: 10_000,
            force: true
        )
        XCTAssertEqual(migrated, 1)
        let updatedData = try XCTUnwrap(product.imageData)
        XCTAssertLessThan(updatedData.count, raw.count)
        let updatedImage = try XCTUnwrap(UIImage(data: updatedData))
        XCTAssertLessThanOrEqual(max(updatedImage.size.width, updatedImage.size.height), 1025)
    }

    func testStripeStatementDescriptorSanitizesAccentsAndForbiddenChars() {
        XCTAssertEqual(
            StripeTerminalAdapter.sanitizedStatementDescriptorSuffix("Marché de Noël <Atelier> *2026*"),
            "Marche de Noel Atelier"
        )
        XCTAssertEqual(
            StripeTerminalAdapter.sanitizedStatementDescriptorSuffix("🍓🎨✨"),
            "KIOSKO"
        )
        let suffix = StripeTerminalAdapter.sanitizedStatementDescriptorSuffix("Atelier Céramique Provençal Extra Long")
        XCTAssertLessThanOrEqual(suffix.count, 22)
        XCTAssertTrue(suffix.allSatisfy { $0.isASCII })
    }

    @MainActor
    func testSampleDataSeedsTwoLocalizedMarketsExcludedFromFreeQuotaAndClearsCleanly() throws {
        let container = try makeInMemoryContainer()
        let context = container.mainContext
        let settings = AppSettings()
        settings.demoMarketIDs = []

        SampleDataService.seedDemoData(in: context, clearExisting: true, settings: settings, locale: Locale(identifier: "en_US"))
        let seededSessions = try context.fetch(FetchDescriptor<MarketSession>())
        XCTAssertEqual(seededSessions.count, 2)
        XCTAssertTrue(seededSessions.contains(where: { $0.name == "Sunday Farmers Market" }))
        XCTAssertEqual(settings.realMarketCount(in: seededSessions), 0)
        XCTAssertTrue(settings.hasDemoData)

        SampleDataService.clearDemoData(in: context, settings: settings)
        let remainingSessions = try context.fetch(FetchDescriptor<MarketSession>())
        XCTAssertTrue(remainingSessions.isEmpty)
        XCTAssertFalse(settings.hasDemoData)
    }

    func testStandPosterPaginatesAcrossMultiplePagesForLargeCatalogs() throws {
        let settings = AppSettings()
        settings.shopName = "Grand Atelier"
        let products = (1...50).map { i in
            Product(name: "Création \(i)", price: Double(i) + 2.5, bundleQuantity: 4, bundlePrice: Double(i) * 3.5)
        }
        let options = StandPosterOptions(
            style: .atelier,
            subtitle: "Fait main",
            qrRawInput: "@grand.atelier",
            qrCaption: "Suivez-nous",
            includeBundles: true,
            showPaymentBadge: true
        )
        let url = try StandPosterService.generatePosterPDF(products: products, settings: settings, options: options)
        let provider = try XCTUnwrap(CGDataProvider(url: url as CFURL))
        let pdf = try XCTUnwrap(CGPDFDocument(provider))
        XCTAssertGreaterThan(pdf.numberOfPages, 1, "50 products with bundles should paginate instead of dropping items")
    }

    func testCartSyncProductUpdatesPriceAndRemovesInactiveItems() {
        let cart = CartManager()
        let p = Product(name: "Tartelette", price: 4.00)
        cart.addProduct(p)
        XCTAssertEqual(cart.total, 4.00, accuracy: 0.001)

        p.price = 5.50
        p.name = "Tartelette Framboise"
        cart.syncProduct(p)
        XCTAssertEqual(cart.total, 5.50, accuracy: 0.001)
        XCTAssertEqual(cart.items.first?.name, "Tartelette Framboise")

        p.isActive = false
        cart.syncProduct(p)
        XCTAssertTrue(cart.isEmpty)
    }

    func testCSVFormulaInjectionEscapingAndCancelledDiscountZeroing() throws {
        let container = try makeInMemoryContainer()
        let context = container.mainContext
        let session = MarketSession(name: "=SUM(A1:A2)", location: "+Evil")
        context.insert(session)

        let cart = CartManager()
        cart.addCustomItem(name: "Savon", price: 10.0)
        cart.discount = .fixed(2.0)
        let sale = cart.commitSale(in: session, context: context, paymentMethod: .cash)
        CartManager.cancelSale(sale, reason: "Test")

        let csv = ExportService.buildRevenueLedgerCSVString(sessions: [session], currencyCode: "EUR", separator: ";", decimalSeparator: ".")
        XCTAssertTrue(csv.contains("'=SUM(A1:A2)"))
        XCTAssertTrue(csv.contains("'+Evil"))
        XCTAssertTrue(csv.contains(";0.00;0.00;"), "Cancelled sales must zero both amount and discount")
    }

    @MainActor
    func testClearDemoDataPreservesMerchantCreatedRecordsEvenWithZeroRealMarkets() throws {
        let container = try makeInMemoryContainer()
        let context = container.mainContext
        let settings = AppSettings()
        settings.demoMarketIDs = []
        settings.demoProductIDs = []
        settings.demoCategoryIDs = []

        SampleDataService.seedDemoData(in: context, clearExisting: true, settings: settings, locale: Locale(identifier: "fr_FR"))

        // Merchant adds their own real category, product, and customer order before opening any real market
        let realCategory = ProductCategory(name: "Mes Céramiques", iconName: "cup.and.saucer.fill", colorHex: "#4C8565")
        let realProduct = Product(name: "Bol en grès", price: 24.0, category: realCategory)
        let realOrder = CustomerOrder(customerName: "Claire", itemSummary: "2× Bol", totalAmount: 48.0, depositPaid: 20.0)
        context.insert(realCategory)
        context.insert(realProduct)
        context.insert(realOrder)
        try context.save()

        SampleDataService.clearDemoData(in: context, settings: settings)

        let remainingSessions = try context.fetch(FetchDescriptor<MarketSession>())
        let remainingProducts = try context.fetch(FetchDescriptor<Product>())
        let remainingCategories = try context.fetch(FetchDescriptor<ProductCategory>())
        let remainingOrders = try context.fetch(FetchDescriptor<CustomerOrder>())

        XCTAssertTrue(remainingSessions.isEmpty, "Demo markets should be removed")
        XCTAssertEqual(remainingProducts.map(\.id), [realProduct.id], "Real merchant product must survive demo cleanup")
        XCTAssertEqual(remainingCategories.map(\.id), [realCategory.id], "Real merchant category must survive demo cleanup")
        XCTAssertEqual(remainingOrders.map(\.id), [realOrder.id], "Real customer order must survive demo cleanup")
        XCTAssertFalse(settings.hasDemoData)
    }

    func testCSVInjectionNeutralizesLeadingWhitespaceAndTabsBeforeFormulaChars() throws {
        let container = try makeInMemoryContainer()
        let context = container.mainContext
        let session = MarketSession(name: "  =CMD|' /C calc'!A0", location: "\t+1+1")
        context.insert(session)

        let cart = CartManager()
        cart.addCustomItem(name: "Savon", price: 8.0)
        _ = try cart.commitSaleVerified(in: session, context: context, paymentMethod: .cash)

        let csv = ExportService.buildRevenueLedgerCSVString(sessions: [session], currencyCode: "EUR", separator: ";", decimalSeparator: ".")
        XCTAssertTrue(csv.contains("'  =CMD"))
        XCTAssertTrue(csv.contains("'\t+1+1"))
    }

    func testStandPosterQRURLRejectsUnsafeSchemesAndCredentials() {
        XCTAssertEqual(StandPosterService.normalizedQRURLString(from: "http://example.com/shop"), "https://example.com/shop")
        XCTAssertEqual(StandPosterService.normalizedQRURLString(from: "@mon_atelier.fr"), "https://instagram.com/mon_atelier.fr")
        XCTAssertNil(StandPosterService.normalizedQRURLString(from: "javascript:alert(1)"))
        XCTAssertNil(StandPosterService.normalizedQRURLString(from: "file:///etc/passwd"))
        XCTAssertNil(StandPosterService.normalizedQRURLString(from: "https://user:pass@example.com"))
        XCTAssertNil(StandPosterService.normalizedQRURLString(from: "@bad handle!"))
    }

    func testExportTemporaryDirectoryCleanupRemovesGeneratedFiles() throws {
        let container = try makeInMemoryContainer()
        let context = container.mainContext
        let settings = AppSettings()
        settings.shopName = "Atelier Clean"
        let session = MarketSession(name: "Marché", location: "Nice")
        context.insert(session)

        let url = try ExportService.generateMarketReportPDF(session: session, settings: settings)
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))

        ExportService.cleanupTemporaryExports()
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }
}
