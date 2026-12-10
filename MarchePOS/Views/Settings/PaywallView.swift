import StoreKit
import SwiftUI

enum PaywallContext {
    case general
    case marketLimit
    case productLimit
    case stock
    case exports

    var icon: String {
        switch self {
        case .general: return "crown.fill"
        case .marketLimit: return "storefront.fill"
        case .productLimit: return "bag.fill.badge.plus"
        case .stock: return "shippingbox.fill"
        case .exports: return "doc.richtext.fill"
        }
    }

    var badgeText: String? {
        switch self {
        case .general: return nil
        case .marketLimit: return String(localized: "pro.context.marketBadge")
        case .productLimit: return String(localized: "pro.context.productBadge")
        case .stock: return String(localized: "pro.context.stockBadge")
        case .exports: return String(localized: "pro.context.exportsBadge")
        }
    }

    var headline: String {
        switch self {
        case .general: return String(localized: "pro.title")
        case .marketLimit: return String(localized: "pro.context.marketTitle")
        case .productLimit: return String(localized: "pro.context.productTitle")
        case .stock: return String(localized: "pro.context.stockTitle")
        case .exports: return String(localized: "pro.context.exportsTitle")
        }
    }

    var subheadline: String {
        switch self {
        case .general: return String(localized: "pro.subtitle")
        case .marketLimit: return String(localized: "pro.context.marketSubtitle")
        case .productLimit: return String(localized: "pro.context.productSubtitle")
        case .stock: return String(localized: "pro.context.stockSubtitle")
        case .exports: return String(localized: "pro.context.exportsSubtitle")
        }
    }
}

struct PaywallView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppSettings.self) private var settings
    @Environment(SubscriptionManager.self) private var subscriptions

    var context: PaywallContext = .general

    @State private var selectedPlan: ProProductID = .annual

    private var selectedStoreProduct: StoreKit.Product? {
        switch selectedPlan {
        case .monthly: return subscriptions.monthlyProduct
        case .seasonal: return subscriptions.seasonalProduct
        case .annual: return subscriptions.annualProduct
        }
    }

    private var ctaTitle: String {
        guard selectedStoreProduct != nil else {
            return String(localized: "pro.ctaRetry")
        }
        switch selectedPlan {
        case .annual: return String(localized: "pro.ctaTrial14")
        case .monthly: return String(localized: "pro.ctaTrial7")
        case .seasonal: return String(localized: "pro.ctaSeasonal")
        }
    }

    private var reassuranceText: String {
        switch selectedPlan {
        case .annual, .monthly:
            return String(localized: "pro.reassurance.trial")
        case .seasonal:
            return String(localized: "pro.reassurance.noCommitment")
        }
    }

    private var annualMonthlyEquivalent: String? {
        if let annual = subscriptions.annualProduct {
            let perMonth = annual.price / 12
            let formatted = perMonth.formatted(annual.priceFormatStyle)
            return String(format: String(localized: "pro.perMonthEquivalent"), formatted)
        }
        return String(localized: "pro.annualMonthlyFallback")
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    VStack(spacing: 10) {
                        ZStack {
                            Circle()
                                .fill(settings.accentPalette.primaryColor.opacity(0.14))
                                .frame(width: 72, height: 72)
                            Image(systemName: context.icon)
                                .font(.system(size: 32, weight: .semibold))
                                .foregroundStyle(settings.accentPalette.primaryColor)
                        }
                        if let badge = context.badgeText {
                            Text(badge)
                                .font(.caption2.weight(.bold))
                                .textCase(.uppercase)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(settings.accentPalette.primaryColor.opacity(0.14), in: Capsule())
                                .foregroundStyle(settings.accentPalette.primaryColor)
                        }
                        Text(context.headline)
                            .font(.title.weight(.bold))
                            .multilineTextAlignment(.center)
                        Text(context.subheadline)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .padding(.top, 6)

                    VStack(alignment: .leading, spacing: 12) {
                        benefitRow(icon: "infinity", text: String(localized: "pro.benefit.unlimited"))
                        benefitRow(icon: "shippingbox.fill", text: String(localized: "pro.benefit.stock"))
                        benefitRow(icon: "doc.richtext.fill", text: String(localized: "pro.benefit.exports"))
                        benefitRow(icon: "chart.xyaxis.line", text: String(localized: "pro.benefit.stats"))
                        benefitRow(icon: "icloud.fill", text: String(localized: "pro.benefit.icloud"))
                    }
                    .padding(18)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))

                    VStack(spacing: 10) {
                        planCard(
                            id: .annual,
                            title: String(localized: "pro.plan.annual"),
                            subtitle: String(localized: "pro.plan.annualSub"),
                            fallbackPrice: "39,99 € / an",
                            secondaryPriceNote: annualMonthlyEquivalent,
                            badge: String(localized: "pro.badge.bestValue"),
                            product: subscriptions.annualProduct
                        )
                        planCard(
                            id: .seasonal,
                            title: String(localized: "pro.plan.seasonal"),
                            subtitle: String(localized: "pro.plan.seasonalSub"),
                            fallbackPrice: "11,99 € / 3 mois",
                            secondaryPriceNote: nil,
                            badge: nil,
                            product: subscriptions.seasonalProduct
                        )
                        planCard(
                            id: .monthly,
                            title: String(localized: "pro.plan.monthly"),
                            subtitle: String(localized: "pro.plan.monthlySub"),
                            fallbackPrice: "4,99 € / mois",
                            secondaryPriceNote: nil,
                            badge: nil,
                            product: subscriptions.monthlyProduct
                        )
                    }

                    if let error = subscriptions.errorMessage {
                        Text(error)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }

                    VStack(spacing: 8) {
                        Button {
                            Task {
                                if let product = selectedStoreProduct {
                                    let ok = await subscriptions.purchase(product)
                                    if ok { dismiss() }
                                } else {
                                    await subscriptions.loadProducts()
                                }
                            }
                        } label: {
                            HStack {
                                if subscriptions.isLoading {
                                    ProgressView().tint(.white)
                                }
                                Text(ctaTitle)
                                    .font(.headline)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 16)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(settings.accentPalette.primaryColor)
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                        .disabled(subscriptions.isLoading)

                        HStack(spacing: 5) {
                            Image(systemName: "checkmark.shield.fill")
                                .font(.caption)
                                .foregroundStyle(.green)
                            Text(reassuranceText)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.secondary)
                        }
                    }

                    HStack(spacing: 18) {
                        Button("pro.restore") {
                            Task { await subscriptions.restorePurchases() }
                        }
                        .font(.footnote.weight(.medium))

                        #if DEBUG
                        Button(subscriptions.debugProOverride ? "Debug: Désactiver Pro" : "Debug: Activer Pro") {
                            subscriptions.debugProOverride.toggle()
                            if subscriptions.isPro { dismiss() }
                        }
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.orange)
                        #endif
                    }

                    HStack(spacing: 16) {
                        Link(String(localized: "legal.privacyPolicy"), destination: AppLinks.privacyPolicy)
                        Text("·").foregroundStyle(.tertiary)
                        Link(String(localized: "legal.termsOfUse"), destination: AppLinks.termsOfUse)
                    }
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)

                    Text("pro.legalNote")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .multilineTextAlignment(.center)
                }
                .padding(20)
            }
            .background(Color(.systemGroupedBackground))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("common.close") { dismiss() }
                }
            }
            .task {
                if subscriptions.products.isEmpty {
                    await subscriptions.loadProducts()
                }
            }
        }
    }

    private func benefitRow(icon: String, text: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.body.weight(.semibold))
                .foregroundStyle(settings.accentPalette.primaryColor)
                .frame(width: 24)
            Text(text)
                .font(.subheadline)
        }
    }

    private func planCard(
        id: ProProductID,
        title: String,
        subtitle: String,
        fallbackPrice: String,
        secondaryPriceNote: String?,
        badge: String?,
        product: StoreKit.Product?
    ) -> some View {
        let isSelected = selectedPlan == id
        return Button {
            selectedPlan = id
            HapticService.light(enabled: settings.hapticsEnabled)
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 8) {
                        Text(title)
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.primary)
                        if let badge {
                            Text(badge)
                                .font(.caption2.weight(.bold))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(settings.accentPalette.primaryColor, in: Capsule())
                                .foregroundStyle(.white)
                        }
                    }
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text(product?.displayPrice ?? fallbackPrice)
                        .font(.headline.weight(.bold))
                        .foregroundStyle(isSelected ? settings.accentPalette.primaryColor : .primary)
                    if let secondaryPriceNote {
                        Text(secondaryPriceNote)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(15)
            .background(
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .fill(Color(.secondarySystemGroupedBackground))
                    .overlay(
                        RoundedRectangle(cornerRadius: 15, style: .continuous)
                            .stroke(isSelected ? settings.accentPalette.primaryColor : .clear, lineWidth: 2)
                    )
            )
        }
        .buttonStyle(.plain)
    }
}
