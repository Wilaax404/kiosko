import SwiftUI
import SwiftData

struct CategoriesSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(AppSettings.self) private var settings

    @Query(sort: [SortDescriptor(\ProductCategory.sortOrder), SortDescriptor(\ProductCategory.name)])
    private var categories: [ProductCategory]

    @State private var newName = ""
    @State private var selectedIcon = CategoryPresetColors.icons[0]
    @State private var selectedHex = CategoryPresetColors.all[0]

    var body: some View {
        NavigationStack {
            List {
                Section(String(localized: "categories.addSection")) {
                    TextField(String(localized: "categories.namePlaceholder"), text: $newName)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(CategoryPresetColors.all, id: \.self) { hex in
                                Button {
                                    selectedHex = hex
                                } label: {
                                    Circle()
                                        .fill(Color(hex: hex))
                                        .frame(width: 28, height: 28)
                                        .overlay(
                                            Circle()
                                                .stroke(Color.primary, lineWidth: selectedHex == hex ? 2.5 : 0)
                                                .padding(-3)
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 6)
                    }

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(CategoryPresetColors.icons, id: \.self) { icon in
                                Button {
                                    selectedIcon = icon
                                } label: {
                                    Image(systemName: icon)
                                        .font(.body)
                                        .frame(width: 36, height: 36)
                                        .background(
                                            selectedIcon == icon
                                                ? Color(hex: selectedHex).opacity(0.2)
                                                : Color(.tertiarySystemGroupedBackground),
                                            in: RoundedRectangle(cornerRadius: 10)
                                        )
                                        .foregroundStyle(selectedIcon == icon ? Color(hex: selectedHex) : .secondary)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 4)
                    }

                    Button {
                        addCategory()
                    } label: {
                        Label("categories.create", systemImage: "plus.circle.fill")
                            .fontWeight(.semibold)
                    }
                    .disabled(newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }

                Section(String(localized: "categories.existingSection")) {
                    if categories.isEmpty {
                        Text("categories.empty")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(categories) { category in
                            HStack(spacing: 12) {
                                Image(systemName: category.iconName)
                                    .foregroundStyle(Color(hex: category.colorHex))
                                    .frame(width: 28)
                                Text(category.name)
                                    .font(.subheadline.weight(.medium))
                                Spacer()
                                Text("\(category.safeProducts.count)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .onDelete { offsets in
                            for idx in offsets {
                                modelContext.delete(categories[idx])
                            }
                        }
                    }
                }
            }
            .navigationTitle("categories.title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("common.done") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
        }
    }

    private func addCategory() {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let category = ProductCategory(
            name: trimmed,
            iconName: selectedIcon,
            colorHex: selectedHex,
            sortOrder: categories.count
        )
        modelContext.insert(category)
        newName = ""
        HapticService.light(enabled: settings.hapticsEnabled)
    }
}
