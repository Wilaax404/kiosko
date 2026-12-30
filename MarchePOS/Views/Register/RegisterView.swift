import SwiftUI
import SwiftData

struct RegisterView: View {
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(AppSettings.self) private var settings
    @Environment(CartManager.self) private var cart

    @Query(
        filter: #Predicate<Product> { $0.isPermanent && $0.isActive },
        sort: [SortDescriptor(\Product.sortOrder), SortDescriptor(\Product.name)]
    )
    private var activeProducts: [Product]

    @Query(sort: [SortDescriptor(\ProductCategory.sortOrder), SortDescriptor(\ProductCategory.name)])
    private var categories: [ProductCategory]

    @Query(sort: [SortDescriptor(\MarketSession.date, order: .reverse)])
    private var sessions: [MarketSession]

    let onOpenMarketTab: () -> Void
    let onOpenCatalogTab: () -> Void

    @State private var selectedCategoryID: UUID? = nil
    @State private var showQuickItemSheet = false
    @State private var showCartSheet = false
    @State private var pendingCheckoutFromCart = false
    @State private var showCheckoutSheet = false
    @State private var lastCompletedSale: Sale? = nil
    @State private var receiptSharePayload: SharePayload? = nil
    @State private var milestoneToast: String? = nil
    @State private var showConfetti = false

    private var openSession: MarketSession? {
        sessions.first { $0.isOpen }
    }

    private var filteredProducts: [Product] {
        guard let selectedCategoryID else { return activeProducts }
        return activeProducts.filter { $0.category?.id == selectedCategoryID }
    }

    var body: some View {
        NavigationStack {
            Group {
                if let session = openSession {
                    if sizeClass == .regular {
                        HStack(spacing: 0) {
                            productArea(session: session)
                            Divider()
                            sideCartPanel(session: session)
                                .frame(width: 340)
                        }
                    } else {
                        productArea(session: session)
                            .safeAreaInset(edge: .bottom) {
                                if !cart.isEmpty {
                                    iPhoneCartBar(session: session)
                                }
                            }
                    }
                } else {
                    noOpenMarketState
                }
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle(openSession?.name ?? String(localized: "tab.register"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if let session = openSession {
                    ToolbarItem(placement: .topBarLeading) {
                        HStack(spacing: 4) {
                            Text(settings.formatCurrency(session.grossRevenue))
                                .font(.subheadline.weight(.bold))
                                .monospacedDigit()
                                .lineLimit(1)
                        }
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, 6)
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            showQuickItemSheet = true
                        } label: {
                            Label("quickItem.short", systemImage: "plus.circle.fill")
                        }
                    }
                }
            }
            .sheet(isPresented: $showQuickItemSheet) {
                QuickItemSheet { name, price, qty in
                    cart.addCustomItem(name: name, price: price, quantity: qty)
                    HapticService.light(enabled: settings.hapticsEnabled)
                }
            }
            .sheet(isPresented: $showCartSheet, onDismiss: {
                if pendingCheckoutFromCart {
                    pendingCheckoutFromCart = false
                    showCheckoutSheet = true
                }
            }) {
                if let session = openSession {
                    NavigationStack {
                        sideCartPanel(session: session)
                            .navigationTitle("cart.title")
                            .navigationBarTitleDisplayMode(.inline)
                            .toolbar {
                                ToolbarItem(placement: .cancellationAction) {
                                    Button("common.close") { showCartSheet = false }
                                }
                            }
                    }
                    .presentationDetents([.medium, .large])
                }
            }
            .sheet(isPresented: $showCheckoutSheet) {
                if let session = openSession {
                    CheckoutSheet(session: session) { sale in
                        let reachedGoalNow = session.revenueGoal > 0
                            && session.isGoalReached
                            && (session.grossRevenue - sale.total) < session.revenueGoal
                        let reachedBreakEvenNow = session.totalExpenses > 0
                            && session.isBreakEvenReached
                            && (session.grossRevenue - sale.total) < session.totalExpenses

                        lastCompletedSale = sale
                        let completedID = sale.id
                        Task {
                            try? await Task.sleep(for: .seconds(7))
                            await MainActor.run {
                                if lastCompletedSale?.id == completedID {
                                    withAnimation { lastCompletedSale = nil }
                                }
                            }
                        }

                        if reachedGoalNow {
                            triggerMilestoneCelebration(String(localized: "goal.reachedBadge"))
                        } else if reachedBreakEvenNow {
                            triggerMilestoneCelebration(String(localized: "goal.breakEvenReached"))
                        }
                    }
                }
            }
            .sheet(item: $receiptSharePayload) { payload in
                ActivityShareSheet(items: [payload.url])
            }
            .onChange(of: categories.map(\.id)) { _, validIDs in
                if let selectedCategoryID, !validIDs.contains(selectedCategoryID) {
                    self.selectedCategoryID = nil
                }
            }
            .overlay(alignment: .top) {
                VStack(spacing: 8) {
                    if let milestoneToast {
                        HStack(spacing: 8) {
                            Image(systemName: "party.popper.fill")
                                .foregroundStyle(.yellow)
                            Text(milestoneToast)
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(.white)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(settings.accentPalette.primaryColor, in: Capsule())
                        .shadow(color: settings.accentPalette.primaryColor.opacity(0.35), radius: 10, y: 4)
                        .transition(.scale.combined(with: .opacity))
                    }
                    if let sale = lastCompletedSale {
                        saleSuccessBanner(sale: sale)
                            .transition(.move(edge: .top).combined(with: .opacity))
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
            }
            .overlay {
                if showConfetti {
                    ConfettiBurstView()
                }
            }
        }
    }

    private func productArea(session: MarketSession) -> some View {
        VStack(spacing: 0) {
            if !categories.isEmpty {
                categoryFilterStrip
            }

            if activeProducts.isEmpty {
                ContentUnavailableView {
                    Label("register.noProducts.title", systemImage: "shippingbox")
                } description: {
                    Text("register.noProducts.subtitle")
                } actions: {
                    Button("register.noProducts.cta") { onOpenCatalogTab() }
                        .buttonStyle(.borderedProminent)
                        .tint(settings.accentPalette.primaryColor)
                    Button("quickItem.title") { showQuickItemSheet = true }
                        .buttonStyle(.bordered)
                }
            } else if filteredProducts.isEmpty {
                ContentUnavailableView {
                    Label("register.emptyCategory.title", systemImage: "tag")
                } description: {
                    Text("register.emptyCategory.subtitle")
                } actions: {
                    Button("common.all") { selectedCategoryID = nil }
                        .buttonStyle(.borderedProminent)
                        .tint(settings.accentPalette.primaryColor)
                }
            } else {
                ScrollView {
                    let columns = sizeClass == .regular
                        ? [GridItem(.adaptive(minimum: 150, maximum: 190), spacing: 12)]
                        : [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]

                    LazyVGrid(columns: columns, spacing: 12) {
                        ForEach(filteredProducts) { product in
                            productTile(product: product, session: session)
                        }
                    }
                    .padding(16)
                }
            }
        }
    }

    private var categoryFilterStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                filterChip(title: String(localized: "common.all"), isSelected: selectedCategoryID == nil) {
                    selectedCategoryID = nil
                }
                ForEach(categories) { category in
                    filterChip(title: category.name, isSelected: selectedCategoryID == category.id) {
                        selectedCategoryID = category.id
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
        .background(Color(.systemBackground))
    }

    private func filterChip(title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button {
            action()
            HapticService.light(enabled: settings.hapticsEnabled)
        } label: {
            Text(title)
                .font(.subheadline.weight(isSelected ? .semibold : .medium))
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(
                    isSelected ? settings.accentPalette.primaryColor : Color(.secondarySystemGroupedBackground),
                    in: Capsule()
                )
                .foregroundStyle(isSelected ? .white : .primary)
        }
        .buttonStyle(.plain)
    }

    private func productTile(product: Product, session: MarketSession) -> some View {
        let inCartQty = cart.quantity(for: product.id)
        let stockEntry = session.stockEntry(for: product.id)
        let effectiveRemaining: Int? = stockEntry.flatMap { entry in
            entry.broughtQuantity > 0 ? max(0, entry.remainingQuantity - inCartQty) : nil
        }
        let isDepleted = effectiveRemaining == 0

        return Button {
            guard !isDepleted else {
                HapticService.warning(enabled: settings.hapticsEnabled)
                return
            }
            cart.addProduct(product)
            HapticService.light(enabled: settings.hapticsEnabled)
            if lastCompletedSale != nil {
                withAnimation { lastCompletedSale = nil }
            }
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                ZStack(alignment: .topTrailing) {
                    productArtwork(product: product)
                        .frame(height: 82)
                        .frame(maxWidth: .infinity)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                    if inCartQty > 0 {
                        Text("\(inCartQty)")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(settings.accentPalette.primaryColor, in: Capsule())
                            .padding(6)
                    }
                }

                Text(product.name)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                if product.hasBundleDeal {
                    Text(String(format: String(localized: "product.bundleBadge"), product.bundleQuantity, settings.formatCurrency(product.bundlePrice)))
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.green.opacity(0.14), in: Capsule())
                        .foregroundStyle(.green)
                }

                HStack(alignment: .center) {
                    Text(settings.formatCurrency(product.price))
                        .font(.headline.weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(settings.accentPalette.primaryColor)
                    Spacer()
                    if let entry = stockEntry, entry.broughtQuantity > 0, let rem = effectiveRemaining {
                        StockPill(remaining: rem, brought: entry.broughtQuantity)
                    }
                }
            }
            .padding(10)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color(.secondarySystemGroupedBackground))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .stroke(inCartQty > 0 ? settings.accentPalette.primaryColor : .clear, lineWidth: 2)
                    )
            )
            .opacity(isDepleted ? 0.5 : 1)
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func productArtwork(product: Product) -> some View {
        if let image = ProductImageService.thumbnail(for: product) {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
        } else {
            let tint = Color(hex: product.category?.colorHex ?? product.colorHex)
            ZStack {
                tint.opacity(0.14)
                if !product.emoji.isEmpty {
                    Text(product.emoji)
                        .font(.system(size: 36))
                } else {
                    Image(systemName: product.category?.iconName ?? "bag.fill")
                        .font(.system(size: 28, weight: .semibold))
                        .foregroundStyle(tint)
                }
            }
        }
    }

    private func iPhoneCartBar(session: MarketSession) -> some View {
        HStack(spacing: 12) {
            Button {
                showCartSheet = true
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(cart.itemCount) \(cart.itemCount > 1 ? String(localized: "cart.itemsPlural") : String(localized: "cart.itemSingular"))")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    Text(settings.formatCurrency(cart.total))
                        .font(.title3.weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(.primary)
                }
            }
            .buttonStyle(.plain)

            Spacer()

            Button {
                showCheckoutSheet = true
                HapticService.medium(enabled: settings.hapticsEnabled)
            } label: {
                Label("register.charge", systemImage: "creditcard.fill")
                    .font(.headline)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 13)
            }
            .buttonStyle(.borderedProminent)
            .tint(settings.accentPalette.primaryColor)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.ultraThinMaterial)
        .overlay(alignment: .top) { Divider() }
    }

    private func sideCartPanel(session: MarketSession) -> some View {
        VStack(spacing: 0) {
            HStack {
                Text("cart.title")
                    .font(.headline)
                Spacer()
                if !cart.isEmpty {
                    Button("cart.clear", role: .destructive) {
                        cart.clear()
                    }
                    .font(.caption.weight(.semibold))
                }
            }
            .padding(16)

            Divider()

            if cart.isEmpty {
                ContentUnavailableView("cart.emptyTitle", systemImage: "cart", description: Text("cart.emptySubtitle"))
            } else {
                List {
                    ForEach(cart.items) { item in
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.name)
                                    .font(.subheadline.weight(.semibold))
                                HStack(spacing: 6) {
                                    Text(settings.formatCurrency(item.subtotal))
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.secondary)
                                    if item.bundleSavings > 0 {
                                        Text(String(format: String(localized: "cart.bundleSaved"), settings.formatCurrency(item.bundleSavings)))
                                            .font(.caption2.weight(.bold))
                                            .foregroundStyle(.green)
                                    }
                                }
                            }
                            Spacer()
                            HStack(spacing: 10) {
                                Button {
                                    cart.decrement(item.id)
                                    HapticService.light(enabled: settings.hapticsEnabled)
                                } label: {
                                    Image(systemName: "minus.circle.fill")
                                        .font(.title3)
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)

                                Text("\(item.quantity)")
                                    .font(.subheadline.weight(.bold))
                                    .monospacedDigit()
                                    .frame(minWidth: 20)

                                let canIncrement: Bool = {
                                    guard let pid = item.productId,
                                          let entry = session.stockEntry(for: pid),
                                          entry.broughtQuantity > 0 else { return true }
                                    return item.quantity < entry.remainingQuantity
                                }()

                                Button {
                                    guard canIncrement else {
                                        HapticService.warning(enabled: settings.hapticsEnabled)
                                        return
                                    }
                                    cart.increment(item.id)
                                    HapticService.light(enabled: settings.hapticsEnabled)
                                } label: {
                                    Image(systemName: "plus.circle.fill")
                                        .font(.title3)
                                        .foregroundStyle(canIncrement ? settings.accentPalette.primaryColor : .secondary.opacity(0.35))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .listStyle(.plain)

                VStack(spacing: 12) {
                    Divider()
                    HStack {
                        Text("cart.total")
                            .font(.headline)
                        Spacer()
                        Text(settings.formatCurrency(cart.total))
                            .font(.title2.weight(.bold))
                            .monospacedDigit()
                    }
                    Button {
                        if showCartSheet {
                            pendingCheckoutFromCart = true
                            showCartSheet = false
                        } else {
                            showCheckoutSheet = true
                        }
                    } label: {
                        Text("\(String(localized: "register.charge")) · \(settings.formatCurrency(cart.total))")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(settings.accentPalette.primaryColor)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .padding(16)
                .background(Color(.secondarySystemGroupedBackground))
            }
        }
        .background(Color(.systemBackground))
    }

    private var noOpenMarketState: some View {
        ContentUnavailableView {
            Label("register.noMarket.title", systemImage: "storefront")
        } description: {
            Text("register.noMarket.subtitle")
        } actions: {
            Button("register.noMarket.cta") {
                onOpenMarketTab()
            }
            .buttonStyle(.borderedProminent)
            .tint(settings.accentPalette.primaryColor)
        }
    }

    private func saleSuccessBanner(sale: Sale) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "checkmark.circle.fill")
                .font(.title2)
                .foregroundStyle(.green)

            VStack(alignment: .leading, spacing: 2) {
                Text("\(String(localized: "checkout.recorded")) · \(settings.formatCurrency(sale.total))")
                    .font(.subheadline.weight(.bold))
                if let change = sale.changeGiven, change > 0 {
                    Text("\(String(localized: "checkout.changeGiven")): \(settings.formatCurrency(change))")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.green)
                } else {
                    Text(sale.paymentMethod.localizedTitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()

            Button {
                if let url = try? ExportService.generateReceiptPDF(sale: sale, settings: settings) {
                    receiptSharePayload = SharePayload(url: url)
                }
            } label: {
                Label("checkout.receipt", systemImage: "square.and.arrow.up")
                    .font(.caption.weight(.semibold))
            }
            .buttonStyle(.bordered)

            Button {
                withAnimation { lastCompletedSale = nil }
            } label: {
                Image(systemName: "xmark")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
    }

    private func triggerMilestoneCelebration(_ message: String) {
        withAnimation(.spring(response: 0.35, dampingFraction: 0.7)) {
            milestoneToast = message
            showConfetti = true
        }
        HapticService.success(enabled: settings.hapticsEnabled)
        Task {
            try? await Task.sleep(for: .seconds(3.5))
            await MainActor.run {
                withAnimation {
                    milestoneToast = nil
                    showConfetti = false
                }
            }
        }
    }
}
