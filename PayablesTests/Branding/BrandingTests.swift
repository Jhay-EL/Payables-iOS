//
//  BrandingTests.swift
//  PayablesTests
//

import Foundation
import SwiftData
import SwiftUI
import Testing
@testable import Payables

struct BrandingTests {

    @Test func brandfetchDomainNormalizationAndSanitization() {
        #expect(BrandfetchService.normalizeDomain("Apple") == "apple.com")
        #expect(BrandfetchService.normalizeDomain("https://www.netflix.com/browse?track=1") == "netflix.com")
        #expect(BrandfetchService.normalizeDomain("http://spotify.com/") == "spotify.com")
        #expect(BrandfetchService.normalizeDomain("   ") == "")
        #expect(BrandfetchService.sanitizeApiKey(" bf-key-123 \n\t ") == "bf-key-123")
    }

    @Test func brandfetchJsonParsingPrefersRasterFormatsAndExtractsColors() {
        let json = """
        {
          "name": "Netflix",
          "domain": "netflix.com",
          "logos": [
            {
              "type": "icon",
              "theme": "dark",
              "formats": [
                { "src": "https://cdn.brandfetch.io/netflix/icon.svg", "format": "svg" },
                { "src": "https://cdn.brandfetch.io/netflix/icon.png", "format": "png" }
              ]
            }
          ],
          "colors": [
            { "hex": "#E50914", "type": "accent" },
            { "hex": "#221F1F", "type": "dark" }
          ]
        }
        """

        let parsed = BrandfetchService.parseBrandData(Data(json.utf8))
        #expect(parsed != nil)
        #expect(parsed?.name == "Netflix")
        #expect(parsed?.domain == "netflix.com")
        #expect(parsed?.logos.count == 1)
        #expect(parsed?.logos.first?.formats.count == 1)
        #expect(parsed?.logos.first?.formats.first?.format == "png")
        #expect(parsed?.colors.map(\.hex) == ["#E50914", "#221F1F"])
    }

    @Test func brandfetchColorSortingPrioritizesAccentOverNeutrals() {
        let json = """
        {
          "name": "Netflix",
          "domain": "netflix.com",
          "logos": [
            {
              "type": "symbol",
              "theme": "dark",
              "formats": [
                { "src": "https://cdn.brandfetch.io/netflix/symbol.png", "format": "png" }
              ]
            }
          ],
          "colors": [
            { "hex": "#000000", "type": "dark" },
            { "hex": "#FFFFFF", "type": "light" },
            { "hex": "#E50914", "type": "accent" }
          ]
        }
        """

        let parsed = BrandfetchService.parseBrandData(Data(json.utf8))
        #expect(parsed?.colors.first?.hex == "#E50914")
    }

    @Test func customIconVisualMetricsDetectsTransparentVsOpaqueAndMonochrome() {
        func makeTestImage(size: Int = 64, draw: (CGContext) -> Void) -> PlatformImage {
            let colorSpace = CGColorSpaceCreateDeviceRGB()
            let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
            let ctx = CGContext(
                data: nil,
                width: size,
                height: size,
                bitsPerComponent: 8,
                bytesPerRow: size * 4,
                space: colorSpace,
                bitmapInfo: bitmapInfo
            )!
            ctx.clear(CGRect(x: 0, y: 0, width: size, height: size))
            draw(ctx)
            let cgImage = ctx.makeImage()!
            #if canImport(UIKit)
            return UIImage(cgImage: cgImage)
            #elseif canImport(AppKit)
            return NSImage(cgImage: cgImage, size: NSSize(width: size, height: size))
            #endif
        }

        // 1. Opaque full-bleed square (like Glovo)
        let opaqueIcon = makeTestImage { ctx in
            ctx.setFillColor(red: 1.0, green: 0.78, blue: 0.17, alpha: 1.0)
            ctx.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
        }
        let opaqueMetrics = CustomIconsStore.analyzeImage(opaqueIcon)
        #expect(opaqueMetrics.hasTransparentEdges == false)
        #expect(opaqueMetrics.needsLightBackingInDarkMode == false)

        // 2. Transparent colorful brand logo (like Netflix red N)
        let transparentRedLogo = makeTestImage { ctx in
            ctx.setFillColor(red: 0.90, green: 0.04, blue: 0.08, alpha: 1.0)
            ctx.fill(CGRect(x: 16, y: 8, width: 32, height: 48))
        }
        let redMetrics = CustomIconsStore.analyzeImage(transparentRedLogo)
        #expect(redMetrics.hasTransparentEdges == true)
        #expect(redMetrics.needsLightBackingInDarkMode == false)
        #expect(redMetrics.needsDarkBackingInLightMode == false)

        // 3. Transparent pure-black monochrome mark (needs light plate in Dark Mode)
        let transparentBlackLogo = makeTestImage { ctx in
            ctx.setFillColor(red: 0.02, green: 0.02, blue: 0.02, alpha: 1.0)
            ctx.fill(CGRect(x: 16, y: 16, width: 32, height: 32))
        }
        let blackMetrics = CustomIconsStore.analyzeImage(transparentBlackLogo)
        #expect(blackMetrics.hasTransparentEdges == true)
        #expect(blackMetrics.needsLightBackingInDarkMode == true)
    }

}
