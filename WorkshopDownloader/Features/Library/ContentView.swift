import SwiftUI

struct ContentView: View {
    @State private var appID = ""
    @State private var publishedFileID = ""
    @State private var itemDetails: SteamWorkshopItemDetails?
    @State private var statusMessage: String?
    @State private var downloadedURL: URL?
    @State private var downloadedDepotURLs: [URL] = []
    @State private var isLookingUp = false
    @State private var isDownloading = false
    @State private var downloadProgress: WorkshopDownloadProgress?
    @State private var activeDownloadTask: Task<Void, Never>?

    private let steamClient = SteamWorkshopClient()
    private let downloadManager = DownloadManager()

    var body: some View {
        TabView {
            NavigationStack {
                discoveryContent
                    .navigationTitle("工坊下载")
            }
            .tabItem {
                Label("发现", systemImage: "safari")
            }

            NavigationStack {
                downloadsContent
                    .navigationTitle("下载")
            }
            .tabItem {
                Label("下载", systemImage: "arrow.down.circle")
            }

            NavigationStack {
                settingsContent
                    .navigationTitle("设置")
            }
            .tabItem {
                Label("设置", systemImage: "gearshape")
            }
        }
    }

    private var discoveryContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("公开条目测试")
                        .font(.headline)

                    Text("输入游戏 AppID 和创意工坊 PublishedFileID，查询 Steam 返回的公开条目信息。此入口用于先验证单个条目，不代表已经支持关键词搜索。")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                VStack(spacing: 12) {
                    TextField("游戏 AppID，例如 646570", text: $appID)
                        .keyboardType(.numberPad)
                        .textFieldStyle(.roundedBorder)

                    TextField("PublishedFileID", text: $publishedFileID)
                        .keyboardType(.numberPad)
                        .textFieldStyle(.roundedBorder)

                    Button {
                        Task { await lookupItem() }
                    } label: {
                        HStack {
                            if isLookingUp {
                                ProgressView()
                                    .tint(.white)
                            }
                            Text(isLookingUp ? "正在查询" : "查询条目")
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(isLookingUp || isDownloading || appID.isEmpty || publishedFileID.isEmpty)
                }

                if let downloadProgress {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(downloadProgress.phase.title)
                            .font(.subheadline.weight(.semibold))
                        Text(downloadProgress.detail)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        if let fraction = downloadProgress.fractionCompleted {
                            ProgressView(value: fraction)
                        } else {
                            ProgressView()
                        }
                        if isDownloading {
                            Button("取消下载") {
                                activeDownloadTask?.cancel()
                            }
                            .buttonStyle(.bordered)
                            .tint(.red)
                            .frame(maxWidth: .infinity, alignment: .trailing)
                        }
                    }
                    .padding(12)
                    .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 10))
                }

                if let statusMessage {
                    Text(statusMessage)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 10))
                }

                if let itemDetails {
                    itemCard(itemDetails)
                }
            }
            .padding()
        }
    }

    private func itemCard(_ item: SteamWorkshopItemDetails) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(item.title)
                .font(.title3.weight(.semibold))

            Text("AppID \(item.appID) · ID \(item.publishedFileID)")
                .font(.caption)
                .foregroundStyle(.secondary)

            if !item.summary.isEmpty {
                Text(item.summary)
                    .font(.subheadline)
                    .lineLimit(8)
                    .textSelection(.enabled)
            }

            if let fileSize = item.fileSize, fileSize > 0 {
                LabeledContent("文件大小", value: ByteCountFormatter.string(fromByteCount: fileSize, countStyle: .file))
            }

            if item.fileURL != nil {
                Button {
                    startDirectDownload(item)
                } label: {
                    HStack {
                        if isDownloading {
                            ProgressView()
                                .tint(.white)
                        }
                        Text(isDownloading ? "正在下载" : "下载文件")
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(isDownloading || isLookingUp)
            } else if item.manifestID != nil, item.consumerAppID != nil {
                Button {
                    startWorkshopDepotDownload(item)
                } label: {
                    HStack {
                        if isDownloading {
                            ProgressView()
                                .tint(.white)
                        }
                        Text(isDownloading ? "正在下载工坊内容" : "下载工坊内容")
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(isDownloading || isLookingUp)
                Text("通过 Steam 官方匿名内容服务获取公开内容；如果 Steam 不授予访问权限，下载会停止。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else if item.hcontentFile != nil {
                Label("Steam 返回了 UGC 标识，但 consumer_app_id 或 manifest ID 无效，暂不能下载。", systemImage: "info.circle")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                Label("Steam 未提供可用的直接下载地址。", systemImage: "exclamationmark.circle")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14))
    }

    private var downloadsContent: some View {
        Group {
            if !downloadedDepotURLs.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 36))
                        .foregroundStyle(.green)
                        .frame(maxWidth: .infinity)

                    Text("工坊内容已保存")
                        .font(.headline)
                        .frame(maxWidth: .infinity)

                    Text("共保存 \(downloadedDepotURLs.count) 个文件")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)

                    ForEach(downloadedDepotURLs, id: \.path) { url in
                        Text(url.lastPathComponent)
                            .font(.footnote)
                            .textSelection(.enabled)
                    }

                    Text("可在“文件”App → 我的 iPad → WorkshopDownloader → Documents → Downloads 中查看。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .padding()
            } else if let downloadedURL {
                VStack(spacing: 14) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 40))
                        .foregroundStyle(.green)

                    Text("文件已保存")
                        .font(.headline)

                    Text(downloadedURL.lastPathComponent)
                        .font(.subheadline)
                        .multilineTextAlignment(.center)
                        .textSelection(.enabled)

                    Text("可在“文件”App → 我的 iPad → WorkshopDownloader → Downloads 中查看。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding()
            } else {
                ContentPlaceholder(
                    symbol: "arrow.down.circle",
                    title: "暂无下载记录",
                    message: "通过“发现”页面下载的文件会保存到应用的 Documents/Downloads 目录。"
                )
            }
        }
    }

    private var settingsContent: some View {
        List {
            Section("数据源") {
                LabeledContent("Steam 公开条目详情", value: "已接入（手动 ID）")
                LabeledContent("Steam file_url 直链", value: "已接入")
                LabeledContent("Steam UGC 清单/CDN", value: "已接入（单样本端到端验证）")
                LabeledContent("补给站", value: "待核实接入")
            }

            Section("应用") {
                LabeledContent("普通直链下载上限", value: "256 MiB")
                LabeledContent("版本", value: "0.1.0")
                LabeledContent("最低系统", value: "iOS 16.0")
                LabeledContent("登录", value: "无需 Steam 登录（公开条目）")
            }
        }
    }

    @MainActor
    private func lookupItem() async {
        isLookingUp = true
        itemDetails = nil
        downloadedURL = nil
        downloadedDepotURLs = []
        statusMessage = nil
        defer { isLookingUp = false }

        do {
            itemDetails = try await steamClient.fetchDetails(
                appID: appID,
                publishedFileID: publishedFileID
            )
            statusMessage = "查询成功。支持 Steam 返回的公开直链，或已确认公开的 UGC manifest 下载路径。"
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    @MainActor
    private func startWorkshopDepotDownload(_ item: SteamWorkshopItemDetails) {
        guard activeDownloadTask == nil else { return }
        activeDownloadTask = Task {
            await downloadWorkshopDepot(item)
        }
    }

    @MainActor
    private func downloadWorkshopDepot(_ item: SteamWorkshopItemDetails) async {
        defer {
            isDownloading = false
            activeDownloadTask = nil
        }

        guard let consumerAppID = item.consumerAppID,
              let manifestID = item.manifestID else {
            downloadProgress = nil
            statusMessage = "Steam 返回的 UGC 标识不完整，无法开始下载。"
            return
        }

        isDownloading = true
        downloadProgress = nil
        statusMessage = nil
        downloadedURL = nil
        downloadedDepotURLs = []
        do {
            downloadProgress = WorkshopDownloadProgress(phase: .resolvingWorkshopDepot)
            let resolvedWorkshopDepotID = try await SteamCMAnonymousClient()
                .requestWorkshopDepotID(appID: consumerAppID)
            let workshopDepotID = resolvedWorkshopDepotID ?? consumerAppID
            if let resolvedWorkshopDepotID {
                statusMessage = "Steam AppInfo 已确认 Workshop depot ID：\(resolvedWorkshopDepotID)。"
            } else {
                statusMessage = "Steam AppInfo 未设置 workshopdepot，使用 consumer_app_id 作为 depot ID。"
            }

            let documentsDirectory = try FileManager.default.url(
                for: .documentDirectory,
                in: .userDomainMask,
                appropriateFor: nil,
                create: true
            )
            let downloadsDirectory = documentsDirectory.appendingPathComponent("Downloads", isDirectory: true)
            try FileManager.default.createDirectory(
                at: downloadsDirectory,
                withIntermediateDirectories: true
            )

            var itemDirectory = downloadsDirectory.appendingPathComponent(
                "Workshop-\(item.publishedFileID)",
                isDirectory: true
            )
            if FileManager.default.fileExists(atPath: itemDirectory.path) {
                itemDirectory = downloadsDirectory.appendingPathComponent(
                    "Workshop-\(item.publishedFileID)-\(UUID().uuidString)",
                    isDirectory: true
                )
            }

            let urls = try await SteamContentDirectoryClient().downloadAndSaveDepot(
                appID: consumerAppID,
                depotID: workshopDepotID,
                manifestID: manifestID,
                to: itemDirectory,
                progress: { value in
                    downloadProgress = value
                }
            )
            downloadedDepotURLs = urls
            statusMessage = "SteamPipe 下载完成，已保存 \(urls.count) 个文件。"
        } catch {
            let wasCancelled = Task.isCancelled
                || error is CancellationError
                || (error as? URLError)?.code == .cancelled
            if wasCancelled {
                downloadProgress = nil
                statusMessage = "下载已取消。"
            } else {
                downloadProgress = nil
                statusMessage = "SteamPipe 下载失败：\(error.localizedDescription)"
            }
        }
    }

    @MainActor
    private func startDirectDownload(_ item: SteamWorkshopItemDetails) {
        guard activeDownloadTask == nil else { return }
        activeDownloadTask = Task {
            await downloadItem(item)
        }
    }

    @MainActor
    private func downloadItem(_ item: SteamWorkshopItemDetails) async {
        defer {
            isDownloading = false
            activeDownloadTask = nil
        }

        guard let remoteURL = item.fileURL else {
            downloadProgress = nil
            statusMessage = "Steam 未返回可用的直接下载地址。"
            return
        }

        isDownloading = true
        downloadProgress = WorkshopDownloadProgress(phase: .downloadingDirectFile)
        statusMessage = nil
        downloadedURL = nil
        downloadedDepotURLs = []
        do {
            downloadedURL = try await downloadManager.download(
                from: remoteURL,
                suggestedFileName: item.fileName,
                progress: { value in
                    downloadProgress = value
                }
            )
            statusMessage = "下载完成，文件已保存到应用 Documents/Downloads。"
        } catch {
            let wasCancelled = Task.isCancelled
                || error is CancellationError
                || (error as? URLError)?.code == .cancelled
            if wasCancelled {
                downloadProgress = nil
                statusMessage = "下载已取消。"
            } else {
                downloadProgress = nil
                statusMessage = "下载失败：\(error.localizedDescription)"
            }
        }
    }
}

private struct ContentPlaceholder: View {
    let symbol: String
    let title: String
    let message: String

    var body: some View {
        VStack(spacing: 12) {
            Spacer()
            Image(systemName: symbol)
                .font(.system(size: 42))
                .foregroundStyle(.secondary)
            Text(title)
                .font(.headline)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 320)
            Spacer()
        }
        .padding()
    }
}
