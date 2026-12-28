import Foundation
import UIKit
import CryptoKit

// MARK: - Errors

enum TMDBError: LocalizedError {
    case missingAPIKey
    case invalidURL
    case httpError(statusCode: Int, message: String?)
    case invalidResponse

    var errorDescription: String? {
        switch self {
        case .missingAPIKey:
            return "请先填写 TMDB API Key 或 Read Access Token"
        case .invalidURL:
            return "TMDB API 地址无效"
        case .httpError(let statusCode, let message):
            if statusCode == 401 {
                return "认证失败 (401)：请检查 TMDB API Key / Token"
            }
            if let message = message, !message.isEmpty {
                return "HTTP \(statusCode)：\(message)"
            }
            return "HTTP 请求失败 (\(statusCode))"
        case .invalidResponse:
            return "服务器返回了无效响应"
        }
    }
}

// MARK: - Poster Image Cache

actor MediaImageCache {
    static let shared = MediaImageCache()

    private let memoryCache = NSCache<NSString, UIImage>()
    private var inFlight: [URL: Task<UIImage?, Never>] = [:]
    private let cacheDirectory: URL
    private let session: URLSession

    init() {
        memoryCache.countLimit = 200
        memoryCache.totalCostLimit = 64 * 1024 * 1024

        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        self.cacheDirectory = base
            .appendingPathComponent("qBitControlMediaCache", isDirectory: true)
            .appendingPathComponent("posters", isDirectory: true)

        try? FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)

        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 30
        self.session = URLSession(configuration: config)
    }

    func image(for url: URL) async -> UIImage? {
        let key = url.absoluteString as NSString
        if let cached = memoryCache.object(forKey: key) {
            return cached
        }

        let fileURL = diskFileURL(for: url)
        if let data = try? Data(contentsOf: fileURL),
           let image = UIImage(data: data) {
            memoryCache.setObject(image, forKey: key, cost: data.count)
            return image
        }

        if let existingTask = inFlight[url] {
            return await existingTask.value
        }

        let task = Task<UIImage?, Never> { [session] in
            var request = URLRequest(url: url)
            request.timeoutInterval = 15
            do {
                let (data, response) = try await session.data(for: request)
                guard let http = response as? HTTPURLResponse,
                      (200...299).contains(http.statusCode),
                      let image = UIImage(data: data) else {
                    return nil
                }
                try? FileManager.default.createDirectory(
                    at: fileURL.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                try? data.write(to: fileURL, options: .atomic)
                return image
            } catch {
                return nil
            }
        }

        inFlight[url] = task
        let result = await task.value
        inFlight[url] = nil

        if let result = result {
            let cost = result.jpegData(compressionQuality: 0.8)?.count ?? 0
            memoryCache.setObject(result, forKey: key, cost: cost)
        }
        return result
    }

    func clear() {
        memoryCache.removeAllObjects()
        inFlight.values.forEach { $0.cancel() }
        inFlight.removeAll()
        try? FileManager.default.removeItem(at: cacheDirectory)
        try? FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
    }

    func diskSizeBytes() -> Int64 {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(
            at: cacheDirectory,
            includingPropertiesForKeys: [.fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else {
            return 0
        }
        var total: Int64 = 0
        for file in files {
            if let size = (try? file.resourceValues(forKeys: [.fileSizeKey]))?.fileSize {
                total += Int64(size)
            }
        }
        return total
    }

    private func diskFileURL(for url: URL) -> URL {
        let digest = SHA256.hash(data: Data(url.absoluteString.utf8))
        let hex = digest.map { String(format: "%02x", $0) }.joined()
        return cacheDirectory.appendingPathComponent(hex).appendingPathExtension("img")
    }
}

// MARK: - TMDB DTOs

private struct TMDBSearchResponse: Decodable {
    let results: [TMDBSearchResult]
}

private struct TMDBSearchResult: Decodable {
    let id: Int
    let media_type: String?
    let title: String?
    let original_title: String?
    let name: String?
    let original_name: String?
    let overview: String?
    let poster_path: String?
    let release_date: String?
    let first_air_date: String?
    let vote_average: Double?
    let vote_count: Int?
    let popularity: Double?

    func resolvedMediaType(fallback: MediaType?) -> MediaType? {
        if let media_type = media_type {
            return MediaType(rawValue: media_type)
        }
        return fallback
    }

    func resolvedTitle(for type: MediaType) -> String {
        if type == .movie {
            return title ?? name ?? original_title ?? original_name ?? ""
        } else {
            return name ?? title ?? original_name ?? original_title ?? ""
        }
    }

    func resolvedOriginalTitle(for type: MediaType) -> String? {
        if type == .movie {
            return original_title ?? original_name
        } else {
            return original_name ?? original_title
        }
    }

    func resolvedReleaseDate(for type: MediaType) -> String? {
        if type == .movie {
            return release_date ?? first_air_date
        } else {
            return first_air_date ?? release_date
        }
    }
}

private struct TMDBSeasonDetail: Decodable {
    let name: String?
    let overview: String?
    let poster_path: String?
    let air_date: String?
    let vote_average: Double?
}

private struct TMDBErrorBody: Decodable {
    let status_message: String?
}

// MARK: - TMDB Service

actor TMDBService {
    static let shared = TMDBService()

    private static let positiveTTL: TimeInterval = 30 * 24 * 3600
    private static let negativeTTL: TimeInterval = 24 * 3600
    private static let maxConcurrentRequests = 4

    private let cacheDirectory: URL
    private let cacheFileURL: URL
    private let session: URLSession

    private var cacheLoaded = false
    private var cache: [String: MediaCacheEntry] = [:]
    private var inFlight: [String: Task<MediaInfo?, Never>] = [:]
    private var activeRequests = 0
    private var waiters: [CheckedContinuation<Void, Never>] = []

    init() {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        self.cacheDirectory = base.appendingPathComponent("qBitControlMediaCache", isDirectory: true)
        self.cacheFileURL = cacheDirectory.appendingPathComponent("tmdb_cache.json")

        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 12
        config.timeoutIntervalForResource = 20
        self.session = URLSession(configuration: config)
    }

    // MARK: - Public API

    func cachedMediaInfo(for torrentName: String, language: String) -> MediaInfo? {
        loadCacheIfNeeded()
        guard let query = TorrentNameParser.parse(torrentName) else {
            return nil
        }
        let key = cacheKey(for: query, language: language)
        guard let entry = cache[key], isValid(entry: entry) else {
            return nil
        }
        return entry.mediaInfo
    }

    func fetchMediaInfo(
        for torrentName: String,
        config: MediaInfoConfiguration,
        forceRefresh: Bool = false
    ) async -> MediaInfo? {
        guard config.isConfigured else { return nil }
        guard let query = TorrentNameParser.parse(torrentName) else { return nil }

        loadCacheIfNeeded()
        let key = cacheKey(for: query, language: config.language)

        if !forceRefresh, let entry = cache[key], isValid(entry: entry) {
            return entry.mediaInfo
        }

        if let existingTask = inFlight[key], !forceRefresh {
            return await existingTask.value
        }

        let task = Task<MediaInfo?, Never> { [weak self] in
            guard let self = self else { return nil }
            return await self.performFetchWithThrottle(query: query, config: config)
        }

        inFlight[key] = task
        let result = await task.value
        inFlight[key] = nil

        cache[key] = MediaCacheEntry(mediaInfo: result, cachedAt: Date())
        saveCacheToDisk()

        return result
    }

    func testConnection(config: MediaInfoConfiguration) async -> Result<String, Error> {
        guard !config.trimmedAPIKey.isEmpty else {
            return .failure(TMDBError.missingAPIKey)
        }
        guard let url = buildURL(path: "/configuration", queryItems: [], config: config) else {
            return .failure(TMDBError.invalidURL)
        }
        let request = buildRequest(url: url, config: config)
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                return .failure(TMDBError.invalidResponse)
            }
            if (200...299).contains(http.statusCode) {
                return .success("连接成功，TMDB API 可正常使用")
            }
            let message = (try? JSONDecoder().decode(TMDBErrorBody.self, from: data))?.status_message
            return .failure(TMDBError.httpError(statusCode: http.statusCode, message: message))
        } catch {
            return .failure(error)
        }
    }

    func cacheStats() async -> (entryCount: Int, diskSizeBytes: Int64) {
        loadCacheIfNeeded()
        let jsonSize = Int64((try? cacheFileURL.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0)
        let imageSize = await MediaImageCache.shared.diskSizeBytes()
        return (entryCount: cache.count, diskSizeBytes: jsonSize + imageSize)
    }

    func clearCache() async {
        loadCacheIfNeeded()
        cache.removeAll()
        inFlight.values.forEach { $0.cancel() }
        inFlight.removeAll()
        try? FileManager.default.removeItem(at: cacheFileURL)
        await MediaImageCache.shared.clear()
    }

    // MARK: - Throttling

    private func acquireSlot() async {
        if activeRequests < Self.maxConcurrentRequests {
            activeRequests += 1
            return
        }
        await withCheckedContinuation { continuation in
            waiters.append(continuation)
        }
    }

    private func releaseSlot() {
        if !waiters.isEmpty {
            let next = waiters.removeFirst()
            next.resume()
        } else {
            activeRequests = max(0, activeRequests - 1)
        }
    }

    private func performFetchWithThrottle(
        query: ParsedMediaQuery,
        config: MediaInfoConfiguration
    ) async -> MediaInfo? {
        await acquireSlot()
        defer { releaseSlot() }
        return await resolveMediaInfo(for: query, config: config)
    }

    // MARK: - Search Cascade & Enrichment

    private func resolveMediaInfo(
        for query: ParsedMediaQuery,
        config: MediaInfoConfiguration
    ) async -> MediaInfo? {
        var candidates: [(TMDBSearchResult, MediaType)] = []

        if query.mediaTypeHint == .tv {
            let useYear = query.year != nil && (query.season == nil || query.season == 1)
            if useYear, let year = query.year {
                let res = await search(path: "/search/tv", keyword: query.title, yearParam: ("first_air_date_year", year), fallbackType: .tv, config: config)
                candidates.append(contentsOf: res)
            }
            if candidates.isEmpty {
                let res = await search(path: "/search/tv", keyword: query.title, yearParam: nil, fallbackType: .tv, config: config)
                candidates.append(contentsOf: res)
            }
            if candidates.isEmpty, let secondary = query.secondaryTitle {
                let res = await search(path: "/search/tv", keyword: secondary, yearParam: nil, fallbackType: .tv, config: config)
                candidates.append(contentsOf: res)
            }
            if candidates.isEmpty {
                let res = await search(path: "/search/multi", keyword: query.title, yearParam: nil, fallbackType: nil, config: config)
                candidates.append(contentsOf: res)
            }
            if candidates.isEmpty, let secondary = query.secondaryTitle {
                let res = await search(path: "/search/multi", keyword: secondary, yearParam: nil, fallbackType: nil, config: config)
                candidates.append(contentsOf: res)
            }
        } else if query.mediaTypeHint == .movie {
            if let year = query.year {
                let res = await search(path: "/search/movie", keyword: query.title, yearParam: ("year", year), fallbackType: .movie, config: config)
                candidates.append(contentsOf: res)
            }
            if candidates.isEmpty {
                let res = await search(path: "/search/movie", keyword: query.title, yearParam: nil, fallbackType: .movie, config: config)
                candidates.append(contentsOf: res)
            }
            if candidates.isEmpty, let secondary = query.secondaryTitle {
                let res = await search(path: "/search/movie", keyword: secondary, yearParam: nil, fallbackType: .movie, config: config)
                candidates.append(contentsOf: res)
            }
            if candidates.isEmpty {
                let res = await search(path: "/search/multi", keyword: query.title, yearParam: nil, fallbackType: nil, config: config)
                candidates.append(contentsOf: res)
            }
        } else {
            let res = await search(path: "/search/multi", keyword: query.title, yearParam: nil, fallbackType: nil, config: config)
            candidates.append(contentsOf: res)
            if candidates.isEmpty, let secondary = query.secondaryTitle {
                let secRes = await search(path: "/search/multi", keyword: secondary, yearParam: nil, fallbackType: nil, config: config)
                candidates.append(contentsOf: secRes)
            }
        }

        guard let best = pickBestCandidate(from: candidates, query: query) else {
            return nil
        }

        let result = best.0
        let mediaType = best.1
        let seriesTitle = result.resolvedTitle(for: mediaType)
        guard !seriesTitle.isEmpty else { return nil }

        var posterPath = result.poster_path
        var overview = result.overview?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        var releaseYear = extractYear(from: result.resolvedReleaseDate(for: mediaType))
        let seriesVoteAverage = result.vote_average ?? 0
        var voteAverage = seriesVoteAverage
        var seasonName: String?

        if mediaType == .tv, let season = query.season, season > 0 {
            if let seasonDetail = await fetchSeasonDetail(tvId: result.id, seasonNumber: season, config: config) {
                if let sp = seasonDetail.poster_path, !sp.isEmpty {
                    posterPath = sp
                }
                if let sy = extractYear(from: seasonDetail.air_date) {
                    releaseYear = sy
                }
                if let so = seasonDetail.overview?.trimmingCharacters(in: .whitespacesAndNewlines), !so.isEmpty {
                    overview = so
                }
                if seriesVoteAverage <= 0, let sv = seasonDetail.vote_average, sv > 0 {
                    voteAverage = sv
                }
                seasonName = seasonDetail.name
            }
        }

        return MediaInfo(
            tmdbId: result.id,
            mediaType: mediaType,
            title: seriesTitle,
            originalTitle: result.resolvedOriginalTitle(for: mediaType),
            overview: overview,
            posterPath: posterPath,
            releaseYear: releaseYear,
            voteAverage: voteAverage,
            voteCount: result.vote_count ?? 0,
            seasonNumber: mediaType == .tv ? query.season : nil,
            seasonName: seasonName,
            language: config.language,
            cachedAt: Date()
        )
    }

    private func search(
        path: String,
        keyword: String,
        yearParam: (String, Int)?,
        fallbackType: MediaType?,
        config: MediaInfoConfiguration
    ) async -> [(TMDBSearchResult, MediaType)] {
        var items = [
            URLQueryItem(name: "query", value: keyword),
            URLQueryItem(name: "language", value: config.language),
            URLQueryItem(name: "include_adult", value: "false")
        ]
        if let yearParam = yearParam {
            items.append(URLQueryItem(name: yearParam.0, value: String(yearParam.1)))
        }

        guard let url = buildURL(path: path, queryItems: items, config: config) else {
            return []
        }
        let request = buildRequest(url: url, config: config)
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse,
                  (200...299).contains(http.statusCode) else {
                return []
            }
            let decoded = try JSONDecoder().decode(TMDBSearchResponse.self, from: data)
            return decoded.results.compactMap { item in
                guard let type = item.resolvedMediaType(fallback: fallbackType) else {
                    return nil
                }
                return (item, type)
            }
        } catch {
            return []
        }
    }

    private func fetchSeasonDetail(
        tvId: Int,
        seasonNumber: Int,
        config: MediaInfoConfiguration
    ) async -> TMDBSeasonDetail? {
        let items = [URLQueryItem(name: "language", value: config.language)]
        guard let url = buildURL(path: "/tv/\(tvId)/season/\(seasonNumber)", queryItems: items, config: config) else {
            return nil
        }
        let request = buildRequest(url: url, config: config)
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse,
                  (200...299).contains(http.statusCode) else {
                return nil
            }
            return try JSONDecoder().decode(TMDBSeasonDetail.self, from: data)
        } catch {
            return nil
        }
    }

    private func pickBestCandidate(
        from candidates: [(TMDBSearchResult, MediaType)],
        query: ParsedMediaQuery
    ) -> (TMDBSearchResult, MediaType)? {
        guard !candidates.isEmpty else { return nil }

        let targetTitles = [query.title, query.secondaryTitle]
            .compactMap { $0?.lowercased().trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        return candidates.max { lhs, rhs in
            scoreCandidate(lhs.0, type: lhs.1, targetTitles: targetTitles, query: query)
                < scoreCandidate(rhs.0, type: rhs.1, targetTitles: targetTitles, query: query)
        }
    }

    private func scoreCandidate(
        _ item: TMDBSearchResult,
        type: MediaType,
        targetTitles: [String],
        query: ParsedMediaQuery
    ) -> Double {
        var score: Double = 0

        let candidateTitles = [
            item.resolvedTitle(for: type),
            item.resolvedOriginalTitle(for: type) ?? ""
        ]
        .map { $0.lowercased().trimmingCharacters(in: .whitespacesAndNewlines) }
        .filter { !$0.isEmpty }

        for target in targetTitles {
            if candidateTitles.contains(target) {
                score += 50
                break
            } else if candidateTitles.contains(where: { $0.contains(target) || target.contains($0) }) {
                score += 20
                break
            }
        }

        if let targetYear = query.year,
           let releaseYearStr = extractYear(from: item.resolvedReleaseDate(for: type)),
           let releaseYear = Int(releaseYearStr) {
            let diff = abs(releaseYear - targetYear)
            if diff == 0 {
                score += 20
            } else if diff == 1 {
                score += 10
            }
        }

        if let hint = query.mediaTypeHint, hint == type {
            score += 15
        }

        // Tie-breaker using normalized popularity
        let pop = min(item.popularity ?? 0, 500)
        score += pop / 100.0

        return score
    }

    // MARK: - Networking Helpers

    private func buildURL(
        path: String,
        queryItems: [URLQueryItem],
        config: MediaInfoConfiguration
    ) -> URL? {
        let base = config.effectiveAPIBaseURL
        guard var components = URLComponents(string: "\(base)\(path)") else {
            return nil
        }
        var items = queryItems
        if !config.isBearerToken {
            items.append(URLQueryItem(name: "api_key", value: config.trimmedAPIKey))
        }
        components.queryItems = items.isEmpty ? nil : items
        return components.url
    }

    private func buildRequest(url: URL, config: MediaInfoConfiguration) -> URLRequest {
        var request = URLRequest(url: url)
        request.timeoutInterval = 12
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if config.isBearerToken {
            request.setValue("Bearer \(config.trimmedAPIKey)", forHTTPHeaderField: "Authorization")
        }
        return request
    }

    private func extractYear(from dateString: String?) -> String? {
        guard let dateString = dateString, dateString.count >= 4 else {
            return nil
        }
        let prefix = String(dateString.prefix(4))
        guard prefix.allSatisfy({ $0.isNumber }) else {
            return nil
        }
        return prefix
    }

    // MARK: - Cache Helpers

    private func cacheKey(for query: ParsedMediaQuery, language: String) -> String {
        "\(language)|\(query.cacheKey)"
    }

    private func isValid(entry: MediaCacheEntry) -> Bool {
        let ttl = entry.mediaInfo != nil ? Self.positiveTTL : Self.negativeTTL
        return Date().timeIntervalSince(entry.cachedAt) < ttl
    }

    private func loadCacheIfNeeded() {
        guard !cacheLoaded else { return }
        cacheLoaded = true
        guard let data = try? Data(contentsOf: cacheFileURL),
              let decoded = try? JSONDecoder().decode([String: MediaCacheEntry].self, from: data) else {
            return
        }
        cache = decoded
    }

    private func saveCacheToDisk() {
        do {
            try FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(cache)
            try data.write(to: cacheFileURL, options: .atomic)
        } catch {
            // Silently ignore disk cache write errors
        }
    }
}
