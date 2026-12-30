import StoreKit
import SwiftUI
import SwiftData

struct MarketDetailView: View {
    @Environment(\.requestReview) private var requestReview
    @Environment(AppSettings.self) private var settings
    @Environment(CartManager.self) private var cart
    @Environment(SubscriptionManager.self) private var subscriptions
    @AppStorage("kiosko_hasRequestedReview") private var hasRequestedReview = false

    @Query(sort: [SortDescriptor(\MarketSession.date, order: .reverse)])
    private var allSessions: [MarketSession]

    @Bindable var session: MarketSession

    @State private var showStockSheet = false
    @State private var showStorySheet = false
    @State private var showCloseConfirm = false
    @State private var showReopenConflictAlert = false
    @State private var showPaywall = false
    @State private var paywallContext: PaywallContext = .exports
    @State private var saleToCancel: Sale? = nil
    @State private var cancelReason = ""
    @State private var sharePayload: SharePayload? = nil
    @State private var showExpensesEditor = false

    private var otherOpenSession: MarketSession? {
        allSessions.first { $0.isOpen && $0.id != session.id }
    }

    var body: some View {
        List {
            // 1. Financial Hero
            Section {
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(session.location.isEmpty ? session.date.formatted(date: .abbreviated, time: .shortened) : "\(session.location) · \(session.date.formatted(date: .abbreviated, time: .shortened))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            if !session.weatherNote.isEmpty {
                                Text(session.weatherNote)
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        statusBadge
                    }

                    HStack(spacing: 10) {
                        MetricTile(
                            title: String(localized: "market.grossRevenue"),
                            value: settings.formatCurrency(session.grossRevenue),
                            icon: settings.currencyCircleSymbol
                        )
                        MetricTile(
                            title: String(localized: "market.netProfit"),
                            value: settings.formatCurrency(session.netProfit),
                            icon: "chart.line.uptrend.xyaxis",
                            valueColor: session.netProfit >= 0 ? .green : .red
                        )
                    }

                    HStack(spacing: 10) {
                        MetricTile(
                            title: String(localized: "market.salesCount"),
                            value: "\(session.salesCount)",
                            subtitle: "\(String(localized: "market.avgBasket")): \(settings.formatCurrency(session.averageBasket))"
                        )
                        MetricTile(
                            title: String(localized: "market.duration"),
                            value: session.durationFormatted,
                            subtitle: "\(String(localized: "market.totalCosts")): \(settings.formatCurrency(session.totalExpenses + session.totalCostOfGoods))"
                        )
                    }

                    if session.revenueGoal > 0 || session.totalExpenses > 0 {
                        VStack(alignment: .leading, spacing: 8) {
                            if session.totalExpenses > 0 {
                                HStack {
                                    Image(systemName: session.isBreakEvenReached ? "checkmark.seal.fill" : "flame.fill")
                                        .foregroundStyle(session.isBreakEvenReached ? .green : .orange)
                                    Text(session.isBreakEvenReached
                                         ? String(localized: "goal.breakEvenReached")
                                         : String(format: String(localized: "goal.remainingBreakEven"), settings.formatCurrency(session.remainingToBreakEven)))
                                        .font(.caption.weight(.semibold))
                                    Spacer()
                                    Text("\(Int((session.breakEvenProgress * 100).rounded())) %")
                                        .font(.caption.weight(.bold))
                                        .monospacedDigit()
                                        .foregroundStyle(session.isBreakEvenReached ? .green : .orange)
                                }
                                ProgressView(value: session.breakEvenProgress)
                                    .tint(session.isBreakEvenReached ? .green : .orange)
                            }

                            if session.revenueGoal > 0 {
                                HStack {
                                    Image(systemName: session.isGoalReached ? "trophy.fill" : "target")
                                        .foregroundStyle(session.isGoalReached ? .green : settings.accentPalette.primaryColor)
                                    Text(session.isGoalReached
                                         ? String(localized: "goal.reachedBadge")
                                         : String(format: String(localized: "goal.progressLabel"), Int((session.goalProgress * 100).rounded()), settings.formatCurrency(session.revenueGoal)))
                                        .font(.caption.weight(.semibold))
                                    Spacer()
                                }
                                ProgressView(value: session.goalProgress)
                                    .tint(session.isGoalReached ? .green : settings.accentPalette.primaryColor)
                            }
                        }
                        .padding(14)
                        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                }
                .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
                .listRowBackground(Color.clear)
            }

            // 2. Payment Breakdown & Cash Drawer
            Section(String(localized: "export.pdf.payments")) {
                paymentRow(method: .cash, amount: session.cashTotal)
                paymentRow(method: .card, amount: session.cardTotal)
                if session.checkTotal > 0 {
                    paymentRow(method: .check, amount: session.checkTotal)
                }
                if session.transferTotal > 0 {
                    paymentRow(method: .transfer, amount: session.transferTotal)
                }
                if session.startingCash > 0 {
                    HStack {
                        Label("market.expectedCashDrawer", systemImage: "tray.full.fill")
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                        Text(settings.formatCurrency(session.expectedCashInDrawer))
                            .font(.subheadline.weight(.bold))
                            .monospacedDigit()
                            .foregroundStyle(settings.accentPalette.primaryColor)
                    }
                }
            }

            // 3. Profitability Details (Editable expenses)
            Section {
                HStack {
                    Text("market.boothFee")
                    Spacer()
                    Text(settings.formatCurrency(session.boothFee))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                HStack {
                    Text("market.extraExpenses")
                    Spacer()
                    Text(settings.formatCurrency(session.extraExpenses))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                HStack {
                    Text("market.costOfGoods")
                    Spacer()
                    Text(settings.formatCurrency(session.totalCostOfGoods))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                Button {
                    showExpensesEditor = true
                } label: {
                    Label("market.editExpenses", systemImage: "pencil")
                }
            } header: {
                Text("market.profitBreakdown")
            }

            // 4. Stock Tracking
            Section {
                let entries = session.safeStockEntries.filter { $0.broughtQuantity > 0 }
                if entries.isEmpty {
                    Button {
                        openStockOrPaywall()
                    } label: {
                        HStack {
                            Label("stock.setupButton", systemImage: "shippingbox.fill")
                            Spacer()
                            if !subscriptions.isPro { ProBadge() }
                        }
                    }
                } else {
                    ForEach(entries) { entry in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(entry.productName)
                                    .font(.subheadline.weight(.medium))
                                Text("\(String(localized: "stock.sold")): \(entry.soldQuantity)/\(entry.broughtQuantity) · \(String(localized: "stock.wasted")): \(entry.wastedQuantity)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            StockPill(remaining: entry.remainingQuantity, brought: entry.broughtQuantity)
                        }
                    }
                    Button {
                        openStockOrPaywall()
                    } label: {
                        Label("stock.manageTitle", systemImage: "slider.horizontal.3")
                    }
                }
            } header: {
                Text("export.pdf.stock")
            }

            // 5. Exports (Story + PDF + URSSAF CSV)
            Section(String(localized: "market.exports")) {
                Button {
                    showStorySheet = true
                } label: {
                    HStack {
                        Label("story.createAction", systemImage: "sparkles.rectangle.stack.fill")
                            .foregroundStyle(settings.accentPalette.primaryColor)
                            .fontWeight(.semibold)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Button {
                    triggerExport {
                        try ExportService.generateMarketReportPDF(session: session, settings: settings)
                    }
                } label: {
                    HStack {
                        Label("export.pdf.action", systemImage: "doc.richtext.fill")
                        Spacer()
                        if !subscriptions.isPro { ProBadge() }
                    }
                }

                Button {
                    triggerExport {
                        try ExportService.exportRevenueLedgerCSV(
                            sessions: [session],
                            currencyCode: settings.currencyCode,
                            fileNamePrefix: "\(String(localized: "export.filePrefix.ledger"))_\(session.name)"
                        )
                    }
                } label: {
                    HStack {
                        Label("export.csv.action", systemImage: "tablecells.fill")
                        Spacer()
                        if !subscriptions.isPro { ProBadge() }
                    }
                }
            }

            // 6. Product Breakdown
            let breakdown = session.productBreakdown()
            if !breakdown.isEmpty {
                Section(String(localized: "export.pdf.products")) {
                    ForEach(breakdown, id: \.name) { row in
                        HStack {
                            Text("\(row.quantity)×")
                                .font(.caption.weight(.bold))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(settings.accentPalette.primaryColor.opacity(0.14), in: Capsule())
                                .foregroundStyle(settings.accentPalette.primaryColor)
                            Text(row.name)
                                .font(.subheadline)
                            Spacer()
                            Text(settings.formatCurrency(row.revenue))
                                .font(.subheadline.weight(.semibold))
                                .monospacedDigit()
                        }
                    }
                    if session.totalDiscounts > 0.001 {
                        HStack {
                            Label("export.pdf.discounts", systemImage: "tag.fill")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text("− \(settings.formatCurrency(session.totalDiscounts))")
                                .font(.subheadline.weight(.semibold))
                                .monospacedDigit()
                                .foregroundStyle(.orange)
                        }
                    }
                }
            }

            // 7. Chronological Sales Log
            Section(String(localized: "market.salesHistory")) {
                if session.safeSales.isEmpty {
                    Text("market.noSalesYet")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(session.safeSales) { sale in
                        saleRow(sale)
                    }
                }
            }

            // 8. Close / Reopen Action
            Section {
                if session.isOpen {
                    Button(role: .destructive) {
                        showCloseConfirm = true
                    } label: {
                        Label("market.closeAction", systemImage: "lock.fill")
                            .frame(maxWidth: .infinity)
                            .fontWeight(.semibold)
                    }
                } else {
                    Button {
                        if otherOpenSession != nil {
                            showReopenConflictAlert = true
                        } else {
                            session.status = .open
                            session.closedAt = nil
                            MarketLiveActivityManager.sync(session: session, settings: settings)
                            HapticService.light(enabled: settings.hapticsEnabled)
                        }
                    } label: {
                        Label("market.reopenAction", systemImage: "lock.open.fill")
                            .frame(maxWidth: .infinity)
                    }
                }
            }
        }
        .navigationTitle(session.name)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showStockSheet) {
            StockPrepSheet(session: session)
        }
        .sheet(isPresented: $showStorySheet) {
            StoryCardSheet(session: session)
        }
        .sheet(isPresented: $showPaywall) {
            PaywallView(context: paywallContext)
        }
        .sheet(isPresented: $showExpensesEditor) {
            MarketExpensesSheet(session: session)
        }
        .sheet(item: $sharePayload) { payload in
            ActivityShareSheet(items: [payload.url])
        }
        .confirmationDialog(String(localized: "market.closeConfirmTitle"), isPresented: $showCloseConfirm, titleVisibility: .visible) {
            Button(String(localized: "market.closeAction"), role: .destructive) {
                session.status = .closed
                session.closedAt = Date()
                cart.clear()
                MarketLiveActivityManager.endAll()
                HapticService.success(enabled: settings.hapticsEnabled)
                // Only ask for an App Store review after closing a REAL (non-demo) market with sales.
                if session.salesCount > 0 && !settings.isDemoMarket(session.id) && !hasRequestedReview {
                    hasRequestedReview = true
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(800))
                        guard !Task.isCancelled else { return }
                        requestReview()
                    }
                }
            }
            Button("common.cancel", role: .cancel) {}
        } message: {
            Text("market.closeConfirmMessage")
        }
        .alert(String(localized: "market.reopenConflictTitle"), isPresented: $showReopenConflictAlert) {
            Button("market.reopenConflictConfirm", role: .destructive) {
                for openMarket in allSessions where openMarket.isOpen && openMarket.id != session.id {
                    openMarket.status = .closed
                    openMarket.closedAt = Date()
                }
                cart.clear()
                session.status = .open
                session.closedAt = nil
                MarketLiveActivityManager.sync(session: session, settings: settings)
                HapticService.success(enabled: settings.hapticsEnabled)
            }
            Button("common.cancel", role: .cancel) {}
        } message: {
            Text(String(format: String(localized: "market.reopenConflictMessage"), otherOpenSession?.name ?? ""))
        }
        .alert(String(localized: "sale.cancelTitle"), isPresented: Binding(
            get: { saleToCancel != nil },
            set: { if !$0 { saleToCancel = nil; cancelReason = "" } }
        )) {
            TextField(String(localized: "sale.cancelReasonPlaceholder"), text: $cancelReason)
            Button("sale.cancelConfirm", role: .destructive) {
                if let sale = saleToCancel {
                    let trimmed = cancelReason.trimmingCharacters(in: .whitespacesAndNewlines)
                    CartManager.cancelSale(
                        sale,
                        reason: trimmed.isEmpty ? String(localized: "sale.cancelDefaultReason") : trimmed
                    )
                    MarketLiveActivityManager.sync(session: session.isOpen ? session : nil, settings: settings)
                    HapticService.warning(enabled: settings.hapticsEnabled)
                }
                saleToCancel = nil
                cancelReason = ""
            }
            Button("common.cancel", role: .cancel) {
                saleToCancel = nil
                cancelReason = ""
            }
        } message: {
            Text("sale.cancelMessage")
        }
    }

    private var statusBadge: some View {
        Text(session.isOpen ? String(localized: "market.status.open") : String(localized: "market.status.closed"))
            .font(.caption.weight(.bold))
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background((session.isOpen ? Color.green : Color.secondary).opacity(0.16), in: Capsule())
            .foregroundStyle(session.isOpen ? .green : .secondary)
    }

    private func paymentRow(method: PaymentMethod, amount: Double) -> some View {
        HStack {
            Label(method.localizedTitle, systemImage: method.systemImage)
            Spacer()
            Text(settings.formatCurrency(amount))
                .fontWeight(.semibold)
                .monospacedDigit()
        }
    }

    private func saleRow(_ sale: Sale) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: sale.isCancelled ? "xmark.circle.fill" : sale.paymentMethod.systemImage)
                .foregroundStyle(sale.isCancelled ? .red : settings.accentPalette.primaryColor)
                .frame(width: 24)
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(sale.timestamp.formatted(date: .omitted, time: .shortened))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    if !sale.receiptNumber.isEmpty {
                        Text("· \(sale.receiptNumber)")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                }
                Text(sale.summaryText)
                    .font(.subheadline)
                    .strikethrough(sale.isCancelled)
                    .foregroundStyle(sale.isCancelled ? .secondary : .primary)
                if sale.isCancelled {
                    Text("\(String(localized: "sale.cancelledTag")): \(sale.cancelReason)")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.red)
                }
            }

            Spacer()

            Text(settings.formatCurrency(sale.total))
                .font(.subheadline.weight(.bold))
                .monospacedDigit()
                .strikethrough(sale.isCancelled)
                .foregroundStyle(sale.isCancelled ? .secondary : .primary)
        }
        .swipeActions(edge: .trailing) {
            if !sale.isCancelled {
                Button(role: .destructive) {
                    saleToCancel = sale
                } label: {
                    Label("sale.cancelAction", systemImage: "arrow.uturn.backward.circle")
                }
            }
            Button {
                if let url = try? ExportService.generateReceiptPDF(sale: sale, settings: settings) {
                    sharePayload = SharePayload(url: url)
                }
            } label: {
                Label("checkout.receipt", systemImage: "square.and.arrow.up")
            }
            .tint(.blue)
        }
    }

    private func openStockOrPaywall() {
        if subscriptions.isPro {
            showStockSheet = true
        } else {
            paywallContext = .stock
            showPaywall = true
        }
    }

    private func triggerExport(_ builder: () throws -> URL) {
        guard subscriptions.isPro else {
            paywallContext = .exports
            showPaywall = true
            return
        }
        if let url = try? builder() {
            sharePayload = SharePayload(url: url)
        }
    }
}

struct MarketExpensesSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppSettings.self) private var settings
    @Bindable var session: MarketSession

    @State private var boothFeeText = ""
    @State private var extraText = ""
    @State private var startingCashText = ""
    @State private var goalText = ""
    @State private var weather = ""
    @State private var notes = ""

    var body: some View {
        NavigationStack {
            Form {
                Section(String(localized: "market.form.finances")) {
                    HStack {
                        Text("market.boothFee")
                        Spacer()
                        TextField("0", text: $boothFeeText)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 100)
                        Text(settings.currencyCode).foregroundStyle(.secondary)
                    }
                    HStack {
                        Text("market.extraExpenses")
                        Spacer()
                        TextField("0", text: $extraText)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 100)
                        Text(settings.currencyCode).foregroundStyle(.secondary)
                    }
                    HStack {
                        Text("market.startingCash")
                        Spacer()
                        TextField("0", text: $startingCashText)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 100)
                        Text(settings.currencyCode).foregroundStyle(.secondary)
                    }
                    HStack {
                        Text("market.revenueGoal")
                        Spacer()
                        TextField(String(localized: "common.optional"), text: $goalText)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 110)
                        Text(settings.currencyCode).foregroundStyle(.secondary)
                    }
                }
                Section(String(localized: "market.notesSection")) {
                    TextField(String(localized: "market.form.weatherPlaceholder"), text: $weather)
                    TextField(String(localized: "market.notesPlaceholder"), text: $notes, axis: .vertical)
                        .lineLimit(3...6)
                }
            }
            .navigationTitle("market.editExpenses")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                boothFeeText = session.boothFee > 0 ? String(format: "%.2f", session.boothFee) : ""
                extraText = session.extraExpenses > 0 ? String(format: "%.2f", session.extraExpenses) : ""
                startingCashText = session.startingCash > 0 ? String(format: "%.2f", session.startingCash) : ""
                goalText = session.revenueGoal > 0 ? String(format: "%.2f", session.revenueGoal) : ""
                weather = session.weatherNote
                notes = session.notes
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("common.cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("common.save") {
                        session.boothFee = max(0, Double(boothFeeText.replacingOccurrences(of: ",", with: ".")) ?? 0)
                        session.extraExpenses = max(0, Double(extraText.replacingOccurrences(of: ",", with: ".")) ?? 0)
                        session.startingCash = max(0, Double(startingCashText.replacingOccurrences(of: ",", with: ".")) ?? 0)
                        session.revenueGoal = max(0, Double(goalText.replacingOccurrences(of: ",", with: ".")) ?? 0)
                        session.weatherNote = weather
                        session.notes = notes
                        if session.isOpen {
                            MarketLiveActivityManager.sync(session: session, settings: settings)
                        }
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("common.done") {
                        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

struct ActivityShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: items, applicationActivities: nil)
        if let popover = controller.popoverPresentationController {
            popover.sourceView = controller.view
            popover.permittedArrowDirections = []
        }
        return controller
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
