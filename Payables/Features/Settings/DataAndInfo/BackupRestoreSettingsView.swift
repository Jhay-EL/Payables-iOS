//
//  BackupRestoreSettingsView.swift
//  Payables
//
//  Unified Backup & Restore settings page combining iCloud Sync status,
//  PDF Statement / Excel Workbook (.xlsx) / JSON Backup exports (Save to Files or Share),
//  and JSON restore (iOS, Android, and single-payable exports).
//

import SwiftUI
import SwiftData
import UniformTypeIdentifiers

struct BackupRestoreSettingsView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.appAppearance) private var appearance

    @Query private var allPayables: [Payable]
    @Query private var allCategories: [Category]
    @Query private var allPaymentMethods: [PaymentMethod]

    @State private var syncCoordinator = CloudKitSyncCoordinator.shared
    @State private var exchangeService = CurrencyExchangeService.shared

    @AppStorage("defaultCurrency") private var defaultCurrency = "USD"
    @AppStorage(NotificationManager.PrefKey.notificationsEnabled) private var notificationsEnabled = true
    @AppStorage(NotificationManager.PrefKey.reminderDaysBefore) private var reminderDaysBefore = 1
    @AppStorage("lastBackupExportTimestamp") private var lastExportTimestamp: Double = 0
    @AppStorage("lastBackupRestoreTimestamp") private var lastRestoreTimestamp: Double = 0

    @State private var exportDestination: PayableExportDestination = .saveToFiles
    @State private var showingFileExporter = false
    @State private var showingImportSheet = false

    @State private var pendingExportDocument: ExportedBinaryDocument?
    @State private var pendingExportContentType: UTType = .json
    @State private var pendingExportFilename: String = ""
    @State private var pendingExportFormat: PayableExportFormat?
    @State private var shareFile: ShareableExportFile?

    @State private var activeOperation: ActiveOperation?
    @State private var statusAlert: StatusAlert?
    @State private var successTrigger = 0

    private enum ActiveOperation: Equatable {
        case exporting(PayableExportFormat)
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

    private var hasForeignPayables: Bool {
        let main = defaultCurrency.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        return allPayables.contains {
            $0.activeCurrencyCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() != main
        }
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
        let currency = defaultCurrency.uppercased()
        if let lastExportDateText {
            return "Last exported \(lastExportDateText) · Totals in \(currency)."
        }
        return "PDF and Excel totals convert to \(currency)."
    }

    private var restoreFooterText: String {
        if let lastRestoreDateText {
            return "Last restored \(lastRestoreDateText) · Merges without duplicating categories or methods."
        }
        return "Merges safely without duplicating categories or payment methods."
    }

    var body: some View {
        Form {
            iCloudSyncSection
            backupAndExportSection
            restoreSection
        }
        .nativeGroupedFormStyle()
        .animation(.easeInOut(duration: 0.22), value: syncCoordinator.status)
        .navigationTitle("Backup & Restore")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .sensoryFeedback(.success, trigger: successTrigger)
        .background {
            filePresenterHost
        }
        .exportShareSheet(item: $shareFile) { completed, error in
            if let error, !ExportFileUtilities.isUserCancellation(error) {
                statusAlert = StatusAlert(title: "Export Failed", message: error.localizedDescription)
            } else if completed {
                lastExportTimestamp = Date().timeIntervalSince1970
                successTrigger += 1
            }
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
            await exchangeService.ensureRatesLoaded(
                mainCurrency: defaultCurrency,
                hasForeignPayables: hasForeignPayables
            )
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

    private var iCloudStatusSubtitle: String? {
        switch syncCoordinator.status {
        case .checking, .synced:
            return nil
        case .noAccount:
            return "Sign in to iCloud in Settings"
        case .restricted:
            return "Restricted on this device"
        case .temporarilyUnavailable:
            #if targetEnvironment(simulator)
            return "Advanced Data Protection isn't supported in Simulator"
            #else
            return "Verify iCloud in Settings or check connection"
            #endif
        case .localOnly(let reason):
            return reason
        }
    }

    private var iCloudFooterText: String {
        if syncCoordinator.isCloudKitContainerActive {
            if let lastRemote = syncCoordinator.lastRemoteChangeDate {
                let formatted = lastRemote.formatted(date: .abbreviated, time: .shortened)
                return "Last synced \(formatted) · Payables, categories, methods, and logos."
            }
            return "Syncs payables, categories, methods, and brand logos via iCloud."
        }
        return "Stored on this device only. Use JSON below to back up or transfer."
    }

    private var iCloudSyncSection: some View {
        Section {
            HStack(spacing: NativeMetrics.iconToLabelSpacing) {
                NativeIconBadge(
                    systemName: syncCoordinator.status.symbolName,
                    tint: iCloudBadgeTint
                )

                VStack(alignment: .leading, spacing: NativeMetrics.labelVerticalSpacing) {
                    Text("Status")
                        .font(.body)
                        .foregroundStyle(.primary)

                    if let subtitle = iCloudStatusSubtitle {
                        Text(subtitle)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .nativeSeparatorAlignedToText()

                Spacer(minLength: 8)

                if syncCoordinator.isRefreshingStatus || syncCoordinator.status == .checking {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Text(syncCoordinator.status.shortLabel)
                        .font(.subheadline)
                        .foregroundStyle(iCloudStatusTextColor)
                }
            }
            .padding(.vertical, 2)

            if syncCoordinator.isCloudKitContainerActive &&
                (syncCoordinator.status == .temporarilyUnavailable || syncCoordinator.status == .noAccount) {
                Button {
                    Task {
                        await syncCoordinator.refreshAccountStatus()
                    }
                } label: {
                    HStack(spacing: NativeMetrics.iconToLabelSpacing) {
                        NativeIconBadge(systemName: "arrow.clockwise", tint: .blue)

                        Text("Check Again")
                            .font(.body)
                            .foregroundStyle(.primary)
                            .nativeSeparatorAlignedToText()

                        Spacer(minLength: 8)
                    }
                    .padding(.vertical, 2)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(syncCoordinator.isRefreshingStatus)
            }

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
                libraryMetricRow(label: "Payables", count: allPayables.count)
                libraryMetricRow(label: "Categories", count: allCategories.count)
                libraryMetricRow(label: "Payment Methods", count: allPaymentMethods.count)
            }
            .padding(.vertical, 2)
        }
    }

    private func libraryMetricRow(label: String, count: Int) -> some View {
        HStack {
            Text(label)
                .font(.body)
                .foregroundStyle(.primary)
            Spacer(minLength: 8)
            Text("\(count)")
                .appAmountFont(.body, weight: .semibold)
                .foregroundStyle(.secondary)
                .contentTransition(.numericText())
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

    // MARK: - 2. Backup & Export (PDF, Excel .xlsx, JSON)

    private var backupAndExportSection: some View {
        Section {
            NativeSegmentedControl(
                "Export destination",
                selection: $exportDestination,
                items: PayableExportDestination.allCases,
                title: \.title,
                systemImage: \.systemImage,
                size: .compact,
                placement: .embedded
            )
            .disabled(isBusy)
            .padding(.vertical, 3)

            actionRowButton(
                icon: PayableExportFormat.pdf.systemImage,
                tint: PayableExportFormat.pdf.badgeTint,
                title: "PDF Statement",
                subtitle: allPayables.isEmpty
                    ? "No payables to export"
                    : "Formatted financial statement",
                badgeExtension: "pdf",
                isLoading: activeOperation == .exporting(.pdf),
                isDisabled: isBusy || allPayables.isEmpty
            ) {
                runAllPayablesExport(format: .pdf)
            }

            actionRowButton(
                icon: PayableExportFormat.excel.systemImage,
                tint: PayableExportFormat.excel.badgeTint,
                title: "Excel Workbook",
                subtitle: allPayables.isEmpty
                    ? "No payables to export"
                    : "Payables & category summary",
                badgeExtension: "xlsx",
                isLoading: activeOperation == .exporting(.excel),
                isDisabled: isBusy || allPayables.isEmpty
            ) {
                runAllPayablesExport(format: .excel)
            }

            actionRowButton(
                icon: PayableExportFormat.json.systemImage,
                tint: PayableExportFormat.json.badgeTint,
                useAppAccent: true,
                title: "JSON Backup",
                subtitle: hasAnyData
                    ? "Full restorable backup"
                    : "No data to back up",
                badgeExtension: "json",
                isLoading: activeOperation == .exporting(.json),
                isDisabled: isBusy || !hasAnyData
            ) {
                runAllPayablesExport(format: .json)
            }
        } header: {
            Text("Export")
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
                title: "Import JSON Backup",
                subtitle: "iOS, Android, or single-payable files",
                badgeExtension: "json",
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
        subtitle: String? = nil,
        badgeExtension: String? = nil,
        isLoading: Bool = false,
        isDisabled: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        let resolvedTint = useAppAccent ? appearance.effectiveAccentColor : tint

        return Button(action: action) {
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

                    if let subtitle {
                        Text(subtitle)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .nativeSeparatorAlignedToText()

                Spacer(minLength: 8)

                if isLoading {
                    ProgressView()
                        #if os(macOS)
                        .controlSize(.small)
                        #endif
                } else if let badgeExtension {
                    Text(".\(badgeExtension)")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(resolvedTint.contrastingForegroundColor)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(resolvedTint, in: Capsule())
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .opacity(isDisabled ? 0.5 : 1.0)
        .accessibilityElement(children: .combine)
        .accessibilityHint(subtitle ?? "")
    }

    // MARK: - Isolated File Importer / Exporter Presenters

    /// Mounts each file panel presenter on its own background view so SwiftUI
    /// does not drop presentations when exporter and importer coexist.
    private var filePresenterHost: some View {
        ZStack {
            Color.clear
                .frame(width: 0, height: 0)
                .fileExporter(
                    isPresented: $showingFileExporter,
                    document: pendingExportDocument,
                    contentType: pendingExportContentType,
                    defaultFilename: pendingExportFilename
                ) { result in
                    handleFileExportResult(result)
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
        .onChange(of: showingFileExporter) { _, isPresented in
            if !isPresented, case .exporting = activeOperation {
                activeOperation = nil
            }
        }
    }

    // MARK: - Export & Restore Actions

    private func runAllPayablesExport(format: PayableExportFormat) {
        guard !isBusy else { return }
        activeOperation = .exporting(format)
        pendingExportFormat = format
        let chosenDestination = exportDestination

        switch format {
        case .json:
            do {
                let payload = try BackupManager.createBackup(modelContext: modelContext)
                let filename = ExportFileUtilities.makeFilename(
                    baseName: "Payables",
                    suffix: "Backup",
                    extension: "json"
                )
                Task {
                    do {
                        let data: Data = try await Task.detached(priority: .userInitiated) {
                            let encoder = JSONEncoder()
                            encoder.dateEncodingStrategy = .iso8601
                            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
                            return try encoder.encode(payload)
                        }.value
                        deliverExportedData(data, filename: filename, format: .json, destination: chosenDestination)
                    } catch {
                        activeOperation = nil
                        statusAlert = StatusAlert(
                            title: "Export Failed",
                            message: "Could not encode JSON backup: \(error.localizedDescription)"
                        )
                    }
                }
            } catch {
                activeOperation = nil
                statusAlert = StatusAlert(
                    title: "Export Failed",
                    message: "Could not prepare JSON backup: \(error.localizedDescription)"
                )
            }

        case .pdf, .excel:
            let snapshot = PayableExportSnapshotBuilder.buildAllPayablesSnapshot(
                payables: allPayables,
                defaultCurrency: defaultCurrency,
                rateTable: exchangeService.rateTable
            )
            let suffix = (format == .pdf) ? "Statement" : "Workbook"
            let filename = ExportFileUtilities.makeFilename(
                baseName: "Payables",
                suffix: suffix,
                extension: format.fileExtension
            )

            Task {
                let data: Data = await Task.detached(priority: .userInitiated) {
                    switch format {
                    case .pdf:
                        return PDFStatementGenerator.generateAllPayablesPDF(from: snapshot)
                    case .excel:
                        return ExcelWorkbookGenerator.generateAllPayablesWorkbook(from: snapshot)
                    case .json:
                        return Data()
                    }
                }.value

                guard !data.isEmpty else {
                    activeOperation = nil
                    statusAlert = StatusAlert(
                        title: "Export Failed",
                        message: "Could not generate \(format.title)."
                    )
                    return
                }
                deliverExportedData(data, filename: filename, format: format, destination: chosenDestination)
            }
        }
    }

    private func deliverExportedData(
        _ data: Data,
        filename: String,
        format: PayableExportFormat,
        destination: PayableExportDestination
    ) {
        pendingExportFilename = filename

        switch destination {
        case .saveToFiles:
            pendingExportDocument = ExportedBinaryDocument(data: data)
            pendingExportContentType = format.utType
            showingFileExporter = true
        case .share:
            do {
                let tempURL = try ExportFileUtilities.writeTemporaryShareFile(
                    data: data,
                    filename: filename
                )
                activeOperation = nil
                shareFile = ShareableExportFile(url: tempURL, filename: filename)
            } catch {
                activeOperation = nil
                statusAlert = StatusAlert(
                    title: "Share Failed",
                    message: error.localizedDescription
                )
            }
        }
    }

    private func handleFileExportResult(_ result: Result<URL, Error>) {
        let exportedFormat = pendingExportFormat
        defer {
            pendingExportDocument = nil
            pendingExportFormat = nil
            activeOperation = nil
        }

        switch result {
        case .success(let url):
            lastExportTimestamp = Date().timeIntervalSince1970
            successTrigger += 1
            let title: String
            switch exportedFormat {
            case .pdf: title = "PDF Statement Exported"
            case .excel: title = "Excel Workbook Exported"
            case .json, .none: title = "Backup Exported"
            }
            statusAlert = StatusAlert(
                title: title,
                message: "Saved \(url.lastPathComponent)."
            )
        case .failure(let error):
            guard !ExportFileUtilities.isUserCancellation(error) else { return }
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
                successTrigger += 1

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
            guard !ExportFileUtilities.isUserCancellation(error) else { return }
            statusAlert = StatusAlert(
                title: "Restore Failed",
                message: "Could not open file: \(error.localizedDescription)"
            )
        }
    }
}

#Preview {
    NavigationStack {
        BackupRestoreSettingsView()
    }
    .modelContainer(for: [Payable.self, Category.self, PaymentMethod.self], inMemory: true)
}
