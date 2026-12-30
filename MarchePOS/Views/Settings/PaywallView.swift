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
        subscriptions.product(for: selectedPlan)
    }

    private var selectedTrialDays: Int? {
        subscriptions.eligibleFreeTrialDays(for: selectedPlan)
    }

    private var ctaTitle: String {
        guard let product = selectedStoreProduct else {
            return String(localized: "pro.ctaRetry")
        }
        if let days = selectedTrialDays {
            return String(format: String(localized: "pro.ctaTrialDays"), days)
        }
        if selectedPlan == .seasonal {
            return String(localized: "pro.ctaSeasonal")
        }
        return String(format: String(localized: "pro.ctaSubscribePrice"), formattedPriceWithPeriod(product, for: selectedPlan))
    }

    private var billingDisclosureText: String? {
        guard let product = selectedStoreProduct else { return nil }
        let priceWithPeriod = formattedPriceWithPeriod(product, for: selectedPlan)
        if let days = selectedTrialDays {
            return String(format: String(localized: "pro.disclosure.trialThenPrice"), days, priceWithPeriod)
        }
        return String(format: String(localized: "pro.disclosure.priceAutoRenew"), priceWithPeriod)
    }

    private var reassuranceText: String {
        if selectedTrialDays != nil {
            return String(localized: "pro.reassurance.trial")
        }
        return String(localized: "pro.reassurance.noCommitment")
    }

    private var annualMonthlyEquivalent: String? {
        guard let annual = subscriptions.annualProduct else { return nil }
        let perMonth = annual.price / 12
        let formatted = perMonth.formatted(annual.priceFormatStyle)
        return String(format: String(localized: "pro.perMonthEquivalent"), formatted)
    }

    private func periodSuffix(for id: ProProductID) -> String {
        switch id {
        case .annual: return String(localized: "pro.period.year")
        case .seasonal: return String(localized: "pro.period.quarter")
        case .monthly: return String(localized: "pro.period.month")
        }
    }

    private func formattedPriceWithPeriod(_ product: StoreKit.Product?, for id: ProProductID) -> String {
        guard let product else { return "—" }
        return "\(product.displayPrice) \(periodSuffix(for: id))"
    }

    private func subtitle(for id: ProProductID) -> String {
        switch id {
        case .annual:
            let savings = subscriptions.annualSavingsPercent()
            if let days = subscriptions.eligibleFreeTrialDays(for: .annual) {
                if let savings {
                    return String(format: String(localized: "pro.plan.annualSubTrialSave"), days, savings)
                }
                return String(format: String(localized: "pro.plan.subTrialOnly"), days)
            } else if let savings {
                return String(format: String(localized: "pro.plan.annualSubSaveOnly"), savings)
            }
            return String(localized: "pro.plan.annualSubNoTrial")
        case .seasonal:
            return String(localized: "pro.plan.seasonalSub")
        case .monthly:
            if let days = subscriptions.eligibleFreeTrialDays(for: .monthly) {
                return String(format: String(localized: "pro.plan.monthlySubTrial"), days)
            }
            return String(localized: "pro.plan.monthlySubNoTrial")
        }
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

                    // Strictly aligned with actual Pro-gated features (iCloud & Stats charts are Free)
                    VStack(alignment: .leading, spacing: 12) {
                        benefitRow(icon: "infinity", text: String(localized: "pro.benefit.unlimited"))
                        benefitRow(icon: "shippingbox.fill", text: String(localized: "pro.benefit.stock"))
                        benefitRow(icon: "doc.richtext.fill", text: String(localized: "pro.benefit.exports"))
                        benefitRow(icon: "sparkles", text: String(localized: "pro.benefit.prep"))
                    }
                    .padding(18)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))

                    VStack(spacing: 10) {
                        planCard(
                            id: .annual,
                            title: String(localized: "pro.plan.annual"),
                            subtitle: subtitle(for: .annual),
                            secondaryPriceNote: annualMonthlyEquivalent,
                            badge: String(localized: "pro.badge.bestValue"),
                            product: subscriptions.annualProduct
                        )
                        planCard(
                            id: .seasonal,
                            title: String(localized: "pro.plan.seasonal"),
                            subtitle: subtitle(for: .seasonal),
                            secondaryPriceNote: nil,
                            badge: nil,
                            product: subscriptions.seasonalProduct
                        )
                        planCard(
                            id: .monthly,
                            title: String(localized: "pro.plan.monthly"),
                            subtitle: subtitle(for: .monthly),
                            secondaryPriceNote: nil,
                            badge: nil,
                            product: subscriptions.monthlyProduct
                        )
                    }

                    if let error = subscriptions.errorMessage {
                        Text(error)
                            .font(.caption)
                            .foregroundStyle(.red)
                            .multilineTextAlignment(.center)
                    }

                    if let info = subscriptions.infoMessage {
                        Text(info)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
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

                        if let billingDisclosureText {
                            Text(billingDisclosureText)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.primary)
                                .multilineTextAlignment(.center)
                        }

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
                            Task {
                                let restored = await subscriptions.restorePurchases()
                                if restored { dismiss() }
                            }
                        }
                        .font(.footnote.weight(.medium))
                        .disabled(subscriptions.isLoading)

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
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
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
                } else {
                    await subscriptions.refreshIntroOfferEligibility()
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
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 2) {
                    Text(formattedPriceWithPeriod(product, for: id))
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(isSelected ? settings.accentPalette.primaryColor : .primary)
                        .multilineTextAlignment(.trailing)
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
