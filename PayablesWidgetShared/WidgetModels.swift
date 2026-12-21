//
//  WidgetModels.swift
//  PayablesWidgetShared
//
//  Shared data models, appearance configuration, and deep link routing
//  compiled into both Payables and PayablesWidgetExtension.
//

import Foundation
import SwiftUI

#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

// MARK: - Constants

public enum PayablesWidgetConstants {
    public static let appGroupID = "group.jhay.el.Payables"
    public static let widgetKind = "PayablesOverviewWidget"
    public static let urlScheme = "payables"

    public static let snapshotFileName = "widget_snapshot_v1.json"
    public static let configFileName = "widget_config_v1.json"
    public static let backgroundSourceFileName = "widget_bg_source.jpg"
    public static let backgroundRenderedFileName = "widget_bg_rendered.jpg"
}

// MARK: - Payables Filter (Matches Android WidgetPayablesFilter)

public enum WidgetPayablesFilter: String, Codable, CaseIterable, Identifiable, Sendable {
    case all = "all"
    case thisWeek = "this_week"
    case thisMonth = "this_month"

    public var id: String { rawValue }

    public var displayTitle: String {
        switch self {
        case .all: return "All"
        case .thisWeek: return "This Week"
        case .thisMonth: return "This Month"
        }
    }
}

// MARK: - Widget Preview / Display Size

public enum PayablesWidgetPreviewSize: String, CaseIterable, Identifiable, Sendable {
    case small = "small"
    case medium = "medium"
    case large = "large"
    case lockScreen = "lockScreen"

    public var id: String { rawValue }

    public var shortLabel: String {
        switch self {
        case .small: return "Small"
        case .medium: return "Medium"
        case .large: return "Large"
        case .lockScreen: return "Lock"
        }
    }

    public var displayLabel: String {
        switch self {
        case .small: return "Small (2×2)"
        case .medium: return "Medium (4×2)"
        case .large: return "Large (4×4)"
        case .lockScreen: return "Lock Screen (2×1)"
        }
    }
}

// MARK: - Snapshot Models

public struct WidgetPriceHistoryItem: Codable, Hashable, Sendable {
    public var effectiveDate: Date
    public var amount: Double
    public var currencyCode: String

    public init(effectiveDate: Date, amount: Double, currencyCode: String) {
        self.effectiveDate = effectiveDate
        self.amount = amount
        self.currencyCode = currencyCode
    }
}

public struct WidgetPayableItem: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var title: String
    public var amount: Double
    public var currencyCode: String
    public var nextDueDate: Date
    public var endDate: Date?
    public var categoryHexColor: String
    public var payableHexColor: String
    public var priceHistory: [WidgetPriceHistoryItem]

    public init(
        id: UUID,
        title: String,
        amount: Double,
        currencyCode: String,
        nextDueDate: Date,
        endDate: Date? = nil,
        categoryHexColor: String,
        payableHexColor: String,
        priceHistory: [WidgetPriceHistoryItem] = []
    ) {
        self.id = id
        self.title = title
        self.amount = amount
        self.currencyCode = currencyCode
        self.nextDueDate = nextDueDate
        self.endDate = endDate
        self.categoryHexColor = categoryHexColor
        self.payableHexColor = payableHexColor
        self.priceHistory = priceHistory
    }

    /// Category color takes priority over individual payable color, matching Android `WidgetUtils.kt`.
    public var dotHexColor: String {
        let trimmed = categoryHexColor.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? payableHexColor : trimmed
    }
}

public struct WidgetSnapshot: Codable, Equatable, Sendable {
    public var generatedAt: Date
    public var defaultCurrency: String
    public var liveRatesPerUSD: [String: Double]
    public var items: [WidgetPayableItem]

    public init(
        generatedAt: Date = Date(),
        defaultCurrency: String = "USD",
        liveRatesPerUSD: [String: Double] = [:],
        items: [WidgetPayableItem] = []
    ) {
        self.generatedAt = generatedAt
        self.defaultCurrency = defaultCurrency
        self.liveRatesPerUSD = liveRatesPerUSD
        self.items = items
    }

    public static func sample(referenceDate: Date = Date(), currency: String = "USD") -> WidgetSnapshot {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: referenceDate)
        func dayOffset(_ days: Int) -> Date {
            calendar.date(byAdding: .day, value: days, to: today) ?? today
        }

        return WidgetSnapshot(
            generatedAt: referenceDate,
            defaultCurrency: currency,
            liveRatesPerUSD: [:],
            items: [
                WidgetPayableItem(
                    id: UUID(uuidString: "11111111-1111-1111-1111-111111111111") ?? UUID(),
                    title: "Netflix",
                    amount: 15.99,
                    currencyCode: currency,
                    nextDueDate: dayOffset(1),
                    categoryHexColor: "#FF3B30",
                    payableHexColor: "#E50914"
                ),
                WidgetPayableItem(
                    id: UUID(uuidString: "22222222-2222-2222-2222-222222222222") ?? UUID(),
                    title: "Spotify",
                    amount: 10.99,
                    currencyCode: currency,
                    nextDueDate: dayOffset(3),
                    categoryHexColor: "#34C759",
                    payableHexColor: "#1DB954"
                ),
                WidgetPayableItem(
                    id: UUID(uuidString: "33333333-3333-3333-3333-333333333333") ?? UUID(),
                    title: "iCloud+",
                    amount: 2.99,
                    currencyCode: currency,
                    nextDueDate: dayOffset(6),
                    categoryHexColor: "#007AFF",
                    payableHexColor: "#007AFF"
                ),
                WidgetPayableItem(
                    id: UUID(uuidString: "44444444-4444-4444-4444-444444444444") ?? UUID(),
                    title: "Adobe Creative Cloud",
                    amount: 54.99,
                    currencyCode: currency,
                    nextDueDate: dayOffset(12),
                    categoryHexColor: "#AF52DE",
                    payableHexColor: "#FF0000"
                ),
                WidgetPayableItem(
                    id: UUID(uuidString: "55555555-5555-5555-5555-555555555555") ?? UUID(),
                    title: "Gym Membership",
                    amount: 39.00,
                    currencyCode: currency,
                    nextDueDate: dayOffset(19),
                    categoryHexColor: "#FF9500",
                    payableHexColor: "#FF9500"
                )
            ]
        )
    }
}

// MARK: - Apple-Native Appearance & Content Config

public enum WidgetBackgroundStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    case adaptive = "adaptive"
    case tinted = "tinted"
    case photo = "photo"

    public var id: String { rawValue }

    public var displayTitle: String {
        switch self {
        case .adaptive: return "Adaptive"
        case .tinted: return "Tinted"
        case .photo: return "Photo"
        }
    }
}

public enum WidgetTintTone: String, Codable, CaseIterable, Identifiable, Sendable {
    case soft = "soft"
    case vibrant = "vibrant"

    public var id: String { rawValue }

    public var displayTitle: String {
        switch self {
        case .soft: return "Soft"
        case .vibrant: return "Vibrant"
        }
    }
}

public struct WidgetAppearanceConfig: Codable, Equatable, Sendable {
    public static let defaultTintColorHex: String = "#3B3F8C"
    public static let defaultPhotoBlur: Double = 0.0
    public static let defaultPhotoDimming: Double = 0.30

    public var backgroundStyle: WidgetBackgroundStyle
    public var tintColorHex: String
    public var tintTone: WidgetTintTone
    public var textColorHex: String?
    public var photoBlur: Double
    public var photoDimming: Double
    public var hasBackgroundImage: Bool
    public var backgroundImageRevision: Int
    public var payablesFilter: WidgetPayablesFilter
    public var showTomorrow: Bool
    public var showUpcoming: Bool
    public var showCount: Bool

    public init(
        backgroundStyle: WidgetBackgroundStyle = .adaptive,
        tintColorHex: String = WidgetAppearanceConfig.defaultTintColorHex,
        tintTone: WidgetTintTone = .vibrant,
        textColorHex: String? = nil,
        photoBlur: Double = WidgetAppearanceConfig.defaultPhotoBlur,
        photoDimming: Double = WidgetAppearanceConfig.defaultPhotoDimming,
        hasBackgroundImage: Bool = false,
        backgroundImageRevision: Int = 0,
        payablesFilter: WidgetPayablesFilter = .all,
        showTomorrow: Bool = true,
        showUpcoming: Bool = true,
        showCount: Bool = true
    ) {
        self.backgroundStyle = backgroundStyle
        self.tintColorHex = tintColorHex
        self.tintTone = tintTone
        self.textColorHex = textColorHex
        self.photoBlur = min(max(photoBlur, 0.0), 25.0)
        self.photoDimming = min(max(photoDimming, 0.0), 0.80)
        self.hasBackgroundImage = hasBackgroundImage
        self.backgroundImageRevision = backgroundImageRevision
        self.payablesFilter = payablesFilter
        self.showTomorrow = showTomorrow
        self.showUpcoming = showUpcoming
        self.showCount = showCount
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.backgroundStyle = (try? container.decodeIfPresent(WidgetBackgroundStyle.self, forKey: .backgroundStyle)) ?? .adaptive
        self.tintColorHex = (try? container.decodeIfPresent(String.self, forKey: .tintColorHex)) ?? Self.defaultTintColorHex
        self.tintTone = (try? container.decodeIfPresent(WidgetTintTone.self, forKey: .tintTone)) ?? .vibrant
        self.textColorHex = try? container.decodeIfPresent(String.self, forKey: .textColorHex)
        let rawBlur = (try? container.decodeIfPresent(Double.self, forKey: .photoBlur)) ?? Self.defaultPhotoBlur
        self.photoBlur = min(max(rawBlur, 0.0), 25.0)
        let rawDimming = (try? container.decodeIfPresent(Double.self, forKey: .photoDimming)) ?? Self.defaultPhotoDimming
        self.photoDimming = min(max(rawDimming, 0.0), 0.80)
        self.hasBackgroundImage = (try? container.decodeIfPresent(Bool.self, forKey: .hasBackgroundImage)) ?? false
        self.backgroundImageRevision = (try? container.decodeIfPresent(Int.self, forKey: .backgroundImageRevision)) ?? 0
        self.payablesFilter = (try? container.decodeIfPresent(WidgetPayablesFilter.self, forKey: .payablesFilter)) ?? .all
        self.showTomorrow = (try? container.decodeIfPresent(Bool.self, forKey: .showTomorrow)) ?? true
        self.showUpcoming = (try? container.decodeIfPresent(Bool.self, forKey: .showUpcoming)) ?? true
        self.showCount = (try? container.decodeIfPresent(Bool.self, forKey: .showCount)) ?? true
    }

    public static let `default` = WidgetAppearanceConfig()

    public var isCustomized: Bool {
        backgroundStyle != .adaptive ||
        textColorHex != nil ||
        hasBackgroundImage ||
        payablesFilter != .all ||
        !showTomorrow ||
        !showUpcoming ||
        !showCount
    }
}

// MARK: - Deep Link Routing

public enum WidgetDeepLink: Equatable, Sendable {
    case allPayables
    case thisWeek
    case thisMonth
    case addPayable
    case payable(id: UUID)
    case scanSharedEmail

    public var url: URL {
        switch self {
        case .allPayables:
            return URL(string: "\(PayablesWidgetConstants.urlScheme)://all")!
        case .thisWeek:
            return URL(string: "\(PayablesWidgetConstants.urlScheme)://upcoming/week")!
        case .thisMonth:
            return URL(string: "\(PayablesWidgetConstants.urlScheme)://upcoming/month")!
        case .addPayable:
            return URL(string: "\(PayablesWidgetConstants.urlScheme)://add")!
        case .payable(let id):
            return URL(string: "\(PayablesWidgetConstants.urlScheme)://payable/\(id.uuidString)")!
        case .scanSharedEmail:
            return URL(string: "\(PayablesWidgetConstants.urlScheme)://scan-shared")!
        }
    }

    public static func parse(_ url: URL) -> WidgetDeepLink? {
        guard url.scheme?.lowercased() == PayablesWidgetConstants.urlScheme else { return nil }
        let host = url.host()?.lowercased() ?? ""
        let segments = url.pathComponents.filter { $0 != "/" && !$0.isEmpty }
        switch host {
        case "all":
            return .allPayables
        case "upcoming":
            switch segments.first?.lowercased() {
            case "week":
                return .thisWeek
            case "month":
                return .thisMonth
            default:
                return .allPayables
            }
        case "add":
            return .addPayable
        case "payable":
            if let first = segments.first, let uuid = UUID(uuidString: first) {
                return .payable(id: uuid)
            }
            return .allPayables
        case "scan-shared":
            return .scanSharedEmail
        default:
            return nil
        }
    }
}

// MARK: - Self-Contained Color Hex Helper for Shared Views

public enum WidgetColorHelper {
    public static func color(fromHex hex: String) -> Color {
        let cleanHex = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleanHex).scanHexInt64(&int)
        let a, r, g, b: UInt64
        switch cleanHex.count {
        case 3:
            (a, r, g, b) = (255, (int >> 8) * 17, (int >> 4 & 0xF) * 17, (int & 0xF) * 17)
        case 6:
            (a, r, g, b) = (255, int >> 16, int >> 8 & 0xFF, int & 0xFF)
        case 8:
            (a, r, g, b) = (int >> 24, int >> 16 & 0xFF, int >> 8 & 0xFF, int & 0xFF)
        default:
            (a, r, g, b) = (255, 0, 122, 255)
        }

        return Color(
            .sRGB,
            red: Double(r) / 255,
            green: Double(g) / 255,
            blue: Double(b) / 255,
            opacity: Double(a) / 255
        )
    }

    public static func hexString(from color: Color) -> String {
        #if canImport(UIKit)
        let native = UIColor(color)
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0
        guard native.getRed(&red, green: &green, blue: &blue, alpha: &alpha) else {
            return "#007AFF"
        }
        #elseif canImport(AppKit)
        let native = NSColor(color)
        guard let rgb = native.usingColorSpace(.sRGB) else {
            return "#007AFF"
        }
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0
        rgb.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        #else
        let red: CGFloat = 0
        let green: CGFloat = 0.48
        let blue: CGFloat = 1
        #endif

        return String(
            format: "#%02lX%02lX%02lX",
            lroundf(Float(min(max(red, 0), 1) * 255)),
            lroundf(Float(min(max(green, 0), 1) * 255)),
            lroundf(Float(min(max(blue, 0), 1) * 255))
        )
    }

    /// Computes relative luminance (0 = black, 1 = white) for automatic foreground legibility.
    public static func relativeLuminance(ofHex hex: String) -> Double {
        let cleanHex = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleanHex).scanHexInt64(&int)
        let r, g, b: Double
        switch cleanHex.count {
        case 6:
            r = Double((int >> 16) & 0xFF) / 255.0
            g = Double((int >> 8) & 0xFF) / 255.0
            b = Double(int & 0xFF) / 255.0
        case 8:
            r = Double((int >> 16) & 0xFF) / 255.0
            g = Double((int >> 8) & 0xFF) / 255.0
            b = Double(int & 0xFF) / 255.0
        default:
            return 0.5
        }
        func linearize(_ c: Double) -> Double {
            c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linearize(r) + 0.7152 * linearize(g) + 0.0722 * linearize(b)
    }
}
