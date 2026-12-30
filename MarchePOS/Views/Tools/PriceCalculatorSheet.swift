import SwiftData
import SwiftUI

struct PriceCalculatorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppSettings.self) private var settings

    @Query(
        filter: #Predicate<Product> { $0.isPermanent },
        sort: [SortDescriptor(\Product.sortOrder), SortDescriptor(\Product.name)]
    )
    private var catalogProducts: [Product]

    var initialPrice: Double? = nil
    var initialCost: Double? = nil
    var onApply: ((Double, Double) -> Void)? = nil

    @State private var selectedProductID: UUID? = nil
    @State private var costText = "3.50"
    @State private var minutesToMake: Double = 15
    @State private var sellingPriceText = "12.00"
    @State private var urssafPreset: UrssafPreset = .resale
    @State private var includeCardFee = true
    @State private var appliedBanner = false
    @FocusState private var focusedField: CalcField?

    private enum CalcField {
        case cost
        case price
    }

    private let quickMinutes: [Double] = [0, 5, 15, 30, 60]

    private var selectedProduct: Product? {
        guard let selectedProductID else { return nil }
        return catalogProducts.first { $0.id == selectedProductID }
    }

    private var parsedPrice: Double {
        max(0, Double(sellingPriceText.replacingOccurrences(of: ",", with: ".")) ?? 0)
    }

    private var parsedCost: Double {
        max(0, Double(costText.replacingOccurrences(of: ",", with: ".")) ?? 0)
    }

    private var analysis: PriceAnalysis {
        PriceCalculatorService.analyze(
            PriceCalculatorInput(
                materialCost: parsedCost,
                packagingCost: 0,
                minutesToMake: minutesToMake,
                targetHourlyRate: 20,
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

    private var statusIcon: String {
        switch analysis.status {
        case .loss: return "exclamationmark.triangle.fill"
        case .tight: return "exclamationmark.circle.fill"
        case .healthy: return "checkmark.seal.fill"
        }
    }

    private var statusLabel: String {
        switch analysis.status {
        case .loss: return String(localized: "calc.status.loss")
        case .tight: return String(localized: "calc.status.tight")
        case .healthy: return String(localized: "calc.status.healthy")
        }
    }

    private var humanAdviceText: String {
        switch analysis.status {
        case .loss:
            return String(
                format: String(localized: "calc.advice.loss"),
                settings.formatCurrency(analysis.suggestedFairPrice)
            )
        case .tight:
            return String(
                format: String(localized: "calc.advice.tight"),
                settings.formatCurrency(analysis.suggestedComfortPrice)
            )
        case .healthy:
            if let hourly = analysis.effectiveHourlyRate, minutesToMake > 0 {
                return String(
                    format: String(localized: "calc.advice.healthyHourly"),
                    Int(analysis.netMarginPercent.rounded()),
                    settings.formatCurrency(hourly)
                )
            }
            return String(
                format: String(localized: "calc.advice.healthy"),
                Int(analysis.netMarginPercent.rounded())
            )
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    // 0. Optional product picker when opened standalone from Home / Catalog
                    if onApply == nil && !catalogProducts.isEmpty {
                        productPickerStrip
                    }

                    // 1. Step 1: Cost & Time
                    stepOneCostCard

                    // 2. Step 2: Status / Taxes (1 tap)
                    stepTwoStatusCard

                    // 3. Step 3: Selling Price + Clear Pocket Ticket + Plain-French Verdict
                    stepThreePriceAndResultCard

                    // 4. Apply button (either to ProductEditor callback OR directly to selected catalog product)
                    applyActionSection
                }
                .padding(16)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("calc.title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("common.close") { dismiss() }
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("common.done") { focusedField = nil }
                        .fontWeight(.semibold)
                }
            }
            .onAppear {
                if let p = initialPrice, p > 0 {
                    sellingPriceText = formatInput(p)
                }
                if let c = initialCost, c >= 0 {
                    costText = formatInput(c)
                }
                if let preset = UrssafPreset(rawValue: settings.defaultUrssafRate) {
                    urssafPreset = preset
                }
            }
        }
    }

    // MARK: - Product Picker Strip

    private var productPickerStrip: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("calc.pickProductTitle")
                .font(.caption.weight(.bold))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    productChip(
                        label: String(localized: "calc.freeSimulation"),
                        isSelected: selectedProductID == nil
                    ) {
                        selectedProductID = nil
                        appliedBanner = false
                    }

                    ForEach(catalogProducts) { product in
                        let title = product.emoji.isEmpty ? product.name : "\(product.emoji) \(product.name)"
                        productChip(
                            label: title,
                            isSelected: selectedProductID == product.id
                        ) {
                            selectedProductID = product.id
                            sellingPriceText = formatInput(product.price)
                            costText = formatInput(product.costPrice ?? 0)
                            minutesToMake = (product.costPrice ?? 0) > 0 ? 10 : 15
                            appliedBanner = false
                            HapticService.light(enabled: settings.hapticsEnabled)
                        }
                    }
                }
            }
        }
    }

    private func productChip(label: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(
                    Capsule()
                        .fill(isSelected ? settings.accentPalette.primaryColor : Color(.secondarySystemGroupedBackground))
                )
                .foregroundStyle(isSelected ? .white : .primary)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Step 1: Cost & Time

    private var stepOneCostCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            stepHeader(number: "1", title: String(localized: "calc.step1.title"))

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("calc.step1.costLabel")
                        .font(.subheadline.weight(.semibold))
                    Text("calc.step1.costHint")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                HStack(spacing: 6) {
                    TextField("0.00", text: $costText)
                        .keyboardType(.decimalPad)
                        .focused($focusedField, equals: .cost)
                        .multilineTextAlignment(.trailing)
                        .font(.headline.weight(.bold))
                        .monospacedDigit()
                        .frame(width: 82)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(Color(.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10))
                    Text(settings.currencyCode)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("calc.step1.timeLabel")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    Text(minutesToMake == 0 ? String(localized: "calc.time.none") : "\(Int(minutesToMake)) min")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(settings.accentPalette.primaryColor)
                }

                HStack(spacing: 8) {
                    ForEach(quickMinutes, id: \.self) { mins in
                        let isSelected = minutesToMake == mins
                        Button {
                            minutesToMake = mins
                            HapticService.light(enabled: settings.hapticsEnabled)
                        } label: {
                            Text(mins == 0 ? "0" : (mins == 60 ? "1 h" : "\(Int(mins)) m"))
                                .font(.caption.weight(.bold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                                .background(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(isSelected ? settings.accentPalette.primaryColor : Color(.tertiarySystemGroupedBackground))
                                )
                                .foregroundStyle(isSelected ? .white : .primary)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    // MARK: - Step 2: Taxes & Card Fee

    private var stepTwoStatusCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            stepHeader(number: "2", title: String(localized: "calc.step2.title"))

            Picker(String(localized: "calc.input.urssaf"), selection: $urssafPreset) {
                ForEach(UrssafPreset.allCases) { preset in
                    Text(preset.localizedTitle).tag(preset)
                }
            }
            .pickerStyle(.segmented)
            .onChange(of: urssafPreset) { _, newValue in
                settings.defaultUrssafRate = newValue.rawValue
            }

            Toggle(String(localized: "calc.input.cardFee"), isOn: $includeCardFee)
                .font(.caption.weight(.medium))
                .tint(settings.accentPalette.primaryColor)
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    // MARK: - Step 3: Stand Price & Clear Pocket Ticket

    private var stepThreePriceAndResultCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            stepHeader(number: "3", title: String(localized: "calc.step3.title"))

            // Big intuitive price stepper / field
            HStack(spacing: 12) {
                Button {
                    let next = max(0, (parsedPrice - 0.5).roundedToCents())
                    sellingPriceText = formatInput(next)
                    HapticService.light(enabled: settings.hapticsEnabled)
                } label: {
                    Image(systemName: "minus")
                        .font(.headline.weight(.bold))
                        .frame(width: 44, height: 44)
                        .background(Color(.tertiarySystemGroupedBackground), in: Circle())
                }
                .buttonStyle(.plain)

                Spacer()

                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    TextField("12.00", text: $sellingPriceText)
                        .keyboardType(.decimalPad)
                        .focused($focusedField, equals: .price)
                        .multilineTextAlignment(.center)
                        .font(.system(size: 34, weight: .heavy, design: .rounded))
                        .monospacedDigit()
                        .frame(minWidth: 96, maxWidth: 140)
                    Text(settings.currencyCode)
                        .font(.headline.weight(.semibold))
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Button {
                    let next = parsedPrice + 0.5
                    sellingPriceText = formatInput(next)
                    HapticService.light(enabled: settings.hapticsEnabled)
                } label: {
                    Image(systemName: "plus")
                        .font(.headline.weight(.bold))
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                        .background(settings.accentPalette.primaryColor, in: Circle())
                }
                .buttonStyle(.plain)
            }

            // 3 quick suggested price buttons
            VStack(alignment: .leading, spacing: 6) {
                Text("calc.suggestedTitle")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)

                HStack(spacing: 8) {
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

            Divider()

            // Crystal-clear "Where does every euro go?" receipt breakdown
            VStack(spacing: 9) {
                ticketLine(
                    label: String(localized: "calc.ticket.clientPays"),
                    value: settings.formatCurrency(parsedPrice),
                    color: .primary,
                    isBold: true
                )
                ticketLine(
                    label: String(localized: "calc.ticket.minusCost"),
                    value: "− \(settings.formatCurrency(analysis.directCost))",
                    color: .orange,
                    isBold: false
                )
                let taxes = (analysis.urssafAmount + analysis.cardFeeAmount).roundedToCents()
                if taxes > 0 {
                    let rateFormatted = urssafPreset.rawValue.formatted(.number.precision(.fractionLength(0...1)))
                    let taxLabel = includeCardFee
                        ? String(format: String(localized: "calc.ticket.minusTaxes"), rateFormatted)
                        : String(format: String(localized: "calc.ticket.minusTaxesOnly"), rateFormatted)
                    ticketLine(
                        label: taxLabel,
                        value: "− \(settings.formatCurrency(taxes))",
                        color: .blue,
                        isBold: false
                    )
                }

                Divider()

                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("calc.youKeep")
                            .font(.subheadline.weight(.bold))
                        if let hourly = analysis.effectiveHourlyRate, minutesToMake > 0 {
                            Text("\(String(localized: "calc.ticket.hourlyShort")) \(settings.formatCurrency(hourly))/h")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    Text(settings.formatCurrency(analysis.netTakeHome))
                        .font(.system(size: 28, weight: .heavy, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(statusColor)
                }
            }

            // Plain-French verdict & actionable advice box
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: statusIcon)
                    .font(.title3)
                    .foregroundStyle(statusColor)
                VStack(alignment: .leading, spacing: 2) {
                    Text(statusLabel)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(statusColor)
                    Text(humanAdviceText)
                        .font(.caption)
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(statusColor.opacity(0.11), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    // MARK: - Apply Action

    @ViewBuilder
    private var applyActionSection: some View {
        if let onApply {
            Button {
                onApply(parsedPrice.roundedToCents(), parsedCost.roundedToCents())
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
        } else if let product = selectedProduct {
            Button {
                product.price = parsedPrice.roundedToCents()
                product.costPrice = parsedCost > 0 ? parsedCost.roundedToCents() : nil
                appliedBanner = true
                HapticService.success(enabled: settings.hapticsEnabled)
            } label: {
                Label(
                    appliedBanner
                        ? String(localized: "calc.appliedSaved")
                        : String(format: String(localized: "calc.applyToNamedProduct"), product.name, settings.formatCurrency(parsedPrice)),
                    systemImage: appliedBanner ? "checkmark.seal.fill" : "arrow.down.doc.fill"
                )
                .font(.headline)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
            }
            .buttonStyle(.borderedProminent)
            .tint(appliedBanner ? .green : settings.accentPalette.primaryColor)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .disabled(parsedPrice <= 0)
        }
    }

    // MARK: - Helpers

    private func stepHeader(number: String, title: String) -> some View {
        HStack(spacing: 8) {
            Text(number)
                .font(.caption.weight(.heavy))
                .foregroundStyle(.white)
                .frame(width: 22, height: 22)
                .background(settings.accentPalette.primaryColor, in: Circle())
            Text(title)
                .font(.subheadline.weight(.bold))
        }
    }

    private func ticketLine(label: String, value: String, color: Color, isBold: Bool) -> some View {
        HStack {
            Text(label)
                .font(isBold ? .subheadline.weight(.semibold) : .subheadline)
                .foregroundStyle(isBold ? .primary : .secondary)
            Spacer()
            Text(value)
                .font(isBold ? .subheadline.weight(.bold) : .subheadline.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(color)
        }
    }

    private func suggestionPill(title: String, price: Double, highlight: Bool) -> some View {
        let isCurrent = abs(parsedPrice - price) < 0.01
        return Button {
            sellingPriceText = formatInput(price)
            appliedBanner = false
            HapticService.light(enabled: settings.hapticsEnabled)
        } label: {
            VStack(spacing: 3) {
                Text(title)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle((highlight || isCurrent) ? .white.opacity(0.9) : .secondary)
                Text(settings.formatCurrency(price))
                    .font(.subheadline.weight(.heavy))
                    .monospacedDigit()
                    .foregroundStyle((highlight || isCurrent) ? .white : .primary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(isCurrent
                          ? settings.accentPalette.primaryColor
                          : (highlight ? settings.accentPalette.primaryColor.opacity(0.82) : Color(.tertiarySystemGroupedBackground)))
            )
        }
        .buttonStyle(.plain)
    }

    private func formatInput(_ value: Double) -> String {
        String(format: "%.2f", value)
    }
}
