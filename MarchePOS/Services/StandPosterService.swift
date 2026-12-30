import CoreImage.CIFilterBuiltins
import Foundation
import UIKit

enum StandPosterStyle: String, CaseIterable, Identifiable {
    case atelier
    case minimal
    case botanical

    var id: String { rawValue }

    var localizedTitle: String {
        switch self {
        case .atelier: return String(localized: "poster.style.atelier")
        case .minimal: return String(localized: "poster.style.minimal")
        case .botanical: return String(localized: "poster.style.botanical")
        }
    }

    var paperColor: UIColor {
        switch self {
        case .atelier: return UIColor(red: 0.996, green: 0.976, blue: 0.953, alpha: 1) // Warm cream
        case .minimal: return .white
        case .botanical: return UIColor(red: 0.961, green: 0.973, blue: 0.953, alpha: 1) // Soft sage paper
        }
    }

    var accentColor: UIColor {
        switch self {
        case .atelier: return UIColor(red: 0.784, green: 0.306, blue: 0.196, alpha: 1) // Terracotta
        case .minimal: return UIColor(red: 0.11, green: 0.11, blue: 0.12, alpha: 1)   // Ink black
        case .botanical: return UIColor(red: 0.216, green: 0.431, blue: 0.302, alpha: 1) // Forest sage
        }
    }

    var inkColor: UIColor {
        switch self {
        case .atelier: return UIColor(red: 0.145, green: 0.094, blue: 0.075, alpha: 1)
        case .minimal: return UIColor(red: 0.08, green: 0.08, blue: 0.09, alpha: 1)
        case .botanical: return UIColor(red: 0.10, green: 0.15, blue: 0.12, alpha: 1)
        }
    }

    var mutedInkColor: UIColor {
        inkColor.withAlphaComponent(0.58)
    }

    var cardTintColor: UIColor {
        accentColor.withAlphaComponent(0.08)
    }
}

struct StandPosterOptions {
    var style: StandPosterStyle = .atelier
    var subtitle: String = ""
    var qrRawInput: String = ""
    var qrCaption: String = ""
    var includeBundles: Bool = true
    var showPaymentBadge: Bool = true
}

enum StandPosterService {
    private static let sharedCIContext = CIContext()

    /// Normalizes a raw handle or URL into a validated HTTPS URL string.
    /// Rejects non-HTTP(S) schemes (e.g. `javascript:`, `file:`) and embedded credentials.
    /// Example: `@atelier.camille` -> `https://instagram.com/atelier.camille`
    static func normalizedQRURLString(from raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains(where: { $0.isWhitespace || $0.isNewline }) else { return nil }
        if trimmed.hasPrefix("@") {
            let handle = String(trimmed.dropFirst())
            let allowedHandle = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "._-"))
            guard !handle.isEmpty,
                  handle.unicodeScalars.allSatisfy({ allowedHandle.contains($0) }) else { return nil }
            let candidate = "https://instagram.com/\(handle)"
            return URL(string: candidate) != nil ? candidate : nil
        }

        let candidate: String
        if let schemeRange = trimmed.range(of: "://") {
            let scheme = trimmed[..<schemeRange.lowerBound].lowercased()
            guard scheme == "https" || scheme == "http" else { return nil }
            let rest = trimmed[schemeRange.upperBound...]
            candidate = "https://\(rest)"
        } else {
            // Reject schemes without "://" such as javascript:, data:, tel:, file:
            if let colon = trimmed.firstIndex(of: ":"),
               let firstSlash = trimmed.firstIndex(of: "/") ?? trimmed.endIndex as String.Index?,
               colon < firstSlash,
               !trimmed[..<colon].contains(".") {
                return nil
            }
            candidate = "https://\(trimmed)"
        }

        guard let components = URLComponents(string: candidate),
              components.scheme == "https",
              components.user == nil,
              components.password == nil,
              let host = components.host,
              !host.isEmpty,
              host.contains(".") else {
            return nil
        }
        return components.url?.absoluteString
    }

    /// Generates a crisp, non-blurry QR Code `UIImage` using CoreImage.
    static func generateQRCode(from string: String, dimension: CGFloat = 240) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(string.utf8)
        filter.correctionLevel = "M"

        guard let outputImage = filter.outputImage else { return nil }
        let scale = max(1, floor(dimension / max(outputImage.extent.width, 1)))
        let scaled = outputImage.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        guard let cgImage = sharedCIContext.createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: cgImage)
    }

    /// Generates a print-ready A4 PDF price sheet with optional logo, bundle deals, and QR code.
    static func generatePosterPDF(
        products: [Product],
        settings: AppSettings,
        options: StandPosterOptions
    ) throws -> URL {
        let pageRect = CGRect(x: 0, y: 0, width: 595, height: 842) // A4 at 72 dpi
        let margin: CGFloat = 42
        let style = options.style
        let activeProducts = products.filter { $0.isPermanent && $0.isActive }

        // Group products by category while preserving order
        var grouped: [(title: String, items: [Product])] = []
        var uncategorized: [Product] = []
        var byCatID: [UUID: (title: String, items: [Product])] = [:]
        var catOrder: [UUID] = []

        for product in activeProducts {
            if let cat = product.category {
                if byCatID[cat.id] == nil {
                    byCatID[cat.id] = (cat.name, [product])
                    catOrder.append(cat.id)
                } else {
                    byCatID[cat.id]?.items.append(product)
                }
            } else {
                uncategorized.append(product)
            }
        }
        for id in catOrder {
            if let entry = byCatID[id] { grouped.append(entry) }
        }
        if !uncategorized.isEmpty {
            let fallbackTitle = grouped.isEmpty
                ? String(localized: "poster.defaultSectionTitle")
                : String(localized: "poster.otherSectionTitle")
            grouped.append((fallbackTitle, uncategorized))
        }

        let qrString = normalizedQRURLString(from: options.qrRawInput)
        let qrImage = qrString.flatMap { generateQRCode(from: $0, dimension: 240) }

        let renderer = UIGraphicsPDFRenderer(bounds: pageRect)
        let data = renderer.pdfData { ctx in
            let centerParagraph = NSMutableParagraphStyle()
            centerParagraph.alignment = .center
            let contentWidth = pageRect.width - margin * 2
            let footerHeight: CGFloat = qrImage != nil ? 122 : 60
            let maxContentY = pageRect.height - footerHeight - 24

            func drawPageChrome(isFirstPage: Bool) -> CGFloat {
                ctx.beginPage()
                let cg = ctx.cgContext

                // Paper background
                style.paperColor.setFill()
                cg.fill(pageRect)

                // Subtle double editorial frame
                let outerFrame = pageRect.insetBy(dx: 22, dy: 22)
                style.accentColor.withAlphaComponent(0.28).setStroke()
                let framePath = UIBezierPath(roundedRect: outerFrame, cornerRadius: 16)
                framePath.lineWidth = 1.5
                framePath.stroke()

                var y: CGFloat = 44

                if isFirstPage {
                    // Optional Shop Logo centered
                    if let logoData = settings.shopLogoData, let logo = UIImage(data: logoData) {
                        let logoSize: CGFloat = 54
                        let logoRect = CGRect(
                            x: (pageRect.width - logoSize) / 2,
                            y: y,
                            width: logoSize,
                            height: logoSize
                        )
                        cg.saveGState()
                        UIBezierPath(roundedRect: logoRect, cornerRadius: 14).addClip()
                        logo.draw(in: logoRect)
                        cg.restoreGState()
                        y += logoSize + 10
                    }

                    let titleAttrs: [NSAttributedString.Key: Any] = [
                        .font: UIFont.systemFont(ofSize: 28, weight: .heavy),
                        .foregroundColor: style.inkColor,
                        .paragraphStyle: centerParagraph
                    ]
                    let titleRect = CGRect(x: margin, y: y, width: contentWidth, height: 36)
                    settings.displayShopName.draw(in: titleRect, withAttributes: titleAttrs)
                    y += 36

                    let subtitleText = options.subtitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        ? String(localized: "poster.defaultSubtitle")
                        : options.subtitle
                    let subAttrs: [NSAttributedString.Key: Any] = [
                        .font: UIFont.systemFont(ofSize: 12, weight: .medium),
                        .foregroundColor: style.mutedInkColor,
                        .paragraphStyle: centerParagraph
                    ]
                    subtitleText.draw(
                        in: CGRect(x: margin, y: y, width: contentWidth, height: 18),
                        withAttributes: subAttrs
                    )
                    y += 22
                } else {
                    let contAttrs: [NSAttributedString.Key: Any] = [
                        .font: UIFont.systemFont(ofSize: 18, weight: .bold),
                        .foregroundColor: style.inkColor,
                        .paragraphStyle: centerParagraph
                    ]
                    settings.displayShopName.draw(
                        in: CGRect(x: margin, y: y, width: contentWidth, height: 24),
                        withAttributes: contAttrs
                    )
                    y += 28
                }

                // Accent divider line
                style.accentColor.setFill()
                UIBezierPath(roundedRect: CGRect(x: (pageRect.width - 72) / 2, y: y, width: 72, height: 3), cornerRadius: 1.5).fill()
                y += 20

                // Bottom Footer Card (QR Code + Payment info) on every page
                let footerTop = pageRect.height - footerHeight - 16
                let footerRect = CGRect(x: margin, y: footerTop, width: contentWidth, height: footerHeight - 24)

                if let qrImage {
                    style.cardTintColor.setFill()
                    UIBezierPath(roundedRect: footerRect, cornerRadius: 14).fill()

                    let qrSize: CGFloat = 74
                    let qrRect = CGRect(
                        x: footerRect.minX + 14,
                        y: footerRect.midY - qrSize / 2,
                        width: qrSize,
                        height: qrSize
                    )
                    UIColor.white.setFill()
                    UIBezierPath(roundedRect: qrRect.insetBy(dx: -4, dy: -4), cornerRadius: 8).fill()
                    qrImage.draw(in: qrRect)

                    let textX = qrRect.maxX + 18
                    let textWidth = footerRect.maxX - textX - 14
                    let caption = options.qrCaption.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        ? String(localized: "poster.defaultQRCaption")
                        : options.qrCaption

                    caption.draw(
                        in: CGRect(x: textX, y: footerRect.minY + 18, width: textWidth, height: 22),
                        withAttributes: [
                            .font: UIFont.systemFont(ofSize: 13.5, weight: .bold),
                            .foregroundColor: style.inkColor
                        ]
                    )

                    let cleanDisplayLink = options.qrRawInput.trimmingCharacters(in: .whitespacesAndNewlines)
                    cleanDisplayLink.draw(
                        in: CGRect(x: textX, y: footerRect.minY + 40, width: textWidth, height: 18),
                        withAttributes: [
                            .font: UIFont.systemFont(ofSize: 11, weight: .medium),
                            .foregroundColor: style.accentColor
                        ]
                    )

                    if options.showPaymentBadge {
                        String(localized: "poster.paymentMethodsHint").draw(
                            in: CGRect(x: textX, y: footerRect.minY + 62, width: textWidth, height: 16),
                            withAttributes: [
                                .font: UIFont.systemFont(ofSize: 10, weight: .medium),
                                .foregroundColor: style.mutedInkColor
                            ]
                        )
                    }
                } else if options.showPaymentBadge {
                    String(localized: "poster.paymentMethodsHint").draw(
                        in: CGRect(x: margin, y: footerTop + 8, width: contentWidth, height: 18),
                        withAttributes: [
                            .font: UIFont.systemFont(ofSize: 11, weight: .semibold),
                            .foregroundColor: style.mutedInkColor,
                            .paragraphStyle: centerParagraph
                        ]
                    )
                }

                // Discreet Kiosko brand watermark at bottom edge
                let watermarkAttrs: [NSAttributedString.Key: Any] = [
                    .font: UIFont.systemFont(ofSize: 8.5, weight: .medium),
                    .foregroundColor: style.mutedInkColor.withAlphaComponent(0.45),
                    .paragraphStyle: centerParagraph
                ]
                String(localized: "poster.watermark").draw(
                    in: CGRect(x: margin, y: pageRect.height - 34, width: contentWidth, height: 12),
                    withAttributes: watermarkAttrs
                )

                return y
            }

            // Layout: 1 column up to 11 items, 2 columns when more
            let useTwoColumns = activeProducts.count > 11
            let colGap: CGFloat = 24
            let colWidth = useTwoColumns ? (contentWidth - colGap) / 2 : contentWidth

            let sectionAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: useTwoColumns ? 11.5 : 13, weight: .bold),
                .foregroundColor: style.accentColor
            ]
            let itemNameAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: useTwoColumns ? 11 : 13, weight: .semibold),
                .foregroundColor: style.inkColor
            ]
            let rightAlign = NSMutableParagraphStyle()
            rightAlign.alignment = .right
            let priceAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.monospacedDigitSystemFont(ofSize: useTwoColumns ? 11.5 : 13.5, weight: .bold),
                .foregroundColor: style.accentColor,
                .paragraphStyle: rightAlign
            ]
            let bundleAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: useTwoColumns ? 9.5 : 10.5, weight: .semibold),
                .foregroundColor: style.accentColor
            ]

            var startY = drawPageChrome(isFirstPage: true)
            var colIndex = 0
            var colY = startY

            func advanceColumnOrPage(neededHeight: CGFloat) {
                guard colY + neededHeight > maxContentY else { return }
                if useTwoColumns && colIndex == 0 {
                    colIndex = 1
                    colY = startY
                } else {
                    startY = drawPageChrome(isFirstPage: false)
                    colIndex = 0
                    colY = startY
                }
            }

            for group in grouped {
                advanceColumnOrPage(neededHeight: 46)

                let colX = margin + CGFloat(colIndex) * (colWidth + colGap)
                group.title.uppercased().draw(
                    in: CGRect(x: colX, y: colY, width: colWidth, height: 18),
                    withAttributes: sectionAttrs
                )
                colY += 18

                style.accentColor.withAlphaComponent(0.22).setFill()
                ctx.cgContext.fill(CGRect(x: colX, y: colY, width: colWidth, height: 1))
                colY += 8

                for product in group.items {
                    let hasBundle = options.includeBundles && product.hasBundleDeal
                    let rowHeight: CGFloat = hasBundle ? (useTwoColumns ? 32 : 38) : (useTwoColumns ? 22 : 27)

                    advanceColumnOrPage(neededHeight: rowHeight)

                    let x = margin + CGFloat(colIndex) * (colWidth + colGap)
                    let displayTitle = product.emoji.isEmpty ? product.name : "\(product.emoji) \(product.name)"
                    let priceWidth: CGFloat = 78

                    displayTitle.draw(
                        in: CGRect(x: x, y: colY, width: colWidth - priceWidth - 6, height: 18),
                        withAttributes: itemNameAttrs
                    )
                    settings.formatCurrency(product.price).draw(
                        in: CGRect(x: x + colWidth - priceWidth, y: colY, width: priceWidth, height: 18),
                        withAttributes: priceAttrs
                    )

                    if hasBundle {
                        let dealText = "★ " + String(
                            format: String(localized: "product.bundleBadge"),
                            product.bundleQuantity,
                            settings.formatCurrency(product.bundlePrice)
                        )
                        let pillRect = CGRect(x: x, y: colY + (useTwoColumns ? 15 : 18), width: colWidth * 0.78, height: 15)
                        style.cardTintColor.setFill()
                        UIBezierPath(roundedRect: pillRect, cornerRadius: 5).fill()
                        dealText.draw(
                            in: pillRect.insetBy(dx: 6, dy: 1),
                            withAttributes: bundleAttrs
                        )
                    }

                    colY += rowHeight
                }
                colY += 10
            }
        }

        let safeName = ExportService.sanitizeFilename(settings.displayShopName)
        let prefix = String(localized: "export.filePrefix.poster")
        let url = try ExportService.exportDirectory().appendingPathComponent("\(prefix)_\(safeName).pdf")
        try data.write(to: url, options: [.atomic, .completeFileProtection])
        return url
    }
}
