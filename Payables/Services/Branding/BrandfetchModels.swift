//
//  BrandfetchModels.swift
//  Payables
//

import Foundation

#if canImport(UIKit)
import UIKit
public typealias PlatformImage = UIImage
#elseif canImport(AppKit)
import AppKit
public typealias PlatformImage = NSImage
#endif

// MARK: - Brandfetch Models

public nonisolated struct BrandLogoFormat: Hashable, Sendable, Identifiable {
    public var id: String { src }
    public let src: String
    public let format: String // png, webp, jpeg, svg

    public init(src: String, format: String) {
        self.src = src
        self.format = format
    }

    /// True for formats that Apple's native image decoders (UIImage/NSImage/AsyncImage) render directly.
    public var isNativelyRenderable: Bool {
        let lower = format.lowercased()
        if ["png", "webp", "jpeg", "jpg"].contains(lower) {
            return true
        }
        let lowerSrc = src.lowercased()
        return lowerSrc.hasSuffix(".png") || lowerSrc.hasSuffix(".webp") || lowerSrc.hasSuffix(".jpg") || lowerSrc.hasSuffix(".jpeg")
    }
}

public nonisolated struct BrandLogo: Hashable, Sendable, Identifiable {
    public var id: String { "\(type)_\(theme)_\(formats.first?.src ?? "")" }
    public let type: String   // icon, logo, symbol
    public let theme: String  // light, dark
    public let formats: [BrandLogoFormat]

    public init(type: String, theme: String, formats: [BrandLogoFormat]) {
        self.type = type
        self.theme = theme
        self.formats = formats
    }
}

public nonisolated struct BrandColor: Hashable, Sendable, Identifiable {
    public var id: String { "\(hex)_\(type)" }
    public let hex: String    // #RRGGBB
    public let type: String   // accent, dark, light, vibrant, etc.

    public init(hex: String, type: String) {
        self.hex = hex
        self.type = type
    }
}

public nonisolated struct BrandSearchResult: Hashable, Sendable, Identifiable {
    public var id: String { domain.isEmpty ? name : domain }
    public let name: String
    public let domain: String
    public let logos: [BrandLogo]
    public let colors: [BrandColor]

    public init(name: String, domain: String, logos: [BrandLogo], colors: [BrandColor] = []) {
        self.name = name
        self.domain = domain
        self.logos = logos
        self.colors = colors
    }
}

public nonisolated enum BrandSearchOutcome: Equatable, Sendable {
    case success([BrandSearchResult])
    case notFound(domain: String)
    case missingApiKey
    case invalidApiKey
    case rateLimitExceeded
    case httpError(Int)
    case networkError(String)
}

public nonisolated struct BrandfetchQuotaSnapshot: Equatable, Sendable {
    public let used: Int64?
    public let limit: Int64?
    public let remaining: Int64?
    public let planName: String?
    public let fetchedAt: Date
}

public nonisolated enum BrandfetchQuotaResult: Equatable, Sendable {
    case success(BrandfetchQuotaSnapshot)
    case missingApiKey
    case invalidApiKey
    case httpError(Int)
    case networkError(String)
}

