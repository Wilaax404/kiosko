import SwiftData
import SwiftUI

struct CustomerOrdersSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(AppSettings.self) private var settings

    @Query(sort: [SortDescriptor(\CustomerOrder.createdAt, order: .reverse)])
    private var orders: [CustomerOrder]

    @Query(sort: [SortDescriptor(\MarketSession.date, order: .reverse)])
    private var sessions: [MarketSession]

    @State private var filterDelivered = false
    @State private var showNewOrder = false
    @State private var editingOrder: CustomerOrder? = nil

    private var activeMarketName: String {
        sessions.first(where: { $0.isOpen })?.name ?? ""
    }

    private var filteredOrders: [CustomerOrder] {
        orders.filter { filterDelivered ? $0.status == .delivered : $0.status != .delivered }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker("", selection: $filterDelivered) {
                        Text("orders.filter.active").tag(false)
                        Text("orders.filter.delivered").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                }

                if filteredOrders.isEmpty {
                    ContentUnavailableView {
                        Label(
                            filterDelivered ? "orders.emptyDeliveredTitle" : "orders.emptyActiveTitle",
                            systemImage: "tray.full"
                        )
                    } description: {
                        Text(filterDelivered ? "orders.emptyDeliveredSubtitle" : "orders.emptyActiveSubtitle")
                    } actions: {
                        if !filterDelivered {
                            Button("orders.newTitle") { showNewOrder = true }
                                .buttonStyle(.borderedProminent)
                                .tint(settings.accentPalette.primaryColor)
                        }
                    }
                    .listRowBackground(Color.clear)
                } else {
                    Section {
                        ForEach(filteredOrders) { order in
                            orderRow(order)
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    editingOrder = order
                                }
                        }
                        .onDelete(perform: deleteOrders)
                    }
                }
            }
            .navigationTitle("orders.title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("common.close") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showNewOrder = true
                    } label: {
                        Image(systemName: "plus")
                    }
                }
            }
            .sheet(isPresented: $showNewOrder) {
                OrderEditorSheet(order: nil, defaultMarketName: activeMarketName)
            }
            .sheet(item: $editingOrder) { order in
                OrderEditorSheet(order: order, defaultMarketName: activeMarketName)
            }
        }
    }

    private func orderRow(_ order: CustomerOrder) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(order.customerName.isEmpty ? String(localized: "orders.unnamedCustomer") : order.customerName)
                        .font(.headline)
                    if !order.contactInfo.isEmpty {
                        Text(order.contactInfo)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Button {
                    order.status = order.status.nextStatus
                    HapticService.light(enabled: settings.hapticsEnabled)
                } label: {
                    Text(order.status.localizedTitle)
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(statusColor(order.status).opacity(0.16), in: Capsule())
                        .foregroundStyle(statusColor(order.status))
                }
                .buttonStyle(.plain)
            }

            if !order.itemSummary.isEmpty {
                Text(order.itemSummary)
                    .font(.subheadline)
            }

            HStack(spacing: 12) {
                if order.totalAmount > 0 {
                    if order.isFullyPaid {
                        Label("orders.paidInFull", systemImage: "checkmark.circle.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.green)
                    } else {
                        Text("\(String(localized: "orders.remainingDue")): \(settings.formatCurrency(order.remainingDue))")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.orange)
                    }
                }
                Spacer()
                Text(order.createdAt.formatted(date: .abbreviated, time: .omitted))
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.vertical, 4)
    }

    private func statusColor(_ status: OrderStatus) -> Color {
        switch status {
        case .pending: return .orange
        case .ready: return .blue
        case .delivered: return .green
        }
    }

    private func deleteOrders(at offsets: IndexSet) {
        for idx in offsets {
            modelContext.delete(filteredOrders[idx])
        }
    }
}

struct OrderEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(AppSettings.self) private var settings

    @Query(
        filter: #Predicate<Product> { $0.isPermanent && $0.isActive },
        sort: [SortDescriptor(\Product.sortOrder), SortDescriptor(\Product.name)]
    )
    private var products: [Product]

    let order: CustomerOrder?
    let defaultMarketName: String

    @State private var customerName = ""
    @State private var contactInfo = ""
    @State private var itemSummary = ""
    @State private var totalText = ""
    @State private var depositText = ""
    @State private var notes = ""
    @State private var status: OrderStatus = .pending

    private var parsedTotal: Double {
        Double(totalText.replacingOccurrences(of: ",", with: ".")) ?? 0
    }

    private var parsedDeposit: Double {
        Double(depositText.replacingOccurrences(of: ",", with: ".")) ?? 0
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(String(localized: "orders.section.customer")) {
                    TextField(String(localized: "orders.customerPlaceholder"), text: $customerName)
                    TextField(String(localized: "orders.contactPlaceholder"), text: $contactInfo)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }

                Section(String(localized: "orders.section.details")) {
                    TextField(String(localized: "orders.itemPlaceholder"), text: $itemSummary, axis: .vertical)
                        .lineLimit(2...4)

                    if !products.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(products.prefix(8)) { product in
                                    Button {
                                        if itemSummary.isEmpty {
                                            itemSummary = "1× \(product.name)"
                                        } else {
                                            itemSummary += ", 1× \(product.name)"
                                        }
                                        let nextTotal = (parsedTotal + product.price).roundedToCents()
                                        totalText = String(format: "%.2f", nextTotal)
                                        HapticService.light(enabled: settings.hapticsEnabled)
                                    } label: {
                                        Text("\(product.emoji.isEmpty ? "" : "\(product.emoji) ")\(product.name)")
                                            .font(.caption.weight(.medium))
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 6)
                                            .background(settings.accentPalette.primaryColor.opacity(0.12), in: Capsule())
                                            .foregroundStyle(settings.accentPalette.primaryColor)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }

                    HStack {
                        Text("orders.totalLabel")
                        Spacer()
                        TextField("0.00", text: $totalText)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 96)
                        Text(settings.currencyCode).foregroundStyle(.secondary)
                    }

                    HStack {
                        Text("orders.depositLabel")
                        Spacer()
                        TextField("0.00", text: $depositText)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 96)
                        Text(settings.currencyCode).foregroundStyle(.secondary)
                    }

                    Picker(String(localized: "orders.statusLabel"), selection: $status) {
                        ForEach(OrderStatus.allCases) { s in
                            Text(s.localizedTitle).tag(s)
                        }
                    }
                }

                Section(String(localized: "orders.section.notes")) {
                    TextField(String(localized: "orders.notesPlaceholder"), text: $notes, axis: .vertical)
                        .lineLimit(2...4)
                }
            }
            .navigationTitle(order == nil ? String(localized: "orders.newTitle") : String(localized: "orders.editTitle"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("common.cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("common.save") {
                        save()
                    }
                    .fontWeight(.bold)
                    .disabled(customerName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
                              itemSummary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("common.done") {
                        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                    }
                }
            }
            .onAppear {
                if let order {
                    customerName = order.customerName
                    contactInfo = order.contactInfo
                    itemSummary = order.itemSummary
                    totalText = order.totalAmount > 0 ? String(format: "%.2f", order.totalAmount) : ""
                    depositText = order.depositPaid > 0 ? String(format: "%.2f", order.depositPaid) : ""
                    notes = order.notes
                    status = order.status
                }
            }
        }
    }

    private func save() {
        let rawDeposit = max(0, parsedDeposit).roundedToCents()
        let rawTotal = max(0, parsedTotal).roundedToCents()
        // If a merchant enters a deposit without typing a total, preserve the deposit as total instead of wiping it to 0.
        let cleanTotal = rawTotal == 0 && rawDeposit > 0 ? rawDeposit : rawTotal
        let cleanDeposit = min(rawDeposit, cleanTotal).roundedToCents()

        if let order {
            order.customerName = customerName.trimmingCharacters(in: .whitespacesAndNewlines)
            order.contactInfo = contactInfo.trimmingCharacters(in: .whitespacesAndNewlines)
            order.itemSummary = itemSummary.trimmingCharacters(in: .whitespacesAndNewlines)
            order.totalAmount = cleanTotal
            order.depositPaid = cleanDeposit
            order.notes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
            order.status = status
        } else {
            let created = CustomerOrder(
                customerName: customerName.trimmingCharacters(in: .whitespacesAndNewlines),
                contactInfo: contactInfo.trimmingCharacters(in: .whitespacesAndNewlines),
                itemSummary: itemSummary.trimmingCharacters(in: .whitespacesAndNewlines),
                totalAmount: cleanTotal,
                depositPaid: cleanDeposit,
                marketName: defaultMarketName,
                notes: notes.trimmingCharacters(in: .whitespacesAndNewlines),
                status: status
            )
            modelContext.insert(created)
        }
        HapticService.success(enabled: settings.hapticsEnabled)
        dismiss()
    }
}
