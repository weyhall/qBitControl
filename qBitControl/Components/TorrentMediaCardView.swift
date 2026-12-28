import SwiftUI

enum MediaCardStyle {
    case compact
    case expanded
}

struct TorrentMediaCardView: View {
    let torrentName: String
    let style: MediaCardStyle

    @ObservedObject private var settings = MediaInfoSettings.shared
    @State private var mediaInfo: MediaInfo?
    @State private var isLoading = false
    @State private var hasAttemptedLoad = false

    private var isEnabledForStyle: Bool {
        guard settings.isConfigured else { return false }
        return style == .compact ? settings.showInList : settings.showInDetails
    }

    private var taskKey: String {
        "\(torrentName)|\(settings.configRevision)|\(settings.isConfigured)|\(isEnabledForStyle)"
    }

    var body: some View {
        Group {
            if isEnabledForStyle {
                switch style {
                case .compact:
                    compactBody
                case .expanded:
                    expandedBody
                }
            }
        }
        .task(id: taskKey) {
            guard isEnabledForStyle else {
                mediaInfo = nil
                isLoading = false
                hasAttemptedLoad = false
                return
            }
            await loadMediaInfo(forceRefresh: false)
        }
    }

    @ViewBuilder
    private var compactBody: some View {
        if let info = mediaInfo {
            VStack(alignment: .leading, spacing: 8) {
                Divider()
                HStack(alignment: .top, spacing: 10) {
                    MediaPosterView(
                        posterPath: info.posterPath,
                        width: 60,
                        height: 88,
                        cornerRadius: 8,
                        size: "w342"
                    )

                    VStack(alignment: .leading, spacing: 4) {
                        Text(info.displayTitle)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)

                        if !info.metadataText.isEmpty {
                            Text(info.metadataText)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }

                        if !info.overview.isEmpty {
                            Text(info.overview)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(3)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }

                    Spacer(minLength: 0)
                }
            }
            .padding(.top, 4)
        }
    }

    @ViewBuilder
    private var expandedBody: some View {
        if let info = mediaInfo {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 12) {
                    MediaPosterView(
                        posterPath: info.posterPath,
                        width: 82,
                        height: 120,
                        cornerRadius: 10,
                        size: "w500"
                    )

                    VStack(alignment: .leading, spacing: 5) {
                        Text(info.displayTitle)
                            .font(.headline)
                            .foregroundStyle(.primary)

                        if let originalTitle = info.originalTitle,
                           !originalTitle.isEmpty,
                           originalTitle.caseInsensitiveCompare(info.title) != .orderedSame {
                            Text(originalTitle)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }

                        if !info.metadataText.isEmpty {
                            HStack(spacing: 4) {
                                Text(info.metadataText)
                                if info.voteCount > 0 {
                                    Text("(\(info.voteCount))")
                                }
                            }
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }

                        if let seasonName = info.seasonName,
                           !seasonName.isEmpty,
                           !info.displayTitle.contains(seasonName) {
                            Text(seasonName)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }

                    Spacer(minLength: 0)
                }

                if !info.overview.isEmpty {
                    Text(info.overview)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                HStack {
                    Spacer()
                    Button {
                        Task {
                            await loadMediaInfo(forceRefresh: true)
                        }
                    } label: {
                        HStack(spacing: 4) {
                            if isLoading {
                                ProgressView()
                                    .controlSize(.small)
                            } else {
                                Image(systemName: "arrow.clockwise")
                            }
                            Text("重新获取")
                        }
                        .font(.caption)
                    }
                    .buttonStyle(.borderless)
                    .disabled(isLoading)
                }
            }
            .padding(.vertical, 4)
        } else if isLoading {
            HStack(spacing: 10) {
                ProgressView()
                Text("正在获取影片信息...")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 6)
        } else if hasAttemptedLoad {
            HStack {
                Label("未匹配到影片信息", systemImage: "film")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("重试") {
                    Task {
                        await loadMediaInfo(forceRefresh: true)
                    }
                }
                .font(.subheadline)
                .buttonStyle(.borderless)
            }
            .padding(.vertical, 4)
        }
    }

    private func loadMediaInfo(forceRefresh: Bool) async {
        let config = settings.currentConfiguration
        guard config.isConfigured else { return }

        if !forceRefresh {
            if let cached = await TMDBService.shared.cachedMediaInfo(for: torrentName, language: config.language) {
                if !Task.isCancelled {
                    mediaInfo = cached
                    hasAttemptedLoad = true
                }
                return
            }
        }

        if style == .expanded {
            isLoading = true
        }

        let fetched = await TMDBService.shared.fetchMediaInfo(
            for: torrentName,
            config: config,
            forceRefresh: forceRefresh
        )

        if !Task.isCancelled {
            mediaInfo = fetched
            hasAttemptedLoad = true
            isLoading = false
        }
    }
}

struct TorrentMediaDetailsSection: View {
    let torrentName: String
    @ObservedObject private var settings = MediaInfoSettings.shared

    var body: some View {
        if settings.isConfigured && settings.showInDetails {
            Section(header: Text("Media Info")) {
                TorrentMediaCardView(torrentName: torrentName, style: .expanded)
            }
        }
    }
}
