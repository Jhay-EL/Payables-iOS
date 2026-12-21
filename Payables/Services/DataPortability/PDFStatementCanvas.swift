//
//  PDFStatementCanvas.swift
//  Payables
//
//  Cross-platform (iOS + macOS) CoreGraphics + CoreText top-down PDF rendering engine
//  with SF Pro tabular typography, two-pass "Page X of Y" pagination, Apple Card primitives,
//  and smart brand logo / SF Symbol drawing.
//

import CoreGraphics
import CoreText
import Foundation
import ImageIO
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

// MARK: - Portable sRGB Color

public nonisolated struct PDFColor: Sendable, Equatable {
    public let r: CGFloat
    public let g: CGFloat
    public let b: CGFloat
    public let a: CGFloat

    public init(r: CGFloat, g: CGFloat, b: CGFloat, a: CGFloat = 1.0) {
        self.r = r
        self.g = g
        self.b = b
        self.a = a
    }

    public init(hex: String, alpha: CGFloat = 1.0) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var value: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&value)
        switch cleaned.count {
        case 6:
            self.r = CGFloat((value >> 16) & 0xFF) / 255.0
            self.g = CGFloat((value >> 8) & 0xFF) / 255.0
            self.b = CGFloat(value & 0xFF) / 255.0
            self.a = alpha
        case 3:
            self.r = CGFloat(((value >> 8) & 0xF) * 17) / 255.0
            self.g = CGFloat(((value >> 4) & 0xF) * 17) / 255.0
            self.b = CGFloat((value & 0xF) * 17) / 255.0
            self.a = alpha
        default:
            self.r = 0.0
            self.g = 0.478
            self.b = 1.0
            self.a = alpha
        }
    }

    public var cgColor: CGColor {
        CGColor(colorSpace: CGColorSpaceCreateDeviceRGB(), components: [r, g, b, a])!
    }

    public var relativeLuminance: Double {
        func linearize(_ c: CGFloat) -> Double {
            let v = Double(c)
            return v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linearize(r) + 0.7152 * linearize(g) + 0.0722 * linearize(b)
    }

    /// Clamps very bright/white brand colors so accents remain crisp and legible on white paper.
    public var printLegibleAccent: PDFColor {
        if relativeLuminance > 0.72 {
            // Deepen pale/bright colors toward readable ink
            return PDFColor(r: r * 0.52, g: g * 0.52, b: b * 0.52, a: a)
        }
        return self
    }

    public func withAlpha(_ alpha: CGFloat) -> PDFColor {
        PDFColor(r: r, g: g, b: b, a: alpha)
    }

    // Apple Minimal Editorial Palette
    public static let white = PDFColor(r: 1, g: 1, b: 1)
    public static let inkPrimary = PDFColor(hex: "#1D1D1F")
    public static let inkSecondary = PDFColor(hex: "#48484A")
    public static let inkMuted = PDFColor(hex: "#8E8E93")
    public static let surfaceSoft = PDFColor(hex: "#F5F5F7")
    public static let surfaceZebra = PDFColor(hex: "#FAFAFC")
    public static let hairline = PDFColor(hex: "#E5E5EA")
    public static let darkPlate = PDFColor(hex: "#1C212C")
    public static let appleBlue = PDFColor(hex: "#007AFF")

    // Semantic Status Pills (Print-Friendly Soft Tints)
    public static let activeBg = PDFColor(hex: "#E8F8EE")
    public static let activeFg = PDFColor(hex: "#147D3F")
    public static let pausedBg = PDFColor(hex: "#FFF4E0")
    public static let pausedFg = PDFColor(hex: "#B45309")
    public static let alertBg = PDFColor(hex: "#FEECEC")
    public static let alertFg = PDFColor(hex: "#C81E1E")
    public static let neutralBg = PDFColor(hex: "#F2F2F7")
    public static let neutralFg = PDFColor(hex: "#48484A")
    public static let infoBg = PDFColor(hex: "#EAF3FF")
    public static let infoFg = PDFColor(hex: "#0062CC")
}

// MARK: - Typography

public nonisolated struct PDFTextStyle: Sendable {
    public enum Weight: Sendable {
        case regular
        case medium
        case semibold
        case bold

        var ctWeight: CGFloat {
            switch self {
            case .regular: return 0.0
            case .medium: return 0.23
            case .semibold: return 0.30
            case .bold: return 0.40
            }
        }
    }

    public enum Alignment: Sendable {
        case left
        case center
        case right
    }

    public let size: CGFloat
    public let weight: Weight
    public let color: PDFColor
    public let alignment: Alignment
    public let monospacedDigits: Bool
    public let tracking: CGFloat

    public init(
        size: CGFloat,
        weight: Weight = .regular,
        color: PDFColor = .inkPrimary,
        alignment: Alignment = .left,
        monospacedDigits: Bool = false,
        tracking: CGFloat = 0
    ) {
        self.size = size
        self.weight = weight
        self.color = color
        self.alignment = alignment
        self.monospacedDigits = monospacedDigits
        self.tracking = tracking
    }

    func makeCTFont() -> CTFont {
        let base = CTFontCreateUIFontForLanguage(.system, size, nil)
            ?? CTFontCreateWithName("HelveticaNeue" as CFString, size, nil)
        let baseDesc = CTFontCopyFontDescriptor(base)

        var attributes: [CFString: Any] = [
            kCTFontTraitsAttribute: [kCTFontWeightTrait: weight.ctWeight]
        ]

        if monospacedDigits {
            let monoFeature: [CFString: Any] = [
                kCTFontFeatureTypeIdentifierKey: kNumberSpacingType,
                kCTFontFeatureSelectorIdentifierKey: kMonospacedNumbersSelector
            ]
            attributes[kCTFontFeatureSettingsAttribute] = [monoFeature]
        }

        let styledDesc = CTFontDescriptorCreateCopyWithAttributes(baseDesc, attributes as CFDictionary)
        return CTFontCreateWithFontDescriptor(styledDesc, size, nil)
    }

    func makeAttributes() -> CFDictionary {
        var dict: [CFString: Any] = [
            kCTFontAttributeName: makeCTFont(),
            kCTForegroundColorAttributeName: color.cgColor
        ]
        if abs(tracking) > 0.001 {
            dict[kCTKernAttributeName] = tracking
        }
        return dict as CFDictionary
    }
}

// MARK: - Top-Down Paginated PDF Canvas

public nonisolated final class PDFStatementCanvas {
    public let pageWidth: CGFloat
    public let pageHeight: CGFloat
    public let margin: CGFloat
    public let contentWidth: CGFloat
    public let footerTopY: CGFloat
    public let contentBottomLimit: CGFloat

    public private(set) var pageNumber: Int = 1
    public private(set) var totalPages: Int = 1
    public var cursorY: CGFloat

    private let context: CGContext?
    private let isDryRun: Bool
    private var footerDrawer: ((PDFStatementCanvas, Int, Int) -> Void)?

    private init(
        pageWidth: CGFloat,
        pageHeight: CGFloat,
        margin: CGFloat,
        context: CGContext?,
        totalPages: Int,
        footerDrawer: ((PDFStatementCanvas, Int, Int) -> Void)?
    ) {
        self.pageWidth = pageWidth
        self.pageHeight = pageHeight
        self.margin = margin
        self.contentWidth = pageWidth - (margin * 2)
        self.footerTopY = pageHeight - 40
        self.contentBottomLimit = pageHeight - 54
        self.cursorY = margin
        self.context = context
        self.isDryRun = (context == nil)
        self.totalPages = totalPages
        self.footerDrawer = footerDrawer
    }

    /// Executes a two-pass render so every page footer receives accurate `Page X of Y`.
    public static func render(
        title: String,
        author: String = "Payables",
        pageWidth: CGFloat = 595,
        pageHeight: CGFloat = 842,
        margin: CGFloat = 40,
        footer: @escaping (PDFStatementCanvas, Int, Int) -> Void,
        body: (PDFStatementCanvas) -> Void
    ) -> Data {
        // Pass 1: Measure exact total page count
        let measureCanvas = PDFStatementCanvas(
            pageWidth: pageWidth,
            pageHeight: pageHeight,
            margin: margin,
            context: nil,
            totalPages: 1,
            footerDrawer: nil
        )
        body(measureCanvas)
        let measuredTotalPages = max(1, measureCanvas.pageNumber)

        // Pass 2: Render into CGPDFContext
        let output = NSMutableData()
        var mediaBox = CGRect(x: 0, y: 0, width: pageWidth, height: pageHeight)
        let pdfInfo: [CFString: Any] = [
            kCGPDFContextTitle: title,
            kCGPDFContextAuthor: author,
            kCGPDFContextCreator: "Payables for Apple"
        ]

        guard let consumer = CGDataConsumer(data: output as CFMutableData),
              let ctx = CGContext(consumer: consumer, mediaBox: &mediaBox, pdfInfo as CFDictionary) else {
            return Data()
        }

        let drawCanvas = PDFStatementCanvas(
            pageWidth: pageWidth,
            pageHeight: pageHeight,
            margin: margin,
            context: ctx,
            totalPages: measuredTotalPages,
            footerDrawer: footer
        )

        drawCanvas.beginCurrentPDFPage()
        body(drawCanvas)
        drawCanvas.finishCurrentPDFPage()
        ctx.closePDF()

        return output as Data
    }

    // MARK: - Pagination

    public func ensureSpace(_ neededHeight: CGFloat, onNewPage: ((PDFStatementCanvas) -> Void)? = nil) {
        if (cursorY + neededHeight) > contentBottomLimit {
            startNewPage(onNewPage: onNewPage)
        }
    }

    public func startNewPage(onNewPage: ((PDFStatementCanvas) -> Void)? = nil) {
        finishCurrentPDFPage()
        pageNumber += 1
        cursorY = margin
        beginCurrentPDFPage()
        onNewPage?(self)
    }

    private func beginCurrentPDFPage() {
        guard let ctx = context else { return }
        var box = CGRect(x: 0, y: 0, width: pageWidth, height: pageHeight)
        ctx.beginPage(mediaBox: &box)
        // Clean white background
        ctx.setFillColor(PDFColor.white.cgColor)
        ctx.fill(box)
    }

    private func finishCurrentPDFPage() {
        guard let ctx = context else { return }
        footerDrawer?(self, pageNumber, totalPages)
        ctx.endPage()
    }

    // MARK: - Coordinate Conversion

    private func pdfRect(fromTopDown rect: CGRect) -> CGRect {
        CGRect(
            x: rect.origin.x,
            y: pageHeight - rect.origin.y - rect.size.height,
            width: rect.size.width,
            height: rect.size.height
        )
    }

    // MARK: - Shapes & Lines

    public func fillRect(_ rect: CGRect, color: PDFColor) {
        guard let ctx = context else { return }
        ctx.saveGState()
        ctx.setFillColor(color.cgColor)
        ctx.fill(pdfRect(fromTopDown: rect))
        ctx.restoreGState()
    }

    public func fillRoundedRect(_ rect: CGRect, radius: CGFloat, color: PDFColor) {
        guard let ctx = context else { return }
        let r = min(radius, min(rect.width, rect.height) / 2.0)
        let path = CGPath(roundedRect: pdfRect(fromTopDown: rect), cornerWidth: r, cornerHeight: r, transform: nil)
        ctx.saveGState()
        ctx.addPath(path)
        ctx.setFillColor(color.cgColor)
        ctx.fillPath()
        ctx.restoreGState()
    }

    public func strokeRoundedRect(_ rect: CGRect, radius: CGFloat, color: PDFColor, lineWidth: CGFloat = 0.65) {
        guard let ctx = context else { return }
        let r = min(radius, min(rect.width, rect.height) / 2.0)
        let path = CGPath(roundedRect: pdfRect(fromTopDown: rect), cornerWidth: r, cornerHeight: r, transform: nil)
        ctx.saveGState()
        ctx.addPath(path)
        ctx.setStrokeColor(color.cgColor)
        ctx.setLineWidth(lineWidth)
        ctx.strokePath()
        ctx.restoreGState()
    }

    public func drawCard(_ rect: CGRect, radius: CGFloat = 10, fill: PDFColor, stroke: PDFColor? = .hairline, lineWidth: CGFloat = 0.65) {
        fillRoundedRect(rect, radius: radius, color: fill)
        if let stroke {
            strokeRoundedRect(rect, radius: radius, color: stroke, lineWidth: lineWidth)
        }
    }

    public func drawCircle(centerX: CGFloat, centerY: CGFloat, radius: CGFloat, color: PDFColor) {
        guard let ctx = context else { return }
        let rect = CGRect(x: centerX - radius, y: centerY - radius, width: radius * 2, height: radius * 2)
        ctx.saveGState()
        ctx.setFillColor(color.cgColor)
        ctx.fillEllipse(in: pdfRect(fromTopDown: rect))
        ctx.restoreGState()
    }

    public func drawLine(fromX x1: CGFloat, y y1: CGFloat, toX x2: CGFloat, y y2: CGFloat, color: PDFColor = .hairline, lineWidth: CGFloat = 0.6) {
        guard let ctx = context else { return }
        ctx.saveGState()
        ctx.setStrokeColor(color.cgColor)
        ctx.setLineWidth(lineWidth)
        ctx.move(to: CGPoint(x: x1, y: pageHeight - y1))
        ctx.addLine(to: CGPoint(x: x2, y: pageHeight - y2))
        ctx.strokePath()
        ctx.restoreGState()
    }

    // MARK: - Text Measurement & Drawing

    public func measureTextWidth(_ text: String, style: PDFTextStyle) -> CGFloat {
        guard !text.isEmpty else { return 0 }
        let attrStr = CFAttributedStringCreate(kCFAllocatorDefault, text as CFString, style.makeAttributes())!
        let line = CTLineCreateWithAttributedString(attrStr)
        return CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
    }

    public func ellipsize(_ text: String, style: PDFTextStyle, maxWidth: CGFloat) -> String {
        guard !text.isEmpty, maxWidth > 0 else { return "" }
        if measureTextWidth(text, style: style) <= maxWidth {
            return text
        }
        let ellipsis = "…"
        let chars = Array(text)
        var low = 0
        var high = chars.count
        var best = ""

        while low <= high {
            let mid = (low + high) / 2
            let candidate = String(chars.prefix(mid)).trimmingCharacters(in: .whitespaces) + ellipsis
            if measureTextWidth(candidate, style: style) <= maxWidth {
                best = candidate
                low = mid + 1
            } else {
                high = mid - 1
            }
        }
        return best.isEmpty ? ellipsis : best
    }

    /// Draws a single line of text aligned relative to `x` (left edge, center X, or right edge) at top-down `baselineY`.
    public func drawText(
        _ text: String,
        x: CGFloat,
        baselineY: CGFloat,
        style: PDFTextStyle,
        maxWidth: CGFloat? = nil
    ) {
        guard let ctx = context, !text.isEmpty else { return }
        let finalString = maxWidth.map { ellipsize(text, style: style, maxWidth: $0) } ?? text
        let attrStr = CFAttributedStringCreate(kCFAllocatorDefault, finalString as CFString, style.makeAttributes())!
        let line = CTLineCreateWithAttributedString(attrStr)
        let width = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))

        let drawX: CGFloat
        switch style.alignment {
        case .left: drawX = x
        case .center: drawX = x - (width / 2.0)
        case .right: drawX = x - width
        }

        ctx.saveGState()
        ctx.textMatrix = .identity
        ctx.textPosition = CGPoint(x: drawX, y: pageHeight - baselineY)
        CTLineDraw(line, ctx)
        ctx.restoreGState()
    }

    /// Wraps multi-paragraph text cleanly to fit within `maxWidth`.
    public func wrapLines(_ text: String, style: PDFTextStyle, maxWidth: CGFloat) -> [String] {
        guard !text.isEmpty, maxWidth > 10 else { return [] }
        let paragraphs = text.replacingOccurrences(of: "\r\n", with: "\n").split(separator: "\n", omittingEmptySubsequences: false)
        var result: [String] = []

        for rawParagraph in paragraphs {
            let paragraph = rawParagraph.trimmingCharacters(in: .whitespaces)
            if paragraph.isEmpty {
                result.append("")
                continue
            }
            let words = paragraph.split(whereSeparator: { $0.isWhitespace }).map(String.init)
            var current = ""

            for word in words {
                let candidate = current.isEmpty ? word : "\(current) \(word)"
                if measureTextWidth(candidate, style: style) <= maxWidth {
                    current = candidate
                } else {
                    if !current.isEmpty {
                        result.append(current)
                        current = ""
                    }
                    if measureTextWidth(word, style: style) <= maxWidth {
                        current = word
                    } else {
                        // Break long unspaced tokens (e.g. URLs)
                        var remaining = Substring(word)
                        while !remaining.isEmpty {
                            var take = 1
                            while take < remaining.count {
                                let slice = String(remaining.prefix(take + 1))
                                if measureTextWidth(slice, style: style) <= maxWidth {
                                    take += 1
                                } else {
                                    break
                                }
                            }
                            result.append(String(remaining.prefix(take)))
                            remaining = remaining.dropFirst(take)
                        }
                    }
                }
            }
            if !current.isEmpty {
                result.append(current)
            }
        }
        return result
    }

    // MARK: - Apple Status Pill & Brand Icon Primitives

    /// Draws a crisp capsule status pill aligned to `rightX` centered vertically at `centerY`. Returns its left X.
    @discardableResult
    public func drawPill(
        _ label: String,
        rightX: CGFloat,
        centerY: CGFloat,
        background: PDFColor,
        foreground: PDFColor,
        fontSize: CGFloat = 7.8
    ) -> CGFloat {
        let style = PDFTextStyle(size: fontSize, weight: .semibold, color: foreground, alignment: .center)
        let textW = measureTextWidth(label, style: style)
        let pillW = textW + 16
        let pillH: CGFloat = 16
        let left = rightX - pillW
        let top = centerY - (pillH / 2.0)

        fillRoundedRect(CGRect(x: left, y: top, width: pillW, height: pillH), radius: pillH / 2.0, color: background)
        drawText(label, x: left + (pillW / 2.0), baselineY: top + 10.8, style: style)
        return left
    }

    /// Draws the payable's custom brand logo (with smart contrast backing for white transparent logos)
    /// or falls back to a crisp Apple squircle badge with the payable's SF Symbol / monogram.
    public func drawPayableBadge(
        in rect: CGRect,
        accentColor: PDFColor,
        customPNGData: Data?,
        visualMetrics: CustomIconVisualMetrics?,
        symbolName: String,
        fallbackInitials: String
    ) {
        guard let ctx = context else { return }
        let cornerRadius = rect.width * 0.24

        if let data = customPNGData, let cgImage = Self.decodeCGImage(from: data) {
            let hasTransparentEdges = visualMetrics?.hasTransparentEdges ?? false
            let needsDarkPlate = visualMetrics?.needsDarkBackingInLightMode ?? false

            if hasTransparentEdges {
                if needsDarkPlate {
                    fillRoundedRect(rect, radius: cornerRadius, color: .darkPlate)
                    strokeRoundedRect(rect, radius: cornerRadius, color: PDFColor.inkPrimary.withAlpha(0.14), lineWidth: 0.6)
                }
                let inset = needsDarkPlate ? rect.width * 0.16 : rect.width * 0.04
                let availRect = rect.insetBy(dx: inset, dy: inset)
                let fitted = aspectFitRect(
                    imageWidth: CGFloat(cgImage.width),
                    imageHeight: CGFloat(cgImage.height),
                    in: availRect
                )
                ctx.saveGState()
                ctx.interpolationQuality = .high
                ctx.draw(cgImage, in: pdfRect(fromTopDown: fitted))
                ctx.restoreGState()
            } else {
                // Opaque square app icon clipped cleanly to continuous squircle
                let pdfBox = pdfRect(fromTopDown: rect)
                let clipPath = CGPath(roundedRect: pdfBox, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)
                ctx.saveGState()
                ctx.addPath(clipPath)
                ctx.clip()
                ctx.interpolationQuality = .high
                ctx.draw(cgImage, in: pdfBox)
                ctx.restoreGState()
                strokeRoundedRect(rect, radius: cornerRadius, color: PDFColor.inkPrimary.withAlpha(0.10), lineWidth: 0.6)
            }
            return
        }

        // Fallback: Apple-style tinted squircle with SF Symbol (or monogram)
        let bgFill = accentColor.relativeLuminance > 0.85 ? PDFColor.surfaceSoft : accentColor
        fillRoundedRect(rect, radius: cornerRadius, color: bgFill)
        if accentColor.relativeLuminance > 0.80 {
            strokeRoundedRect(rect, radius: cornerRadius, color: .hairline, lineWidth: 0.7)
        }

        let fgColor: PDFColor = bgFill.relativeLuminance > 0.45 ? .inkPrimary : .white
        if let symbolImage = Self.renderSFSymbolCGImage(
            named: symbolName,
            pointSize: rect.width * 0.46,
            color: fgColor
        ) {
            let availRect = rect.insetBy(dx: rect.width * 0.22, dy: rect.height * 0.22)
            let fitted = aspectFitRect(
                imageWidth: CGFloat(symbolImage.width),
                imageHeight: CGFloat(symbolImage.height),
                in: availRect
            )
            ctx.saveGState()
            ctx.interpolationQuality = .high
            ctx.draw(symbolImage, in: pdfRect(fromTopDown: fitted))
            ctx.restoreGState()
        } else {
            let monoStyle = PDFTextStyle(size: rect.width * 0.44, weight: .bold, color: fgColor, alignment: .center)
            drawText(fallbackInitials, x: rect.midX, baselineY: rect.midY + (rect.height * 0.15), style: monoStyle)
        }
    }

    // MARK: - Image Decoding & SF Symbol Rasterization

    private func aspectFitRect(imageWidth: CGFloat, imageHeight: CGFloat, in bounds: CGRect) -> CGRect {
        guard imageWidth > 0, imageHeight > 0 else { return bounds }
        let scale = min(bounds.width / imageWidth, bounds.height / imageHeight)
        let w = imageWidth * scale
        let h = imageHeight * scale
        return CGRect(
            x: bounds.minX + (bounds.width - w) / 2.0,
            y: bounds.minY + (bounds.height - h) / 2.0,
            width: w,
            height: h
        )
    }

    private static func decodeCGImage(from data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    private static func renderSFSymbolCGImage(
        named symbolName: String,
        pointSize: CGFloat,
        color: PDFColor
    ) -> CGImage? {
        #if canImport(UIKit)
        let config = UIImage.SymbolConfiguration(pointSize: pointSize, weight: .semibold)
        let uiColor = UIColor(red: color.r, green: color.g, blue: color.b, alpha: color.a)
        guard let base = UIImage(systemName: symbolName, withConfiguration: config)?
            .withTintColor(uiColor, renderingMode: .alwaysOriginal) else {
            return nil
        }
        let targetSize = base.size
        guard targetSize.width > 0, targetSize.height > 0 else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 3.0
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
        let rendered = renderer.image { _ in
            base.draw(in: CGRect(origin: .zero, size: targetSize))
        }
        return rendered.cgImage
        #elseif canImport(AppKit)
        let config = NSImage.SymbolConfiguration(pointSize: pointSize, weight: .semibold)
        let nsColor = NSColor(srgbRed: color.r, green: color.g, blue: color.b, alpha: color.a)
        let colorConfig = NSImage.SymbolConfiguration(hierarchicalColor: nsColor)
        guard let symbol = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)?
            .withSymbolConfiguration(config.applying(colorConfig)) else {
            return nil
        }
        let scale: CGFloat = 3.0
        let size = symbol.size
        guard size.width > 0, size.height > 0 else { return nil }
        let pixelW = max(1, Int((size.width * scale).rounded()))
        let pixelH = max(1, Int((size.height * scale).rounded()))
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: pixelW,
            pixelsHigh: pixelH,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            return nil
        }
        rep.size = size
        NSGraphicsContext.saveGraphicsState()
        if let gCtx = NSGraphicsContext(bitmapImageRep: rep) {
            NSGraphicsContext.current = gCtx
            symbol.draw(in: NSRect(origin: .zero, size: size))
        }
        NSGraphicsContext.restoreGraphicsState()
        return rep.cgImage
        #else
        return nil
        #endif
    }
}
