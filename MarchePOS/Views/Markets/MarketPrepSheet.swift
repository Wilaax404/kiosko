import SwiftUI
import SwiftData

struct PrepChecklistItem: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var title: String
    var isChecked: Bool = false
}

struct MarketPrepSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppSettings.self) private var settings

    @Query(
        filter: #Predicate<Product> { $0.isPermanent && $0.isActive },
        sort: [SortDescriptor(\Product.sortOrder), SortDescriptor(\Product.name)]
    )
    private var products: [Product]

    @Query(sort: [SortDescriptor(\MarketSession.date, order: .reverse)])
    private var sessions: [MarketSession]

    @State private var checklist: [PrepChecklistItem] = []
    @State private var newItemText = ""
    @State private var appliedIDs: Set<UUID> = []

    private static let storageKey = "kiosko.prep.checklist.v1"

    private var suggestions: [StockSuggestion] {
        MarketPrepService.buildStockSuggestions(products: products, sessions: sessions)
    }

    private var checkedCount: Int {
        checklist.filter(\.isChecked).count
    }

    var body: some View {
        NavigationStack {
            List {
                // 1. Smart Stock Advice based on past markets
                Section {
                    if suggestions.isEmpty {
                        Label("prep.noAdviceYet", systemImage: "sparkles")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(suggestions) { suggestion in
                            suggestionRow(suggestion)
                        }
                    }
                } header: {
                    Text("prep.adviceSection")
                } footer: {
                    Text("prep.adviceFooter")
                }

                // 2. Departure Checklist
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
            .onAppear(perform: loadChecklist)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("common.done") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
        }
    }

    private func suggestionRow(_ s: StockSuggestion) -> some View {
        let isIncrease = s.kind == .increase
        let wasApplied = appliedIDs.contains(s.productId)

        return HStack(spacing: 12) {
            Image(systemName: isIncrease ? "arrow.up.right.circle.fill" : "arrow.down.right.circle.fill")
                .font(.title2)
                .foregroundStyle(isIncrease ? .green : .orange)

            VStack(alignment: .leading, spacing: 3) {
                Text(s.productName)
                    .font(.subheadline.weight(.semibold))
                Text(isIncrease
                     ? String(format: String(localized: "prep.advice.increase"), Int((s.averageSellThrough * 100).rounded()), s.suggestedQty)
                     : String(format: String(localized: "prep.advice.reduce"), Int((s.averageSellThrough * 100).rounded()), s.suggestedQty))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button {
                if let product = products.first(where: { $0.id == s.productId }) {
                    product.defaultStockQuantity = s.suggestedQty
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
        if let data = UserDefaults.standard.data(forKey: Self.storageKey),
           let decoded = try? JSONDecoder().decode([PrepChecklistItem].self, from: data),
           !decoded.isEmpty {
            checklist = decoded
        } else {
            checklist = [
                PrepChecklistItem(title: String(localized: "prep.default.float")),
                PrepChecklistItem(title: String(localized: "prep.default.reader")),
                PrepChecklistItem(title: String(localized: "prep.default.battery")),
                PrepChecklistItem(title: String(localized: "prep.default.bags")),
                PrepChecklistItem(title: String(localized: "prep.default.prices")),
                PrepChecklistItem(title: String(localized: "prep.default.stand"))
            ]
            saveChecklist()
        }
    }

    private func saveChecklist() {
        if let data = try? JSONEncoder().encode(checklist) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
    }
}
