import SwiftUI
import SwiftData

struct HomeView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(SubscriptionManager.self) private var subscriptions

    @Query(sort: [SortDescriptor(\MarketSession.date, order: .reverse)])
    private var sessions: [MarketSession]

    @Query(filter: #Predicate<Product> { $0.isPermanent })
    private var permanentProducts: [Product]

    @Query private var orders: [CustomerOrder]

    let onGoToRegister: () -> Void
    let onGoToMarkets: () -> Void
    let onGoToCatalog: () -> Void

    @State private var showSettings = false
    @State private var showOpenMarket = false
    @State private var showPrepSheet = false
    @State private var showPaywall = false
    @State private var showStandPoster = false
    @State private var showPriceCalculator = false
    @State private var showOrders = false
    @State private var saleToCancel: Sale? = nil
    @State private var cancelReason = ""

    private var pendingOrdersCount: Int {
        orders.filter { $0.status != .delivered }.count
    }

    private var openMarket: MarketSession? {
        sessions.first { $0.isOpen }
    }

    private var hasAddedProduct: Bool { !permanentProducts.isEmpty }
    private var hasCreatedMarket: Bool { !sessions.isEmpty }
    private var hasRecordedSale: Bool { sessions.contains(where: { $0.salesCount > 0 }) }
    private var quickStartCompletedCount: Int {
        [hasAddedProduct, hasCreatedMarket, hasRecordedSale].filter { $0 }.count
    }
    private var shouldShowQuickStartGuide: Bool {
        !settings.hasDismissedQuickStartGuide && quickStartCompletedCount < 3
    }

    private var greetingLine: String {
        let name = settings.ownerName.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty {
            return String(localized: "home.greetingGeneric")
        }
        return String(format: String(localized: "home.greetingNamed"), name)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    // Header bar (mirrors Android HomeScreen header: shop logo, catalog & profile shortcuts)
                    headerBar

                    // Greeting & Date
                    VStack(alignment: .leading, spacing: 4) {
                        Text(greetingLine)
                            .font(.title.weight(.bold))
                        Text(openMarket != nil
                             ? String(localized: "home.subtitle.open")
                             : String(localized: "home.subtitle.closed"))
                            .font(.title2.weight(.bold))
                            .foregroundStyle(settings.accentPalette.primaryColor)
                        Text(Date().formatted(.dateTime.weekday(.wide).day().month(.wide)).capitalized)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .padding(.top, 2)
                    }

                    // Hero Revenue Card
                    heroCard

                    // Interactive First-Steps Checklist (auto-hides once completed or dismissed)
                    if shouldShowQuickStartGuide {
                        quickStartCard
                    }

                    // KPI Row (Avg basket + Card/Cash split)
                    kpiRow

                    // Primary Action Buttons
                    actionButtons

                    // Quick Stand Tools (Affiche QR, Calculateur Prix Juste, Commandes)
                    standToolsStrip

                    // Recent Sales
                    recentSalesSection
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 14)
            }
            .background(Color(.systemGroupedBackground))
            .navigationBarHidden(true)
            .sheet(isPresented: $showSettings) {
                SettingsView()
            }
            .sheet(isPresented: $showOpenMarket) {
                OpenMarketSheet { _ in
                    onGoToRegister()
                }
            }
            .sheet(isPresented: $showPaywall) {
                PaywallView(context: .marketLimit)
            }
            .sheet(isPresented: $showPrepSheet) {
                MarketPrepSheet()
            }
            .sheet(isPresented: $showStandPoster) {
                StandPosterSheet()
            }
            .sheet(isPresented: $showPriceCalculator) {
                PriceCalculatorSheet()
            }
            .sheet(isPresented: $showOrders) {
                CustomerOrdersSheet()
            }
            .onAppear {
                MarketLiveActivityManager.sync(session: openMarket, settings: settings)
            }
            .onChange(of: openMarket?.salesCount) { _, _ in
                MarketLiveActivityManager.sync(session: openMarket, settings: settings)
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
                        MarketLiveActivityManager.sync(session: openMarket, settings: settings)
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
    }

    private var headerBar: some View {
        HStack(spacing: 12) {
            ShopAvatarView(logoData: settings.shopLogoData, palette: settings.accentPalette, size: 46)

            VStack(alignment: .leading, spacing: 1) {
                Text(settings.displayShopName)
                    .font(.headline.weight(.bold))
                    .lineLimit(1)
                Text("home.brandSubtitle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button {
                onGoToCatalog()
            } label: {
                Image(systemName: "bag.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(settings.accentPalette.primaryColor)
                    .frame(width: 40, height: 40)
                    .background(Color(.secondarySystemGroupedBackground), in: Circle())
            }
            .accessibilityLabel(Text("tab.catalog"))

            Button {
                showPrepSheet = true
            } label: {
                Image(systemName: "checklist")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(settings.accentPalette.primaryColor)
                    .frame(width: 40, height: 40)
                    .background(Color(.secondarySystemGroupedBackground), in: Circle())
            }
            .accessibilityLabel(Text("prep.title"))

            Button {
                showSettings = true
            } label: {
                Image(systemName: "gearshape.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(settings.accentPalette.primaryColor)
                    .frame(width: 40, height: 40)
                    .background(Color(.secondarySystemGroupedBackground), in: Circle())
            }
            .accessibilityLabel(Text("settings.title"))
        }
    }

    private var heroCard: some View {
        let total = openMarket?.grossRevenue ?? 0
        let net = openMarket?.netProfit ?? 0
        let count = openMarket?.salesCount ?? 0

        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(openMarket?.name ?? String(localized: "home.noOpenMarketLabel"))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.92))
                Spacer()
                if openMarket != nil {
                    Text("\(count) \(count > 1 ? String(localized: "market.salesPlural") : String(localized: "market.saleSingular"))")
                        .font(.caption.weight(.bold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(.white.opacity(0.22), in: Capsule())
                        .foregroundStyle(.white)
                }
            }

            Text(settings.formatCurrency(total))
                .font(.system(size: 40, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white)

            if let market = openMarket {
                // Live break-even & goal progress inside the Hero card
                if market.revenueGoal > 0 {
                    VStack(alignment: .leading, spacing: 5) {
                        HStack {
                            Text(market.isGoalReached
                                 ? String(localized: "goal.reachedBadge")
                                 : String(format: String(localized: "goal.progressLabel"), Int((market.goalProgress * 100).rounded()), settings.formatCurrency(market.revenueGoal)))
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.white)
                            Spacer()
                            if market.isBreakEvenReached {
                                Text("goal.breakEvenShort")
                                    .font(.caption2.weight(.bold))
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(.white.opacity(0.24), in: Capsule())
                                    .foregroundStyle(.white)
                            }
                        }
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(.white.opacity(0.25))
                                Capsule()
                                    .fill(.white)
                                    .frame(width: max(6, geo.size.width * market.goalProgress))
                            }
                        }
                        .frame(height: 6)
                    }
                    .padding(.top, 2)
                } else if market.totalExpenses > 0 {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(market.isBreakEvenReached
                             ? String(localized: "goal.breakEvenReached")
                             : String(format: String(localized: "goal.remainingBreakEven"), settings.formatCurrency(market.remainingToBreakEven)))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white)
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(.white.opacity(0.25))
                                Capsule()
                                    .fill(.white)
                                    .frame(width: max(6, geo.size.width * market.breakEvenProgress))
                            }
                        }
                        .frame(height: 6)
                    }
                    .padding(.top, 2)
                }

                HStack(spacing: 12) {
                    Label("\(String(localized: "market.netShort")): \(settings.formatCurrency(net))", systemImage: "chart.line.uptrend.xyaxis")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.95))
                    Spacer()
                    if !market.location.isEmpty {
                        Label(market.location, systemImage: "mappin.and.ellipse")
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.85))
                            .lineLimit(1)
                    }
                }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            LinearGradient(
                colors: [settings.accentPalette.primaryColor, settings.accentPalette.secondaryColor],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ),
            in: RoundedRectangle(cornerRadius: 22, style: .continuous)
        )
        .shadow(color: settings.accentPalette.primaryColor.opacity(0.28), radius: 14, y: 6)
    }

    private var quickStartCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "sparkles")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(settings.accentPalette.primaryColor)
                Text("quickstart.title")
                    .font(.subheadline.weight(.bold))
                Text("\(quickStartCompletedCount)/3")
                    .font(.caption2.weight(.bold))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(settings.accentPalette.primaryColor.opacity(0.14), in: Capsule())
                    .foregroundStyle(settings.accentPalette.primaryColor)
                Spacer()
                Button {
                    withAnimation {
                        settings.hasDismissedQuickStartGuide = true
                    }
                } label: {
                    Image(systemName: "xmark")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.secondary)
                        .padding(6)
                }
                .buttonStyle(.plain)
            }

            ProgressView(value: Double(quickStartCompletedCount), total: 3)
                .tint(settings.accentPalette.primaryColor)

            VStack(spacing: 8) {
                quickStartRow(
                    number: "1",
                    title: String(localized: "quickstart.step1"),
                    isDone: hasAddedProduct
                ) {
                    onGoToCatalog()
                }
                quickStartRow(
                    number: "2",
                    title: String(localized: "quickstart.step2"),
                    isDone: hasCreatedMarket
                ) {
                    if openMarket != nil {
                        onGoToMarkets()
                    } else if subscriptions.canCreateMarket(currentMarketCount: settings.realMarketCount(in: sessions)) {
                        showOpenMarket = true
                    } else {
                        showPaywall = true
                    }
                }
                quickStartRow(
                    number: "3",
                    title: String(localized: "quickstart.step3"),
                    isDone: hasRecordedSale
                ) {
                    if openMarket != nil {
                        onGoToRegister()
                    } else if subscriptions.canCreateMarket(currentMarketCount: settings.realMarketCount(in: sessions)) {
                        showOpenMarket = true
                    } else {
                        showPaywall = true
                    }
                }
            }
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func quickStartRow(number: String, title: String, isDone: Bool, action: @escaping () -> Void) -> some View {
        Button {
            HapticService.light(enabled: settings.hapticsEnabled)
            action()
        } label: {
            HStack(spacing: 10) {
                if isDone {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.body)
                        .foregroundStyle(.green)
                        .frame(width: 22)
                } else {
                    Text(number)
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.white)
                        .frame(width: 22, height: 22)
                        .background(settings.accentPalette.primaryColor, in: Circle())
                }
                Text(title)
                    .font(.subheadline.weight(isDone ? .regular : .medium))
                    .strikethrough(isDone)
                    .foregroundStyle(isDone ? .secondary : .primary)
                Spacer()
                if !isDone {
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(.vertical, 4)
        }
        .buttonStyle(.plain)
    }

    private var kpiRow: some View {
        let cardAndCash = (openMarket?.cardTotal ?? 0) + (openMarket?.cashTotal ?? 0)
        let avg = openMarket?.averageBasket ?? 0
        let cardPct = cardAndCash > 0 ? Int(((openMarket?.cardTotal ?? 0) / cardAndCash * 100).rounded()) : 0
        let cashPct = cardAndCash > 0 ? max(0, 100 - cardPct) : 0

        return HStack(spacing: 10) {
            MetricTile(
                title: String(localized: "market.avgBasket"),
                value: settings.formatCurrency(avg),
                icon: "cart"
            )
            MetricTile(
                title: String(localized: "home.cardCashSplit"),
                value: cardAndCash > 0 ? "\(cardPct)% / \(cashPct)%" : "— / —",
                icon: "creditcard"
            )
        }
    }

    private var standToolsStrip: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("tools.sectionTitle")
                .font(.subheadline.weight(.bold))
                .foregroundStyle(.secondary)

            HStack(spacing: 10) {
                homeToolPill(icon: "qrcode", title: String(localized: "tools.posterShort"), badge: nil) {
                    showStandPoster = true
                }
                homeToolPill(icon: settings.currencyGaugeSymbol, title: String(localized: "tools.calculatorShort"), badge: nil) {
                    showPriceCalculator = true
                }
                homeToolPill(
                    icon: "tray.full.fill",
                    title: String(localized: "tools.ordersShort"),
                    badge: pendingOrdersCount > 0 ? "\(pendingOrdersCount)" : nil
                ) {
                    showOrders = true
                }
            }
        }
    }

    private func homeToolPill(icon: String, title: String, badge: String?, action: @escaping () -> Void) -> some View {
        Button {
            HapticService.light(enabled: settings.hapticsEnabled)
            action()
        } label: {
            VStack(spacing: 6) {
                ZStack(alignment: .topTrailing) {
                    Image(systemName: icon)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(settings.accentPalette.primaryColor)
                        .frame(width: 32, height: 28)
                    if let badge {
                        Text(badge)
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(settings.accentPalette.primaryColor, in: Capsule())
                            .offset(x: 8, y: -4)
                    }
                }
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .padding(.horizontal, 6)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 15, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var actionButtons: some View {
        HStack(spacing: 10) {
            Button {
                HapticService.medium(enabled: settings.hapticsEnabled)
                if openMarket != nil {
                    onGoToRegister()
                } else if subscriptions.canCreateMarket(currentMarketCount: settings.realMarketCount(in: sessions)) {
                    showOpenMarket = true
                } else {
                    showPaywall = true
                }
            } label: {
                Label(
                    openMarket != nil ? String(localized: "register.charge") : String(localized: "market.openTitle"),
                    systemImage: openMarket != nil ? "plus.circle.fill" : "storefront.fill"
                )
                .font(.subheadline.weight(.bold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 15)
            }
            .buttonStyle(.borderedProminent)
            .tint(settings.accentPalette.primaryColor)
            .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))

            Button {
                HapticService.light(enabled: settings.hapticsEnabled)
                onGoToMarkets()
            } label: {
                Label(
                    openMarket != nil ? String(localized: "home.viewMarket") : String(localized: "home.viewMarkets"),
                    systemImage: "list.bullet.rectangle"
                )
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 15)
            }
            .buttonStyle(.bordered)
            .tint(settings.accentPalette.primaryColor)
            .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
        }
    }

    private var recentSalesSection: some View {
        let recent = Array((openMarket?.safeSales ?? []).prefix(5))
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("home.recentSales")
                    .font(.title3.weight(.bold))
                Spacer()
                if let market = openMarket, !market.safeSales.isEmpty {
                    NavigationLink {
                        MarketDetailView(session: market)
                    } label: {
                        Text("home.seeAll")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(settings.accentPalette.primaryColor)
                    }
                }
            }

            if recent.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "receipt")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                    Text("home.noSalesToday")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 28)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
            } else {
                VStack(spacing: 8) {
                    ForEach(recent) { sale in
                        HStack(spacing: 12) {
                            Image(systemName: sale.isCancelled ? "xmark.circle.fill" : sale.paymentMethod.systemImage)
                                .font(.body.weight(.semibold))
                                .foregroundStyle(sale.isCancelled ? .red : settings.accentPalette.primaryColor)
                                .frame(width: 34, height: 34)
                                .background(
                                    (sale.isCancelled ? Color.red : settings.accentPalette.primaryColor).opacity(0.12),
                                    in: RoundedRectangle(cornerRadius: 10)
                                )

                            VStack(alignment: .leading, spacing: 2) {
                                Text(sale.summaryText)
                                    .font(.subheadline.weight(.semibold))
                                    .lineLimit(1)
                                    .strikethrough(sale.isCancelled)
                                Text("\(sale.timestamp.formatted(date: .omitted, time: .shortened)) · \(sale.paymentMethod.localizedTitle)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }

                            Spacer()

                            Text(settings.formatCurrency(sale.total))
                                .font(.subheadline.weight(.bold))
                                .monospacedDigit()
                                .strikethrough(sale.isCancelled)
                                .foregroundStyle(sale.isCancelled ? .secondary : .primary)

                            if !sale.isCancelled {
                                Button {
                                    saleToCancel = sale
                                } label: {
                                    Image(systemName: "arrow.uturn.backward.circle")
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(12)
                        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
                    }
                }
            }
        }
    }
}
