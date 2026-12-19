//
//  BackupSettingsView.swift
//  Payables
//
//  Dedicated Backup & Export settings page.
//

import SwiftUI
import SwiftData
import UniformTypeIdentifiers

struct BackupSettingsView: View {
    @Environment(\.modelContext) private var modelContext
    @Query private var allPayables: [Payable]

    @State private var showingExportSheet = false
    @State private var showingCSVExportSheet = false
    @State private var showingSampleAlert = false
    @State private var exportDocument: PayablesBackupDocument?
    @State private var csvDocument: CSVDocument?
    @State private var statusMessage: String?
    @State private var showingStatusAlert = false

    var body: some View {
        Form {
            Section {
                HStack(alignment: .top, spacing: NativeMetrics.iconToLabelSpacing) {
                    NativeIconBadge(systemName: "icloud.fill", tint: .blue)

                    VStack(alignment: .leading, spacing: NativeMetrics.labelVerticalSpacing) {
                        Text("iCloud Sync (CloudKit)")
                            .font(.body)
                            .foregroundStyle(.primary)
                        Text("Automatically syncs your \(allPayables.count) payables across iOS, iPadOS, and macOS via SwiftData.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .nativeSeparatorAlignedToText()
                }
            } header: {
                Text("Cloud Sync")
            }

            Section {
                Button {
                    prepareJSONExport()
                } label: {
                    HStack(spacing: NativeMetrics.iconToLabelSpacing) {
                        NativeIconBadge(systemName: "square.and.arrow.up", tint: .blue, useAppAccent: true)

                        VStack(alignment: .leading, spacing: NativeMetrics.labelVerticalSpacing) {
                            Text("JSON Export")
                                .font(.body)
                                .foregroundStyle(.primary)
                            Text("Save a full .json backup file")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        .nativeSeparatorAlignedToText()
                    }
                }

                Button {
                    prepareCSVExport()
                } label: {
                    HStack(spacing: NativeMetrics.iconToLabelSpacing) {
                        NativeIconBadge(systemName: "tablecells", tint: .blue, useAppAccent: true)

                        VStack(alignment: .leading, spacing: NativeMetrics.labelVerticalSpacing) {
                            Text("Spreadsheet Export (CSV)")
                                .font(.body)
                                .foregroundStyle(.primary)
                            Text("Export payables as a .csv table")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        .nativeSeparatorAlignedToText()
                    }
                }
            } header: {
                Text("Local Export")
            } footer: {
                Text("Export your data locally to share, archive, or inspect in Numbers, Excel, or other apps.")
            }

            Section {
                Button {
                    showingSampleAlert = true
                } label: {
                    HStack(spacing: NativeMetrics.iconToLabelSpacing) {
                        NativeIconBadge(systemName: "arrow.down.doc.fill", tint: .orange)

                        VStack(alignment: .leading, spacing: NativeMetrics.labelVerticalSpacing) {
                            Text("Load Sample Payables")
                                .font(.body)
                                .foregroundStyle(.primary)
                            Text("Add example subscriptions for testing")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        .nativeSeparatorAlignedToText()
                    }
                }
            } header: {
                Text("Sample Data")
            }
        }
        .nativeGroupedFormStyle()
        .navigationTitle("Backup & Export")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .fileExporter(
            isPresented: $showingExportSheet,
            document: exportDocument,
            contentType: .json,
            defaultFilename: "Payables-Backup.json"
        ) { result in
            switch result {
            case .success(let url):
                statusMessage = "Backup successfully exported to: \(url.lastPathComponent)"
                showingStatusAlert = true
            case .failure(let error):
                statusMessage = "Export failed: \(error.localizedDescription)"
                showingStatusAlert = true
            }
        }
        .fileExporter(
            isPresented: $showingCSVExportSheet,
            document: csvDocument,
            contentType: .commaSeparatedText,
            defaultFilename: "Payables-Report.csv"
        ) { result in
            switch result {
            case .success(let url):
                statusMessage = "CSV report exported to: \(url.lastPathComponent)"
                showingStatusAlert = true
            case .failure(let error):
                statusMessage = "CSV export failed: \(error.localizedDescription)"
                showingStatusAlert = true
            }
        }
        .alert("Status", isPresented: $showingStatusAlert) {
            Button("OK") {}
        } message: {
            Text(statusMessage ?? "")
        }
        .alert("Load Sample Payables", isPresented: $showingSampleAlert) {
            Button("Load Samples") {
                withAnimation {
                    DataSeedHelper.seedSamplePayables(modelContext: modelContext)
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This will insert sample subscriptions (Netflix, Spotify, iCloud+, etc.) for testing.")
        }
    }

    private func prepareJSONExport() {
        do {
            let payload = try BackupManager.createBackup(modelContext: modelContext)
            exportDocument = PayablesBackupDocument(payload: payload)
            showingExportSheet = true
        } catch {
            statusMessage = "Failed to create backup: \(error.localizedDescription)"
            showingStatusAlert = true
        }
    }

    private func prepareCSVExport() {
        let csv = CSVExporter.generateCSV(from: allPayables)
        csvDocument = CSVDocument(csvString: csv)
        showingCSVExportSheet = true
    }
}
