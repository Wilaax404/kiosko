import ActivityKit
import SwiftUI
import WidgetKit

struct KioskoLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: MarketActivityAttributes.self) { context in
            lockScreenView(context: context)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 6) {
                        Image(systemName: "storefront.fill")
                            .foregroundStyle(widgetColor(hex: context.attributes.accentHex))
                        Text(context.attributes.marketName)
                            .font(.caption.weight(.bold))
                            .lineLimit(1)
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(formatAmount(context.state.grossRevenue, code: context.state.currencyCode))
                        .font(.headline.weight(.bold))
                        .monospacedDigit()
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 6) {
                        HStack {
                            Text(salesCountLabel(context.state.salesCount))
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text(netProfitLabel(context.state.netProfit, code: context.state.currencyCode))
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(context.state.netProfit >= 0 ? .green : .red)
                        }
                        if context.state.revenueGoal > 0 {
                            ProgressView(value: context.state.goalProgress)
                                .tint(widgetColor(hex: context.attributes.accentHex))
                        }
                    }
                    .padding(.top, 4)
                }
            } compactLeading: {
                Image(systemName: "storefront.fill")
                    .foregroundStyle(widgetColor(hex: context.attributes.accentHex))
            } compactTrailing: {
                Text(formatCompactAmount(context.state.grossRevenue, code: context.state.currencyCode))
                    .font(.caption2.weight(.bold))
                    .monospacedDigit()
            } minimal: {
                Image(systemName: "storefront.fill")
                    .foregroundStyle(widgetColor(hex: context.attributes.accentHex))
            }
        }
    }

    private func lockScreenView(context: ActivityViewContext<MarketActivityAttributes>) -> some View {
        let accent = widgetColor(hex: context.attributes.accentHex)
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                HStack(spacing: 6) {
                    Image(systemName: "storefront.fill")
                        .foregroundStyle(accent)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(context.attributes.marketName)
                            .font(.subheadline.weight(.bold))
                            .lineLimit(1)
                        Text(context.attributes.shopName)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if context.state.isBreakEvenReached {
                    Text(String(localized: "widget.breakEvenReached"))
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.green.opacity(0.18), in: Capsule())
                        .foregroundStyle(.green)
                }
            }

            HStack(alignment: .firstTextBaseline) {
                Text(formatAmount(context.state.grossRevenue, code: context.state.currencyCode))
                    .font(.title2.weight(.bold))
                    .monospacedDigit()
                Spacer()
                VStack(alignment: .trailing, spacing: 1) {
                    Text(salesCountLabel(context.state.salesCount))
                        .font(.caption.weight(.semibold))
                    Text(netProfitLabel(context.state.netProfit, code: context.state.currencyCode))
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(context.state.netProfit >= 0 ? .green : .red)
                }
            }

            if context.state.revenueGoal > 0 {
                ProgressView(value: context.state.goalProgress)
                    .tint(accent)
            }
        }
        .padding(16)
        .activityBackgroundTint(Color(.systemBackground).opacity(0.92))
    }

    private func salesCountLabel(_ count: Int) -> String {
        let format = count == 1
            ? String(localized: "widget.salesCountSingular")
            : String(localized: "widget.salesCountPlural")
        return String(format: format, count)
    }

    private func netProfitLabel(_ value: Double, code: String) -> String {
        String(format: String(localized: "widget.netFormat"), formatAmount(value, code: code))
    }

    private func formatAmount(_ value: Double, code: String) -> String {
        value.formatted(.currency(code: code))
    }

    private func formatCompactAmount(_ value: Double, code: String) -> String {
        value.formatted(.currency(code: code).precision(.fractionLength(0)))
    }

    private func widgetColor(hex: String) -> Color {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let r = Double((int >> 16) & 0xFF) / 255
        let g = Double((int >> 8) & 0xFF) / 255
        let b = Double(int & 0xFF) / 255
        return Color(.sRGB, red: r, green: g, blue: b, opacity: 1)
    }
}

@main
struct KioskoWidgetsBundle: WidgetBundle {
    var body: some Widget {
        KioskoLiveActivityWidget()
    }
}
