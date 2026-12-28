import SwiftUI

struct MediaInfoSettingsView: View {
    @ObservedObject private var settings = MediaInfoSettings.shared

    @State private var showAPIKey = false
    @State private var isTesting = false
    @State private var testStatusMessage: String?
    @State private var testSucceeded = false
    @State private var cacheEntryCount = 0
    @State private var cacheSizeBytes: Int64 = 0
    @State private var showClearCacheAlert = false

    private let languageOptions: [(code: String, label: String)] = [
        ("zh-CN", "简体中文 (zh-CN)"),
        ("zh-TW", "繁體中文 (zh-TW)"),
        ("en-US", "English (en-US)"),
        ("ja-JP", "日本語 (ja-JP)")
    ]

    var body: some View {
        Form {
            Section(header: Text("显示设置")) {
                Toggle("启用影片信息", isOn: $settings.isEnabled)
                Toggle("在任务列表中显示", isOn: $settings.showInList)
                    .disabled(!settings.isEnabled)
                Toggle("在任务详情中显示", isOn: $settings.showInDetails)
                    .disabled(!settings.isEnabled)
            }

            Section {
                HStack {
                    if showAPIKey {
                        TextField("API Key / Read Access Token", text: $settings.apiKey)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    } else {
                        SecureField("API Key / Read Access Token", text: $settings.apiKey)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }

                    Button {
                        showAPIKey.toggle()
                    } label: {
                        Image(systemName: showAPIKey ? "eye.slash" : "eye")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.borderless)
                }

                Picker("信息语言", selection: $settings.language) {
                    ForEach(languageOptions, id: \.code) { option in
                        Text(option.label).tag(option.code)
                    }
                }

                Button {
                    runConnectionTest()
                } label: {
                    HStack {
                        Text("测试 TMDB 连接")
                        Spacer()
                        if isTesting {
                            ProgressView()
                        }
                    }
                }
                .disabled(isTesting || settings.trimmedAPIKey.isEmpty)

                if let status = testStatusMessage {
                    HStack(spacing: 6) {
                        Image(systemName: testSucceeded ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        Text(status)
                    }
                    .font(.caption)
                    .foregroundStyle(testSucceeded ? .green : .red)
                }
            } header: {
                Text("TMDB API")
            } footer: {
                Text("可前往 themoviedb.org/settings/api 免费申请 API Key（v3）或 API Read Access Token（v4），程序会自动识别。")
            }

            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text("API 地址")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    TextField(MediaInfoSettings.defaultAPIBaseURL, text: $settings.apiBaseURL)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("图片地址")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    TextField(MediaInfoSettings.defaultImageBaseURL, text: $settings.imageBaseURL)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }

                Button("恢复默认地址") {
                    settings.resetProxyURLs()
                    testStatusMessage = nil
                }
            } header: {
                Text("网络代理（可选）")
            } footer: {
                Text("若所在网络无法直连 TMDB，可填写自建反代地址（不含末尾斜杠）。")
            }

            Section(header: Text("本地缓存")) {
                HStack {
                    Text("已缓存条目")
                    Spacer()
                    Text("\(cacheEntryCount)")
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }

                HStack {
                    Text("占用存储空间")
                    Spacer()
                    Text(formattedCacheSize)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }

                Button("清除影片缓存", role: .destructive) {
                    showClearCacheAlert = true
                }
            }
        }
        .navigationTitle("Media Info")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: settings.apiKey) { _ in
            settings.notifyConfigChanged()
            testStatusMessage = nil
        }
        .onChange(of: settings.language) { _ in
            settings.notifyConfigChanged()
        }
        .onChange(of: settings.apiBaseURL) { _ in
            settings.notifyConfigChanged()
            testStatusMessage = nil
        }
        .onChange(of: settings.imageBaseURL) { _ in
            settings.notifyConfigChanged()
        }
        .task {
            await refreshCacheStats()
        }
        .alert("清除影片缓存", isPresented: $showClearCacheAlert) {
            Button("清除", role: .destructive) {
                Task {
                    await TMDBService.shared.clearCache()
                    settings.notifyConfigChanged()
                    await refreshCacheStats()
                }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("将删除所有已缓存的影片元数据和海报图片。")
        }
    }

    private var formattedCacheSize: String {
        ByteCountFormatter.string(fromByteCount: cacheSizeBytes, countStyle: .file)
    }

    private func runConnectionTest() {
        isTesting = true
        testStatusMessage = nil
        let config = settings.currentConfiguration

        Task {
            let result = await TMDBService.shared.testConnection(config: config)
            isTesting = false
            switch result {
            case .success(let message):
                testSucceeded = true
                testStatusMessage = message
            case .failure(let error):
                testSucceeded = false
                testStatusMessage = error.localizedDescription
            }
        }
    }

    private func refreshCacheStats() async {
        let stats = await TMDBService.shared.cacheStats()
        cacheEntryCount = stats.entryCount
        cacheSizeBytes = stats.diskSizeBytes
    }
}
