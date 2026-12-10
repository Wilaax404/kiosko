import SwiftUI

struct PriceCalculatorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppSettings.self) private var settings

    var initialPrice: Double? = nil
    var initialCost: Double? = nil
    var onApply: ((Double, Double) -> Void)? = nil

    @State private var sellingPriceText = "12"
    @State private var materialText = "3.20"
    @State private var packagingText = "0.50"
    @State private var minutesToMake: Double = 15
    @State private var targetHourlyRate: Double = 20
    @State private var urssafPreset: UrssafPreset = .resale
    @State private var includeCardFee = true

    private var parsedPrice: Double {
        Double(sellingPriceText.replacingOccurrences(of: ",", with: ".")) ?? 0
    }

    private var parsedMaterial: Double {
        Double(materialText.replacingOccurrences(of: ",", with: ".")) ?? 0
    }

    private var parsedPackaging: Double {
        Double(packagingText.replacingOccurrences(of: ",", with: ".")) ?? 0
    }

    private var analysis: PriceAnalysis {
        PriceCalculatorService.analyze(
            PriceCalculatorInput(
                materialCost: parsedMaterial,
                packagingCost: parsedPackaging,
                minutesToMake: minutesToMake,
                targetHourlyRate: targetHourlyRate,
                urssafRatePercent: urssafPreset.rawValue,
                cardFeePercent: includeCardFee ? 1.75 : 0,
                sellingPrice: parsedPrice
            )
        )
    }

    private var statusColor: Color {
        switch analysis.status {
        case .loss: return .red
        case .tight: return .orange
        case .healthy: return .green
        }
    }

    private var statusLabel: String {
        switch analysis.status {
        case .loss: return String(localized: "calc.status.loss")
        case .tight: return String(localized: "calc.status.tight")
        case .healthy: return String(localized: "calc.status.healthy")
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    verdictHeroCard
                    suggestedPricesCard
                    inputsCard
                    if let onApply {
                        Button {
                            onApply(parsedPrice.roundedToCents(), analysis.directCost)
                            HapticService.success(enabled: settings.hapticsEnabled)
                            dismiss()
                        } label: {
                            Label("calc.applyToProduct", systemImage: "checkmark.circle.fill")
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 16)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(settings.accentPalette.primaryColor)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .disabled(parsedPrice <= 0)
                    }
                }
                .padding(18)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("calc.title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("common.close") { dismiss() }
                }
            }
            .onAppear {
                if let p = initialPrice, p > 0 {
                    sellingPriceText = String(format: "%.2f", p)
                }
                if let c = initialCost, c >= 0 {
                    materialText = String(format: "%.2f", c)
                    packagingText = "0"
                }
                if let preset = UrssafPreset(rawValue: settings.defaultUrssafRate) {
                    urssafPreset = preset
                }
            }
        }
    }

    private var verdictHeroCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("calc.youKeep")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text(statusLabel)
                    .font(.caption.weight(.bold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(statusColor.opacity(0.16), in: Capsule())
                    .foregroundStyle(statusColor)
            }

            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(settings.formatCurrency(analysis.netTakeHome))
                    .font(.system(size: 38, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(statusColor)
                Text("(\(Int(analysis.netMarginPercent.rounded())) %)")
                    .font(.headline.weight(.semibold))
                    .foregroundStyle(.secondary)
            }

            // Breakdown bar
            if parsedPrice > 0 {
                let costShare = min(1, max(0, analysis.directCost / parsedPrice))
                let taxShare = min(1 - costShare, max(0, (analysis.urssafAmount + analysis.cardFeeAmount) / parsedPrice))
                let netShare = max(0, 1 - costShare - taxShare)

                GeometryReader { geo in
                    HStack(spacing: 2) {
                        if costShare > 0.01 {
                            RoundedRectangle(cornerRadius: 4)
                                .fill(Color.orange)
                                .frame(width: max(4, geo.size.width * costShare))
                        }
                        if taxShare > 0.01 {
                            RoundedRectangle(cornerRadius: 4)
                                .fill(Color.blue)
                                .frame(width: max(4, geo.size.width * taxShare))
                        }
                        if netShare > 0.01 {
                            RoundedRectangle(cornerRadius: 4)
                                .fill(Color.green)
                                .frame(width: max(4, geo.size.width * netShare))
                        }
                    }
                }
                .frame(height: 10)
            }

            VStack(spacing: 6) {
                breakdownRow(
                    color: .orange,
                    label: String(localized: "calc.breakdown.directCosts"),
                    value: settings.formatCurrency(analysis.directCost)
                )
                breakdownRow(
                    color: .blue,
                    label: String(format: String(localized: "calc.breakdown.taxesAndFees"), String(format: "%.1f", urssafPreset.rawValue)),
                    value: settings.formatCurrency(analysis.urssafAmount + analysis.cardFeeAmount)
                )
                if let hourly = analysis.effectiveHourlyRate {
                    breakdownRow(
                        color: .green,
                        label: String(localized: "calc.breakdown.hourlyRate"),
                        value: "\(settings.formatCurrency(hourly)) / h"
                    )
                }
            }
            .padding(.top, 2)
        }
        .padding(18)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func breakdownRow(color: Color, label: String, value: String) -> some View {
        HStack {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .font(.caption.weight(.bold))
                .monospacedDigit()
        }
    }

    private var suggestedPricesCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("calc.suggestedTitle")
                .font(.subheadline.weight(.bold))
            Text("calc.suggestedSubtitle")
                .font(.caption)
                .foregroundStyle(.secondary)

            HStack(spacing: 10) {
                suggestionPill(
                    title: String(localized: "calc.tier.fair"),
                    price: analysis.suggestedFairPrice,
                    highlight: false
                )
                suggestionPill(
                    title: String(localized: "calc.tier.comfort"),
                    price: analysis.suggestedComfortPrice,
                    highlight: true
                )
                suggestionPill(
                    title: String(localized: "calc.tier.premium"),
                    price: analysis.suggestedPremiumPrice,
                    highlight: false
                )
            }
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func suggestionPill(title: String, price: Double, highlight: Bool) -> some View {
        Button {
            sellingPriceText = String(format: "%.2f", price)
            HapticService.light(enabled: settings.hapticsEnabled)
        } label: {
            VStack(spacing: 4) {
                Text(title)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(highlight ? .white.opacity(0.88) : .secondary)
                Text(settings.formatCurrency(price))
                    .font(.subheadline.weight(.heavy))
                    .monospacedDigit()
                    .foregroundStyle(highlight ? .white : .primary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(highlight ? settings.accentPalette.primaryColor : Color(.tertiarySystemGroupedBackground))
            )
        }
        .buttonStyle(.plain)
    }

    private var inputsCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            numberField(label: String(localized: "calc.input.sellingPrice"), text: $sellingPriceText)
            Divider()
            numberField(label: String(localized: "calc.input.materials"), text: $materialText)
            numberField(label: String(localized: "calc.input.packaging"), text: $packagingText)

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("calc.input.time")
                        .font(.subheadline)
                    Spacer()
                    Text("\(Int(minutesToMake)) min")
                        .font(.subheadline.weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(settings.accentPalette.primaryColor)
                }
                Slider(value: $minutesToMake, in: 0...120, step: 5)
                    .tint(settings.accentPalette.primaryColor)
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("calc.input.hourlyGoal")
                        .font(.subheadline)
                    Spacer()
                    Text("\(settings.formatCurrency(targetHourlyRate)) / h")
                        .font(.subheadline.weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(settings.accentPalette.primaryColor)
                }
                Slider(value: $targetHourlyRate, in: 10...60, step: 2)
                    .tint(settings.accentPalette.primaryColor)
            }

            Divider()

            VStack(alignment: .leading, spacing: 8) {
                Text("calc.input.urssaf")
                    .font(.subheadline.weight(.semibold))
                Picker(String(localized: "calc.input.urssaf"), selection: $urssafPreset) {
                    ForEach(UrssafPreset.allCases) { preset in
                        Text(preset.localizedTitle).tag(preset)
                    }
                }
                .pickerStyle(.segmented)
                .onChange(of: urssafPreset) { _, newValue in
                    settings.defaultUrssafRate = newValue.rawValue
                }
            }

            Toggle(String(localized: "calc.input.cardFee"), isOn: $includeCardFee)
                .font(.subheadline)
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func numberField(label: String, text: Binding<String>) -> some View {
        HStack {
            Text(label)
                .font(.subheadline)
            Spacer()
            TextField("0.00", text: text)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .font(.subheadline.weight(.bold))
                .monospacedDigit()
                .frame(width: 96)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(Color(.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10))
            Text(settings.currencyCode)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}
