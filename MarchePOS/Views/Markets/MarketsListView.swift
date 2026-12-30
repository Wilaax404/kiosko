import SwiftUI
import SwiftData

struct MarketsListView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(AppSettings.self) private var settings
    @Environment(SubscriptionManager.self) private var subscriptions

    @Query(sort: [SortDescriptor(\MarketSession.date, order: .reverse)])
    private var sessions: [MarketSession]

    let onSwitchToRegister: () -> Void

    @State private var showOpenSheet = false
    @State private var showPrepSheet = false
    @State private var showPaywall = false
    @State private var marketPendingDeletion: MarketSession? = nil

    private var openSessions: [MarketSession] {
        sessions.filter { $0.isOpen }
    }

    private var openSession: MarketSession? {
        openSessions.first
    }

    private var closedSessions: [MarketSession] {
        sessions.filter { !$0.isOpen }
    }

    var body: some View {
        NavigationStack {
            List {
                if !openSessions.isEmpty {
                    Section(String(localized: "market.currentSection")) {
                        ForEach(openSessions) { active in
                            NavigationLink {
                                MarketDetailView(session: active)
                            } label: {
                                activeMarketCard(active)
                            }
                            .listRowInsets(EdgeInsets(top: 10, leading: 16, bottom: 10, trailing: 16))
                        }

                        Button {
                            onSwitchToRegister()
                        } label: {
                            Label("market.goToRegister", systemImage: "cart.fill")
                                .fontWeight(.semibold)
                                .foregroundStyle(settings.accentPalette.primaryColor)
                        }
                    }
                } else {
                    Section {
                        Button {
                            attemptOpenNewMarket()
                        } label: {
                            HStack(spacing: 14) {
                                Image(systemName: "plus.circle.fill")
                                    .font(.title2)
                                    .foregroundStyle(settings.accentPalette.primaryColor)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("market.openTitle")
                                        .font(.headline)
                                        .foregroundStyle(.primary)
                                    Text("market.openSubtitle")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                            }
                            .padding(.vertical, 6)
                        }
                    }
                }

                if !closedSessions.isEmpty {
                    Section(String(localized: "market.historySection")) {
                        ForEach(closedSessions) { session in
                            NavigationLink {
                                MarketDetailView(session: session)
                            } label: {
                                pastMarketRow(session)
                            }
                        }
                        .onDelete(perform: deleteMarkets)
                    }
                } else if openSession == nil {
                    ContentUnavailableView(
                        "market.emptyTitle",
                        systemImage: "tent.fill",
                        description: Text("market.emptySubtitle")
                    )
                    .listRowBackground(Color.clear)
                }
            }
            .navigationTitle("tab.markets")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        showPrepSheet = true
                    } label: {
                        Label("prep.title", systemImage: "checklist")
                    }
                }
                if openSession == nil {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            attemptOpenNewMarket()
                        } label: {
                            Image(systemName: "plus")
                        }
                    }
                }
            }
            .sheet(isPresented: $showOpenSheet) {
                OpenMarketSheet { _ in
                    onSwitchToRegister()
                }
            }
            .sheet(isPresented: $showPrepSheet) {
                MarketPrepSheet()
            }
            .sheet(isPresented: $showPaywall) {
                PaywallView(context: .marketLimit)
            }
            .confirmationDialog(
                String(localized: "market.deleteConfirmTitle"),
                isPresented: Binding(
                    get: { marketPendingDeletion != nil },
                    set: { if !$0 { marketPendingDeletion = nil } }
                ),
                titleVisibility: .visible,
                presenting: marketPendingDeletion
            ) { market in
                Button(String(localized: "market.deleteAction"), role: .destructive) {
                    modelContext.delete(market)
                    marketPendingDeletion = nil
                }
                Button("common.cancel", role: .cancel) {
                    marketPendingDeletion = nil
                }
            } message: { market in
                Text(String(format: String(localized: "market.deleteConfirmMessage"), market.name))
            }
        }
    }

    private func activeMarketCard(_ session: MarketSession) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                HStack(spacing: 6) {
                    Circle().fill(.green).frame(width: 8, height: 8)
                    Text("market.status.open")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.green)
                }
                Spacer()
                Text(session.durationFormatted)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Text(session.name)
                .font(.title3.weight(.bold))
            if !session.location.isEmpty {
                Text(session.location)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("market.grossRevenue")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text(settings.formatCurrency(session.grossRevenue))
                        .font(.headline.weight(.bold))
                        .monospacedDigit()
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("market.netProfit")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text(settings.formatCurrency(session.netProfit))
                        .font(.headline.weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(session.netProfit >= 0 ? .green : .red)
                }
                Spacer()
                Text("\(session.salesCount) \(session.salesCount > 1 ? String(localized: "market.salesPlural") : String(localized: "market.saleSingular"))")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }

    private func pastMarketRow(_ session: MarketSession) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(session.name)
                    .font(.subheadline.weight(.semibold))
                let dateStr = session.date.formatted(date: .abbreviated, time: .omitted)
                Text(session.location.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? dateStr : "\(dateStr) · \(session.location)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 3) {
                Text(settings.formatCurrency(session.grossRevenue))
                    .font(.subheadline.weight(.bold))
                    .monospacedDigit()
                Text("\(String(localized: "market.netShort")): \(settings.formatCurrency(session.netProfit))")
                    .font(.caption2.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(session.netProfit >= 0 ? .green : .red)
            }
        }
        .padding(.vertical, 2)
    }

    private func attemptOpenNewMarket() {
        if subscriptions.canCreateMarket(currentMarketCount: settings.realMarketCount(in: sessions)) {
            showOpenSheet = true
        } else {
            showPaywall = true
        }
    }

    /// Deleting a market also deletes all its sales (on every synced device), so the
    /// swipe only asks: the deletion happens once confirmed.
    private func deleteMarkets(at offsets: IndexSet) {
        guard let idx = offsets.first, closedSessions.indices.contains(idx) else { return }
        marketPendingDeletion = closedSessions[idx]
    }
}
