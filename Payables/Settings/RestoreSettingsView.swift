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
                            Text("Select a Payables .json backup file")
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
                Text("Restore payables, categories, and payment methods from a previously exported Payables JSON backup.")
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
            guard url.startAccessingSecurityScopedResource() else {
                statusMessage = "Permission denied to access file."
                showingStatusAlert = true
                return
            }
            defer { url.stopAccessingSecurityScopedResource() }

            do {
                let data = try Data(contentsOf: url)
                let decoder = JSONDecoder()
                decoder.dateDecodingStrategy = .iso8601
                let payload = try decoder.decode(BackupPayload.self, from: data)
                try BackupManager.restoreBackup(payload, modelContext: modelContext)
                statusMessage = "Successfully imported \(payload.payables.count) payables!"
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
