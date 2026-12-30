import Foundation
import UIKit

enum ExportService {
    // Explicit print-safe light-paper colors so PDFs never render white-on-white in iOS Dark Mode.
    private static let pdfPaper = UIColor.white
    private static let pdfInk = UIColor(white: 0.10, alpha: 1.0)
    private static let pdfSecondary = UIColor(white: 0.40, alpha: 1.0)
    private static let pdfTertiary = UIColor(white: 0.55, alpha: 1.0)
    private static let pdfDivider = UIColor(white: 0.84, alpha: 1.0)
    private static let pdfGreen = UIColor(red: 0.11, green: 0.54, blue: 0.25, alpha: 1.0)
    private static let pdfRed = UIColor(red: 0.78, green: 0.17, blue: 0.20, alpha: 1.0)
    private static let exportFolderName = "KioskoExports"

    /// Dedicated temp directory for generated PDF/CSV/PNG exports, automatically purged on launch.
    static func exportDirectory() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(exportFolderName, isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    /// Removes abandoned temporary exports containing sensitive sales/business information.
    static func cleanupTemporaryExports() {
        let fm = FileManager.default
        let tmp = fm.temporaryDirectory
        let exportDir = tmp.appendingPathComponent(exportFolderName, isDirectory: true)
        if fm.fileExists(atPath: exportDir.path) {
            try? fm.removeItem(at: exportDir)
        }
        let legacyPrefixes = [
            "Bilan_", "Summary_", "Recu_", "Receipt_",
            "Livre_Recettes_", "Sales_Ledger_", "Tarifs_", "Price_Sign_", "Story_Kiosko_"
        ]
        if let entries = try? fm.contentsOfDirectory(at: tmp, includingPropertiesForKeys: nil) {
            for file in entries where legacyPrefixes.contains(where: { file.lastPathComponent.hasPrefix($0) }) {
                try? fm.removeItem(at: file)
            }
        }
    }

    // MARK: - 1. Market Summary Report PDF

    static func generateMarketReportPDF(
        session: MarketSession,
        settings: AppSettings
    ) throws -> URL {
        let pageRect = CGRect(x: 0, y: 0, width: 595.2, height: 841.8) // A4
        let renderer = UIGraphicsPDFRenderer(bounds: pageRect)

        let margin: CGFloat = 42
        let contentWidth = pageRect.width - margin * 2
        let accentUIColor = UIColor(settings.accentPalette.primaryColor)

        let data = renderer.pdfData { context in
            func drawFooter() {
                let footerY = pageRect.height - 38
                drawDivider(at: footerY - 8, margin: margin, width: contentWidth, in: context.cgContext)
                var footerText = "Kiosko · \(settings.displayShopName)"
                if !settings.siretOrBusinessID.isEmpty {
                    footerText += " · \(settings.siretOrBusinessID)"
                }
                if settings.showVatExemptionMention {
                    footerText += " · \(String(localized: "legal.vatExemptShort"))"
                }
                footerText.draw(
                    in: CGRect(x: margin, y: footerY, width: contentWidth, height: 18),
                    withAttributes: [
                        .font: UIFont.systemFont(ofSize: 9),
                        .foregroundColor: pdfTertiary
                    ]
                )
            }

            func startNewPage() {
                context.beginPage()
                context.cgContext.setFillColor(pdfPaper.cgColor)
                context.cgContext.fill(pageRect)
                drawFooter()
            }

            startNewPage()
            var y: CGFloat = margin

            // Header
            let shopAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 12, weight: .semibold),
                .foregroundColor: accentUIColor
            ]
            settings.displayShopName.uppercased().draw(at: CGPoint(x: margin, y: y), withAttributes: shopAttrs)
            y += 18

            let titleAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 24, weight: .bold),
                .foregroundColor: pdfInk
            ]
            String(localized: "export.pdf.title").draw(at: CGPoint(x: margin, y: y), withAttributes: titleAttrs)
            y += 32

            let subAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 13, weight: .medium),
                .foregroundColor: pdfSecondary
            ]
            let dateStr = session.date.formatted(date: .long, time: .shortened)
            let subtitle = session.location.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? "\(session.name) — \(dateStr)"
                : "\(session.name) · \(session.location) — \(dateStr)"
            subtitle.draw(in: CGRect(x: margin, y: y, width: contentWidth, height: 22), withAttributes: subAttrs)
            y += 28

            drawDivider(at: y, margin: margin, width: contentWidth, in: context.cgContext)
            y += 18

            // Financial Hero Box
            let heroRect = CGRect(x: margin, y: y, width: contentWidth, height: 86)
            context.cgContext.setFillColor(accentUIColor.withAlphaComponent(0.08).cgColor)
            let heroPath = UIBezierPath(roundedRect: heroRect, cornerRadius: 12)
            heroPath.fill()

            let colWidth = contentWidth / 3
            drawMetric(
                label: String(localized: "market.grossRevenue"),
                value: settings.formatCurrency(session.grossRevenue),
                at: CGPoint(x: margin + 16, y: y + 16),
                accent: pdfInk
            )
            drawMetric(
                label: String(localized: "market.totalCosts"),
                value: settings.formatCurrency(session.totalExpenses + session.totalCostOfGoods),
                at: CGPoint(x: margin + colWidth + 10, y: y + 16),
                accent: pdfSecondary
            )
            drawMetric(
                label: String(localized: "market.netProfit"),
                value: settings.formatCurrency(session.netProfit),
                at: CGPoint(x: margin + colWidth * 2 + 4, y: y + 16),
                accent: session.netProfit >= 0 ? pdfGreen : pdfRed
            )
            y += 104

            // Secondary KPIs
            let kpis: [(String, String)] = [
                (String(localized: "market.salesCount"), "\(session.salesCount)"),
                (String(localized: "market.avgBasket"), settings.formatCurrency(session.averageBasket)),
                (String(localized: "market.duration"), session.durationFormatted),
                (String(localized: "market.boothFee"), settings.formatCurrency(session.boothFee))
            ]
            let kpiCol = contentWidth / CGFloat(kpis.count)
            for (idx, item) in kpis.enumerated() {
                drawSmallMetric(
                    label: item.0,
                    value: item.1,
                    at: CGPoint(x: margin + CGFloat(idx) * kpiCol, y: y)
                )
            }
            y += 48

            drawDivider(at: y, margin: margin, width: contentWidth, in: context.cgContext)
            y += 18

            // Payment Breakdown
            drawSectionHeader(String(localized: "export.pdf.payments"), at: CGPoint(x: margin, y: y))
            y += 22

            let payments: [(String, Double)] = [
                (PaymentMethod.cash.localizedTitle, session.cashTotal),
                (PaymentMethod.card.localizedTitle, session.cardTotal),
                (PaymentMethod.check.localizedTitle, session.checkTotal),
                (PaymentMethod.transfer.localizedTitle, session.transferTotal)
            ].filter { $0.1 > 0 || $0.0 == PaymentMethod.cash.localizedTitle || $0.0 == PaymentMethod.card.localizedTitle }

            for (label, amount) in payments {
                drawKeyValueRow(
                    left: label,
                    right: settings.formatCurrency(amount),
                    y: y,
                    margin: margin,
                    width: contentWidth
                )
                y += 20
            }

            if session.startingCash > 0 {
                y += 4
                drawKeyValueRow(
                    left: String(localized: "market.expectedCashDrawer"),
                    right: settings.formatCurrency(session.expectedCashInDrawer),
                    y: y,
                    margin: margin,
                    width: contentWidth,
                    bold: true
                )
                y += 22
            }

            y += 10
            drawDivider(at: y, margin: margin, width: contentWidth, in: context.cgContext)
            y += 18

            // Top Products Table
            drawSectionHeader(String(localized: "export.pdf.products"), at: CGPoint(x: margin, y: y))
            y += 22

            let breakdown = session.productBreakdown()
            if breakdown.isEmpty {
                String(localized: "market.noSalesYet").draw(
                    at: CGPoint(x: margin, y: y),
                    withAttributes: [.font: UIFont.systemFont(ofSize: 12), .foregroundColor: pdfSecondary]
                )
                y += 20
            } else {
                for row in breakdown {
                    if y > pageRect.height - 90 {
                        startNewPage()
                        y = margin
                    }
                    let left = "\(row.quantity)×  \(row.name)"
                    drawKeyValueRow(
                        left: left,
                        right: settings.formatCurrency(row.revenue),
                        y: y,
                        margin: margin,
                        width: contentWidth
                    )
                    y += 19
                }
                if session.totalDiscounts > 0.001 {
                    if y > pageRect.height - 90 {
                        startNewPage()
                        y = margin
                    }
                    drawKeyValueRow(
                        left: String(localized: "export.pdf.discounts"),
                        right: "− \(settings.formatCurrency(session.totalDiscounts))",
                        y: y,
                        margin: margin,
                        width: contentWidth,
                        rightColor: UIColor(red: 0.78, green: 0.31, blue: 0.20, alpha: 1.0)
                    )
                    y += 19
                }
            }

            // Stock Summary if tracked
            let trackedStock = session.safeStockEntries.filter { $0.broughtQuantity > 0 }
            if !trackedStock.isEmpty {
                y += 14
                if y > pageRect.height - 140 {
                    startNewPage()
                    y = margin
                }
                drawDivider(at: y, margin: margin, width: contentWidth, in: context.cgContext)
                y += 18
                drawSectionHeader(String(localized: "export.pdf.stock"), at: CGPoint(x: margin, y: y))
                y += 22

                for entry in trackedStock {
                    if y > pageRect.height - 80 {
                        startNewPage()
                        y = margin
                    }
                    let right = "\(entry.soldQuantity)/\(entry.broughtQuantity) (\(String(localized: "stock.remainingShort")): \(entry.remainingQuantity))"
                    drawKeyValueRow(
                        left: entry.productName,
                        right: right,
                        y: y,
                        margin: margin,
                        width: contentWidth
                    )
                    y += 19
                }
            }
        }

        let safeName = sanitizeFilename(session.name)
        let prefix = String(localized: "export.filePrefix.summary")
        let url = try exportDirectory()
            .appendingPathComponent("\(prefix)_\(safeName).pdf")
        try data.write(to: url, options: [.atomic, .completeFileProtection])
        return url
    }

    // MARK: - 2. Customer Receipt PDF

    static func generateReceiptPDF(sale: Sale, settings: AppSettings) throws -> URL {
        let width: CGFloat = 320
        var estimatedHeight: CGFloat = 180 + CGFloat(sale.safeLines.count) * 22
        if sale.isCancelled { estimatedHeight += 36 }
        if !settings.siretOrBusinessID.isEmpty { estimatedHeight += 18 }
        if sale.discountAmount > 0 { estimatedHeight += 20 }
        if let received = sale.cashReceived, sale.changeGiven != nil, received > 0 { estimatedHeight += 22 }
        if settings.showVatExemptionMention { estimatedHeight += 40 }
        estimatedHeight += 44 // thanks + bottom breathing room

        let pageRect = CGRect(x: 0, y: 0, width: width, height: max(360, estimatedHeight))
        let renderer = UIGraphicsPDFRenderer(bounds: pageRect)
        let margin: CGFloat = 22
        let contentWidth = width - margin * 2

        let data = renderer.pdfData { context in
            context.beginPage()
            context.cgContext.setFillColor(pdfPaper.cgColor)
            context.cgContext.fill(pageRect)
            var y: CGFloat = 24

            let centered = NSMutableParagraphStyle()
            centered.alignment = .center

            if sale.isCancelled {
                let bannerRect = CGRect(x: margin, y: y, width: contentWidth, height: 24)
                context.cgContext.setFillColor(pdfRed.withAlphaComponent(0.14).cgColor)
                UIBezierPath(roundedRect: bannerRect, cornerRadius: 6).fill()
                String(localized: "export.receipt.cancelledBanner").uppercased().draw(
                    in: CGRect(x: margin, y: y + 5, width: contentWidth, height: 16),
                    withAttributes: [
                        .font: UIFont.systemFont(ofSize: 11, weight: .bold),
                        .foregroundColor: pdfRed,
                        .paragraphStyle: centered
                    ]
                )
                y += 32
            }

            settings.displayShopName.draw(
                in: CGRect(x: margin, y: y, width: contentWidth, height: 24),
                withAttributes: [
                    .font: UIFont.systemFont(ofSize: 17, weight: .bold),
                    .foregroundColor: pdfInk,
                    .paragraphStyle: centered
                ]
            )
            y += 24

            if !settings.siretOrBusinessID.isEmpty {
                settings.siretOrBusinessID.draw(
                    in: CGRect(x: margin, y: y, width: contentWidth, height: 16),
                    withAttributes: [
                        .font: UIFont.systemFont(ofSize: 10),
                        .foregroundColor: pdfSecondary,
                        .paragraphStyle: centered
                    ]
                )
                y += 16
            }

            let meta = "\(sale.receiptNumber) · \(sale.timestamp.formatted(date: .abbreviated, time: .shortened))"
            meta.draw(
                in: CGRect(x: margin, y: y, width: contentWidth, height: 16),
                withAttributes: [
                    .font: UIFont.systemFont(ofSize: 10),
                    .foregroundColor: pdfSecondary,
                    .paragraphStyle: centered
                ]
            )
            y += 24

            drawDivider(at: y, margin: margin, width: contentWidth, in: context.cgContext)
            y += 14

            for line in sale.safeLines {
                drawKeyValueRow(
                    left: "\(line.quantity)× \(line.productName)",
                    right: settings.formatCurrency(line.subtotal),
                    y: y,
                    margin: margin,
                    width: contentWidth,
                    fontSize: 12
                )
                y += 20
            }

            if sale.discountAmount > 0 {
                drawKeyValueRow(
                    left: String(localized: "cart.discount"),
                    right: "-\(settings.formatCurrency(sale.discountAmount))",
                    y: y,
                    margin: margin,
                    width: contentWidth,
                    fontSize: 11
                )
                y += 18
            }

            y += 6
            drawDivider(at: y, margin: margin, width: contentWidth, in: context.cgContext)
            y += 12

            drawKeyValueRow(
                left: String(localized: "cart.total"),
                right: settings.formatCurrency(sale.total),
                y: y,
                margin: margin,
                width: contentWidth,
                bold: true,
                fontSize: 15
            )
            y += 24

            drawKeyValueRow(
                left: String(localized: "checkout.paymentMethod"),
                right: sale.paymentMethod.localizedTitle,
                y: y,
                margin: margin,
                width: contentWidth,
                fontSize: 11
            )
            y += 20

            if let received = sale.cashReceived, let change = sale.changeGiven, received > 0 {
                drawKeyValueRow(
                    left: String(localized: "checkout.changeGiven"),
                    right: settings.formatCurrency(change),
                    y: y,
                    margin: margin,
                    width: contentWidth,
                    fontSize: 11
                )
                y += 20
            }

            if settings.showVatExemptionMention {
                y += 10
                String(localized: "legal.vatExemptShort").draw(
                    in: CGRect(x: margin, y: y, width: contentWidth, height: 28),
                    withAttributes: [
                        .font: UIFont.systemFont(ofSize: 9.5),
                        .foregroundColor: pdfSecondary,
                        .paragraphStyle: centered
                    ]
                )
                y += 28
            }

            String(localized: "export.receipt.thanks").draw(
                in: CGRect(x: margin, y: y + 6, width: contentWidth, height: 18),
                withAttributes: [
                    .font: UIFont.systemFont(ofSize: 11, weight: .medium),
                    .foregroundColor: pdfInk,
                    .paragraphStyle: centered
                ]
            )
        }

        let safeCode = sanitizeFilename(sale.receiptNumber.isEmpty ? sale.id.uuidString : sale.receiptNumber)
        let prefix = String(localized: "export.filePrefix.receipt")
        let url = try exportDirectory()
            .appendingPathComponent("\(prefix)_\(safeCode).pdf")
        try data.write(to: url, options: [.atomic, .completeFileProtection])
        return url
    }

    // MARK: - 3. URSSAF / Accounting Revenue Ledger CSV

    /// Generates a chronological revenue ledger CSV ("Livre de recettes") compatible with Excel/Numbers.
    static func buildRevenueLedgerCSVString(
        sessions: [MarketSession],
        currencyCode: String,
        separator: String? = nil,
        decimalSeparator: String = Locale.current.decimalSeparator ?? ","
    ) -> String {
        let effectiveSeparator = separator ?? (decimalSeparator == "," ? ";" : ",")

        let header = [
            String(localized: "export.csv.date"),
            String(localized: "export.csv.time"),
            String(localized: "export.csv.reference"),
            String(localized: "export.csv.market"),
            String(localized: "export.csv.location"),
            String(localized: "export.csv.detail"),
            String(localized: "export.csv.paymentMethod"),
            "\(String(localized: "export.csv.amount"))_\(currencyCode)",
            String(localized: "export.csv.discount"),
            String(localized: "export.csv.status")
        ].joined(separator: effectiveSeparator)

        let posix = Locale(identifier: "en_US_POSIX")
        let dateFormatter = DateFormatter()
        dateFormatter.locale = posix
        dateFormatter.dateFormat = "yyyy-MM-dd"
        let timeFormatter = DateFormatter()
        timeFormatter.locale = posix
        timeFormatter.dateFormat = "HH:mm"

        let allSales = sessions
            .flatMap { session in
                session.safeSales.map { (session: session, sale: $0) }
            }
            .sorted { $0.sale.timestamp < $1.sale.timestamp }

        var rows: [String] = [header]
        for entry in allSales {
            let sale = entry.sale
            let amountStr = formatCSVAmount(sale.isCancelled ? 0.0 : sale.total, decimalSeparator: decimalSeparator)
            let discountStr = formatCSVAmount(sale.isCancelled ? 0.0 : sale.discountAmount, decimalSeparator: decimalSeparator)
            let status: String
            if sale.isCancelled {
                let cancelledTag = String(localized: "export.csv.statusCancelled")
                status = sale.cancelReason.isEmpty ? cancelledTag : "\(cancelledTag) (\(sale.cancelReason))"
            } else {
                status = String(localized: "export.csv.statusValid")
            }

            let fields = [
                dateFormatter.string(from: sale.timestamp),
                timeFormatter.string(from: sale.timestamp),
                csvEscape(sale.receiptNumber, separator: effectiveSeparator),
                csvEscape(entry.session.name, separator: effectiveSeparator),
                csvEscape(entry.session.location, separator: effectiveSeparator),
                csvEscape(sale.summaryText, separator: effectiveSeparator),
                csvEscape(sale.paymentMethod.localizedTitle, separator: effectiveSeparator),
                amountStr,
                discountStr,
                csvEscape(status, separator: effectiveSeparator)
            ]
            rows.append(fields.joined(separator: effectiveSeparator))
        }

        // UTF-8 BOM for clean accent rendering in Excel
        return "\u{FEFF}" + rows.joined(separator: "\n")
    }

    private static func formatCSVAmount(_ value: Double, decimalSeparator: String) -> String {
        let raw = String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), value)
        guard decimalSeparator != "." else { return raw }
        return raw.replacingOccurrences(of: ".", with: decimalSeparator)
    }

    static func exportRevenueLedgerCSV(
        sessions: [MarketSession],
        currencyCode: String,
        fileNamePrefix: String? = nil
    ) throws -> URL {
        let content = buildRevenueLedgerCSVString(sessions: sessions, currencyCode: currencyCode)
        let dateFormatter = DateFormatter()
        dateFormatter.locale = Locale(identifier: "en_US_POSIX")
        dateFormatter.dateFormat = "yyyy-MM-dd"
        let prefix = fileNamePrefix ?? String(localized: "export.filePrefix.ledger")
        let url = try exportDirectory()
            .appendingPathComponent("\(sanitizeFilename(prefix))_\(dateFormatter.string(from: Date())).csv")
        guard let data = content.data(using: .utf8) else {
            throw CocoaError(.fileWriteInapplicableStringEncoding)
        }
        try data.write(to: url, options: [.atomic, .completeFileProtection])
        return url
    }

    // MARK: - Private PDF Helpers

    private static func drawDivider(at y: CGFloat, margin: CGFloat, width: CGFloat, in ctx: CGContext) {
        ctx.setStrokeColor(pdfDivider.cgColor)
        ctx.setLineWidth(0.75)
        ctx.move(to: CGPoint(x: margin, y: y))
        ctx.addLine(to: CGPoint(x: margin + width, y: y))
        ctx.strokePath()
    }

    private static func drawSectionHeader(_ text: String, at point: CGPoint) {
        text.uppercased().draw(
            at: point,
            withAttributes: [
                .font: UIFont.systemFont(ofSize: 10.5, weight: .bold),
                .foregroundColor: pdfSecondary
            ]
        )
    }

    private static func drawMetric(label: String, value: String, at point: CGPoint, accent: UIColor) {
        label.uppercased().draw(
            at: point,
            withAttributes: [
                .font: UIFont.systemFont(ofSize: 9.5, weight: .semibold),
                .foregroundColor: pdfSecondary
            ]
        )
        value.draw(
            at: CGPoint(x: point.x, y: point.y + 18),
            withAttributes: [
                .font: UIFont.systemFont(ofSize: 21, weight: .bold),
                .foregroundColor: accent
            ]
        )
    }

    private static func drawSmallMetric(label: String, value: String, at point: CGPoint) {
        label.draw(
            at: point,
            withAttributes: [
                .font: UIFont.systemFont(ofSize: 10),
                .foregroundColor: pdfSecondary
            ]
        )
        value.draw(
            at: CGPoint(x: point.x, y: point.y + 15),
            withAttributes: [
                .font: UIFont.systemFont(ofSize: 14, weight: .semibold),
                .foregroundColor: pdfInk
            ]
        )
    }

    private static func drawKeyValueRow(
        left: String,
        right: String,
        y: CGFloat,
        margin: CGFloat,
        width: CGFloat,
        bold: Bool = false,
        fontSize: CGFloat = 12,
        rightColor: UIColor? = nil
    ) {
        let font = UIFont.systemFont(ofSize: fontSize, weight: bold ? .bold : .regular)
        let rightStyle = NSMutableParagraphStyle()
        rightStyle.alignment = .right

        left.draw(
            in: CGRect(x: margin, y: y, width: width * 0.65, height: 18),
            withAttributes: [.font: font, .foregroundColor: pdfInk]
        )
        right.draw(
            in: CGRect(x: margin + width * 0.65, y: y, width: width * 0.35, height: 18),
            withAttributes: [.font: font, .foregroundColor: rightColor ?? pdfInk, .paragraphStyle: rightStyle]
        )
    }

    private static func csvEscape(_ value: String, separator: String) -> String {
        var safe = value
        // Neutralize spreadsheet formula injection even when preceded by whitespace/tabs/newlines.
        let firstSignificant = safe.first(where: { !$0.isWhitespace && !$0.isNewline })
        if let first = firstSignificant, first == "=" || first == "+" || first == "-" || first == "@" {
            safe = "'" + safe
        }
        if safe.contains(separator) || safe.contains("\"") || safe.contains("\n") || safe.contains("\r") {
            return "\"\(safe.replacingOccurrences(of: "\"", with: "\"\""))\""
        }
        return safe
    }

    static func sanitizeFilename(_ raw: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        let cleaned = raw
            .folding(options: .diacriticInsensitive, locale: .current)
            .components(separatedBy: allowed.inverted)
            .filter { !$0.isEmpty }
            .joined(separator: "_")
        return cleaned.isEmpty ? "Marche" : cleaned
    }
}
