import SwiftUI
import SwiftData

struct PrepChecklistItem: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var title: String
    var isChecked: Bool = false
}

struct MarketPrepSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(AppSettings.self) private var settings
    @Environment(SubscriptionManager.self) private var subscriptions

    @Query(
        filter: #Predicate<Product> { $0.isPermanent && $0.isActive },
        sort: [SortDescriptor(\Product.sortOrder), SortDescriptor(\Product.name)]
    )
    private var products: [Product]

    @Query(sort: [SortDescriptor(\MarketSession.date, order: .reverse)])
    private var sessions: [MarketSession]

    @State private var checklist: [PrepChecklistItem] = []
    @State private var newItemText = ""
    @State private var frozenSuggestions: [StockSuggestion] = []
    @State private var appliedIDs: Set<UUID> = []
    @State private var showStockPaywall = false

    private static let storageKey = "kiosko.prep.checklist.v1"
    private static let initializedKey = "kiosko.prep.checklist.initialized.v1"

    private var checkedCount: Int {
        checklist.filter(\.isChecked).count
    }

    var body: some View {
        NavigationStack {
            List {
                // 1. Smart Stock Advice based on past markets (Pro feature)
                Section {
                    if !subscriptions.isPro {
                        Button {
                            showStockPaywall = true
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "sparkles")
                                    .font(.title3)
                                    .foregroundStyle(settings.accentPalette.primaryColor)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("prep.proUnlockTitle")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.primary)
                                    Text("prep.proUnlockSubtitle")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                ProBadge()
                            }
                            .padding(.vertical, 4)
                        }
                    } else if frozenSuggestions.isEmpty {
                        Label("prep.noAdviceYet", systemImage: "sparkles")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(frozenSuggestions) { suggestion in
                            suggestionRow(suggestion)
                        }
                    }
                } header: {
                    Text("prep.adviceSection")
                } footer: {
                    Text("prep.adviceFooter")
                }

                // 2. Departure Checklist (Free)
                Section {
                    if !checklist.isEmpty {
                        HStack {
                            Text("\(checkedCount) / \(checklist.count)")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(settings.accentPalette.primaryColor)
                            ProgressView(value: Double(checkedCount), total: Double(max(1, checklist.count)))
                                .tint(settings.accentPalette.primaryColor)
                        }
                    }

                    ForEach($checklist) { $item in
                        Button {
                            item.isChecked.toggle()
                            saveChecklist()
                            HapticService.light(enabled: settings.hapticsEnabled)
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: item.isChecked ? "checkmark.circle.fill" : "circle")
                                    .font(.title3)
                                    .foregroundStyle(item.isChecked ? .green : .secondary)
                                Text(item.title)
                                    .font(.subheadline)
                                    .strikethrough(item.isChecked)
                                    .foregroundStyle(item.isChecked ? .secondary : .primary)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                    .onDelete { offsets in
                        checklist.remove(atOffsets: offsets)
                        saveChecklist()
                    }

                    HStack {
                        TextField(String(localized: "prep.addItemPlaceholder"), text: $newItemText)
                        Button {
                            addChecklistItem()
                        } label: {
                            Image(systemName: "plus.circle.fill")
                                .font(.title3)
                                .foregroundStyle(settings.accentPalette.primaryColor)
                        }
                        .disabled(newItemText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                } header: {
                    HStack {
                        Text("prep.checklistSection")
                        Spacer()
                        if checkedCount > 0 {
                            Button("prep.resetChecks") {
                                for idx in checklist.indices {
                                    checklist[idx].isChecked = false
                                }
                                saveChecklist()
                            }
                            .font(.caption.weight(.semibold))
                            .textCase(nil)
                        }
                    }
                }
            }
            .navigationTitle("prep.title")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                loadChecklist()
                if frozenSuggestions.isEmpty {
                    frozenSuggestions = MarketPrepService.buildStockSuggestions(products: products, sessions: sessions)
                }
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("common.done") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
            .sheet(isPresented: $showStockPaywall) {
                PaywallView(context: .stock)
            }
        }
    }

    private func suggestionRow(_ s: StockSuggestion) -> some View {
        let isIncrease = s.kind == .increase
        let wasApplied = appliedIDs.contains(s.productId)

        let detailText: String
        if !s.hasTrackedStock {
            detailText = String(format: String(localized: "prep.advice.fromSales"), Int(s.averageUnitsSold.rounded()), s.suggestedQty)
        } else if isIncrease {
            detailText = String(format: String(localized: "prep.advice.increase"), Int((s.averageSellThrough * 100).rounded()), s.suggestedQty)
        } else {
            detailText = String(format: String(localized: "prep.advice.reduce"), Int((s.averageSellThrough * 100).rounded()), s.suggestedQty)
        }

        return HStack(spacing: 12) {
            Image(systemName: isIncrease ? "arrow.up.right.circle.fill" : "arrow.down.right.circle.fill")
                .font(.title2)
                .foregroundStyle(isIncrease ? .green : .orange)

            VStack(alignment: .leading, spacing: 3) {
                Text(s.productName)
                    .font(.subheadline.weight(.semibold))
                Text(detailText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button {
                if let product = products.first(where: { $0.id == s.productId }) {
                    product.defaultStockQuantity = s.suggestedQty
                    try? modelContext.save()
                    appliedIDs.insert(s.productId)
                    HapticService.success(enabled: settings.hapticsEnabled)
                }
            } label: {
                Text(wasApplied ? String(localized: "prep.applied") : String(localized: "prep.apply"))
                    .font(.caption.weight(.bold))
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
            .tint(wasApplied ? .green : settings.accentPalette.primaryColor)
            .disabled(wasApplied)
        }
        .padding(.vertical, 2)
    }

    private func addChecklistItem() {
        let trimmed = newItemText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        checklist.append(PrepChecklistItem(title: trimmed))
        newItemText = ""
        saveChecklist()
        HapticService.light(enabled: settings.hapticsEnabled)
    }

    private func loadChecklist() {
        let defaults = UserDefaults.standard
        if let data = defaults.data(forKey: Self.storageKey),
           let decoded = try? JSONDecoder().decode([PrepChecklistItem].self, from: data) {
            if !decoded.isEmpty || defaults.bool(forKey: Self.initializedKey) {
                checklist = decoded
                return
            }
        }
        checklist = [
            PrepChecklistItem(title: String(localized: "prep.default.float")),
            PrepChecklistItem(title: String(localized: "prep.default.reader")),
            PrepChecklistItem(title: String(localized: "prep.default.battery")),
            PrepChecklistItem(title: String(localized: "prep.default.bags")),
            PrepChecklistItem(title: String(localized: "prep.default.prices")),
            PrepChecklistItem(title: String(localized: "prep.default.stand"))
        ]
        defaults.set(true, forKey: Self.initializedKey)
        saveChecklist()
    }

    private func saveChecklist() {
        if let data = try? JSONEncoder().encode(checklist) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
            UserDefaults.standard.set(true, forKey: Self.initializedKey)
        }
    }
}
