import SwiftUI

struct QuickItemSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppSettings.self) private var settings

    let onAdd: (String, Double, Int) -> Void

    @State private var name = ""
    @State private var priceText = ""
    @State private var quantity = 1

    private var parsedPrice: Double? {
        let normalized = priceText.replacingOccurrences(of: ",", with: ".")
        guard let value = Double(normalized), value > 0 else { return nil }
        return value
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(String(localized: "quickItem.details")) {
                    TextField(String(localized: "quickItem.namePlaceholder"), text: $name)
                    HStack {
                        TextField(String(localized: "quickItem.pricePlaceholder"), text: $priceText)
                            .keyboardType(.decimalPad)
                        Text(settings.currencyCode)
                            .foregroundStyle(.secondary)
                    }
                    Stepper(value: $quantity, in: 1...99) {
                        HStack {
                            Text("quickItem.quantity")
                            Spacer()
                            Text("\(quantity)")
                                .font(.headline)
                                .monospacedDigit()
                        }
                    }
                }
            }
            .navigationTitle("quickItem.title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("common.cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("quickItem.add") {
                        if let price = parsedPrice {
                            let label = name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                ? String(localized: "quickItem.defaultName")
                                : name
                            onAdd(label, price, quantity)
                            dismiss()
                        }
                    }
                    .disabled(parsedPrice == nil)
                    .fontWeight(.semibold)
                }
            }
        }
        .presentationDetents([.medium])
    }
}
