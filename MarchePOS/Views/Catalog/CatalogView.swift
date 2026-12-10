import SwiftUI
import SwiftData

struct CatalogView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(AppSettings.self) private var settings
    @Environment(CartManager.self) private var cart
    @Environment(SubscriptionManager.self) private var subscriptions

    @Query(
        filter: #Predicate<Product> { $0.isPermanent },
        sort: [SortDescriptor(\Product.sortOrder), SortDescriptor(\Product.name)]
    )
    private var products: [Product]

    @Query private var orders: [CustomerOrder]

    @State private var searchText = ""
    @State private var editingProduct: Product? = nil
    @State private var showNewProduct = false
    @State private var showCategories = false
    @State private var showPaywall = false
    @State private var showStandPoster = false
    @State private var showPriceCalculator = false
    @State private var showOrders = false

    private var pendingOrdersCount: Int {
        orders.filter { $0.status != .delivered }.count
    }

    private var filteredProducts: [Product] {
        guard !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return products
        }
        return products.filter {
            $0.name.localizedCaseInsensitiveContains(searchText) ||
            ($0.category?.name.localizedCaseInsensitiveContains(searchText) ?? false)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                // Magnet Stand Tools strip (free tools for every maker)
                Section {
                    HStack(spacing: 10) {
                        catalogToolTile(
                            icon: "qrcode",
                            title: String(localized: "tools.posterShort"),
                            badge: nil
                        ) {
                            showStandPoster = true
                        }
                        catalogToolTile(
                            icon: "eurosign.gauge.chart.lefthalf.righthalf",
                            title: String(localized: "tools.calculatorShort"),
                            badge: nil
                        ) {
                            showPriceCalculator = true
                        }
                        catalogToolTile(
                            icon: "tray.full.fill",
                            title: String(localized: "tools.ordersShort"),
                            badge: pendingOrdersCount > 0 ? "\(pendingOrdersCount)" : nil
                        ) {
                            showOrders = true
                        }
                    }
                    .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0))
                    .listRowBackground(Color.clear)
                }

                if !subscriptions.isPro {
                    Section {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(products.count) / \(FreeTierLimits.maxProducts) \(String(localized: "catalog.freeQuota"))")
                                    .font(.subheadline.weight(.semibold))
                                Text("catalog.freeQuotaHint")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("pro.upgrade") { showPaywall = true }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)
                                .tint(settings.accentPalette.primaryColor)
                        }
                    }
                }

                if filteredProducts.isEmpty {
                    if !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !products.isEmpty {
                        ContentUnavailableView.search(text: searchText)
                            .listRowBackground(Color.clear)
                    } else {
                        ContentUnavailableView {
                            Label("catalog.emptyTitle", systemImage: "bag.badge.plus")
                        } description: {
                            Text("catalog.emptySubtitle")
                        } actions: {
                            Button("product.newTitle") { attemptAddProduct() }
                                .buttonStyle(.borderedProminent)
                                .tint(settings.accentPalette.primaryColor)
                        }
                        .listRowBackground(Color.clear)
                    }
                } else {
                    Section {
                        ForEach(filteredProducts) { product in
                            Button {
                                editingProduct = product
                            } label: {
                                productRow(product)
                            }
                            .buttonStyle(.plain)
                        }
                        .onDelete(perform: deleteProducts)
                    }
                }
            }
            .searchable(text: $searchText, prompt: Text("catalog.searchPrompt"))
            .navigationTitle("tab.catalog")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        showCategories = true
                    } label: {
                        Label("categories.title", systemImage: "folder")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        attemptAddProduct()
                    } label: {
                        Image(systemName: "plus")
                    }
                }
            }
            .sheet(isPresented: $showNewProduct) {
                ProductEditorSheet(product: nil)
            }
            .sheet(item: $editingProduct) { product in
                ProductEditorSheet(product: product)
            }
            .sheet(isPresented: $showCategories) {
                CategoriesSheet()
            }
            .sheet(isPresented: $showPaywall) {
                PaywallView(context: .productLimit)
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
        }
    }

    private func catalogToolTile(icon: String, title: String, badge: String?, action: @escaping () -> Void) -> some View {
        Button {
            HapticService.light(enabled: settings.hapticsEnabled)
            action()
        } label: {
            VStack(spacing: 6) {
                ZStack(alignment: .topTrailing) {
                    Image(systemName: icon)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(settings.accentPalette.primaryColor)
                        .frame(width: 36, height: 32)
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
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func productRow(_ product: Product) -> some View {
        HStack(spacing: 12) {
            Group {
                if let data = product.imageData, let uiImage = UIImage(data: data) {
                    Image(uiImage: uiImage)
                        .resizable()
                        .scaledToFill()
                } else {
                    let color = Color(hex: product.category?.colorHex ?? product.colorHex)
                    ZStack {
                        color.opacity(0.16)
                        if !product.emoji.isEmpty {
                            Text(product.emoji).font(.title3)
                        } else {
                            Image(systemName: product.category?.iconName ?? "bag.fill")
                                .foregroundStyle(color)
                        }
                    }
                }
            }
            .frame(width: 46, height: 46)
            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(product.name)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(product.isActive ? .primary : .secondary)
                    if !product.isActive {
                        Text("product.hiddenTag")
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.secondary.opacity(0.15), in: Capsule())
                            .foregroundStyle(.secondary)
                    }
                }

                HStack(spacing: 6) {
                    if let cat = product.category {
                        Text(cat.name)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if let margin = product.unitMargin {
                        Text("\(product.category != nil ? "· " : "")\(String(localized: "product.marginShort")): \(settings.formatCurrency(margin))")
                            .font(.caption)
                            .foregroundStyle(margin >= 0 ? .green : .red)
                    }
                }
            }

            Spacer()

            Text(settings.formatCurrency(product.price))
                .font(.subheadline.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(settings.accentPalette.primaryColor)
        }
        .padding(.vertical, 2)
    }

    private func attemptAddProduct() {
        if subscriptions.canCreateProduct(currentPermanentCount: products.count) {
            showNewProduct = true
        } else {
            showPaywall = true
        }
    }

    private func deleteProducts(at offsets: IndexSet) {
        for idx in offsets {
            let product = filteredProducts[idx]
            cart.removeProduct(product.id)
            modelContext.delete(product)
        }
    }
}
