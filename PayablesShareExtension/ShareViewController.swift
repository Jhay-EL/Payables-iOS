//
//  ShareViewController.swift
//  PayablesShareExtension
//
//  Zero-password Share Extension ("Scan with Payables") allowing users to share
//  emails, .eml files, billing receipts, or PDF invoices from Apple Mail, Files,
//  or any app directly into Payables' 100% on-device Apple Intelligence scanner.
//

import Foundation
import PDFKit
import SwiftUI
import UniformTypeIdentifiers

#if canImport(UIKit)
import UIKit

@objc(ShareViewController)
final class ShareViewController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear

        let hostView = ShareExtensionHostView(
            extensionContext: extensionContext,
            onOpenHostApp: { [weak self] url in
                self?.openContainerApp(url)
            },
            onComplete: { [weak self] in
                self?.extensionContext?.completeRequest(returningItems: nil)
            },
            onCancel: { [weak self] in
                self?.extensionContext?.cancelRequest(
                    withError: NSError(domain: "jhay.el.Payables.ShareExtension", code: 0)
                )
            }
        )

        let hostingController = UIHostingController(rootView: hostView)
        addChild(hostingController)
        hostingController.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(hostingController.view)
        NSLayoutConstraint.activate([
            hostingController.view.topAnchor.constraint(equalTo: view.topAnchor),
            hostingController.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            hostingController.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            hostingController.view.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])
        hostingController.didMove(toParent: self)
    }

    private func openContainerApp(_ url: URL) {
        // Prefer standard NSExtensionContext.open first, then walk responder chain as fallback.
        extensionContext?.open(url) { [weak self] opened in
            if !opened {
                DispatchQueue.main.async {
                    self?.openViaResponderChain(url)
                }
            }
        }
    }

    private func openViaResponderChain(_ url: URL) {
        var responder: UIResponder? = self
        while let current = responder {
            if let application = current as? UIApplication {
                application.open(url, options: [:], completionHandler: nil)
                return
            }
            responder = current.next
        }
    }
}

#elseif canImport(AppKit)
import AppKit

@objc(ShareViewController)
final class ShareViewController: NSViewController {
    override func loadView() {
        let hostView = ShareExtensionHostView(
            extensionContext: extensionContext,
            onOpenHostApp: { url in
                NSWorkspace.shared.open(url)
            },
            onComplete: { [weak self] in
                self?.extensionContext?.completeRequest(returningItems: nil)
            },
            onCancel: { [weak self] in
                self?.extensionContext?.cancelRequest(
                    withError: NSError(domain: "jhay.el.Payables.ShareExtension", code: 0)
                )
            }
        )
        let hostingController = NSHostingController(rootView: hostView)
        hostingController.preferredContentSize = NSSize(width: 400, height: 320)
        self.view = hostingController.view
        addChild(hostingController)
    }
}
#endif

// MARK: - SwiftUI Share Card

private struct ShareExtensionHostView: View {
    let extensionContext: NSExtensionContext?
    let onOpenHostApp: (URL) -> Void
    let onComplete: () -> Void
    let onCancel: () -> Void

    @State private var isLoading = true
    @State private var payloads: [SharedEmailPayload] = []
    @State private var errorMessage: String?
    @State private var isHandingOff = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 18) {
                if isLoading {
                    Spacer()
                    ProgressView("Reading shared email or receipt…")
                    Spacer()
                } else if let errorMessage {
                    Spacer()
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 40))
                        .foregroundStyle(.orange)
                    Text("Unable to Read Item")
                        .font(.headline)
                    Text(errorMessage)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)
                    Spacer()
                } else {
                    VStack(spacing: 12) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .fill(Color.purple.gradient)
                                .frame(width: 56, height: 56)
                            Image(systemName: "apple.intelligence")
                                .font(.system(size: 26, weight: .semibold))
                                .foregroundStyle(.white)
                        }

                        Text("Scan with Payables")
                            .font(.title3.bold())

                        Text("Ready to scan \(payloads.count) shared item\(payloads.count == 1 ? "" : "s") on-device with Apple Intelligence.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .padding(.top, 8)

                    if let first = payloads.first {
                        VStack(alignment: .leading, spacing: 6) {
                            Label(first.sourceLabel, systemImage: "envelope.fill")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                            Text(previewText(from: first.rawContent))
                                .font(.footnote)
                                .foregroundStyle(.primary)
                                .lineLimit(4)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(14)
                        .background(Color.secondary.opacity(0.1), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }

                    Label("100% on-device · No email login required", systemImage: "lock.shield.fill")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Spacer(minLength: 8)

                    Button {
                        handoffToMainApp()
                    } label: {
                        HStack {
                            if isHandingOff {
                                ProgressView().controlSize(.small)
                            } else {
                                Image(systemName: "sparkles")
                            }
                            Text(isHandingOff ? "Opening Payables…" : "Open in Payables to Scan")
                                .fontWeight(.semibold)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(payloads.isEmpty || isHandingOff)
                }
            }
            .padding()
            .navigationTitle("Payables")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        onCancel()
                    }
                }
            }
        }
        .task {
            await extractSharedItems()
        }
    }

    private func previewText(from raw: String) -> String {
        raw
            .replacingOccurrences(of: "\r\n", with: "\n")
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .prefix(4)
            .joined(separator: "\n")
    }

    private func handoffToMainApp() {
        isHandingOff = true
        SharedEmailHandoffStore.enqueue(payloads)
        onOpenHostApp(SharedEmailHandoffStore.scanSharedDeepLinkURL)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            onComplete()
        }
    }

    private func extractSharedItems() async {
        defer { isLoading = false }
        guard let inputItems = extensionContext?.inputItems as? [NSExtensionItem], !inputItems.isEmpty else {
            errorMessage = "No email or text content was attached."
            return
        }

        var collected: [SharedEmailPayload] = []

        for item in inputItems {
            let attachments = item.attachments ?? []
            if attachments.isEmpty, let attrText = item.attributedContentText?.string,
               !attrText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                collected.append(
                    SharedEmailPayload(
                        rawContent: attrText,
                        sourceLabel: item.attributedTitle?.string ?? "Shared Text"
                    )
                )
                continue
            }

            for provider in attachments {
                if let extracted = await extractPayload(from: provider, fallbackTitle: item.attributedTitle?.string) {
                    collected.append(extracted)
                }
            }
        }

        if collected.isEmpty {
            errorMessage = "Could not extract readable text from the shared item. Share an email, .eml file, receipt text, or text-based PDF invoice."
        } else {
            payloads = collected
        }
    }

    private func extractPayload(from provider: NSItemProvider, fallbackTitle: String?) async -> SharedEmailPayload? {
        let emailType = UTType.emailMessage.identifier
        let pdfType = UTType.pdf.identifier
        let htmlType = UTType.html.identifier
        let plainTextType = UTType.plainText.identifier
        let fileURLType = UTType.fileURL.identifier

        if provider.hasItemConformingToTypeIdentifier(emailType),
           let text = await loadTextOrFile(from: provider, typeIdentifier: emailType) {
            return SharedEmailPayload(rawContent: text.content, sourceLabel: text.label ?? fallbackTitle ?? "Shared Email")
        }

        if provider.hasItemConformingToTypeIdentifier(pdfType),
           let pdfText = await loadPDFText(from: provider) {
            return SharedEmailPayload(rawContent: pdfText.content, sourceLabel: pdfText.label ?? fallbackTitle ?? "Shared PDF Receipt")
        }

        if provider.hasItemConformingToTypeIdentifier(htmlType),
           let text = await loadTextOrFile(from: provider, typeIdentifier: htmlType) {
            return SharedEmailPayload(rawContent: text.content, sourceLabel: text.label ?? fallbackTitle ?? "Shared Email")
        }

        if provider.hasItemConformingToTypeIdentifier(plainTextType),
           let text = await loadTextOrFile(from: provider, typeIdentifier: plainTextType) {
            return SharedEmailPayload(rawContent: text.content, sourceLabel: text.label ?? fallbackTitle ?? "Shared Receipt")
        }

        if provider.hasItemConformingToTypeIdentifier(fileURLType),
           let text = await loadTextOrFile(from: provider, typeIdentifier: fileURLType) {
            return SharedEmailPayload(rawContent: text.content, sourceLabel: text.label ?? fallbackTitle ?? "Shared File")
        }

        return nil
    }

    private func loadTextOrFile(from provider: NSItemProvider, typeIdentifier: String) async -> (content: String, label: String?)? {
        await withCheckedContinuation { continuation in
            provider.loadItem(forTypeIdentifier: typeIdentifier, options: nil) { item, _ in
                if let str = item as? String, !str.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    continuation.resume(returning: (str, nil))
                    return
                }
                if let data = item as? Data,
                   let decoded = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1),
                   !decoded.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    continuation.resume(returning: (decoded, nil))
                    return
                }
                if let url = item as? URL {
                    let accessed = url.startAccessingSecurityScopedResource()
                    defer { if accessed { url.stopAccessingSecurityScopedResource() } }

                    if url.pathExtension.lowercased() == "pdf", let doc = PDFDocument(url: url),
                       let pdfStr = doc.string, !pdfStr.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        continuation.resume(returning: (pdfStr, url.lastPathComponent))
                        return
                    }
                    if let data = try? Data(contentsOf: url),
                       let decoded = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1),
                       !decoded.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        continuation.resume(returning: (decoded, url.lastPathComponent))
                        return
                    }
                }
                continuation.resume(returning: nil)
            }
        }
    }

    private func loadPDFText(from provider: NSItemProvider) async -> (content: String, label: String?)? {
        await withCheckedContinuation { continuation in
            provider.loadItem(forTypeIdentifier: UTType.pdf.identifier, options: nil) { item, _ in
                if let url = item as? URL {
                    let accessed = url.startAccessingSecurityScopedResource()
                    defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                    if let doc = PDFDocument(url: url),
                       let str = doc.string, !str.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        continuation.resume(returning: (str, url.lastPathComponent))
                        return
                    }
                } else if let data = item as? Data,
                          let doc = PDFDocument(data: data),
                          let str = doc.string, !str.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    continuation.resume(returning: (str, "PDF Invoice"))
                    return
                }
                continuation.resume(returning: nil)
            }
        }
    }
}
