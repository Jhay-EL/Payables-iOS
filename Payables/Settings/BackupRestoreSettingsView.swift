//
//  BackupRestoreSettingsView.swift
//  Payables
//
//  Unified Backup & Restore settings page combining iCloud Sync status,
//  JSON/CSV export, and JSON restore (iOS & Android).
//

import SwiftUI
import SwiftData
import UniformTypeIdentifiers

struct BackupRestoreSettingsView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase

    @Query private var allPayables: [Payable]
    @Query private var allCategories: [Category]
    @Query private var allPaymentMethods: [PaymentMethod]

    @State private var syncCoordinator = CloudKitSyncCoordinator.shared

    @AppStorage(NotificationManager.PrefKey.notificationsEnabled) private var notificationsEnabled = true
    @AppStorage(NotificationManager.PrefKey.reminderDaysBefore) private var reminderDaysBefore = 1
    @AppStorage("lastBackupExportTimestamp") private var lastExportTimestamp: Double = 0
    @AppStorage("lastBackupRestoreTimestamp") private var lastRestoreTimestamp: Double = 0

    @State private var showingJSONExportSheet = false
    @State private var showingCSVExportSheet = false
    @State private var showingImportSheet = false

    @State private var exportDocument: PayablesBackupDocument?
    @State private var csvDocument: CSVDocument?

    @State private var activeOperation: ActiveOperation?
    @State private var statusAlert: StatusAlert?

    private enum ActiveOperation {
        case exportingJSON
        case exportingCSV
        case restoringJSON
    }

    private struct StatusAlert: Identifiable {
        let id = UUID()
        let title: String
        let message: String
    }

    private var isBusy: Bool {
        activeOperation != nil
    }

    private var hasAnyData: Bool {
        !allPayables.isEmpty || !allCategories.isEmpty || !allPaymentMethods.isEmpty
    }

    private var lastExportDateText: String? {
        guard lastExportTimestamp > 0 else { return nil }
        return Date(timeIntervalSince1970: lastExportTimestamp).formatted(date: .abbreviated, time: .shortened)
    }

    private var lastRestoreDateText: String? {
        guard lastRestoreTimestamp > 0 else { return nil }
        return Date(timeIntervalSince1970: lastRestoreTimestamp).formatted(date: .abbreviated, time: .shortened)
    }

    private var exportFooterText: String {
        let base = "JSON backups save payables, categories, payment methods, and icon metadata. CSV exports are formatted for Numbers, Excel, and other spreadsheet apps."
        if let lastExportDateText {
            return "Last exported \(lastExportDateText). \(base)"
        }
        return base
    }

    private var restoreFooterText: String {
        let base = "Merges records safely without duplicating existing categories or payment methods. Android backups also restore embedded brand logos."
        if let lastRestoreDateText {
            return "Last restored \(lastRestoreDateText). \(base)"
        }
        return base
    }

    var body: some View {
        Form {
            iCloudSyncSection
            backupAndExportSection
            restoreSection
        }
        .nativeGroupedFormStyle()
        .navigationTitle("Backup & Restore")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .background {
            filePresenterHost
        }
        .alert(item: $statusAlert) { alert in
            Alert(
                title: Text(alert.title),
                message: Text(alert.message),
                dismissButton: .default(Text("OK"))
            )
        }
        .task {
            await syncCoordinator.refreshAccountStatus()
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active {
                Task {
                    await syncCoordinator.refreshAccountStatus()
                }
            }
        }
    }

    // MARK: - 1. iCloud Sync & Library Overview

    private var iCloudBadgeTint: Color {
        switch syncCoordinator.status {
        case .synced, .checking:
            return .blue
        case .noAccount, .restricted, .temporarilyUnavailable:
            return .orange
        case .localOnly:
            return .gray
        }
    }

    private var iCloudStatusTextColor: Color {
        switch syncCoordinator.status {
        case .synced:
            return .green
        case .checking, .localOnly:
            return .secondary
        case .noAccount, .restricted, .temporarilyUnavailable:
            return .orange
        }
    }

    private var iCloudFooterText: String {
        var base: String
        if syncCoordinator.isCloudKitContainerActive {
            base = "When signed into iCloud on another Apple device, SwiftData automatically syncs payables, categories, payment methods, and custom brand logos."
        } else {
            base = "iCloud Sync requires a signed build with iCloud enabled. You can still back up and transfer your library anytime using JSON files below."
        }
        if let lastRemote = syncCoordinator.lastRemoteChangeDate {
            let formatted = lastRemote.formatted(date: .abbreviated, time: .shortened)
            return "Last synced \(formatted). \(base)"
        }
        return base
    }

    private var iCloudSyncSection: some View {
        Section {
            HStack(alignment: .top, spacing: NativeMetrics.iconToLabelSpacing) {
                NativeIconBadge(
                    systemName: syncCoordinator.status.symbolName,
                    tint: iCloudBadgeTint
                )

                VStack(alignment: .leading, spacing: NativeMetrics.labelVerticalSpacing) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("iCloud Sync")
                            .font(.body)
                            .foregroundStyle(.primary)

                        Spacer(minLength: 4)

                        if syncCoordinator.isRefreshingStatus || syncCoordinator.status == .checking {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Text(syncCoordinator.status.shortLabel)
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(iCloudStatusTextColor)
                        }
                    }

                    Text(syncCoordinator.status.detailMessage)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .nativeSeparatorAlignedToText()
            }
            .padding(.vertical, 2)

            librarySummaryRow
        } header: {
            Text("iCloud Sync")
        } footer: {
            Text(iCloudFooterText)
        }
        .nativeAdaptiveRowBackground()
    }

    private var librarySummaryRow: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 0) {
                libraryMetric(count: allPayables.count, label: allPayables.count == 1 ? "Payable" : "Payables")
                Divider()
                    .frame(height: 28)
                libraryMetric(count: allCategories.count, label: allCategories.count == 1 ? "Category" : "Categories")
                Divider()
                    .frame(height: 28)
                libraryMetric(count: allPaymentMethods.count, label: allPaymentMethods.count == 1 ? "Method" : "Methods")
            }
            .padding(.vertical, 4)

            VStack(spacing: 8) {
                LabeledContent("Payables") {
                    Text("\(allPayables.count)")
                        .appAmountFont(.body, weight: .semibold)
                        .contentTransition(.numericText())
                }
                LabeledContent("Categories") {
                    Text("\(allCategories.count)")
                        .appAmountFont(.body, weight: .semibold)
                        .contentTransition(.numericText())
                }
                LabeledContent("Payment Methods") {
                    Text("\(allPaymentMethods.count)")
                        .appAmountFont(.body, weight: .semibold)
                        .contentTransition(.numericText())
                }
            }
            .padding(.vertical, 2)
        }
    }

    private func libraryMetric(count: Int, label: String) -> some View {
        VStack(spacing: 2) {
            Text("\(count)")
                .appAmountFont(.headline, weight: .semibold)
                .foregroundStyle(.primary)
                .contentTransition(.numericText())
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(label): \(count)")
    }

    // MARK: - 2. Backup & Export

    private var backupAndExportSection: some View {
        Section {
            actionRowButton(
                icon: "square.and.arrow.up",
                tint: .blue,
                useAppAccent: true,
                title: "Export JSON Backup…",
                subtitle: hasAnyData
                    ? "Save a full .json backup file"
                    : "Add data to create a backup",
                isLoading: activeOperation == .exportingJSON,
                isDisabled: isBusy || !hasAnyData
            ) {
                prepareJSONExport()
            }

            actionRowButton(
                icon: "tablecells",
                tint: .green,
                title: "Export CSV Spreadsheet…",
                subtitle: allPayables.isEmpty
                    ? "Add payables to export a .csv table"
                    : "Export payables for Numbers or Excel",
                isLoading: activeOperation == .exportingCSV,
                isDisabled: isBusy || allPayables.isEmpty
            ) {
                prepareCSVExport()
            }
        } header: {
            Text("Backup & Export")
        } footer: {
            Text(exportFooterText)
        }
        .nativeAdaptiveRowBackground()
    }

    // MARK: - 3. Restore

    private var restoreSection: some View {
        Section {
            actionRowButton(
                icon: "square.and.arrow.down",
                tint: .indigo,
                title: "Restore from JSON Backup…",
                subtitle: "Import an iOS or Android Payables .json file",
                isLoading: activeOperation == .restoringJSON,
                isDisabled: isBusy
            ) {
                showingImportSheet = true
            }
        } header: {
            Text("Restore")
        } footer: {
            Text(restoreFooterText)
        }
        .nativeAdaptiveRowBackground()
    }

    // MARK: - Reusable Action Row

    private func actionRowButton(
        icon: String,
        tint: Color,
        useAppAccent: Bool = false,
        title: String,
        subtitle: String,
        isLoading: Bool = false,
        isDisabled: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: NativeMetrics.iconToLabelSpacing) {
                NativeIconBadge(
                    systemName: icon,
                    tint: tint,
                    useAppAccent: useAppAccent
                )

                VStack(alignment: .leading, spacing: NativeMetrics.labelVerticalSpacing) {
                    Text(title)
                        .font(.body)
                        .foregroundStyle(.primary)
                    Text(subtitle)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .nativeSeparatorAlignedToText()

                Spacer(minLength: 8)

                if isLoading {
                    ProgressView()
                        #if os(macOS)
                        .controlSize(.small)
                        #endif
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .opacity(isDisabled ? 0.5 : 1.0)
        .accessibilityElement(children: .combine)
        .accessibilityHint(subtitle)
    }

    // MARK: - Isolated File Importer / Exporter Presenters

    /// Mounts each file panel presenter on its own background view so SwiftUI
    /// does not drop presentations when multiple exporters/importers coexist.
    private var filePresenterHost: some View {
        ZStack {
            Color.clear
                .frame(width: 0, height: 0)
                .fileExporter(
                    isPresented: $showingJSONExportSheet,
                    document: exportDocument,
                    contentType: .json,
                    defaultFilename: Self.datedFilename(prefix: "Payables-Backup", ext: "json")
                ) { result in
                    handleJSONExportResult(result)
                }

            Color.clear
                .frame(width: 0, height: 0)
                .fileExporter(
                    isPresented: $showingCSVExportSheet,
                    document: csvDocument,
                    contentType: .commaSeparatedText,
                    defaultFilename: Self.datedFilename(prefix: "Payables-Report", ext: "csv")
                ) { result in
                    handleCSVExportResult(result)
                }

            Color.clear
                .frame(width: 0, height: 0)
                .fileImporter(
                    isPresented: $showingImportSheet,
                    allowedContentTypes: [.json]
                ) { result in
                    handleImportResult(result)
                }
        }
        .accessibilityHidden(true)
        .onChange(of: showingJSONExportSheet) { _, isPresented in
            if !isPresented && activeOperation == .exportingJSON {
                activeOperation = nil
            }
        }
        .onChange(of: showingCSVExportSheet) { _, isPresented in
            if !isPresented && activeOperation == .exportingCSV {
                activeOperation = nil
            }
        }
    }

    // MARK: - Export & Restore Actions

    private func prepareJSONExport() {
        activeOperation = .exportingJSON
        do {
            let payload = try BackupManager.createBackup(modelContext: modelContext)
            exportDocument = PayablesBackupDocument(payload: payload)
            showingJSONExportSheet = true
        } catch {
            activeOperation = nil
            statusAlert = StatusAlert(
                title: "Export Failed",
                message: "Could not prepare JSON backup: \(error.localizedDescription)"
            )
        }
    }

    private func handleJSONExportResult(_ result: Result<URL, Error>) {
        defer {
            exportDocument = nil
            activeOperation = nil
        }

        switch result {
        case .success(let url):
            lastExportTimestamp = Date().timeIntervalSince1970
            statusAlert = StatusAlert(
                title: "Backup Exported",
                message: "Saved JSON backup to \(url.lastPathComponent)."
            )
        case .failure(let error):
            guard !Self.isUserCancellation(error) else { return }
            statusAlert = StatusAlert(
                title: "Export Failed",
                message: error.localizedDescription
            )
        }
    }

    private func prepareCSVExport() {
        activeOperation = .exportingCSV
        let csv = CSVExporter.generateCSV(from: allPayables)
        csvDocument = CSVDocument(csvString: csv)
        showingCSVExportSheet = true
    }

    private func handleCSVExportResult(_ result: Result<URL, Error>) {
        defer {
            csvDocument = nil
            activeOperation = nil
        }

        switch result {
        case .success(let url):
            lastExportTimestamp = Date().timeIntervalSince1970
            statusAlert = StatusAlert(
                title: "Spreadsheet Exported",
                message: "Saved CSV report to \(url.lastPathComponent)."
            )
        case .failure(let error):
            guard !Self.isUserCancellation(error) else { return }
            statusAlert = StatusAlert(
                title: "Export Failed",
                message: error.localizedDescription
            )
        }
    }

    private func handleImportResult(_ result: Result<URL, Error>) {
        activeOperation = .restoringJSON
        defer {
            activeOperation = nil
        }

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
                lastRestoreTimestamp = Date().timeIntervalSince1970

                if notificationsEnabled,
                   let refreshedPayables = try? modelContext.fetch(FetchDescriptor<Payable>()) {
                    NotificationManager.shared.rescheduleAll(
                        payables: refreshedPayables,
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

                statusAlert = StatusAlert(
                    title: "Restore Complete",
                    message: "Restored \(parts.joined(separator: ", ")) from \(summary.sourceFormat.rawValue) backup."
                )
            } catch {
                statusAlert = StatusAlert(
                    title: "Restore Failed",
                    message: error.localizedDescription
                )
            }
        case .failure(let error):
            guard !Self.isUserCancellation(error) else { return }
            statusAlert = StatusAlert(
                title: "Restore Failed",
                message: "Could not open file: \(error.localizedDescription)"
            )
        }
    }

    // MARK: - Helpers

    private static func datedFilename(prefix: String, ext: String) -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return "\(prefix)-\(formatter.string(from: Date())).\(ext)"
    }

    private static func isUserCancellation(_ error: Error) -> Bool {
        if error is CancellationError {
            return true
        }
        let nsError = error as NSError
        return nsError.domain == NSCocoaErrorDomain && nsError.code == CocoaError.userCancelled.rawValue
    }
}

#Preview {
    NavigationStack {
        BackupRestoreSettingsView()
    }
    .modelContainer(for: [Payable.self, Category.self, PaymentMethod.self], inMemory: true)
}
