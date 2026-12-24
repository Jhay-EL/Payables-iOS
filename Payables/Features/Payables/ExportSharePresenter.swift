//
//  ExportSharePresenter.swift
//  Payables
//
//  Cross-platform native Share Sheet presentation (UIActivityViewController on iOS/iPadOS,
//  NSSharingServicePicker on macOS) for exported PDF, Excel, and JSON files.
//

import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

struct ShareableExportFile: Identifiable, Equatable {
    let id = UUID()
    let url: URL
    let filename: String
}

#if canImport(UIKit)
struct ActivityShareSheet: UIViewControllerRepresentable {
    let fileURL: URL
    var onComplete: ((Bool, Error?) -> Void)? = nil

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(
            activityItems: [fileURL],
            applicationActivities: nil
        )
        controller.completionWithItemsHandler = { _, completed, _, error in
            onComplete?(completed, error)
        }
        return controller
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {
        if let popover = uiViewController.popoverPresentationController,
           popover.sourceView == nil,
           let windowScene = uiViewController.view.window?.windowScene,
           let rootView = windowScene.windows.first(where: { $0.isKeyWindow })?.rootViewController?.view {
            popover.sourceView = rootView
            popover.sourceRect = CGRect(x: rootView.bounds.midX, y: rootView.bounds.midY, width: 1, height: 1)
            popover.permittedArrowDirections = []
        }
    }
}
#elseif os(macOS)
struct MacSharePickerPresenter: NSViewRepresentable {
    @Binding var shareFile: ShareableExportFile?
    var onComplete: ((Bool) -> Void)? = nil

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        view.wantsLayer = false
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.parent = self
        guard let file = shareFile,
              context.coordinator.presentedFileID != file.id else {
            return
        }
        context.coordinator.presentedFileID = file.id
        DispatchQueue.main.async {
            guard let window = nsView.window else {
                context.coordinator.presentedFileID = nil
                self.shareFile = nil
                self.onComplete?(false)
                return
            }
            let picker = NSSharingServicePicker(items: [file.url])
            picker.delegate = context.coordinator
            let mouseInWindow = window.convertPoint(fromScreen: NSEvent.mouseLocation)
            let mouseInView = nsView.convert(mouseInWindow, from: nil)
            let anchorRect: NSRect
            if nsView.bounds.insetBy(dx: -400, dy: -400).contains(mouseInView) {
                anchorRect = NSRect(x: mouseInView.x - 1, y: mouseInView.y - 1, width: 2, height: 2)
            } else {
                anchorRect = nsView.bounds
            }
            picker.show(relativeTo: anchorRect, of: nsView, preferredEdge: .minY)
        }
    }

    final class Coordinator: NSObject, NSSharingServicePickerDelegate {
        var parent: MacSharePickerPresenter
        var presentedFileID: UUID?

        init(parent: MacSharePickerPresenter) {
            self.parent = parent
        }

        func sharingServicePicker(_ sharingServicePicker: NSSharingServicePicker, didChoose service: NSSharingService?) {
            let didShare = (service != nil)
            DispatchQueue.main.async {
                self.presentedFileID = nil
                self.parent.shareFile = nil
                self.parent.onComplete?(didShare)
            }
        }
    }
}
#endif

extension View {
    @ViewBuilder
    func exportShareSheet(
        item: Binding<ShareableExportFile?>,
        onComplete: ((Bool, Error?) -> Void)? = nil
    ) -> some View {
        #if canImport(UIKit)
        self.sheet(item: item) { file in
            ActivityShareSheet(fileURL: file.url) { completed, error in
                item.wrappedValue = nil
                onComplete?(completed, error)
            }
            .presentationDetents([.medium, .large])
            .ignoresSafeArea()
        }
        #elseif os(macOS)
        self.background(
            MacSharePickerPresenter(shareFile: item) { didShare in
                onComplete?(didShare, nil)
            }
            .frame(width: 1, height: 1)
            .allowsHitTesting(false)
        )
        #else
        self
        #endif
    }
}
