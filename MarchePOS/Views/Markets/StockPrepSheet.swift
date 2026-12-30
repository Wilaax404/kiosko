import SwiftUI
import SwiftData

struct StockPrepSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(AppSettings.self) private var settings

    @Query(
        filter: #Predicate<Product> { $0.isPermanent && $0.isActive },
        sort: [SortDescriptor(\Product.sortOrder), SortDescriptor(\Product.name)]
    )
    private var activeProducts: [Product]

    let session: MarketSession

    var body: some View {
        NavigationStack {
            List {
                if activeProducts.isEmpty {
                    ContentUnavailableView("stock.emptyTitle", systemImage: "shippingbox", description: Text("stock.emptySubtitle"))
                } else {
                    Section {
                        ForEach(activeProducts) { product in
                            stockRow(for: product)
                        }
                    } footer: {
                        Text("stock.helpFooter")
                    }
                }
            }
            .navigationTitle("stock.manageTitle")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("common.done") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
        }
    }

    private func stockRow(for product: Product) -> some View {
        let entry = session.stockEntry(for: product.id)
        let brought = entry?.broughtQuantity ?? 0
        let sold = entry?.soldQuantity ?? 0
        let wasted = entry?.wastedQuantity ?? 0

        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(product.name)
                    .font(.subheadline.weight(.semibold))
                Spacer()
                if brought > 0 {
                    StockPill(remaining: max(0, brought - sold - wasted), brought: brought)
                }
            }

            HStack {
                Stepper(value: Binding(
                    get: { brought },
                    set: { newValue in
                        updateBrought(for: product, value: newValue)
                    }
                ), in: 0...999) {
                    Text("\(String(localized: "stock.brought")): **\(brought)**")
                        .font(.caption)
                }
            }

            if brought > 0 {
                HStack {
                    Text("\(String(localized: "stock.sold")): \(sold)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Stepper(value: Binding(
                        get: { wasted },
                        set: { newValue in
                            updateWasted(for: product, value: newValue)
                        }
                    ), in: 0...max(0, brought - sold)) {
                        Text("\(String(localized: "stock.wasted")): **\(wasted)**")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                    .fixedSize()
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func updateBrought(for product: Product, value: Int) {
        if let entry = session.stockEntry(for: product.id) {
            entry.broughtQuantity = value
            entry.productName = product.name
            let maxWasted = max(0, value - entry.soldQuantity)
            if entry.wastedQuantity > maxWasted {
                entry.wastedQuantity = maxWasted
            }
        } else if value > 0 {
            let newEntry = MarketStockEntry(
                session: session,
                productId: product.id,
                productName: product.name,
                broughtQuantity: value
            )
            modelContext.insert(newEntry)
        }
        HapticService.light(enabled: settings.hapticsEnabled)
    }

    private func updateWasted(for product: Product, value: Int) {
        guard let entry = session.stockEntry(for: product.id) else { return }
        entry.wastedQuantity = value
        HapticService.light(enabled: settings.hapticsEnabled)
    }
}
