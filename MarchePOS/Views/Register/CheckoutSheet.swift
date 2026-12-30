import SwiftUI
import SwiftData

struct CheckoutSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(AppSettings.self) private var settings
    @Environment(CartManager.self) private var cart
    @Environment(CardTerminalManager.self) private var terminal

    let session: MarketSession
    let onCompleted: (Sale) -> Void

    @State private var selectedMethod: PaymentMethod = .cash
    @State private var cashReceivedText: String = ""
    @State private var mixedCashText: String = ""
    @State private var discountInput: String = ""
    @State private var discountIsPercent: Bool = false
    @State private var showDiscountEditor: Bool = false
    @State private var note: String = ""
    @State private var errorMessage: String? = nil
    @State private var isProcessing: Bool = false
    @State private var didCompleteSale: Bool = false
    @FocusState private var isNumericInputFocused: Bool

    private var cashReceived: Double? {
        let trimmed = cashReceivedText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let normalized = trimmed.replacingOccurrences(of: ",", with: ".")
        return Double(normalized)
    }

    private var hasInsufficientCash: Bool {
        guard selectedMethod == .cash, let received = cashReceived else { return false }
        return received < cart.total
    }

    private var mixedCashAmount: Double {
        let normalized = mixedCashText.replacingOccurrences(of: ",", with: ".")
        return min(cart.total, max(0, Double(normalized) ?? 0)).roundedToCents()
    }

    private var mixedCardAmount: Double {
        max(0, (cart.total - mixedCashAmount).roundedToCents())
    }

    private var changeToGive: Double? {
        guard selectedMethod == .cash, let received = cashReceived, received >= cart.total else { return nil }
        return CartManager.calculateChange(total: cart.total, cashReceived: received)
    }

    private var quickCashSuggestions: [Double] {
        let total = cart.total
        let roundedUp = ceil(total)
        let bills: [Double] = [5, 10, 20, 50, 100]
        var result: [Double] = [total]
        if roundedUp > total { result.append(roundedUp) }
        for b in bills where b > total && !result.contains(b) {
            result.append(b)
        }
        return Array(result.prefix(5))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    totalHeaderCard
                    discountCard
                    paymentMethodSelector

                    if selectedMethod == .cash {
                        cashChangeCalculator
                    } else if selectedMethod == .mixed {
                        mixedSplitCard
                    } else if selectedMethod == .card && terminal.isExternalTerminalActive {
                        externalTerminalBanner
                    }

                    noteField

                    if let errorMessage {
                        VStack(alignment: .leading, spacing: 10) {
                            Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                                .font(.footnote.weight(.medium))
                                .foregroundStyle(.red)

                            if (selectedMethod == .card || selectedMethod == .mixed) && terminal.isExternalTerminalActive {
                                Button {
                                    recordSaleDirectly(terminalCode: nil)
                                } label: {
                                    Label("terminal.ux.fallbackManual", systemImage: "checkmark.circle")
                                        .font(.caption.weight(.semibold))
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 8)
                                }
                                .buttonStyle(.bordered)
                                .tint(.orange)
                                .disabled(selectedMethod == .mixed && (mixedCashAmount <= 0 || mixedCardAmount <= 0))
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .background(Color.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
                    }
                }
                .padding(20)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("checkout.title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("common.cancel") {
                        cart.discount = .none
                        dismiss()
                    }
                    .disabled(isProcessing)
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("common.done") {
                        isNumericInputFocused = false
                    }
                    .fontWeight(.semibold)
                }
            }
            .safeAreaInset(edge: .bottom) {
                confirmButtonBar
            }
            .onDisappear {
                // Prevent swipe-to-dismiss from leaving a hidden active discount on the shared cart.
                if !didCompleteSale {
                    cart.discount = .none
                }
            }
        }
    }

    private var totalHeaderCard: some View {
        VStack(spacing: 6) {
            Text("checkout.amountDue")
                .font(.caption.weight(.semibold))
                .textCase(.uppercase)
                .foregroundStyle(.secondary)
            Text(settings.formatCurrency(cart.total))
                .font(.system(size: 44, weight: .bold, design: .rounded))
                .monospacedDigit()
            if cart.discountAmount > 0 {
                Text("\(String(localized: "cart.subtotal")): \(settings.formatCurrency(cart.subtotal)) · \(String(localized: "cart.discount")): -\(settings.formatCurrency(cart.discountAmount))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Text("\(cart.itemCount) \(cart.itemCount > 1 ? String(localized: "cart.itemsPlural") : String(localized: "cart.itemSingular"))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 20)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private var discountCard: some View {
        VStack(spacing: 10) {
            Button {
                withAnimation { showDiscountEditor.toggle() }
            } label: {
                HStack {
                    Label("cart.discount", systemImage: "percent")
                        .font(.subheadline.weight(.medium))
                    Spacer()
                    if cart.discountAmount > 0 {
                        Text("-\(settings.formatCurrency(cart.discountAmount))")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.green)
                    } else {
                        Text("common.add")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    Image(systemName: showDiscountEditor ? "chevron.up" : "chevron.down")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .buttonStyle(.plain)

            if showDiscountEditor {
                HStack(spacing: 10) {
                    Picker("", selection: $discountIsPercent) {
                        Text(settings.currencyCode).tag(false)
                        Text("%").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 110)

                    TextField("0", text: $discountInput)
                        .keyboardType(.decimalPad)
                        .focused($isNumericInputFocused)
                        .padding(10)
                        .background(Color(.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10))
                        .onChange(of: discountInput) { _, _ in applyDiscount() }
                        .onChange(of: discountIsPercent) { _, _ in applyDiscount() }

                    if cart.discountAmount > 0 {
                        Button {
                            discountInput = ""
                            cart.discount = .none
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }

    private var paymentMethodSelector: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("checkout.paymentMethod")
                .font(.caption.weight(.semibold))
                .textCase(.uppercase)
                .foregroundStyle(.secondary)

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                ForEach(PaymentMethod.allCases) { method in
                    let isSelected = selectedMethod == method
                    Button {
                        selectedMethod = method
                        errorMessage = nil
                        HapticService.light(enabled: settings.hapticsEnabled)
                        if method == .mixed && mixedCashText.isEmpty {
                            mixedCashText = String(format: "%.2f", (cart.total / 2).roundedToCents())
                        }
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: method.systemImage)
                                .font(.title3)
                            Text(method.localizedTitle)
                                .font(.subheadline.weight(.semibold))
                            Spacer()
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 14)
                        .background(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(isSelected ? settings.accentPalette.primaryColor.opacity(0.14) : Color(.secondarySystemGroupedBackground))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .stroke(isSelected ? settings.accentPalette.primaryColor : .clear, lineWidth: 2)
                                )
                        )
                        .foregroundStyle(isSelected ? settings.accentPalette.primaryColor : .primary)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var cashChangeCalculator: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("checkout.cashReceived")
                .font(.caption.weight(.semibold))
                .textCase(.uppercase)
                .foregroundStyle(.secondary)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(quickCashSuggestions, id: \.self) { suggestion in
                        let isExact = suggestion == cart.total
                        Button {
                            cashReceivedText = String(format: "%.2f", suggestion)
                            HapticService.light(enabled: settings.hapticsEnabled)
                        } label: {
                            Text(isExact ? String(localized: "checkout.exactAmount") : settings.formatCurrency(suggestion))
                                .font(.subheadline.weight(.semibold))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 9)
                                .background(Color(.tertiarySystemGroupedBackground), in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            HStack {
                TextField(String(localized: "checkout.cashPlaceholder"), text: $cashReceivedText)
                    .keyboardType(.decimalPad)
                    .focused($isNumericInputFocused)
                    .font(.title3.weight(.semibold))
                    .monospacedDigit()
                if !cashReceivedText.isEmpty {
                    Button {
                        cashReceivedText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(12)
            .background(Color(.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))

            if let change = changeToGive {
                HStack {
                    Text("checkout.changeToReturn")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    Text(settings.formatCurrency(change))
                        .font(.title2.weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(.green)
                }
                .padding(14)
                .background(Color.green.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))
            } else if let received = cashReceived, received < cart.total {
                let missing = (cart.total - received).roundedToCents()
                Text("\(String(localized: "checkout.missingAmount")): \(settings.formatCurrency(missing))")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.orange)
            }
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }

    private var mixedSplitCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("checkout.mixedSplitTitle")
                .font(.caption.weight(.semibold))
                .textCase(.uppercase)
                .foregroundStyle(.secondary)

            HStack {
                Label(PaymentMethod.cash.localizedTitle, systemImage: "banknote")
                    .font(.subheadline.weight(.medium))
                Spacer()
                TextField("0.00", text: $mixedCashText)
                    .keyboardType(.decimalPad)
                    .focused($isNumericInputFocused)
                    .multilineTextAlignment(.trailing)
                    .font(.headline)
                    .monospacedDigit()
                    .frame(width: 110)
                    .padding(8)
                    .background(Color(.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10))
            }

            Divider()

            HStack {
                Label(PaymentMethod.card.localizedTitle, systemImage: "creditcard")
                    .font(.subheadline.weight(.medium))
                Spacer()
                Text(settings.formatCurrency(mixedCardAmount))
                    .font(.headline)
                    .monospacedDigit()
                    .foregroundStyle(settings.accentPalette.primaryColor)
            }
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }

    private var externalTerminalBanner: some View {
        HStack(spacing: 12) {
            Image(systemName: terminal.selectedProvider.systemImage)
                .font(.title2)
                .foregroundStyle(settings.accentPalette.primaryColor)
            VStack(alignment: .leading, spacing: 2) {
                Text(terminal.selectedProvider.localizedTitle)
                    .font(.subheadline.weight(.semibold))
                Text(terminal.isActiveConnected
                     ? String(localized: "terminal.sumupLaunchHint")
                     : String(localized: "terminal.notConnectedHint"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }

    private var noteField: some View {
        TextField(String(localized: "checkout.notePlaceholder"), text: $note)
            .padding(14)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
    }

    private var confirmButtonBar: some View {
        VStack(spacing: 0) {
            Divider()
            Button {
                Task { await submitCheckout() }
            } label: {
                HStack(spacing: 10) {
                    if isProcessing {
                        ProgressView()
                            .tint(.white)
                    } else {
                        Image(systemName: "checkmark.circle.fill")
                    }
                    Text("\(String(localized: "checkout.confirm")) · \(settings.formatCurrency(cart.total))")
                        .font(.headline)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
            }
            .buttonStyle(.borderedProminent)
            .tint(settings.accentPalette.primaryColor)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .disabled(
                isProcessing ||
                cart.isEmpty ||
                hasInsufficientCash ||
                (selectedMethod == .mixed && (mixedCashAmount <= 0 || mixedCardAmount <= 0))
            )
            .padding(16)
            .background(.ultraThinMaterial)
        }
    }

    private func applyDiscount() {
        let normalized = discountInput.replacingOccurrences(of: ",", with: ".")
        guard let value = Double(normalized), value > 0 else {
            cart.discount = .none
            rebalanceMixedCashIfNeeded()
            return
        }
        cart.discount = discountIsPercent ? .percent(value) : .fixed(value)
        rebalanceMixedCashIfNeeded()
    }

    private func rebalanceMixedCashIfNeeded() {
        guard selectedMethod == .mixed, !mixedCashText.isEmpty else { return }
        if mixedCashAmount >= cart.total && cart.total > 0 {
            let half = (cart.total / 2).roundedToCents()
            mixedCashText = String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), half)
        }
    }

    @MainActor
    private func submitCheckout() async {
        errorMessage = nil
        var txCode: String? = nil

        let cardPortion: Double = switch selectedMethod {
        case .card: cart.total
        case .mixed: mixedCardAmount
        default: 0
        }

        if cardPortion > 0 && terminal.isExternalTerminalActive {
            isProcessing = true
            let result = await terminal.checkout(
                amount: cardPortion,
                currencyCode: settings.currencyCode,
                title: "\(settings.displayShopName) - \(session.name)"
            )
            isProcessing = false
            switch result {
            case .succeeded(let code):
                txCode = code
            case .cancelled:
                errorMessage = String(localized: "terminal.error.cancelled")
                return
            case .failed(let message):
                errorMessage = message
                return
            }
        }

        recordSaleDirectly(terminalCode: txCode)
    }

    @MainActor
    private func recordSaleDirectly(terminalCode: String?) {
        // A second tap landing before the sheet closes must not record an empty sale.
        guard !cart.isEmpty else { return }
        if selectedMethod == .mixed && (mixedCashAmount <= 0 || mixedCardAmount <= 0) {
            return
        }
        do {
            let sale = try cart.commitSaleVerified(
                in: session,
                context: modelContext,
                paymentMethod: selectedMethod,
                cashAmount: selectedMethod == .mixed ? mixedCashAmount : 0,
                cardAmount: selectedMethod == .mixed ? mixedCardAmount : 0,
                cashReceived: selectedMethod == .cash ? cashReceived : nil,
                terminalTransactionCode: terminalCode,
                note: note
            )
            didCompleteSale = true
            MarketLiveActivityManager.sync(session: session, settings: settings)
            HapticService.success(enabled: settings.hapticsEnabled)
            onCompleted(sale)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
            HapticService.warning(enabled: settings.hapticsEnabled)
        }
    }
}
