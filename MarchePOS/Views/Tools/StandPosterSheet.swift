import SwiftData
import SwiftUI

struct StandPosterSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppSettings.self) private var settings

    @Query(
        filter: #Predicate<Product> { $0.isPermanent && $0.isActive },
        sort: [SortDescriptor(\Product.sortOrder), SortDescriptor(\Product.name)]
    )
    private var activeProducts: [Product]

    @State private var style: StandPosterStyle = .atelier
    @State private var subtitle = ""
    @State private var qrLink = ""
    @State private var qrCaption = ""
    @State private var includeBundles = true
    @State private var showPaymentBadge = true
    @State private var sharePayload: SharePayload? = nil

    private var previewQRImage: UIImage? {
        guard let normalized = StandPosterService.normalizedQRURLString(from: qrLink) else { return nil }
        return StandPosterService.generateQRCode(from: normalized, dimension: 160)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    // Live miniature A4 poster preview
                    posterPreviewCard

                    // Style selector
                    Picker(String(localized: "poster.styleLabel"), selection: $style) {
                        ForEach(StandPosterStyle.allCases) { item in
                            Text(item.localizedTitle).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)

                    // Customization card
                    VStack(alignment: .leading, spacing: 14) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("poster.subtitleLabel")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                            TextField(String(localized: "poster.defaultSubtitle"), text: $subtitle)
                                .padding(12)
                                .background(Color(.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
                        }

                        VStack(alignment: .leading, spacing: 6) {
                            Text("poster.qrLinkLabel")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                            TextField(String(localized: "poster.qrLinkPlaceholder"), text: $qrLink)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .keyboardType(.URL)
                                .padding(12)
                                .background(Color(.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
                            Text("poster.qrLinkHint")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }

                        if !qrLink.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("poster.qrCaptionLabel")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                TextField(String(localized: "poster.defaultQRCaption"), text: $qrCaption)
                                    .padding(12)
                                    .background(Color(.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
                            }
                        }

                        Toggle(String(localized: "poster.includeBundles"), isOn: $includeBundles)
                            .font(.subheadline)
                        Toggle(String(localized: "poster.showPaymentBadge"), isOn: $showPaymentBadge)
                            .font(.subheadline)
                    }
                    .padding(16)
                    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))

                    // Primary Share / Print CTA
                    Button {
                        settings.posterQRLink = qrLink
                        settings.posterQRLabel = qrCaption
                        let opts = StandPosterOptions(
                            style: style,
                            subtitle: subtitle,
                            qrRawInput: qrLink,
                            qrCaption: qrCaption,
                            includeBundles: includeBundles,
                            showPaymentBadge: showPaymentBadge
                        )
                        if let url = try? StandPosterService.generatePosterPDF(
                            products: activeProducts,
                            settings: settings,
                            options: opts
                        ) {
                            HapticService.success(enabled: settings.hapticsEnabled)
                            sharePayload = SharePayload(url: url)
                        }
                    } label: {
                        Label("poster.exportButton", systemImage: "printer.fill")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 16)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(settings.accentPalette.primaryColor)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .disabled(activeProducts.isEmpty)
                }
                .padding(18)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("poster.title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("common.close") { dismiss() }
                }
            }
            .sheet(item: $sharePayload) { payload in
                ActivityShareSheet(items: [payload.url])
            }
            .onAppear {
                qrLink = settings.posterQRLink
                qrCaption = settings.posterQRLabel
            }
        }
    }

    private var posterPreviewCard: some View {
        let paper = Color(uiColor: style.paperColor)
        let accent = Color(uiColor: style.accentColor)
        let ink = Color(uiColor: style.inkColor)

        return VStack(spacing: 10) {
            if let logoData = settings.shopLogoData, let uiImg = UIImage(data: logoData) {
                Image(uiImage: uiImg)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 36, height: 36)
                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            }

            VStack(spacing: 3) {
                Text(settings.displayShopName)
                    .font(.title3.weight(.heavy))
                    .foregroundStyle(ink)
                Text(subtitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                     ? String(localized: "poster.defaultSubtitle")
                     : subtitle)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(ink.opacity(0.6))
                Capsule()
                    .fill(accent)
                    .frame(width: 40, height: 2.5)
                    .padding(.top, 4)
            }

            if activeProducts.isEmpty {
                Text("poster.emptyProducts")
                    .font(.caption)
                    .foregroundStyle(ink.opacity(0.5))
                    .padding(.vertical, 24)
            } else {
                VStack(spacing: 6) {
                    ForEach(activeProducts.prefix(5)) { product in
                        VStack(alignment: .leading, spacing: 2) {
                            HStack {
                                Text(product.emoji.isEmpty ? product.name : "\(product.emoji) \(product.name)")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(ink)
                                    .lineLimit(1)
                                Spacer()
                                Text(settings.formatCurrency(product.price))
                                    .font(.caption.weight(.bold))
                                    .monospacedDigit()
                                    .foregroundStyle(accent)
                            }
                            if includeBundles, product.hasBundleDeal {
                                Text("★ " + String(
                                    format: String(localized: "product.bundleBadge"),
                                    product.bundleQuantity,
                                    settings.formatCurrency(product.bundlePrice)
                                ))
                                    .font(.system(size: 9, weight: .semibold))
                                    .foregroundStyle(accent)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(accent.opacity(0.1), in: Capsule())
                            }
                        }
                    }
                    if activeProducts.count > 5 {
                        Text("+ \(activeProducts.count - 5) \(String(localized: "poster.moreItems"))")
                            .font(.caption2)
                            .foregroundStyle(ink.opacity(0.5))
                            .padding(.top, 2)
                    }
                }
                .padding(.top, 4)
            }

            if let previewQRImage {
                HStack(spacing: 10) {
                    Image(uiImage: previewQRImage)
                        .interpolation(.none)
                        .resizable()
                        .frame(width: 48, height: 48)
                        .padding(4)
                        .background(.white, in: RoundedRectangle(cornerRadius: 8))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(qrCaption.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                             ? String(localized: "poster.defaultQRCaption")
                             : qrCaption)
                            .font(.caption.weight(.bold))
                            .foregroundStyle(ink)
                        Text(qrLink)
                            .font(.caption2)
                            .foregroundStyle(accent)
                            .lineLimit(1)
                        if showPaymentBadge {
                            Text("poster.paymentMethodsHint")
                                .font(.system(size: 9.5, weight: .medium))
                                .foregroundStyle(ink.opacity(0.55))
                                .lineLimit(1)
                        }
                    }
                    Spacer()
                }
                .padding(10)
                .background(accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
            } else if showPaymentBadge {
                Text("poster.paymentMethodsHint")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(ink.opacity(0.55))
                    .padding(.top, 4)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity)
        .background(paper, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(accent.opacity(0.28), lineWidth: 1.5)
        )
        .shadow(color: .black.opacity(0.08), radius: 14, y: 6)
    }
}
