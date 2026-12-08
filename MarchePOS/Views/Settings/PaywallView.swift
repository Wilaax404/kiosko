import StoreKit
import SwiftUI

struct PaywallView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppSettings.self) private var settings
    @Environment(SubscriptionManager.self) private var subscriptions

    @State private var selectedPlan: ProProductID = .annual

    private var selectedStoreProduct: StoreKit.Product? {
        switch selectedPlan {
        case .monthly: return subscriptions.monthlyProduct
        case .seasonal: return subscriptions.seasonalProduct
        case .annual: return subscriptions.annualProduct
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 22) {
                    VStack(spacing: 10) {
                        Image(systemName: "crown.fill")
                            .font(.system(size: 48))
                            .foregroundStyle(settings.accentPalette.primaryColor)
                        Text("pro.title")
                            .font(.largeTitle.weight(.bold))
                        Text("pro.subtitle")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .padding(.top, 10)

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
                            badge: String(localized: "pro.badge.bestValue"),
                            product: subscriptions.annualProduct
                        )
                        planCard(
                            id: .seasonal,
                            title: String(localized: "pro.plan.seasonal"),
                            subtitle: String(localized: "pro.plan.seasonalSub"),
                            fallbackPrice: "11,99 € / 3 mois",
                            badge: nil,
                            product: subscriptions.seasonalProduct
                        )
                        planCard(
                            id: .monthly,
                            title: String(localized: "pro.plan.monthly"),
                            subtitle: String(localized: "pro.plan.monthlySub"),
                            fallbackPrice: "4,99 € / mois",
                            badge: nil,
                            product: subscriptions.monthlyProduct
                        )
                    }

                    if let error = subscriptions.errorMessage {
                        Text(error)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }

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
                            Text(selectedStoreProduct != nil
                                 ? String(localized: "pro.ctaSubscribe")
                                 : String(localized: "pro.ctaUnavailable"))
                                .font(.headline)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(settings.accentPalette.primaryColor)
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                    .disabled(subscriptions.isLoading)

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
                Text(product?.displayPrice ?? fallbackPrice)
                    .font(.headline.weight(.bold))
                    .foregroundStyle(isSelected ? settings.accentPalette.primaryColor : .primary)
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
