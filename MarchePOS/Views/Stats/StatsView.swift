import Charts
import SwiftUI
import SwiftData

enum StatsPeriod: String, CaseIterable, Identifiable {
    case week
    case month
    case quarter
    case year
    case all

    var id: String { rawValue }

    var localizedTitle: String {
        switch self {
        case .week: return String(localized: "stats.period.week")
        case .month: return String(localized: "stats.period.month")
        case .quarter: return String(localized: "stats.period.quarter")
        case .year: return String(localized: "stats.period.year")
        case .all: return String(localized: "stats.period.all")
        }
    }

    func includes(_ date: Date, relativeTo now: Date = Date()) -> Bool {
        let cal = Calendar.current
        switch self {
        case .week:
            return cal.isDate(date, equalTo: now, toGranularity: .weekOfYear)
        case .month:
            return cal.isDate(date, equalTo: now, toGranularity: .month)
        case .quarter:
            guard let start = cal.date(byAdding: .month, value: -3, to: now) else { return true }
            return date >= start
        case .year:
            return cal.isDate(date, equalTo: now, toGranularity: .year)
        case .all:
            return true
        }
    }
}

struct StatsView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(SubscriptionManager.self) private var subscriptions

    @Query(sort: [SortDescriptor(\MarketSession.date, order: .forward)])
    private var allSessions: [MarketSession]

    @State private var period: StatsPeriod = .year
    @State private var showPaywall = false
    @State private var sharePayload: SharePayload? = nil

    private var filteredSessions: [MarketSession] {
        allSessions.filter { period.includes($0.date) }
    }

    private var totalGross: Double {
        filteredSessions.reduce(0) { $0 + $1.grossRevenue }
    }

    private var totalNet: Double {
        filteredSessions.reduce(0) { $0 + $1.netProfit }
    }

    private var totalSalesCount: Int {
        filteredSessions.reduce(0) { $0 + $1.salesCount }
    }

    private var averageBasket: Double {
        totalSalesCount > 0 ? totalGross / Double(totalSalesCount) : 0
    }

    private var hourlySales: [(hour: Int, revenue: Double)] {
        var buckets: [Int: Double] = [:]
        let cal = Calendar.current
        for session in filteredSessions {
            for sale in session.activeSales {
                let h = cal.component(.hour, from: sale.timestamp)
                buckets[h, default: 0] += sale.total
            }
        }
        return buckets.map { (hour: $0.key, revenue: $0.value) }.sorted { $0.hour < $1.hour }
    }

    private var paymentBreakdown: [(method: String, amount: Double)] {
        let cash = filteredSessions.reduce(0) { $0 + $1.cashTotal }
        let card = filteredSessions.reduce(0) { $0 + $1.cardTotal }
        let check = filteredSessions.reduce(0) { $0 + $1.checkTotal }
        let transfer = filteredSessions.reduce(0) { $0 + $1.transferTotal }
        return [
            (PaymentMethod.cash.localizedTitle, cash),
            (PaymentMethod.card.localizedTitle, card),
            (PaymentMethod.check.localizedTitle, check),
            (PaymentMethod.transfer.localizedTitle, transfer)
        ].filter { $0.amount > 0 }
    }

    private var topProducts: [(name: String, qty: Int, revenue: Double)] {
        var buckets: [String: (qty: Int, revenue: Double)] = [:]
        for session in filteredSessions {
            for sale in session.activeSales {
                for line in sale.safeLines {
                    let cur = buckets[line.productName] ?? (0, 0)
                    buckets[line.productName] = (cur.qty + line.quantity, cur.revenue + line.subtotal)
                }
            }
        }
        return buckets
            .map { (name: $0.key, qty: $0.value.qty, revenue: $0.value.revenue) }
            .sorted { $0.revenue > $1.revenue }
            .prefix(7)
            .map { $0 }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    Picker("", selection: $period) {
                        ForEach(StatsPeriod.allCases) { p in
                            Text(p.localizedTitle).tag(p)
                        }
                    }
                    .pickerStyle(.segmented)

                    if filteredSessions.isEmpty {
                        ContentUnavailableView(
                            "stats.emptyTitle",
                            systemImage: "chart.bar.xaxis",
                            description: Text("stats.emptySubtitle")
                        )
                        .padding(.top, 40)
                    } else {
                        kpiGrid
                        revenueByMarketChart
                        if !hourlySales.isEmpty {
                            peakHoursChart
                        }
                        if !paymentBreakdown.isEmpty {
                            paymentSplitCard
                        }
                        if !topProducts.isEmpty {
                            topProductsCard
                        }
                        accountingExportCard
                    }
                }
                .padding(16)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("tab.stats")
            .sheet(isPresented: $showPaywall) {
                PaywallView(context: .exports)
            }
            .sheet(item: $sharePayload) { payload in
                ActivityShareSheet(items: [payload.url])
            }
        }
    }

    private var kpiGrid: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                MetricTile(
                    title: String(localized: "market.grossRevenue"),
                    value: settings.formatCurrency(totalGross),
                    subtitle: "\(filteredSessions.count) \(String(localized: "stats.marketsCount"))",
                    icon: settings.currencyCircleSymbol
                )
                MetricTile(
                    title: String(localized: "market.netProfit"),
                    value: settings.formatCurrency(totalNet),
                    icon: "chart.line.uptrend.xyaxis",
                    valueColor: totalNet >= 0 ? .green : .red
                )
            }
            HStack(spacing: 10) {
                MetricTile(
                    title: String(localized: "market.salesCount"),
                    value: "\(totalSalesCount)",
                    icon: "bag"
                )
                MetricTile(
                    title: String(localized: "market.avgBasket"),
                    value: settings.formatCurrency(averageBasket),
                    icon: "cart"
                )
            }
        }
    }

    private struct MarketChartPoint: Identifiable {
        let id: UUID
        let axisKey: String
        let label: String
        let gross: Double
        let net: Double
    }

    private func shortChartLabel(for name: String) -> String {
        let prefixes = [
            "Marché de l'", "Marché de l’", "Marché de la ",
            "Marché des ", "Marché du ", "Marché de ", "Marché ",
            "Market "
        ]
        var cleaned = name
        for prefix in prefixes {
            if cleaned.lowercased().hasPrefix(prefix.lowercased()) {
                let rest = String(cleaned.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
                if !rest.isEmpty {
                    cleaned = rest
                }
                break
            }
        }
        if let firstWord = cleaned.split(separator: " ").first, cleaned.count > 12 {
            cleaned = String(firstWord)
        }
        return cleaned
    }

    private var marketChartPoints: [MarketChartPoint] {
        let recent = Array(filteredSessions.suffix(8))
        let baseLabels = recent.map { shortChartLabel(for: $0.name) }
        let baseCounts = Dictionary(grouping: baseLabels, by: { $0 }).mapValues(\.count)
        var seenLabels: [String: Int] = [:]

        return zip(recent, baseLabels).map { session, base in
            let isDuplicate = (baseCounts[base] ?? 0) > 1
            var display = base
            if isDuplicate {
                let dateTag = session.date.formatted(.dateTime.day().month(.twoDigits))
                display = "\(base) \(dateTag)"
            }
            let occurrence = (seenLabels[display] ?? 0) + 1
            seenLabels[display] = occurrence
            if occurrence > 1 {
                display = "\(display) #\(occurrence)"
            }
            return MarketChartPoint(
                id: session.id,
                axisKey: display,
                label: display,
                gross: session.grossRevenue,
                net: session.netProfit
            )
        }
    }

    private var revenueByMarketChart: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("stats.chart.byMarket")
                .font(.headline)

            Chart(marketChartPoints) { point in
                BarMark(
                    x: .value("Market", point.axisKey),
                    y: .value("Revenue", point.gross)
                )
                .foregroundStyle(settings.accentPalette.primaryColor.gradient)
                .cornerRadius(6)

                LineMark(
                    x: .value("Market", point.axisKey),
                    y: .value("Net", point.net)
                )
                .foregroundStyle(.green)
                .symbol(.circle)
                .lineStyle(StrokeStyle(lineWidth: 2.5))
            }
            .frame(height: 210)

            HStack(spacing: 16) {
                Label("market.grossRevenue", systemImage: "square.fill")
                    .font(.caption)
                    .foregroundStyle(settings.accentPalette.primaryColor)
                Label("market.netProfit", systemImage: "circle.fill")
                    .font(.caption)
                    .foregroundStyle(.green)
            }
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func formattedHour(_ hour: Int) -> String {
        let comps = DateComponents(hour: hour)
        if let date = Calendar.current.date(from: comps) {
            return date.formatted(.dateTime.hour())
        }
        return "\(hour)h"
    }

    private var peakHoursChart: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("stats.chart.peakHours")
                .font(.headline)

            Chart(hourlySales, id: \.hour) { item in
                AreaMark(
                    x: .value("Hour", formattedHour(item.hour)),
                    y: .value("Revenue", item.revenue)
                )
                .foregroundStyle(settings.accentPalette.primaryColor.opacity(0.2))
                .interpolationMethod(.catmullRom)

                LineMark(
                    x: .value("Hour", formattedHour(item.hour)),
                    y: .value("Revenue", item.revenue)
                )
                .foregroundStyle(settings.accentPalette.primaryColor)
                .interpolationMethod(.catmullRom)
                .symbol(.circle)
                .lineStyle(StrokeStyle(lineWidth: 2.5))
            }
            .frame(height: 170)
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var paymentSplitCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("export.pdf.payments")
                .font(.headline)

            Chart(paymentBreakdown, id: \.method) { item in
                SectorMark(
                    angle: .value("Amount", item.amount),
                    innerRadius: .ratio(0.58),
                    angularInset: 2
                )
                .foregroundStyle(by: .value("Method", item.method))
                .cornerRadius(4)
            }
            .frame(height: 180)
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var topProductsCard: some View {
        let maxRev = max(0.01, topProducts.first?.revenue ?? 1)
        return VStack(alignment: .leading, spacing: 12) {
            Text("stats.topProducts")
                .font(.headline)

            ForEach(topProducts, id: \.name) { item in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(item.name)
                            .font(.subheadline.weight(.medium))
                        Spacer()
                        Text("\(item.qty)× · \(settings.formatCurrency(item.revenue))")
                            .font(.caption.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.secondary.opacity(0.14))
                            Capsule()
                                .fill(settings.accentPalette.primaryColor)
                                .frame(width: max(8, geo.size.width * (item.revenue / maxRev)))
                        }
                    }
                    .frame(height: 7)
                }
            }
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var accountingExportCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("stats.urssafTitle", systemImage: "doc.badge.arrow.up.fill")
                    .font(.headline)
                Spacer()
                if !subscriptions.isPro { ProBadge() }
            }
            Text("stats.urssafSubtitle")
                .font(.caption)
                .foregroundStyle(.secondary)

            Button {
                guard subscriptions.isPro else {
                    showPaywall = true
                    return
                }
                if let url = try? ExportService.exportRevenueLedgerCSV(
                    sessions: filteredSessions,
                    currencyCode: settings.currencyCode,
                    fileNamePrefix: "\(String(localized: "export.filePrefix.ledger"))_\(period.rawValue)"
                ) {
                    sharePayload = SharePayload(url: url)
                }
            } label: {
                Label("export.csv.action", systemImage: "square.and.arrow.up")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
            }
            .buttonStyle(.borderedProminent)
            .tint(settings.accentPalette.primaryColor)
            .clipShape(RoundedRectangle(cornerRadius: 12))
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}
