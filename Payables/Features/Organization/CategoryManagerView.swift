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
    @State private var categoryToEdit: Category? = nil
    @State private var categoryPendingDelete: Category? = nil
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
        Group {
            #if os(macOS)
            macOSCategoriesGrid
            #else
            List {
                Section("Categories (\(categories.count))") {
                    ForEach(categories) { category in
                        Button {
                            prepareEdit(category)
                        } label: {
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
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .appRowDensity()
                    }
                    .onDelete(perform: deleteCategories)
                }
                .nativeAdaptiveRowBackground()
            }
            .nativeGroupedListStyle()
            #endif
        }
        .navigationTitle("Manage Categories")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    prepareNewCategory()
                    showingAddCategory = true
                } label: {
                    Label("Add Category", systemImage: "plus")
                }
                .help("New Category (⇧⌘N)")
            }
        }
        .sheet(isPresented: $showingAddCategory) {
            categoryEditorSheet(editingCategory: nil)
                .macOSSheetFrame(minWidth: 440, idealWidth: 460, minHeight: 420, idealHeight: 460)
        }
        .sheet(item: $categoryToEdit) { category in
            categoryEditorSheet(editingCategory: category)
                .macOSSheetFrame(minWidth: 440, idealWidth: 460, minHeight: 420, idealHeight: 460)
        }
        .alert(
            "Delete Category",
            isPresented: Binding(
                get: { categoryPendingDelete != nil },
                set: { if !$0 { categoryPendingDelete = nil } }
            ),
            presenting: categoryPendingDelete
        ) { category in
            Button("Delete", role: .destructive) {
                modelContext.delete(category)
                try? modelContext.save()
                categoryPendingDelete = nil
            }
            Button("Cancel", role: .cancel) {
                categoryPendingDelete = nil
            }
        } message: { category in
            let count = category.payables?.count ?? 0
            if count > 0 {
                Text("Delete '\(category.name)'? \(count) linked payable\(count == 1 ? "" : "s") will become uncategorized.")
            } else {
                Text("Are you sure you want to delete '\(category.name)'?")
            }
        }
    }

    #if os(macOS)
    private var macOSCategoriesGrid: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                DesktopSectionHeader(
                    title: "Categories",
                    count: categories.count,
                    trailingActionTitle: "Add Category",
                    trailingAction: {
                        prepareNewCategory()
                        showingAddCategory = true
                    }
                )

                if categories.isEmpty {
                    ContentUnavailableView(
                        "No Categories Yet",
                        systemImage: "folder",
                        description: Text("Create categories to organize your subscriptions and recurring bills.")
                    )
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 48)
                    .nativeSurfaceCard(cornerRadius: NativeMetrics.cardCornerRadius)
                } else {
                    LazyVGrid(
                        columns: [GridItem(.adaptive(minimum: 250, maximum: 360), spacing: 14)],
                        spacing: 14
                    ) {
                        ForEach(categories) { category in
                            HStack(spacing: 12) {
                                NativeIconBadge(
                                    systemName: category.iconName,
                                    tint: category.color,
                                    size: 38,
                                    cornerRadius: 10,
                                    symbolSize: 18
                                )

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(category.name)
                                        .font(.body.weight(.semibold))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)

                                    let count = category.payables?.count ?? 0
                                    Text("\(count) \(count == 1 ? "payable" : "payables")")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }

                                Spacer(minLength: 8)

                                HStack(spacing: 4) {
                                    Button {
                                        prepareEdit(category)
                                    } label: {
                                        Image(systemName: "pencil")
                                            .font(.caption.weight(.semibold))
                                            .frame(width: 26, height: 26)
                                    }
                                    .buttonStyle(.borderless)
                                    .help("Edit Category")

                                    Button(role: .destructive) {
                                        categoryPendingDelete = category
                                    } label: {
                                        Image(systemName: "trash")
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(.red)
                                            .frame(width: 26, height: 26)
                                    }
                                    .buttonStyle(.borderless)
                                    .help("Delete Category")
                                }
                            }
                            .padding(14)
                            .nativeSurfaceCard(cornerRadius: NativeMetrics.cardCornerRadius)
                            .desktopHoverCard(cornerRadius: NativeMetrics.cardCornerRadius)
                            .contextMenu {
                                Button {
                                    prepareEdit(category)
                                } label: {
                                    Label("Edit", systemImage: "pencil")
                                }
                                Divider()
                                Button(role: .destructive) {
                                    categoryPendingDelete = category
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 20)
            .macOSReadableWidth(980)
        }
        .background(AppCanvasBackdropView())
    }
    #endif

    private func categoryEditorSheet(editingCategory: Category?) -> some View {
        NavigationStack {
            Form {
                Section("Category Name") {
                    TextField("e.g. Subscriptions, Utilities", text: $newCategoryName)
                }

                Section("Icon") {
                    #if os(macOS)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 42), spacing: 10)], spacing: 10) {
                        ForEach(availableIcons, id: \.self) { icon in
                            Button {
                                selectedIcon = icon
                            } label: {
                                Image(systemName: icon)
                                    .font(.title3)
                                    .frame(width: 40, height: 40)
                                    .background(selectedIcon == icon ? Color(hex: selectedColorHex) : Color.secondary.opacity(0.12))
                                    .foregroundStyle(selectedIcon == icon ? .white : .primary)
                                    .clipShape(Circle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 4)
                    #else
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
                    #endif
                }

                Section("Color") {
                    #if os(macOS)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 34), spacing: 10)], spacing: 10) {
                        ForEach(availableColors, id: \.self) { hex in
                            Button {
                                selectedColorHex = hex
                            } label: {
                                Circle()
                                    .fill(Color(hex: hex))
                                    .frame(width: 32, height: 32)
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
                    #else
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
                    #endif
                }
            }
            .nativeGroupedFormStyle()
            .navigationTitle(editingCategory == nil ? "New Category" : "Edit Category")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        showingAddCategory = false
                        categoryToEdit = nil
                    }
                    .keyboardShortcut(.cancelAction)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(editingCategory == nil ? "Add" : "Save") {
                        let trimmed = newCategoryName.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !trimmed.isEmpty else { return }
                        if let editingCategory {
                            editingCategory.name = trimmed
                            editingCategory.iconName = selectedIcon
                            editingCategory.hexColor = selectedColorHex
                            categoryToEdit = nil
                        } else {
                            let category = Category(
                                name: trimmed,
                                iconName: selectedIcon,
                                hexColor: selectedColorHex
                            )
                            modelContext.insert(category)
                            showingAddCategory = false
                        }
                        try? modelContext.save()
                        newCategoryName = ""
                    }
                    .disabled(newCategoryName.trimmingCharacters(in: .whitespaces).isEmpty)
                    .keyboardShortcut(.defaultAction)
                }
            }
        }
        #if os(iOS)
        .presentationDetents([.medium])
        #endif
    }

    private func prepareNewCategory() {
        newCategoryName = ""
        selectedIcon = "folder.fill"
        selectedColorHex = "#007AFF"
    }

    private func prepareEdit(_ category: Category) {
        newCategoryName = category.name
        selectedIcon = category.iconName
        selectedColorHex = category.hexColor
        categoryToEdit = category
    }

    private func deleteCategories(at offsets: IndexSet) {
        for index in offsets {
            modelContext.delete(categories[index])
        }
        try? modelContext.save()
    }
}
