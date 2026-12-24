//
//  ExportPayableSheet.swift
//  Payables
//
//  Apple-inspired modal export sheet for a single payable, supporting
//  PDF Statement, Excel Workbook (.xlsx), and JSON File with Save to Files or Share.
//

import SwiftUI
import UniformTypeIdentifiers

struct ExportPayableSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.appAppearance) private var appearance

    @AppStorage("defaultCurrency") private var defaultCurrency = "USD"
    @State private var exchangeService = CurrencyExchangeService.shared

    let payable: Payable

    @State private var destination: PayableExportDestination = .saveToFiles
    @State private var activeFormat: PayableExportFormat? = nil
    @State private var feedback: ExportFeedback? = nil
    @State private var successTrigger = 0

    // Save to Files (.fileExporter) state
    @State private var showingFileExporter = false
    @State private var pendingExportDocument: ExportedBinaryDocument?
    @State private var pendingExportContentType: UTType = .pdf
    @State private var pendingExportFilename: String = ""

    // Native Share Sheet state
    @State private var shareFile: ShareableExportFile?

    private struct ExportFeedback: Equatable {
        let isError: Bool
        let message: String
    }

    private var isBusy: Bool {
        activeFormat != nil
    }

    private var paymentCountSummary: String {
        let summary = PayablePaymentScheduleCalculator.buildSummary(
            for: payable,
            defaultCurrency: defaultCurrency,
            rateTable: exchangeService.rateTable
        )
        let count = summary.items.count
        let paymentLabel = count == 1 ? "1 payment entry" : "\(count) payment entries"
        if !payable.priceHistory.isEmpty {
            return "Includes full details, price history, and \(paymentLabel)."
        }
        return "Includes full billing details, schedule, and \(paymentLabel)."
    }

    var body: some View {
        Group {
            #if os(macOS)
            VStack(spacing: 0) {
                HStack {
                    Text("Export Payable")
                        .font(.headline)
                        .foregroundStyle(.primary)
                    Spacer()
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 14)

                Divider()

                exportScrollContent

                Divider()

                HStack {
                    Spacer()
                    Button("Done") {
                        dismiss()
                    }
                    .nativeSecondaryButton()
                    .controlSize(.large)
                    .disabled(isBusy)
                    .keyboardShortcut(.cancelAction)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .background(.bar)
            }
            .background(AppCanvasBackdropView())
            #else
            NavigationStack {
                exportScrollContent
                    .appCanvasBackground()
                    .navigationTitle("Export Payable")
                    #if os(iOS)
                    .navigationBarTitleDisplayMode(.inline)
                    #endif
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Done") {
                                dismiss()
                            }
                            .disabled(isBusy)
                        }
                    }
            }
            #endif
        }
        .sensoryFeedback(.success, trigger: successTrigger)
        .fileExporter(
            isPresented: $showingFileExporter,
            document: pendingExportDocument,
            contentType: pendingExportContentType,
            defaultFilename: pendingExportFilename
        ) { result in
            handleFileExportResult(result)
        }
        .exportShareSheet(item: $shareFile) { completed, error in
            if let error, !ExportFileUtilities.isUserCancellation(error) {
                showFeedback(ExportFeedback(isError: true, message: error.localizedDescription))
            } else if completed {
                successTrigger += 1
                showFeedback(ExportFeedback(isError: false, message: "Shared \(pendingExportFilename)"))
            }
        }
        .onChange(of: showingFileExporter) { _, presented in
            if !presented && activeFormat != nil {
                activeFormat = nil
            }
        }
    }

    private var exportScrollContent: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 18) {
                payableHeaderCard

                NativeSegmentedControl(
                    "Export destination",
                    selection: $destination,
                    items: PayableExportDestination.allCases,
                    title: \.title,
                    systemImage: \.systemImage,
                    size: .regular,
                    placement: .standalone
                )
                .disabled(isBusy)
                .opacity(isBusy ? 0.65 : 1.0)

                formatSelectionGroup

                if let feedback {
                    feedbackBanner(feedback)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }

                Text(paymentCountSummary)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
            }
            .padding(.horizontal, 18)
            .padding(.top, 12)
            .padding(.bottom, 24)
        }
    }

    // MARK: - Subviews

    private var payableHeaderCard: some View {
        let trimmedPlan = payable.planDetails.trimmingCharacters(in: .whitespacesAndNewlines)
        let subtitle: String = {
            var parts: [String] = []
            if !trimmedPlan.isEmpty { parts.append(trimmedPlan) }
            if let cat = payable.category?.name, !cat.isEmpty { parts.append(cat) }
            if parts.isEmpty {
                parts.append(payable.isRecurring ? payable.billingCycle.displayName : "One-time")
            }
            return parts.joined(separator: " · ")
        }()

        return HStack(spacing: 12) {
            NativePayableIconBadge(
                iconName: payable.iconName,
                customIconFileName: payable.customIconFileName,
                customIconData: payable.customIconData,
                tint: payable.color,
                size: 44,
                cornerRadius: 11,
                presentation: .row
            )

            VStack(alignment: .leading, spacing: 2) {
                Text(payable.title)
                    .font(.headline)
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            VStack(alignment: .trailing, spacing: 2) {
                Text(payable.formattedAmount)
                    .appAmountFont(.headline, weight: .bold)
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                Text(payable.isRecurring ? payable.billingCycle.displayName : "One-time")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .nativeSurfaceCard(cornerRadius: NativeMetrics.cardCornerRadius)
    }

    private var formatSelectionGroup: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Format")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.leading, 8)

            VStack(spacing: 0) {
                ForEach(Array(PayableExportFormat.allCases.enumerated()), id: \.element.id) { index, format in
                    formatOptionRow(format)
                        .desktopHoverCard(cornerRadius: 10)

                    if index < PayableExportFormat.allCases.count - 1 {
                        Divider()
                            .padding(.leading, 58)
                    }
                }
            }
            .nativeSurfaceCard(cornerRadius: NativeMetrics.cardCornerRadius)
        }
    }

    private func formatOptionRow(_ format: PayableExportFormat) -> some View {
        let isLoading = (activeFormat == format)

        return Button {
            runExport(format: format)
        } label: {
            HStack(spacing: NativeMetrics.iconToLabelSpacing) {
                NativeIconBadge(
                    systemName: format.systemImage,
                    tint: format.badgeTint,
                    size: 34,
                    cornerRadius: 9,
                    symbolSize: 16
                )

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(format.title)
                            .font(.body.weight(.medium))
                            .foregroundStyle(.primary)

                        Text(".\(format.fileExtension)")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(format.badgeTint.contrastingForegroundColor)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(format.badgeTint, in: Capsule())
                    }

                    Text(format.singlePayableSubtitle)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 8)

                if isLoading {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Image(systemName: destination == .share ? "square.and.arrow.up" : "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 13)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isBusy)
        .opacity(isBusy && !isLoading ? 0.5 : 1.0)
        .accessibilityHint("\(destination.title) as \(format.title)")
    }

    private func feedbackBanner(_ feedback: ExportFeedback) -> some View {
        let tint: Color = feedback.isError ? .red : .green
        return HStack(spacing: 9) {
            Image(systemName: feedback.isError ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                .font(.subheadline.weight(.semibold))

            Text(feedback.message)
                .font(.footnote.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 0)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background(tint, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    // MARK: - Export Execution

    private func runExport(format: PayableExportFormat) {
        guard !isBusy else { return }
        activeFormat = format
        withAnimation(.easeInOut(duration: 0.2)) {
            feedback = nil
        }

        let snapshot = PayableExportSnapshotBuilder.buildSingleSnapshot(
            for: payable,
            defaultCurrency: defaultCurrency,
            rateTable: exchangeService.rateTable
        )
        let suffix: String = {
            switch format {
            case .pdf: return "Statement"
            case .excel: return "Workbook"
            case .json: return "Data"
            }
        }()
        let filename = ExportFileUtilities.makeFilename(
            baseName: payable.title,
            suffix: suffix,
            extension: format.fileExtension
        )
        let chosenDestination = destination

        Task {
            do {
                let data: Data = try await Task.detached(priority: .userInitiated) {
                    switch format {
                    case .pdf:
                        return PDFStatementGenerator.generateSinglePayablePDF(from: snapshot)
                    case .excel:
                        return ExcelWorkbookGenerator.generateSinglePayableWorkbook(from: snapshot)
                    case .json:
                        return try SinglePayableJSONGenerator.generateJSONData(from: snapshot)
                    }
                }.value

                guard !data.isEmpty else {
                    throw CocoaError(.fileWriteUnknown)
                }

                pendingExportFilename = filename

                switch chosenDestination {
                case .saveToFiles:
                    pendingExportDocument = ExportedBinaryDocument(data: data)
                    pendingExportContentType = format.utType
                    showingFileExporter = true
                case .share:
                    let tempURL = try ExportFileUtilities.writeTemporaryShareFile(
                        data: data,
                        filename: filename
                    )
                    activeFormat = nil
                    shareFile = ShareableExportFile(url: tempURL, filename: filename)
                }
            } catch {
                activeFormat = nil
                showFeedback(ExportFeedback(isError: true, message: "Export failed: \(error.localizedDescription)"))
            }
        }
    }

    private func handleFileExportResult(_ result: Result<URL, Error>) {
        defer {
            pendingExportDocument = nil
            activeFormat = nil
        }

        switch result {
        case .success(let url):
            successTrigger += 1
            showFeedback(ExportFeedback(isError: false, message: "Saved \(url.lastPathComponent)"))
        case .failure(let error):
            guard !ExportFileUtilities.isUserCancellation(error) else { return }
            showFeedback(ExportFeedback(isError: true, message: error.localizedDescription))
        }
    }

    private func showFeedback(_ newFeedback: ExportFeedback) {
        withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) {
            feedback = newFeedback
        }
    }
}
