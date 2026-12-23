//
//  BrandingTests.swift
//  PayablesTests
//

import Foundation
import SwiftData
import SwiftUI
import Testing
@testable import Payables

@Suite(.serialized)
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

    @Test func theSVGBundledCatalogLoadsAllBrandsAndReadsOfflineSVGs() {
        let catalog = TheSVGCatalogService.shared
        let stats = catalog.stats()
        #expect(stats.bundledBrandCount >= 8150)
        #expect(stats.totalVariantCount >= 14000)

        let netflix = catalog.brand(slug: "netflix")
        #expect(netflix != nil)
        #expect(netflix?.normalizedHexColor != nil)

        let netflixSVG = catalog.loadSVGString(slug: "netflix", variant: netflix?.primaryVariant ?? "default")
        #expect(netflixSVG?.contains("<svg") == true)

        let spotify = catalog.brand(slug: "spotify")
        #expect(spotify != nil)
        let spotifySVG = catalog.loadSVGString(slug: "spotify", variant: spotify?.primaryVariant ?? "default")
        #expect(spotifySVG?.contains("<svg") == true)
    }

    @Test func theSVGOfflineSearchAndEmailScannerMatching() {
        let catalog = TheSVGCatalogService.shared

        let searchResults = catalog.search(query: "spotify", limit: 10)
        #expect(searchResults.first?.slug == "spotify")

        let emailMatchByTitle = catalog.findBestMatch(title: "Spotify Premium Family", website: "")
        #expect(emailMatchByTitle?.slug == "spotify")

        let emailMatchByDomain = catalog.findBestMatch(title: "Streaming Sub", website: "https://www.netflix.com/account")
        #expect(emailMatchByDomain?.slug == "netflix")

        // Personal generic bills should not falsely match a brand logo
        let genericBill = catalog.findBestMatch(title: "Apartment Rent", website: "")
        #expect(genericBill == nil)
    }

    @Test func theSVGUpdateDiffIdentifiesNewBrandsAndNewVariants() {
        let remote = [
            TheSVGBrand(slug: "netflix", title: "Netflix", hex: "E50914", variants: ["default", "mono", "wordmark"]),
            TheSVGBrand(slug: "brand-new-app", title: "Brand New App", hex: "123456", variants: ["default", "dark"])
        ]

        let diff = TheSVGCatalogService.computeUpdateDiff(
            remoteBrands: remote,
            localBrandSlugs: ["netflix"],
            hasLocalVariant: { slug, variant in
                slug == "netflix" && (variant == "default" || variant == "mono")
            }
        )

        #expect(diff.hasUpdates == true)
        #expect(diff.newBrandCount == 1)
        #expect(diff.newVariantCount == 3) // netflix/wordmark + brand-new-app/{default,dark}
        #expect(diff.pendingUpdates.count == 2)
    }

    @Test @MainActor func svgRasterizerCacheKeyMatchesAndReleasesIdleRenderers() async {
        let rasterizer = SVGRasterizer.shared
        rasterizer.clearCache()
        let svg = #"<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24"><rect width="24" height="24" fill="currentColor"/></svg>"#

        let img = await rasterizer.renderImage(
            svgString: svg,
            cacheKey: "unit_test_square",
            pixelSize: 64,
            currentColorHex: "#FF0000"
        )
        #expect(img != nil)
        #expect(rasterizer.cachedImage(cacheKey: "unit_test_square", pixelSize: 64, currentColorHex: "#FF0000") != nil)
        #expect(rasterizer.cachedImage(cacheKey: "unit_test_square", pixelSize: 64, currentColorHex: "#00FF00") == nil)

        rasterizer.releaseIdleRenderers()
        #expect(rasterizer.allocatedRendererCount == 0)
    }

    @Test func autoBrandLogoResolverMatchesKnownBrandViaOfflineProvider() async {
        let result = await AutoBrandLogoResolver.resolve(
            query: "Spotify Premium",
            preferredProvider: .theSVG,
            useAppleIntelligence: false
        )

        #expect(result != nil)
        #expect(result?.provider == .theSVG)
        #expect(result?.matchedBrandName.lowercased().contains("spotify") == true)
        #expect(result?.fileName.isEmpty == false)

        if let fileName = result?.fileName {
            CustomIconsStore.shared.deleteIcons(fileNames: [fileName])
        }
    }

    @Test func autoBrandLogoResolverSkipsGenericPersonalBillsAndShortInput() async {
        let shortResult = await AutoBrandLogoResolver.resolve(
            query: "a",
            preferredProvider: .theSVG,
            useAppleIntelligence: false
        )
        #expect(shortResult == nil)

        let genericResult = await AutoBrandLogoResolver.resolve(
            query: "Monthly Rent",
            preferredProvider: .theSVG,
            useAppleIntelligence: false
        )
        #expect(genericResult == nil)

        let unknownResult = await AutoBrandLogoResolver.resolve(
            query: "ZZZNonexistentLocalVendor999",
            preferredProvider: .theSVG,
            useAppleIntelligence: false
        )
        #expect(unknownResult == nil)
    }

}
