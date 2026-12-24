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

    var body: some View {
        Group {
            #if os(macOS)
            macOSCategoriesGrid
            #else
            List {
                Section("Categories (\(categories.count))") {
                    ForEach(categories) { category in
                        Button {
                            categoryToEdit = category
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
                    showingAddCategory = true
                } label: {
                    Label("Add Category", systemImage: "plus")
                }
                .help("New Category (⇧⌘N)")
            }
            .preferVerticalBarAxis()
        }
        .sheet(isPresented: $showingAddCategory) {
            CategoryEditorSheet(editingCategory: nil)
                .macOSSheetFrame(minWidth: 440, idealWidth: 480, minHeight: 500, idealHeight: 540)
        }
        .sheet(item: $categoryToEdit) { category in
            CategoryEditorSheet(editingCategory: category)
                .macOSSheetFrame(minWidth: 440, idealWidth: 480, minHeight: 500, idealHeight: 540)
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
                    count: categories.count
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
                                        categoryToEdit = category
                                    } label: {
                                        Image(systemName: "pencil")
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(.secondary)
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
                            .nativeSurfaceCard(cornerRadius: NativeMetrics.cardCornerRadius, interactive: true)
                            .contextMenu {
                                Button {
                                    categoryToEdit = category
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

    private func deleteCategories(at offsets: IndexSet) {
        for index in offsets {
            modelContext.delete(categories[index])
        }
        try? modelContext.save()
    }
}

private struct CategoryIconOption: Identifiable, Hashable {
    let id: String
    let label: String
}

struct CategoryEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    let editingCategory: Category?

    @State private var categoryName: String
    @State private var selectedIcon: String
    @State private var selectedColorHex: String
    @State private var customColor: Color

    private let availableIcons: [CategoryIconOption] = [
        CategoryIconOption(id: "folder.fill", label: "General"),
        CategoryIconOption(id: "sparkles", label: "Subscriptions"),
        CategoryIconOption(id: "film.fill", label: "Entertainment"),
        CategoryIconOption(id: "bolt.fill", label: "Utilities"),
        CategoryIconOption(id: "house.fill", label: "Housing"),
        CategoryIconOption(id: "cloud.fill", label: "Cloud"),
        CategoryIconOption(id: "heart.fill", label: "Health"),
        CategoryIconOption(id: "car.fill", label: "Transport"),
        CategoryIconOption(id: "fork.knife", label: "Dining"),
        CategoryIconOption(id: "graduationcap.fill", label: "Education"),
        CategoryIconOption(id: "bag.fill", label: "Shopping"),
        CategoryIconOption(id: "gamecontroller.fill", label: "Gaming"),
        CategoryIconOption(id: "airplane", label: "Travel"),
        CategoryIconOption(id: "gift.fill", label: "Gifts"),
        CategoryIconOption(id: "briefcase.fill", label: "Work")
    ]

    private let availableColors = [
        "#007AFF", "#5856D6", "#AF52DE", "#FF2D55", "#FF3B30", "#FF9500",
        "#FFCC00", "#34C759", "#00C7BE", "#30B0C7", "#5AC8FA", "#1C1C1E"
    ]

    init(editingCategory: Category?) {
        self.editingCategory = editingCategory
        let initialHex = editingCategory?.hexColor ?? "#007AFF"
        _categoryName = State(initialValue: editingCategory?.name ?? "")
        _selectedIcon = State(initialValue: editingCategory?.iconName ?? "folder.fill")
        _selectedColorHex = State(initialValue: initialHex)
        _customColor = State(initialValue: Color(hex: initialHex))
    }

    private var isCustomColorSelected: Bool {
        !availableColors.contains { $0.caseInsensitiveCompare(selectedColorHex) == .orderedSame }
    }

    private func saveCategory() {
        let trimmed = categoryName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if let editingCategory {
            editingCategory.name = trimmed
            editingCategory.iconName = selectedIcon
            editingCategory.hexColor = selectedColorHex
        } else {
            let category = Category(
                name: trimmed,
                iconName: selectedIcon,
                hexColor: selectedColorHex
            )
            modelContext.insert(category)
        }
        try? modelContext.save()
        dismiss()
    }

    var body: some View {
        #if os(macOS)
        VStack(spacing: 0) {
            HStack {
                Text(editingCategory == nil ? "New Category" : "Edit Category")
                    .font(.headline)
                    .foregroundStyle(.primary)
                Spacer()
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)

            Divider()

            categoryEditorForm
                .formStyle(.grouped)
                .scrollContentBackground(.hidden)

            Divider()

            HStack(spacing: 10) {
                Spacer()

                Button("Cancel") {
                    dismiss()
                }
                .nativeSecondaryButton()
                .keyboardShortcut(.cancelAction)

                Button(editingCategory == nil ? "Add" : "Save") {
                    saveCategory()
                }
                .buttonStyle(.borderedProminent)
                .disabled(categoryName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .keyboardShortcut(.defaultAction)
            }
            .controlSize(.large)
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .background(.bar)
        }
        .background(AppCanvasBackdropView())
        #else
        NavigationStack {
            categoryEditorForm
                .nativeGroupedFormStyle()
                .navigationTitle(editingCategory == nil ? "New Category" : "Edit Category")
                #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
                #endif
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") {
                            dismiss()
                        }
                        .keyboardShortcut(.cancelAction)
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(editingCategory == nil ? "Add" : "Save") {
                            saveCategory()
                        }
                        .disabled(categoryName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .keyboardShortcut(.defaultAction)
                    }
                }
        }
        #endif
    }

    private var categoryEditorForm: some View {
        Form {
            Section("Category Name") {
                TextField("e.g. Subscriptions, Utilities", text: $categoryName)
            }

                Section("Icon") {
                    #if os(macOS)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 42), spacing: 10)], spacing: 10) {
                        ForEach(availableIcons) { option in
                            let isSelected = selectedIcon == option.id
                            Button {
                                selectedIcon = option.id
                            } label: {
                                NativeSymbolImage(name: option.id, size: 18, weight: .semibold)
                                    .frame(width: 40, height: 40)
                                    .background(isSelected ? Color(hex: selectedColorHex) : Color.secondary.opacity(0.12))
                                    .foregroundStyle(isSelected ? Color(hex: selectedColorHex).contrastingForegroundColor : .primary)
                                    .clipShape(Circle())
                            }
                            .buttonStyle(.plain)
                            .help(option.label)
                            .accessibilityLabel(option.label)
                        }
                    }
                    .padding(.vertical, 4)
                    #else
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 46), spacing: 12)], spacing: 12) {
                        ForEach(availableIcons) { option in
                            let isSelected = selectedIcon == option.id
                            Button {
                                selectedIcon = option.id
                            } label: {
                                NativeSymbolImage(name: option.id, size: 19, weight: .semibold)
                                    .frame(width: 44, height: 44)
                                    .background(isSelected ? Color(hex: selectedColorHex) : Color.secondary.opacity(0.12))
                                    .foregroundStyle(isSelected ? Color(hex: selectedColorHex).contrastingForegroundColor : .primary)
                                    .clipShape(Circle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(option.label)
                        }
                    }
                    .padding(.vertical, 4)
                    #endif
                }

                Section("Color") {
                    let colorColumns = Array(repeating: GridItem(.flexible(), spacing: 10), count: 6)

                    LazyVGrid(columns: colorColumns, spacing: 12) {
                        ForEach(availableColors, id: \.self) { hex in
                            let swatchColor = Color(hex: hex)
                            let isSelected = selectedColorHex.caseInsensitiveCompare(hex) == .orderedSame
                            Button {
                                withAnimation(.easeInOut(duration: 0.18)) {
                                    selectedColorHex = hex
                                    customColor = swatchColor
                                }
                            } label: {
                                ZStack {
                                    Circle()
                                        .fill(swatchColor.gradient)
                                        .frame(width: 32, height: 32)
                                        .overlay(
                                            Circle()
                                                .strokeBorder(Color.primary.opacity(0.18), lineWidth: 0.75)
                                        )

                                    if isSelected {
                                        Image(systemName: "checkmark")
                                            .font(.system(size: 12, weight: .bold))
                                            .foregroundStyle(swatchColor.contrastingForegroundColor)

                                        Circle()
                                            .strokeBorder(swatchColor, lineWidth: 2.2)
                                            .frame(width: 38, height: 38)
                                    }
                                }
                                .frame(width: 38, height: 38)
                                .contentShape(Circle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Preset color \(hex)")
                        }
                    }
                    .padding(.vertical, 6)

                    ColorPicker(selection: $customColor, supportsOpacity: false) {
                        HStack(spacing: NativeMetrics.iconToLabelSpacing) {
                            ZStack {
                                let activeColor = Color(hex: selectedColorHex)
                                Circle()
                                    .fill(activeColor.gradient)
                                    .frame(width: 28, height: 28)
                                    .overlay(
                                        Circle()
                                            .strokeBorder(Color.primary.opacity(0.18), lineWidth: 0.75)
                                    )

                                Image(systemName: "eyedropper.halffull")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(activeColor.contrastingForegroundColor)
                            }

                            Text("Custom")
                                .font(.body)

                            Spacer(minLength: 8)

                            if isCustomColorSelected {
                                Text(selectedColorHex.uppercased())
                                    .font(.footnote.monospaced())
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .onChange(of: customColor) { _, newColor in
                        selectedColorHex = newColor.toHex()
                    }
                }
        }
    }
}
