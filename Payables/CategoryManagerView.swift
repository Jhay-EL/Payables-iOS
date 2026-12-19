//
//  CategoryManagerView.swift
//  Payables
//
//  Created for Payables Apple Multiplatform.
//

import SwiftUI
import SwiftData

struct CategoryManagerView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Category.name) private var categories: [Category]

    @State private var showingAddCategory = false
    @State private var newCategoryName = ""
    @State private var selectedIcon = "folder.fill"
    @State private var selectedColorHex = "#007AFF"

    private let availableIcons = [
        "folder.fill", "sparkles", "film.fill", "bolt.fill", "house.fill",
        "cloud.fill", "heart.fill", "car.fill", "fork.knife", "graduationcap.fill",
        "bag.fill", "gamecontroller.fill", "airplane", "gift.fill", "briefcase.fill"
    ]

    private let availableColors = [
        "#007AFF", "#34C759", "#FF9500", "#FF2D55", "#5856D6",
        "#AF52DE", "#5AC8FA", "#FFCC00", "#E50914", "#1DB954"
    ]

    var body: some View {
        List {
            Section("Categories (\(categories.count))") {
                ForEach(categories) { category in
                    HStack(spacing: NativeMetrics.iconToLabelSpacing) {
                        NativeIconBadge(systemName: category.iconName, tint: category.color)

                        Text(category.name)
                            .font(.body)
                            .foregroundStyle(.primary)
                            .nativeSeparatorAlignedToText()

                        Spacer(minLength: 8)

                        Text("\(category.payables?.count ?? 0)")
                            .appAmountFont(.body, weight: .regular)
                            .foregroundStyle(.secondary)
                    }
                    .appRowDensity()
                }
                .onDelete(perform: deleteCategories)
            }
            .nativeAdaptiveRowBackground()
        }
        .nativeGroupedListStyle()
        .navigationTitle("Manage Categories")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    showingAddCategory = true
                } label: {
                    Label("Add Category", systemImage: "plus")
                }
            }
        }
        .sheet(isPresented: $showingAddCategory) {
            NavigationStack {
                Form {
                    Section("Category Name") {
                        TextField("e.g. Subscriptions, Utilities", text: $newCategoryName)
                    }

                    Section("Icon") {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 12) {
                                ForEach(availableIcons, id: \.self) { icon in
                                    Button {
                                        selectedIcon = icon
                                    } label: {
                                        Image(systemName: icon)
                                            .font(.title3)
                                            .frame(width: 44, height: 44)
                                            .background(selectedIcon == icon ? Color(hex: selectedColorHex) : Color.secondary.opacity(0.12))
                                            .foregroundStyle(selectedIcon == icon ? .white : .primary)
                                            .clipShape(Circle())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }

                    Section("Color") {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 12) {
                                ForEach(availableColors, id: \.self) { hex in
                                    Button {
                                        selectedColorHex = hex
                                    } label: {
                                        Circle()
                                            .fill(Color(hex: hex))
                                            .frame(width: 36, height: 36)
                                            .overlay {
                                                if selectedColorHex == hex {
                                                    Image(systemName: "checkmark")
                                                        .font(.caption.bold())
                                                        .foregroundStyle(.white)
                                                }
                                            }
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }
                .navigationTitle("New Category")
                #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
                #endif
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") {
                            showingAddCategory = false
                        }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Add") {
                            let category = Category(
                                name: newCategoryName,
                                iconName: selectedIcon,
                                hexColor: selectedColorHex
                            )
                            modelContext.insert(category)
                            try? modelContext.save()
                            newCategoryName = ""
                            showingAddCategory = false
                        }
                        .disabled(newCategoryName.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
            }
            .presentationDetents([.medium])
        }
    }

    private func deleteCategories(at offsets: IndexSet) {
        for index in offsets {
            modelContext.delete(categories[index])
        }
        try? modelContext.save()
    }
}
