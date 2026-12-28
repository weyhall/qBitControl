import Foundation
import Combine

struct MediaInfoConfiguration: Sendable, Equatable {
    let isEnabled: Bool
    let showInList: Bool
    let showInDetails: Bool
    let apiKey: String
    let language: String
    let apiBaseURL: String
    let imageBaseURL: String

    var trimmedAPIKey: String {
        apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var isConfigured: Bool {
        isEnabled && !trimmedAPIKey.isEmpty
    }

    var isBearerToken: Bool {
        let key = trimmedAPIKey
        return key.count > 40 && key.contains(".")
    }

    var effectiveAPIBaseURL: String {
        let trimmed = apiBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return trimmed.isEmpty ? MediaInfoSettings.defaultAPIBaseURL : trimmed
    }

    var effectiveImageBaseURL: String {
        let trimmed = imageBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return trimmed.isEmpty ? MediaInfoSettings.defaultImageBaseURL : trimmed
    }

    func posterURL(path: String, size: String = "w342") -> URL? {
        let cleanPath = path.hasPrefix("/") ? path : "/\(path)"
        return URL(string: "\(effectiveImageBaseURL)/\(size)\(cleanPath)")
    }
}

@MainActor
final class MediaInfoSettings: ObservableObject {
    static let shared = MediaInfoSettings()

    static let defaultAPIBaseURL = "https://api.themoviedb.org/3"
    static let defaultImageBaseURL = "https://image.tmdb.org/t/p"

    private enum Keys {
        static let isEnabled = "qBitControl.mediaInfo.isEnabled"
        static let showInList = "qBitControl.mediaInfo.showInList"
        static let showInDetails = "qBitControl.mediaInfo.showInDetails"
        static let apiKey = "qBitControl.mediaInfo.apiKey"
        static let language = "qBitControl.mediaInfo.language"
        static let apiBaseURL = "qBitControl.mediaInfo.apiBaseURL"
        static let imageBaseURL = "qBitControl.mediaInfo.imageBaseURL"
    }

    private let defaults: UserDefaults

    @Published var isEnabled: Bool {
        didSet { defaults.set(isEnabled, forKey: Keys.isEnabled) }
    }

    @Published var showInList: Bool {
        didSet { defaults.set(showInList, forKey: Keys.showInList) }
    }

    @Published var showInDetails: Bool {
        didSet { defaults.set(showInDetails, forKey: Keys.showInDetails) }
    }

    @Published var apiKey: String {
        didSet { defaults.set(apiKey, forKey: Keys.apiKey) }
    }

    @Published var language: String {
        didSet { defaults.set(language, forKey: Keys.language) }
    }

    @Published var apiBaseURL: String {
        didSet { defaults.set(apiBaseURL, forKey: Keys.apiBaseURL) }
    }

    @Published var imageBaseURL: String {
        didSet { defaults.set(imageBaseURL, forKey: Keys.imageBaseURL) }
    }

    @Published var configRevision: Int = 0

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.isEnabled = defaults.object(forKey: Keys.isEnabled) as? Bool ?? true
        self.showInList = defaults.object(forKey: Keys.showInList) as? Bool ?? true
        self.showInDetails = defaults.object(forKey: Keys.showInDetails) as? Bool ?? true
        self.apiKey = defaults.string(forKey: Keys.apiKey) ?? ""
        self.language = defaults.string(forKey: Keys.language) ?? "zh-CN"
        self.apiBaseURL = defaults.string(forKey: Keys.apiBaseURL) ?? Self.defaultAPIBaseURL
        self.imageBaseURL = defaults.string(forKey: Keys.imageBaseURL) ?? Self.defaultImageBaseURL
    }

    var trimmedAPIKey: String {
        apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var isConfigured: Bool {
        isEnabled && !trimmedAPIKey.isEmpty
    }

    var effectiveAPIBaseURL: String {
        let trimmed = apiBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return trimmed.isEmpty ? Self.defaultAPIBaseURL : trimmed
    }

    var effectiveImageBaseURL: String {
        let trimmed = imageBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return trimmed.isEmpty ? Self.defaultImageBaseURL : trimmed
    }

    var isBearerToken: Bool {
        let key = trimmedAPIKey
        return key.count > 40 && key.contains(".")
    }

    var currentConfiguration: MediaInfoConfiguration {
        MediaInfoConfiguration(
            isEnabled: isEnabled,
            showInList: showInList,
            showInDetails: showInDetails,
            apiKey: apiKey,
            language: language,
            apiBaseURL: apiBaseURL,
            imageBaseURL: imageBaseURL
        )
    }

    func posterURL(path: String, size: String = "w342") -> URL? {
        currentConfiguration.posterURL(path: path, size: size)
    }

    func resetProxyURLs() {
        apiBaseURL = Self.defaultAPIBaseURL
        imageBaseURL = Self.defaultImageBaseURL
        notifyConfigChanged()
    }

    func notifyConfigChanged() {
        configRevision &+= 1
    }
}
