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
                HStack(spacing: 12) {
                    Image(systemName: "icloud.fill")
                        .font(.title3)
                        .foregroundStyle(.blue)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("iCloud Sync (CloudKit)")
                            .font(.subheadline.weight(.semibold))
                        Text("Automatically syncs your \(allPayables.count) payables across iOS, iPadOS, and macOS via SwiftData.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 4)
            } header: {
                Text("Cloud Sync")
            }

            Section {
                Button {
                    prepareJSONExport()
                } label: {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("JSON Export")
                                .foregroundStyle(.primary)
                            Text("Save a full .json backup file")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    } icon: {
                        Image(systemName: "square.and.arrow.up")
                            .foregroundStyle(Color.accentColor)
                    }
                }

                Button {
                    prepareCSVExport()
                } label: {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Spreadsheet Export (CSV)")
                                .foregroundStyle(.primary)
                            Text("Export payables as a .csv table")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    } icon: {
                        Image(systemName: "tablecells")
                            .foregroundStyle(Color.accentColor)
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
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Load Sample Payables")
                                .foregroundStyle(.primary)
                            Text("Add example subscriptions for testing")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    } icon: {
                        Image(systemName: "arrow.down.doc.fill")
                            .foregroundStyle(.orange)
                    }
                }
            } header: {
                Text("Sample Data")
            }
        }
        .formStyle(.grouped)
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
