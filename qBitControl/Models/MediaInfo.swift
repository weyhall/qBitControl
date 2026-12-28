import Foundation

enum MediaType: String, Codable, Hashable, Sendable {
    case movie
    case tv

    func localizedLabel(language: String) -> String {
        if language.hasPrefix("zh-TW") || language.hasPrefix("zh-HK") {
            return self == .movie ? "電影" : "劇集"
        } else if language.hasPrefix("zh") {
            return self == .movie ? "电影" : "剧集"
        } else if language.hasPrefix("ja") {
            return self == .movie ? "映画" : "ドラマ"
        } else {
            return self == .movie ? "Movie" : "TV"
        }
    }
}

struct ParsedMediaQuery: Equatable, Hashable, Sendable {
    let title: String
    let secondaryTitle: String?
    let year: Int?
    let season: Int?
    let episode: Int?
    let mediaTypeHint: MediaType?

    var cacheKey: String {
        let typePart = mediaTypeHint?.rawValue ?? "auto"
        let normalizedTitle = Self.normalizeForCacheKey(title)
        var parts = [typePart, normalizedTitle]
        if let season = season {
            parts.append("s\(season)")
            if season == 1, let year = year {
                parts.append("y\(year)")
            }
        } else if let year = year {
            parts.append("y\(year)")
        }
        return parts.joined(separator: "|")
    }

    private static func normalizeForCacheKey(_ value: String) -> String {
        let lowered = value.lowercased()
        var result = ""
        result.reserveCapacity(lowered.count)
        var lastWasSpace = true

        for scalar in lowered.unicodeScalars {
            let isASCIIAlphaNum = (scalar.value >= 0x30 && scalar.value <= 0x39)
                || (scalar.value >= 0x61 && scalar.value <= 0x7A)
            let isCJK = (scalar.value >= 0x4E00 && scalar.value <= 0x9FFF)
                || (scalar.value >= 0x3400 && scalar.value <= 0x4DBF)
                || (scalar.value >= 0x3040 && scalar.value <= 0x30FF)
                || (scalar.value >= 0xAC00 && scalar.value <= 0xD7AF)
            let isOtherLetterOrNum = CharacterSet.alphanumerics.contains(scalar)

            if isASCIIAlphaNum || isCJK || isOtherLetterOrNum {
                result.unicodeScalars.append(scalar)
                lastWasSpace = false
            } else if !lastWasSpace {
                result.append(" ")
                lastWasSpace = true
            }
        }
        return result.trimmingCharacters(in: .whitespaces)
    }
}

struct MediaInfo: Codable, Hashable, Sendable {
    let tmdbId: Int
    let mediaType: MediaType
    let title: String
    let originalTitle: String?
    let overview: String
    let posterPath: String?
    let releaseYear: String?
    let voteAverage: Double
    let voteCount: Int
    let seasonNumber: Int?
    let seasonName: String?
    let language: String
    let cachedAt: Date

    var displayTitle: String {
        guard mediaType == .tv, let season = seasonNumber, season > 0 else {
            return title
        }
        if language.hasPrefix("zh") {
            return "\(title) · 第\(season)季"
        } else if language.hasPrefix("ja") {
            return "\(title) · シーズン\(season)"
        } else {
            return "\(title) · Season \(season)"
        }
    }

    var formattedRating: String? {
        guard voteAverage > 0 else { return nil }
        return String(format: "%.1f", voteAverage)
    }

    var metadataText: String {
        var items: [String] = []
        if let releaseYear = releaseYear, !releaseYear.isEmpty {
            items.append(releaseYear)
        }
        items.append(mediaType.localizedLabel(language: language))
        if let rating = formattedRating {
            items.append("★ \(rating)")
        }
        return items.joined(separator: " · ")
    }
}

struct MediaCacheEntry: Codable, Sendable {
    let mediaInfo: MediaInfo?
    let cachedAt: Date
}
