//
//  BrandGeneratorService.swift
//  Payables
//
//  On-device Apple Intelligence brand color, prompt, and icon emblem generator,
//  paired with Brandfetch as an optional secondary provider in Brand Generator settings.
//

import SwiftUI
#if canImport(FoundationModels)
import FoundationModels
#endif
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

// MARK: - Provider Preference

public enum BrandGeneratorProvider: String, CaseIterable, Identifiable, Sendable {
    case appleIntelligence = "appleIntelligence"
    case brandfetch = "brandfetch"

    public static let storageKey = "brandGeneratorProvider"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .appleIntelligence: return "Apple Intelligence"
        case .brandfetch: return "Brandfetch"
        }
    }

    public var subtitle: String {
        switch self {
        case .appleIntelligence: return "On-device icons & brand colors"
        case .brandfetch: return "Official brand logos & colors via API"
        }
    }

    public var iconName: String {
        switch self {
        case .appleIntelligence: return "apple.intelligence"
        case .brandfetch: return "photo.badge.magnifyingglass"
        }
    }

    public static var current: BrandGeneratorProvider {
        let raw = UserDefaults.standard.string(forKey: storageKey) ?? ""
        return BrandGeneratorProvider(rawValue: raw) ?? .appleIntelligence
    }
}

// MARK: - Generation Proposal & Preview Variant

public struct BrandGenerationProposal: Equatable, Sendable {
    public let brandName: String
    public let primaryHex: String
    public let secondaryHex: String
    public let accentHex: String
    public let symbolName: String
    public let conceptPrompt: String
    public let usedOnDeviceAI: Bool

    public var brandColorHexes: [String] {
        var seen = Set<String>()
        var result: [String] = []
        for hex in [primaryHex, secondaryHex, accentHex] {
            let normalized = Self.normalizeHex(hex)
            if let normalized, !seen.contains(normalized) {
                seen.insert(normalized)
                result.append(normalized)
            }
        }
        return result.isEmpty ? ["#007AFF"] : result
    }

    public static func normalizeHex(_ raw: String) -> String? {
        let clean = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "#", with: "")
            .uppercased()
        guard clean.count == 6,
              clean.allSatisfy({ $0.isHexDigit }) else {
            return nil
        }
        return "#\(clean)"
    }
}

public struct GeneratedBrandIconPreview: Identifiable {
    public enum Style: String, CaseIterable {
        case monogram = "Monogram"
        case symbol = "Symbol"
        case darkGlow = "Dark Badge"
    }

    public let id: String
    public let style: Style
    public let imageData: Data
    public let brandColorHexes: [String]
}

#if canImport(FoundationModels)
@available(iOS 26.0, macOS 26.0, visionOS 26.0, *)
@Generable
private struct GeneratedBrandDesignOutput {
    @Guide(description: "Primary brand hex color in #RRGGBB format, e.g. #1DB954.")
    var primaryHex: String

    @Guide(description: "Secondary contrasting hex color in #RRGGBB format, e.g. #191414.")
    var secondaryHex: String

    @Guide(description: "Accent highlight hex color in #RRGGBB format, e.g. #FFFFFF.")
    var accentHex: String

    @Guide(description: "One valid Apple SF Symbol name that best fits the service or bill, such as play.tv.fill, music.note, cloud.fill, bolt.fill, house.fill, wifi, cart.fill, dumbbell.fill, car.fill, shield.fill, gamecontroller.fill, or creditcard.fill.")
    var symbolName: String

    @Guide(description: "Short visual description (max 14 words) for generating a clean minimalist app icon representing this service or bill without text.")
    var conceptPrompt: String
}
#endif

// MARK: - Brand Generator Service

public enum BrandGeneratorService {
    public static var isLanguageModelAvailable: Bool {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, macOS 26.0, visionOS 26.0, *) {
            if case .available = SystemLanguageModel.default.availability {
                return true
            }
        }
        #endif
        return false
    }

    private static let allowedSymbols: Set<String> = [
        "creditcard.fill", "play.tv.fill", "film.fill", "music.note", "tv.fill",
        "gamecontroller.fill", "cloud.fill", "wifi", "bolt.fill", "house.fill",
        "car.fill", "cart.fill", "fork.knife", "heart.fill", "graduationcap.fill",
        "sparkles", "app.badge.fill", "newspaper.fill", "bag.fill", "lock.shield.fill",
        "shippingbox.fill", "dumbbell.fill", "phone.fill", "drop.fill", "flame.fill",
        "book.fill", "headphones", "globe", "briefcase.fill", "shield.fill"
    ]

    public static func generateProposal(for rawQuery: String) async -> BrandGenerationProposal {
        let query = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let fallback = deterministicProposal(for: query)

        #if canImport(FoundationModels)
        if #available(iOS 26.0, macOS 26.0, visionOS 26.0, *),
           case .available = SystemLanguageModel.default.availability,
           !query.isEmpty {
            do {
                let session = LanguageModelSession(
                    instructions: """
                    You are a visual brand designer for a subscription and bill tracker app.
                    Given a subscription service or bill name, return accurate, recognizable brand hex colors (#RRGGBB),
                    one valid Apple SF Symbol name from standard iOS symbols, and a concise visual concept prompt
                    for generating a minimalist square app icon with no letters or words.
                    """
                )
                let response = try await session.respond(
                    to: "Design an icon color palette, SF Symbol, and minimalist icon concept for: \(query)",
                    generating: GeneratedBrandDesignOutput.self
                )
                let output = response.content

                let primary = BrandGenerationProposal.normalizeHex(output.primaryHex) ?? fallback.primaryHex
                let secondary = BrandGenerationProposal.normalizeHex(output.secondaryHex) ?? fallback.secondaryHex
                let accent = BrandGenerationProposal.normalizeHex(output.accentHex) ?? fallback.accentHex
                let candidateSymbol = output.symbolName.trimmingCharacters(in: .whitespacesAndNewlines)
                let symbol = allowedSymbols.contains(candidateSymbol) ? candidateSymbol : fallback.symbolName
                let prompt = output.conceptPrompt.trimmingCharacters(in: .whitespacesAndNewlines)

                return BrandGenerationProposal(
                    brandName: query,
                    primaryHex: primary,
                    secondaryHex: secondary,
                    accentHex: accent,
                    symbolName: symbol,
                    conceptPrompt: prompt.isEmpty ? fallback.conceptPrompt : prompt,
                    usedOnDeviceAI: true
                )
            } catch {
                return fallback
            }
        }
        #endif

        return fallback
    }

    @MainActor
    public static func renderPreviewVariants(for proposal: BrandGenerationProposal) -> [GeneratedBrandIconPreview] {
        var results: [GeneratedBrandIconPreview] = []
        let colors = proposal.brandColorHexes
        let monogram = monogramText(from: proposal.brandName)

        for style in GeneratedBrandIconPreview.Style.allCases {
            let iconView = GeneratedBrandEmblemView(
                monogram: monogram,
                symbolName: proposal.symbolName,
                primaryHex: proposal.primaryHex,
                secondaryHex: proposal.secondaryHex,
                style: style
            )
            let renderer = ImageRenderer(content: iconView)
            renderer.scale = 1.0

            #if canImport(UIKit)
            if let uiImage = renderer.uiImage, let data = uiImage.pngData() {
                results.append(
                    GeneratedBrandIconPreview(
                        id: "\(proposal.brandName)_\(style.rawValue)",
                        style: style,
                        imageData: data,
                        brandColorHexes: colors
                    )
                )
            }
            #elseif canImport(AppKit)
            if let nsImage = renderer.nsImage,
               let tiff = nsImage.tiffRepresentation,
               let rep = NSBitmapImageRep(data: tiff),
               let data = rep.representation(using: .png, properties: [:]) {
                results.append(
                    GeneratedBrandIconPreview(
                        id: "\(proposal.brandName)_\(style.rawValue)",
                        style: style,
                        imageData: data,
                        brandColorHexes: colors
                    )
                )
            }
            #endif
        }

        return results
    }

    private static func monogramText(from name: String) -> String {
        let words = name
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .split(whereSeparator: { $0.isWhitespace || $0 == "-" || $0 == "_" })
        if words.count >= 2,
           let first = words[0].first,
           let second = words[1].first {
            return "\(first)\(second)".uppercased()
        }
        if let first = name.trimmingCharacters(in: .whitespacesAndNewlines).first {
            return String(first).uppercased()
        }
        return "P"
    }

    // MARK: - Curated & Deterministic Fallback

    private struct CuratedPreset {
        let keywords: [String]
        let primary: String
        let secondary: String
        let accent: String
        let symbol: String
        let prompt: String
    }

    private static let curatedPresets: [CuratedPreset] = [
        CuratedPreset(keywords: ["netflix"], primary: "#E50914", secondary: "#141414", accent: "#FFFFFF", symbol: "film.fill", prompt: "Minimalist bold crimson cinema ribbon app icon on dark obsidian background"),
        CuratedPreset(keywords: ["spotify"], primary: "#1DB954", secondary: "#121212", accent: "#FFFFFF", symbol: "music.note", prompt: "Minimalist glowing emerald sound wave app icon on deep charcoal background"),
        CuratedPreset(keywords: ["apple", "icloud", "itunes"], primary: "#007AFF", secondary: "#1C1C1E", accent: "#5AC8FA", symbol: "cloud.fill", prompt: "Sleek luminous sky-blue frosted cloud emblem app icon, minimalist Apple style"),
        CuratedPreset(keywords: ["youtube"], primary: "#FF0000", secondary: "#212121", accent: "#FFFFFF", symbol: "play.tv.fill", prompt: "Minimalist vivid red rounded play button icon on clean modern canvas"),
        CuratedPreset(keywords: ["disney"], primary: "#113CCF", secondary: "#040714", accent: "#63B3ED", symbol: "sparkles", prompt: "Minimalist sapphire blue starry arc app icon with subtle luminous shimmer"),
        CuratedPreset(keywords: ["amazon", "prime", "audible"], primary: "#FF9900", secondary: "#232F3E", accent: "#FFFFFF", symbol: "shippingbox.fill", prompt: "Minimalist warm amber delivery parcel emblem on deep slate blue background"),
        CuratedPreset(keywords: ["microsoft", "365", "office", "xbox"], primary: "#0078D4", secondary: "#107C10", accent: "#FFB900", symbol: "briefcase.fill", prompt: "Clean geometric four-tile productivity emblem in blue green amber red"),
        CuratedPreset(keywords: ["google", "gmail", "drive"], primary: "#4285F4", secondary: "#34A853", accent: "#FBBC05", symbol: "cloud.fill", prompt: "Minimalist multicolored geometric sphere app icon in blue red yellow green"),
        CuratedPreset(keywords: ["openai", "chatgpt", "claude", "gemini", "ai"], primary: "#10A37F", secondary: "#1F2937", accent: "#A7F3D0", symbol: "sparkles", prompt: "Minimalist geometric glowing teal neural flower emblem on dark background"),
        CuratedPreset(keywords: ["proton"], primary: "#6D4AFF", secondary: "#1B1340", accent: "#C4B5FD", symbol: "lock.shield.fill", prompt: "Minimalist violet geometric security shield emblem with soft gradient"),
        CuratedPreset(keywords: ["playstation", "psn", "steam", "nintendo", "game"], primary: "#003791", secondary: "#1A1A2E", accent: "#00D4FF", symbol: "gamecontroller.fill", prompt: "Minimalist electric blue gaming controller emblem on dark indigo background"),
        CuratedPreset(keywords: ["glovo", "uber", "deliveroo", "doordash", "food"], primary: "#FFC244", secondary: "#00A082", accent: "#FFFFFF", symbol: "fork.knife", prompt: "Minimalist sunny golden yellow delivery pin icon with emerald accent"),
        CuratedPreset(keywords: ["gym", "fitness", "peloton", "strava", "health"], primary: "#FF3B30", secondary: "#1C1C1E", accent: "#FF9500", symbol: "dumbbell.fill", prompt: "Minimalist energetic coral-red fitness dumbbell icon, modern rounded style"),
        CuratedPreset(keywords: ["rent", "mortgage", "house", "home", "apartment"], primary: "#5856D6", secondary: "#1E1B4B", accent: "#A5B4FC", symbol: "house.fill", prompt: "Minimalist warm indigo architectural house roof emblem app icon"),
        CuratedPreset(keywords: ["electric", "power", "energy", "utility", "utilities"], primary: "#FF9500", secondary: "#2C1D0B", accent: "#FFCC00", symbol: "bolt.fill", prompt: "Minimalist glowing amber lightning bolt emblem on dark warm slate"),
        CuratedPreset(keywords: ["water"], primary: "#32ADE6", secondary: "#0A2540", accent: "#BAE6FD", symbol: "drop.fill", prompt: "Minimalist glossy cyan water droplet emblem app icon"),
        CuratedPreset(keywords: ["internet", "wifi", "fiber", "broadband", "mobile", "phone"], primary: "#0A84FF", secondary: "#0B192C", accent: "#64D2FF", symbol: "wifi", prompt: "Minimalist glowing blue concentric signal wave emblem app icon"),
        CuratedPreset(keywords: ["car", "auto", "insurance", "fuel", "parking"], primary: "#30B0C7", secondary: "#102A43", accent: "#A5F3FC", symbol: "car.fill", prompt: "Minimalist sleek teal automobile silhouette emblem app icon")
    ]

    private static let fallbackPalettes: [(String, String, String)] = [
        ("#007AFF", "#0A2540", "#5AC8FA"),
        ("#5856D6", "#1E1B4B", "#A5B4FC"),
        ("#34C759", "#0D2E1A", "#86EFAC"),
        ("#FF9500", "#331D00", "#FFD60A"),
        ("#FF2D55", "#330914", "#FF6482"),
        ("#AF52DE", "#2B103A", "#DA8FFF"),
        ("#00C7BE", "#082F2E", "#5EEAD4")
    ]

    private static func deterministicProposal(for query: String) -> BrandGenerationProposal {
        let lower = query.lowercased()
        if let match = curatedPresets.first(where: { preset in
            preset.keywords.contains(where: { lower.contains($0) })
        }) {
            return BrandGenerationProposal(
                brandName: query.isEmpty ? "Payable" : query,
                primaryHex: match.primary,
                secondaryHex: match.secondary,
                accentHex: match.accent,
                symbolName: match.symbol,
                conceptPrompt: match.prompt,
                usedOnDeviceAI: false
            )
        }

        let hash = abs(lower.unicodeScalars.reduce(0) { ($0 &* 31) &+ Int($1.value) })
        let palette = fallbackPalettes[hash % fallbackPalettes.count]
        let display = query.isEmpty ? "Subscription" : query

        return BrandGenerationProposal(
            brandName: display,
            primaryHex: palette.0,
            secondaryHex: palette.1,
            accentHex: palette.2,
            symbolName: "sparkles",
            conceptPrompt: "Minimalist modern geometric app icon representing \(display), clean glossy emblem, no text",
            usedOnDeviceAI: false
        )
    }
}

// MARK: - Rendered Emblem Template (512×512 PNG)

private struct GeneratedBrandEmblemView: View {
    let monogram: String
    let symbolName: String
    let primaryHex: String
    let secondaryHex: String
    let style: GeneratedBrandIconPreview.Style

    private var primaryColor: Color { Color(hex: primaryHex) }
    private var secondaryColor: Color { Color(hex: secondaryHex) }

    var body: some View {
        ZStack {
            switch style {
            case .monogram:
                LinearGradient(
                    colors: [primaryColor, secondaryColor],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )

                Circle()
                    .fill(Color.white.opacity(0.14))
                    .frame(width: 420, height: 420)
                    .offset(x: -110, y: -130)

                Text(monogram)
                    .font(.system(size: monogram.count > 1 ? 210 : 260, weight: .bold, design: .rounded))
                    .foregroundStyle(primaryColor.contrastingForegroundColor)
                    .shadow(color: .black.opacity(0.22), radius: 14, y: 8)

            case .symbol:
                LinearGradient(
                    colors: [primaryColor, primaryColor.opacity(0.78)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )

                RoundedRectangle(cornerRadius: 110, style: .continuous)
                    .fill(Color.white.opacity(0.16))
                    .frame(width: 340, height: 340)

                Image(systemName: symbolName)
                    .font(.system(size: 190, weight: .semibold))
                    .foregroundStyle(primaryColor.contrastingForegroundColor)
                    .shadow(color: .black.opacity(0.2), radius: 12, y: 6)

            case .darkGlow:
                LinearGradient(
                    colors: [Color(hex: "#16161A"), Color(hex: "#0A0A0D")],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )

                Circle()
                    .fill(primaryColor.opacity(0.32))
                    .frame(width: 360, height: 360)
                    .blur(radius: 48)

                Image(systemName: symbolName)
                    .font(.system(size: 200, weight: .semibold))
                    .foregroundStyle(primaryColor.adaptiveBrandAccent(for: .dark))
                    .shadow(color: primaryColor.opacity(0.45), radius: 18, y: 6)
            }
        }
        .frame(width: 512, height: 512)
    }
}
