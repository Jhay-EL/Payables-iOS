//
//  RestoreSettingsView.swift
//  Payables
//
//  Dedicated Restore settings page.
//

import SwiftUI
import SwiftData
import UniformTypeIdentifiers

struct RestoreSettingsView: View {
    @Environment(\.modelContext) private var modelContext

    @AppStorage("notificationsEnabled") private var notificationsEnabled = true
    @AppStorage("reminderDaysBefore") private var reminderDaysBefore = 1

    @State private var showingImportSheet = false
    @State private var statusMessage: String?
    @State private var showingStatusAlert = false

    var body: some View {
        Form {
            Section {
                Button {
                    showingImportSheet = true
                } label: {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("JSON Restore")
                                .foregroundStyle(.primary)
                            Text("Select an iOS or Android Payables .json backup file")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    } icon: {
                        Image(systemName: "square.and.arrow.down")
                            .foregroundStyle(Color.accentColor)
                    }
                }
            } header: {
                Text("Local Restore")
            } footer: {
                Text("Restore payables, categories, payment methods, and brand logos from an iOS or Android Payables JSON backup.")
            }

            Section {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: "icloud.and.arrow.down")
                        .font(.title3)
                        .foregroundStyle(.blue)

                    VStack(alignment: .leading, spacing: 4) {
                        Text("Automatic iCloud Restore")
                            .font(.subheadline.weight(.semibold))
                        Text("When signed into iCloud on a new Apple device, SwiftData automatically restores your Payables database without manual import.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 4)
            } header: {
                Text("Cloud Sync")
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Restore")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .fileImporter(
            isPresented: $showingImportSheet,
            allowedContentTypes: [.json]
        ) { result in
            handleImport(result: result)
        }
        .alert("Restore Status", isPresented: $showingStatusAlert) {
            Button("OK") {}
        } message: {
            Text(statusMessage ?? "")
        }
    }

    private func handleImport(result: Result<URL, Error>) {
        switch result {
        case .success(let url):
            let didStartAccessing = url.startAccessingSecurityScopedResource()
            defer {
                if didStartAccessing {
                    url.stopAccessingSecurityScopedResource()
                }
            }

            do {
                let data = try Data(contentsOf: url)
                let summary = try BackupManager.restoreFromJSONData(data, modelContext: modelContext)

                if notificationsEnabled,
                   let allPayables = try? modelContext.fetch(FetchDescriptor<Payable>()) {
                    NotificationManager.shared.rescheduleAll(
                        payables: allPayables,
                        daysBefore: reminderDaysBefore
                    )
                }

                var parts = ["\(summary.payablesCount) payable\(summary.payablesCount == 1 ? "" : "s")"]
                if summary.categoriesCount > 0 {
                    parts.append("\(summary.categoriesCount) categor\(summary.categoriesCount == 1 ? "y" : "ies")")
                }
                if summary.paymentMethodsCount > 0 {
                    parts.append("\(summary.paymentMethodsCount) payment method\(summary.paymentMethodsCount == 1 ? "" : "s")")
                }
                if summary.restoredIconsCount > 0 {
                    parts.append("\(summary.restoredIconsCount) brand logo\(summary.restoredIconsCount == 1 ? "" : "s")")
                }

                statusMessage = "Restored \(parts.joined(separator: ", ")) from \(summary.sourceFormat.rawValue) backup!"
                showingStatusAlert = true
            } catch {
                statusMessage = "Import failed: \(error.localizedDescription)"
                showingStatusAlert = true
            }
        case .failure(let error):
            statusMessage = "Could not open file: \(error.localizedDescription)"
            showingStatusAlert = true
        }
    }
}
