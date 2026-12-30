import PhotosUI
import SwiftUI
import SwiftData

struct ProductEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(AppSettings.self) private var settings
    @Environment(CartManager.self) private var cart
    @Environment(SubscriptionManager.self) private var subscriptions

    @Query(sort: [SortDescriptor(\ProductCategory.sortOrder), SortDescriptor(\ProductCategory.name)])
    private var categories: [ProductCategory]

    let product: Product?

    @State private var name = ""
    @State private var priceText = ""
    @State private var costPriceText = ""
    @State private var bundleEnabled = false
    @State private var bundleQty = 4
    @State private var bundlePriceText = ""
    @State private var emoji = ""
    @State private var defaultStock = 0
    @State private var isActive = true
    @State private var selectedCategory: ProductCategory? = nil
    @State private var selectedColorHex = CategoryPresetColors.all[0]
    @State private var photoItem: PhotosPickerItem? = nil
    @State private var imageData: Data? = nil
    @State private var showPriceCalculator = false
    @State private var showStockPaywall = false

    private var isBundleDiscountValid: Bool {
        guard bundleEnabled else { return true }
        guard let unit = parsedPrice, let bPrice = parsedBundlePrice else { return false }
        return bPrice < unit * Double(bundleQty)
    }

    private var parsedPrice: Double? {
        guard let v = Double(priceText.replacingOccurrences(of: ",", with: ".")), v > 0 else { return nil }
        return v.roundedToCents()
    }

    private var parsedCost: Double? {
        let trimmed = costPriceText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let v = Double(trimmed.replacingOccurrences(of: ",", with: ".")),
              v >= 0 else { return nil }
        return v.roundedToCents()
    }

    private var parsedBundlePrice: Double? {
        guard bundleEnabled else { return nil }
        guard let v = Double(bundlePriceText.replacingOccurrences(of: ",", with: ".")), v > 0 else { return nil }
        return v.roundedToCents()
    }

    private var liveMargin: (amount: Double, percent: Double)? {
        guard let p = parsedPrice, let c = parsedCost, p > 0 else { return nil }
        let m = (p - c).roundedToCents()
        return (m, (m / p) * 100)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 16) {
                        PhotosPicker(selection: $photoItem, matching: .images) {
                            Group {
                                if let imageData, let uiImage = UIImage(data: imageData) {
                                    Image(uiImage: uiImage)
                                        .resizable()
                                        .scaledToFill()
                                } else {
                                    ZStack {
                                        Color(hex: selectedColorHex).opacity(0.16)
                                        if !emoji.isEmpty {
                                            Text(emoji).font(.system(size: 32))
                                        } else {
                                            Image(systemName: "camera.fill")
                                                .font(.title2)
                                                .foregroundStyle(Color(hex: selectedColorHex))
                                        }
                                    }
                                }
                            }
                            .frame(width: 72, height: 72)
                            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }

                        VStack(alignment: .leading, spacing: 8) {
                            TextField(String(localized: "product.namePlaceholder"), text: $name)
                                .font(.headline)
                            HStack {
                                TextField(String(localized: "product.emojiPlaceholder"), text: $emoji)
                                    .frame(width: 90)
                                if imageData != nil {
                                    Button(String(localized: "product.removePhoto"), role: .destructive) {
                                        imageData = nil
                                        photoItem = nil
                                    }
                                    .font(.caption)
                                }
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }

                Section {
                    HStack {
                        Text("product.salePrice")
                        Spacer()
                        TextField("0.00", text: $priceText)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 100)
                        Text(settings.currencyCode).foregroundStyle(.secondary)
                    }

                    HStack {
                        Text("product.costPrice")
                        Spacer()
                        TextField(String(localized: "common.optional"), text: $costPriceText)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 110)
                        Text(settings.currencyCode).foregroundStyle(.secondary)
                    }

                    if let margin = liveMargin {
                        HStack {
                            Text("product.unitMargin")
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text("\(settings.formatCurrency(margin.amount)) (\(Int(margin.percent.rounded())) %)")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(margin.amount >= 0 ? .green : .red)
                        }
                    }

                    Button {
                        showPriceCalculator = true
                    } label: {
                        Label("calc.openFromProduct", systemImage: settings.currencyGaugeSymbol)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(settings.accentPalette.primaryColor)
                    }
                } header: {
                    Text("product.pricingSection")
                } footer: {
                    Text("product.costPriceFooter")
                }

                Section {
                    Toggle(String(localized: "product.bundleToggle"), isOn: $bundleEnabled)
                    if bundleEnabled {
                        Stepper(value: $bundleQty, in: 2...50) {
                            HStack {
                                Text("product.bundleQty")
                                Spacer()
                                Text("\(bundleQty)")
                                    .fontWeight(.semibold)
                                    .monospacedDigit()
                            }
                        }
                        HStack {
                            Text("product.bundlePrice")
                            Spacer()
                            TextField("10.00", text: $bundlePriceText)
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                                .frame(width: 100)
                            Text(settings.currencyCode).foregroundStyle(.secondary)
                        }
                        if !bundlePriceText.isEmpty && !isBundleDiscountValid {
                            Text("product.bundleInvalidWarning")
                                .font(.caption)
                                .foregroundStyle(.orange)
                        }
                    }
                } header: {
                    Text("product.bundleSection")
                } footer: {
                    Text("product.bundleFooter")
                }

                Section(String(localized: "product.organizationSection")) {
                    Picker(String(localized: "product.category"), selection: $selectedCategory) {
                        Text("product.noCategory").tag(Optional<ProductCategory>.none)
                        ForEach(categories) { cat in
                            Text(cat.name).tag(Optional(cat))
                        }
                    }

                    if subscriptions.isPro {
                        Stepper(value: $defaultStock, in: 0...999) {
                            HStack {
                                Text("product.defaultStock")
                                Spacer()
                                Text(defaultStock == 0 ? "—" : "\(defaultStock)")
                                    .fontWeight(.semibold)
                                    .monospacedDigit()
                            }
                        }
                    } else {
                        Button {
                            showStockPaywall = true
                        } label: {
                            HStack {
                                Text("product.defaultStock")
                                    .foregroundStyle(.primary)
                                Spacer()
                                ProBadge()
                            }
                        }
                    }

                    Toggle(String(localized: "product.visibleInRegister"), isOn: $isActive)
                }
            }
            .navigationTitle(product == nil ? String(localized: "product.newTitle") : String(localized: "product.editTitle"))
            .navigationBarTitleDisplayMode(.inline)
            .onAppear(perform: loadExisting)
            .onChange(of: photoItem) { _, newItem in
                Task {
                    if let raw = try? await newItem?.loadTransferable(type: Data.self),
                       let compressed = ProductImageService.preparedForStorage(raw) {
                        imageData = compressed
                    }
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("common.cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("common.save") {
                        save()
                    }
                    .fontWeight(.semibold)
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || parsedPrice == nil)
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("common.done") {
                        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                    }
                }
            }
            .sheet(isPresented: $showStockPaywall) {
                PaywallView(context: .stock)
            }
            .sheet(isPresented: $showPriceCalculator) {
                PriceCalculatorSheet(
                    initialPrice: parsedPrice,
                    initialCost: parsedCost
                ) { newPrice, newCost in
                    priceText = String(format: "%.2f", newPrice)
                    if newCost > 0 {
                        costPriceText = String(format: "%.2f", newCost)
                    }
                }
            }
        }
    }

    private func loadExisting() {
        guard let product else {
            selectedColorHex = settings.accentPalette.hex
            return
        }
        name = product.name
        priceText = String(format: "%.2f", product.price)
        if let cost = product.costPrice {
            costPriceText = String(format: "%.2f", cost)
        }
        bundleEnabled = product.hasBundleDeal
        if product.hasBundleDeal {
            bundleQty = product.bundleQuantity
            bundlePriceText = String(format: "%.2f", product.bundlePrice)
        }
        emoji = product.emoji
        defaultStock = product.defaultStockQuantity
        isActive = product.isActive
        selectedCategory = product.category
        selectedColorHex = product.colorHex
        imageData = product.imageData
    }

    private func save() {
        guard let price = parsedPrice else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedEmoji = String(emoji.trimmingCharacters(in: .whitespacesAndNewlines).prefix(2))

        let effectiveBundleQty = (bundleEnabled && isBundleDiscountValid && parsedBundlePrice != nil) ? bundleQty : 0
        let effectiveBundlePrice = (effectiveBundleQty >= 2 ? (parsedBundlePrice ?? 0) : 0)

        if let product {
            product.name = trimmed
            product.price = price
            product.costPrice = parsedCost
            product.bundleQuantity = effectiveBundleQty
            product.bundlePrice = effectiveBundlePrice
            product.category = selectedCategory
            if subscriptions.isPro {
                product.defaultStockQuantity = defaultStock
            }
            product.isActive = isActive
            product.emoji = trimmedEmoji
            product.colorHex = selectedCategory?.colorHex ?? selectedColorHex
            product.imageData = imageData
            cart.syncProduct(product)
        } else {
            let created = Product(
                name: trimmed,
                price: price,
                costPrice: parsedCost,
                bundleQuantity: effectiveBundleQty,
                bundlePrice: effectiveBundlePrice,
                category: selectedCategory,
                isPermanent: true,
                isActive: isActive,
                defaultStockQuantity: subscriptions.isPro ? defaultStock : 0,
                colorHex: selectedCategory?.colorHex ?? selectedColorHex,
                emoji: trimmedEmoji,
                imageData: imageData
            )
            modelContext.insert(created)
        }
        try? modelContext.save()
        HapticService.success(enabled: settings.hapticsEnabled)
        dismiss()
    }
}
