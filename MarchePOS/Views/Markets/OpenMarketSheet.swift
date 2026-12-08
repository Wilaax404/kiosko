import SwiftUI
import SwiftData

struct OpenMarketSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(AppSettings.self) private var settings

    @Query(
        filter: #Predicate<Product> { $0.isPermanent && $0.isActive },
        sort: [SortDescriptor(\Product.sortOrder), SortDescriptor(\Product.name)]
    )
    private var activeProducts: [Product]

    let onOpened: (MarketSession) -> Void

    @State private var name = ""
    @State private var location = ""
    @State private var date = Date()
    @State private var boothFeeText = ""
    @State private var extraExpensesText = ""
    @State private var startingCashText = ""
    @State private var revenueGoalText = ""
    @State private var weatherNote = ""
    @State private var enableStockTracking = true

    private func parseAmount(_ text: String) -> Double {
        Double(text.replacingOccurrences(of: ",", with: ".")) ?? 0
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(String(localized: "market.form.info")) {
                    TextField(String(localized: "market.form.namePlaceholder"), text: $name)
                    TextField(String(localized: "market.form.locationPlaceholder"), text: $location)
                    DatePicker(String(localized: "market.form.date"), selection: $date)
                    TextField(String(localized: "market.form.weatherPlaceholder"), text: $weatherNote)
                }

                Section {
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
                        TextField("0", text: $extraExpensesText)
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
                        TextField(String(localized: "common.optional"), text: $revenueGoalText)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 110)
                        Text(settings.currencyCode).foregroundStyle(.secondary)
                    }
                    HStack(spacing: 8) {
                        ForEach([150, 300, 500, 800], id: \.self) { preset in
                            Button("\(preset) \(settings.currencyCode)") {
                                revenueGoalText = "\(preset)"
                                HapticService.light(enabled: settings.hapticsEnabled)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                        }
                    }
                } header: {
                    Text("market.form.finances")
                } footer: {
                    Text("market.form.financesFooter")
                }

                if !activeProducts.isEmpty {
                    Section {
                        Toggle(String(localized: "market.form.initStock"), isOn: $enableStockTracking)
                    } footer: {
                        Text("market.form.initStockFooter")
                    }
                }
            }
            .navigationTitle("market.openTitle")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("common.cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("market.openAction") {
                        createMarket()
                    }
                    .fontWeight(.semibold)
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }

    private func createMarket() {
        let session = MarketSession(
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            location: location.trimmingCharacters(in: .whitespacesAndNewlines),
            date: date,
            status: .open,
            boothFee: max(0, parseAmount(boothFeeText)),
            extraExpenses: max(0, parseAmount(extraExpensesText)),
            startingCash: max(0, parseAmount(startingCashText)),
            revenueGoal: max(0, parseAmount(revenueGoalText)),
            weatherNote: weatherNote.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        modelContext.insert(session)

        if enableStockTracking {
            for product in activeProducts where product.defaultStockQuantity > 0 {
                let entry = MarketStockEntry(
                    session: session,
                    productId: product.id,
                    productName: product.name,
                    broughtQuantity: product.defaultStockQuantity
                )
                modelContext.insert(entry)
            }
        }

        MarketLiveActivityManager.sync(session: session, settings: settings)
        HapticService.success(enabled: settings.hapticsEnabled)
        onOpened(session)
        dismiss()
    }
}
