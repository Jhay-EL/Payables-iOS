//
//  SVGRasterizer.swift
//  Payables
//
//  Renders raw SVG strings into crisp transparent PNGs / PlatformImages using
//  Apple's built-in WebKit (zero external dependencies, full SVG spec support
//  including linearGradient, masks, clipPaths, and viewBox scaling).
//

import Foundation
import WebKit
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

@MainActor
public final class SVGRasterizer: NSObject {
    public static let shared = SVGRasterizer()

    private let imageCache = NSCache<NSString, PlatformImage>()
    private var inFlightTasks: [String: Task<PlatformImage?, Never>] = [:]
    private var activeRenderers: [SingleWebViewRenderer] = []
    private var availableRenderers: [SingleWebViewRenderer] = []
    private var waiterContinuations: [CheckedContinuation<SingleWebViewRenderer, Never>] = []
    private var idleTeardownTask: Task<Void, Never>?
    private var lifecycleObservers: [NSObjectProtocol] = []
    #if os(iOS)
    private let maxConcurrentRenderers = 2
    #else
    private let maxConcurrentRenderers = 3
    #endif
    private let idleTeardownDelaySeconds: UInt64 = 12

    private override init() {
        super.init()
        imageCache.countLimit = 250
        imageCache.totalCostLimit = 24 * 1024 * 1024
        registerLifecycleObservers()
    }

    private static func makeCacheKey(
        cacheKey: String,
        pixelSize: Int,
        currentColorHex: String?
    ) -> String {
        "\(cacheKey)_\(pixelSize)_\(currentColorHex ?? "")"
    }

    public func cachedImage(
        cacheKey: String,
        pixelSize: Int,
        currentColorHex: String? = nil
    ) -> PlatformImage? {
        let fullKey = Self.makeCacheKey(
            cacheKey: cacheKey,
            pixelSize: pixelSize,
            currentColorHex: currentColorHex
        )
        return imageCache.object(forKey: fullKey as NSString)
    }

    public func clearCache() {
        imageCache.removeAllObjects()
    }

    /// Tears down all currently idle offscreen `WKWebView` renderers to release
    /// WebKit WebContent / GPU helper processes and save memory & battery.
    public func releaseIdleRenderers() {
        idleTeardownTask?.cancel()
        idleTeardownTask = nil
        guard !availableRenderers.isEmpty else { return }
        let idleSet = Set(availableRenderers.map(ObjectIdentifier.init))
        for renderer in availableRenderers {
            renderer.teardown()
        }
        availableRenderers.removeAll()
        activeRenderers.removeAll { idleSet.contains(ObjectIdentifier($0)) }
    }

    /// Number of currently allocated `WKWebView` renderer instances (exposed for diagnostics/tests).
    public var allocatedRendererCount: Int {
        activeRenderers.count
    }

    private func registerLifecycleObservers() {
        #if canImport(UIKit)
        let bgObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didEnterBackgroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.releaseIdleRenderers()
            }
        }
        let memObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.imageCache.removeAllObjects()
                self?.releaseIdleRenderers()
            }
        }
        lifecycleObservers = [bgObserver, memObserver]
        #endif
    }

    /// Renders an SVG string to a transparent `PlatformImage` at `pixelSize × pixelSize`.
    public func renderImage(
        svgString: String,
        cacheKey: String? = nil,
        pixelSize: Int = 128,
        currentColorHex: String? = nil
    ) async -> PlatformImage? {
        let fullKey = cacheKey.map {
            Self.makeCacheKey(cacheKey: $0, pixelSize: pixelSize, currentColorHex: currentColorHex)
        }
        if let fullKey, let cached = imageCache.object(forKey: fullKey as NSString) {
            return cached
        }
        if let fullKey, let existingTask = inFlightTasks[fullKey] {
            return await existingTask.value
        }

        let task = Task<PlatformImage?, Never> { @MainActor [weak self] in
            guard let self else { return nil }
            let renderer = await self.acquireRenderer()
            let image = await renderer.render(
                svgString: svgString,
                pixelSize: pixelSize,
                currentColorHex: currentColorHex
            )
            self.releaseRenderer(renderer)

            if let fullKey {
                if let image {
                    let pixelCost = max(1, pixelSize * pixelSize * 4)
                    self.imageCache.setObject(image, forKey: fullKey as NSString, cost: pixelCost)
                }
                self.inFlightTasks.removeValue(forKey: fullKey)
            }
            return image
        }

        if let fullKey {
            inFlightTasks[fullKey] = task
        }
        return await task.value
    }

    /// Renders an SVG string directly to high-resolution transparent PNG bytes (for saving into CustomIconsStore).
    public func renderPNGData(
        svgString: String,
        cacheKey: String? = nil,
        pixelSize: Int = 512,
        currentColorHex: String? = nil
    ) async -> Data? {
        guard let image = await renderImage(
            svgString: svgString,
            cacheKey: cacheKey,
            pixelSize: pixelSize,
            currentColorHex: currentColorHex
        ) else {
            return nil
        }

        #if canImport(UIKit)
        return image.pngData()
        #elseif canImport(AppKit)
        guard let tiff = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff) else {
            return nil
        }
        return bitmap.representation(using: .png, properties: [:])
        #endif
    }

    // MARK: - Renderer Pool

    private func acquireRenderer() async -> SingleWebViewRenderer {
        idleTeardownTask?.cancel()
        idleTeardownTask = nil
        if let idle = availableRenderers.popLast() {
            return idle
        }
        if activeRenderers.count < maxConcurrentRenderers {
            let fresh = SingleWebViewRenderer()
            activeRenderers.append(fresh)
            return fresh
        }
        return await withCheckedContinuation { continuation in
            waiterContinuations.append(continuation)
        }
    }

    private func releaseRenderer(_ renderer: SingleWebViewRenderer) {
        if !waiterContinuations.isEmpty {
            let next = waiterContinuations.removeFirst()
            next.resume(returning: renderer)
        } else {
            availableRenderers.append(renderer)
            scheduleIdleTeardownIfAllIdle()
        }
    }

    private func scheduleIdleTeardownIfAllIdle() {
        guard waiterContinuations.isEmpty, availableRenderers.count == activeRenderers.count else {
            return
        }
        idleTeardownTask?.cancel()
        let delay = idleTeardownDelaySeconds
        idleTeardownTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(Int(delay)))
            guard !Task.isCancelled, let self else { return }
            if self.waiterContinuations.isEmpty && self.availableRenderers.count == self.activeRenderers.count {
                self.releaseIdleRenderers()
            }
        }
    }
}

// MARK: - Single Reusable Offscreen WKWebView Renderer

@MainActor
private final class SingleWebViewRenderer: NSObject, WKNavigationDelegate {
    private let webView: WKWebView
    private var loadContinuation: CheckedContinuation<Bool, Never>?

    override init() {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        // Static SVG artwork never needs JavaScript; disabling JS prevents WebKit from
        // warming up JSC JIT threads and reduces WebContent RAM/battery footprint.
        config.defaultWebpagePreferences.allowsContentJavaScript = false
        #if canImport(UIKit)
        config.allowsInlineMediaPlayback = false
        #endif
        let wv = WKWebView(frame: CGRect(x: 0, y: 0, width: 128, height: 128), configuration: config)
        #if canImport(UIKit)
        wv.isOpaque = false
        wv.backgroundColor = .clear
        wv.scrollView.backgroundColor = .clear
        wv.scrollView.isScrollEnabled = false
        #elseif canImport(AppKit)
        wv.setValue(false, forKey: "drawsBackground")
        #endif
        self.webView = wv
        super.init()
        wv.navigationDelegate = self
    }

    func teardown() {
        if let pending = loadContinuation {
            loadContinuation = nil
            pending.resume(returning: false)
        }
        webView.stopLoading()
        webView.navigationDelegate = nil
    }

    func render(svgString: String, pixelSize: Int, currentColorHex: String?) async -> PlatformImage? {
        let clampedPixels = max(32, min(1024, pixelSize))
        #if canImport(UIKit)
        let scale = max(1.0, UITraitCollection.current.displayScale)
        let pointDim = CGFloat(clampedPixels) / scale
        #elseif canImport(AppKit)
        let scale = max(1.0, NSScreen.main?.backingScaleFactor ?? 2.0)
        let pointDim = CGFloat(clampedPixels) / scale
        #endif

        webView.frame = CGRect(x: 0, y: 0, width: pointDim, height: pointDim)
        let colorStyle = currentColorHex ?? "#111111"

        let html = """
        <!doctype html>
        <html>
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1.0, maximum-scale=1.0, user-scalable=no">
        <style>
          * { box-sizing: border-box; }
          html, body {
            margin: 0;
            padding: 0;
            width: 100%;
            height: 100%;
            background: transparent !important;
            overflow: hidden;
            display: flex;
            align-items: center;
            justify-content: center;
            color: \(colorStyle);
          }
          svg {
            width: 90%;
            height: 90%;
            max-width: 90%;
            max-height: 90%;
            display: block;
          }
        </style>
        </head>
        <body>\(svgString)</body>
        </html>
        """

        let loaded = await loadHTMLWithTimeout(html, timeoutSeconds: 4.0)
        guard loaded else { return nil }

        // Allow one brief layout tick for complex SVG gradients/filters to paint
        try? await Task.sleep(for: .milliseconds(25))

        let snapConfig = WKSnapshotConfiguration()
        snapConfig.rect = CGRect(x: 0, y: 0, width: pointDim, height: pointDim)
        snapConfig.snapshotWidth = NSNumber(value: Double(pointDim))
        snapConfig.afterScreenUpdates = true

        return await withCheckedContinuation { continuation in
            webView.takeSnapshot(with: snapConfig) { image, _ in
                continuation.resume(returning: image)
            }
        }
    }

    private var loadTimeoutTask: Task<Void, Never>?

    private func loadHTMLWithTimeout(_ html: String, timeoutSeconds: Double) async -> Bool {
        loadTimeoutTask?.cancel()
        loadTimeoutTask = nil
        return await withCheckedContinuation { continuation in
            self.loadContinuation = continuation
            self.webView.loadHTMLString(html, baseURL: nil)

            self.loadTimeoutTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(timeoutSeconds))
                guard !Task.isCancelled else { return }
                if let pending = self?.loadContinuation {
                    self?.loadContinuation = nil
                    self?.loadTimeoutTask = nil
                    pending.resume(returning: false)
                }
            }
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        loadTimeoutTask?.cancel()
        loadTimeoutTask = nil
        if let pending = loadContinuation {
            loadContinuation = nil
            pending.resume(returning: true)
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        loadTimeoutTask?.cancel()
        loadTimeoutTask = nil
        if let pending = loadContinuation {
            loadContinuation = nil
            pending.resume(returning: false)
        }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        loadTimeoutTask?.cancel()
        loadTimeoutTask = nil
        if let pending = loadContinuation {
            loadContinuation = nil
            pending.resume(returning: false)
        }
    }
}
