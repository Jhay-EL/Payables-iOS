//
//  BrandfetchService.swift
//  Payables
//

import Foundation

// MARK: - Brandfetch Service

public nonisolated enum BrandfetchService {
    public static let brandAPIBase = "https://api.brandfetch.io/v2/brands/"
    public static let viewerAPIURL = "https://api.brandfetch.io/v2/viewer"
    private static let validationTestDomain = "brandfetch.com"

    // MARK: - Decodable DTOs

    private struct BrandfetchFormatDTO: Decodable {
        let src: String?
        let format: String?
    }

    private struct BrandfetchLogoDTO: Decodable {
        let type: String?
        let theme: String?
        let formats: [BrandfetchFormatDTO]?
    }

    private struct BrandfetchColorDTO: Decodable {
        let hex: String?
        let type: String?
    }

    private struct BrandfetchResponseDTO: Decodable {
        let name: String?
        let domain: String?
        let logos: [BrandfetchLogoDTO]?
        let colors: [BrandfetchColorDTO]?
    }

    private struct BrandfetchViewerUsageDTO: Decodable {
        let used: Int64?
        let quota: Int64?
    }

    private struct BrandfetchViewerResponseDTO: Decodable {
        let name: String?
        let type: String?
        let usage: BrandfetchViewerUsageDTO?
        let used: Int64?
        let quota: Int64?
    }

    // MARK: - Helpers

    public static func sanitizeApiKey(_ raw: String?) -> String {
        guard let raw else { return "" }
        return raw.components(separatedBy: .whitespacesAndNewlines).joined()
    }

    /// Normalizes a brand name or URL into a clean domain:
    /// "Apple" -> "apple.com", "https://www.netflix.com/browse?track=1" -> "netflix.com"
    public static func normalizeDomain(_ brandInput: String) -> String {
        var domain = brandInput.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if domain.hasPrefix("https://") {
            domain.removeFirst("https://".count)
        } else if domain.hasPrefix("http://") {
            domain.removeFirst("http://".count)
        }
        if domain.hasPrefix("www.") {
            domain.removeFirst("www.".count)
        }
        if let slashIndex = domain.firstIndex(of: "/") {
            domain = String(domain[..<slashIndex])
        }
        if let queryIndex = domain.firstIndex(of: "?") {
            domain = String(domain[..<queryIndex])
        }
        if let hashIndex = domain.firstIndex(of: "#") {
            domain = String(domain[..<hashIndex])
        }
        domain = domain.components(separatedBy: .whitespacesAndNewlines).joined()
        guard !domain.isEmpty else { return "" }
        if !domain.contains(".") {
            domain += ".com"
        }
        return domain
    }

    /// Parses raw JSON returned by Brandfetch `/v2/brands/{domain}`.
    public static func parseBrandData(_ data: Data) -> BrandSearchResult? {
        guard let dto = try? JSONDecoder().decode(BrandfetchResponseDTO.self, from: data) else {
            return nil
        }

        let name = dto.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let domain = dto.domain?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !name.isEmpty else { return nil }

        let brandLogos: [BrandLogo] = (dto.logos ?? []).compactMap { logoDTO in
            let allFormats: [BrandLogoFormat] = (logoDTO.formats ?? []).compactMap { fmtDTO in
                let src = fmtDTO.src?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                guard !src.isEmpty else { return nil }
                let fmt = fmtDTO.format?.trimmingCharacters(in: .whitespacesAndNewlines)
                return BrandLogoFormat(src: src, format: (fmt?.isEmpty == false ? fmt! : "png"))
            }

            // Prefer natively renderable raster formats (PNG/WebP/JPEG) so AsyncImage & UIImage render cleanly.
            let renderableFormats = allFormats.filter(\.isNativelyRenderable)
            let chosenFormats = renderableFormats.isEmpty ? allFormats : renderableFormats
            guard !chosenFormats.isEmpty else { return nil }

            let type = (logoDTO.type?.isEmpty == false ? logoDTO.type! : "logo")
            let theme = (logoDTO.theme?.isEmpty == false ? logoDTO.theme! : "light")
            return BrandLogo(type: type, theme: theme, formats: chosenFormats)
        }

        guard !brandLogos.isEmpty else { return nil }

        let rawBrandColors: [BrandColor] = (dto.colors ?? []).compactMap { colorDTO in
            let hex = colorDTO.hex?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !hex.isEmpty else { return nil }
            let type = (colorDTO.type?.isEmpty == false ? colorDTO.type! : "unknown")
            return BrandColor(hex: hex, type: type)
        }

        // Prioritize signature brand hues (accent/vibrant/brand/primary) ahead of pure dark/light neutrals
        let brandColors = rawBrandColors.sorted { lhs, rhs in
            colorTypePriority(lhs.type) < colorTypePriority(rhs.type)
        }

        return BrandSearchResult(name: name, domain: domain, logos: brandLogos, colors: brandColors)
    }

    private static func colorTypePriority(_ type: String) -> Int {
        switch type.lowercased() {
        case "accent": return 0
        case "vibrant", "brand", "primary": return 1
        case "dark": return 3
        case "light": return 4
        default: return 2
        }
    }

    // MARK: - Network Requests

    /// Searches Brandfetch for a brand name or domain using the stored/built-in API key.
    public static func searchBrands(query: String, session: URLSession = .shared) async -> BrandSearchOutcome {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .success([]) }

        let apiKey = BrandfetchKeyStore.effectiveApiKey
        guard !apiKey.isEmpty else { return .missingApiKey }

        return await searchBrands(query: trimmed, apiKey: apiKey, session: session)
    }

    public static func searchBrands(
        query: String,
        apiKey: String,
        apiBase: String = brandAPIBase,
        session: URLSession = .shared
    ) async -> BrandSearchOutcome {
        let sanitizedKey = sanitizeApiKey(apiKey)
        guard !sanitizedKey.isEmpty else { return .missingApiKey }

        let domain = normalizeDomain(query)
        guard !domain.isEmpty else { return .success([]) }

        let encoded = domain.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? domain
        return await executeBrandRequest(
            urlString: "\(apiBase)\(encoded)",
            domainLabel: domain,
            bearerKey: sanitizedKey,
            session: session
        )
    }

    /// Validates a user-entered API key against `brandfetch.com` without falling back to any built-in key.
    public static func validateApiKey(
        _ apiKey: String,
        apiBase: String = brandAPIBase,
        session: URLSession = .shared
    ) async -> BrandSearchOutcome {
        let sanitizedKey = sanitizeApiKey(apiKey)
        guard !sanitizedKey.isEmpty else { return .missingApiKey }

        return await executeBrandRequest(
            urlString: "\(apiBase)\(validationTestDomain)",
            domainLabel: validationTestDomain,
            bearerKey: sanitizedKey,
            session: session
        )
    }

    /// Queries Brandfetch's free `/v2/viewer` endpoint for account/key usage and quota.
    public static func fetchQuotaStatus(
        apiKey: String? = nil,
        viewerURL: String = viewerAPIURL,
        session: URLSession = .shared
    ) async -> BrandfetchQuotaResult {
        let key = sanitizeApiKey(apiKey ?? BrandfetchKeyStore.effectiveApiKey)
        guard !key.isEmpty else { return .missingApiKey }

        guard let url = URL(string: viewerURL) else {
            return .networkError("Invalid viewer URL")
        }

        var request = URLRequest(url: url, timeoutInterval: 10)
        request.httpMethod = "GET"
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                return .networkError("Unexpected response")
            }

            switch http.statusCode {
            case 200:
                let dto = try JSONDecoder().decode(BrandfetchViewerResponseDTO.self, from: data)
                let used = dto.usage?.used ?? dto.used
                let quota = dto.usage?.quota ?? dto.quota
                let remaining: Int64? = if let quota, let used {
                    max(0, quota - used)
                } else {
                    nil
                }
                let snapshot = BrandfetchQuotaSnapshot(
                    used: used,
                    limit: quota,
                    remaining: remaining,
                    planName: dto.name,
                    fetchedAt: Date()
                )
                return .success(snapshot)
            case 401, 403:
                return .invalidApiKey
            default:
                return .httpError(http.statusCode)
            }
        } catch is CancellationError {
            return .networkError("Cancelled")
        } catch {
            return .networkError(error.localizedDescription)
        }
    }

    private static func executeBrandRequest(
        urlString: String,
        domainLabel: String,
        bearerKey: String,
        session: URLSession
    ) async -> BrandSearchOutcome {
        guard let url = URL(string: urlString) else {
            return .networkError("Invalid Brandfetch URL")
        }

        var request = URLRequest(url: url, timeoutInterval: 12)
        request.httpMethod = "GET"
        request.setValue("Bearer \(bearerKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                return .networkError("Unexpected response")
            }

            switch http.statusCode {
            case 200:
                if let parsed = parseBrandData(data) {
                    return .success([parsed])
                } else {
                    return .notFound(domain: domainLabel)
                }
            case 404:
                return .notFound(domain: domainLabel)
            case 401, 403:
                return .invalidApiKey
            case 429:
                return .rateLimitExceeded
            default:
                return .httpError(http.statusCode)
            }
        } catch is CancellationError {
            return .networkError("Cancelled")
        } catch {
            return .networkError(error.localizedDescription)
        }
    }

    /// Downloads a logo from URL, normalizes it to PNG (max 512px preserving aspect ratio),
    /// and saves it to persistent local storage via `CustomIconsStore`.
    public static func downloadAndCacheLogo(
        from logoURLString: String,
        brandName: String,
        brandColorHexes: [String] = [],
        session: URLSession = .shared
    ) async -> String? {
        guard let url = URL(string: logoURLString) else { return nil }

        do {
            let (data, response) = try await session.data(from: url)
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                return nil
            }
            return CustomIconsStore.shared.saveImageData(
                data,
                name: brandName,
                brandColorHexes: brandColorHexes
            )
        } catch {
            return nil
        }
    }
}

