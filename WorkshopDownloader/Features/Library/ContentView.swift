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
    @State private var downloadHistory: [DownloadHistoryEntry] = []
    @State private var historyLoadError: String?
    @State private var downloadTasks: [DownloadTaskRecord] = []
    @State private var taskStoreError: String?
    @State private var didRestoreTaskState = false

    private let steamClient = SteamWorkshopClient()
    private let downloadManager = DownloadManager()
    private let historyStore = DownloadHistoryStore()
    private let taskStore = DownloadTaskStore()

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
        .onAppear(perform: loadApplicationState)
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
        List {
            if let historyLoadError {
                Section {
                    Label("下载历史读取失败：\(historyLoadError)", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.secondary)
                }
            }

            Section("任务状态") {
                if let taskStoreError {
                    Label("任务状态读取失败：\(taskStoreError)", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.secondary)
                }
                let visibleTasks = downloadTasks.filter { $0.status != .completed }
                if visibleTasks.isEmpty {
                    Text("暂无未完成任务。应用退出后未结束的任务会显示为已中断。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(visibleTasks) { task in
                        VStack(alignment: .leading, spacing: 5) {
                            HStack {
                                Text(task.title)
                                    .font(.headline)
                                    .lineLimit(2)
                                Spacer(minLength: 8)
                                Text(task.status.title)
                                    .font(.caption)
                                    .foregroundColor(task.status == .failed ? .red : .secondary)
                            }
                            Text("\(task.source.displayName) · 第 \(task.attempt) 次")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text(task.updatedAt.formatted(date: .numeric, time: .shortened))
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                            if let errorMessage = task.errorMessage {
                                Text(errorMessage)
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                            if task.source == .steamAnonymous
                                && (task.status == .failed || task.status == .cancelled || task.status == .interrupted) {
                                Button("从头重试") {
                                    retryDownloadTask(task)
                                }
                                .font(.caption)
                                .disabled(isDownloading || isLookingUp || activeDownloadTask != nil)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
            }

            Section("已完成") {
                if downloadHistory.isEmpty {
                    ContentPlaceholder(
                        symbol: "arrow.down.circle",
                        title: "暂无下载记录",
                        message: "Steam 和其他数据源完成下载后，记录会保存在这里。"
                    )
                } else {
                    ForEach(downloadHistory) { entry in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(alignment: .firstTextBaseline) {
                                Text(entry.title)
                                    .font(.headline)
                                    .lineLimit(2)
                                Spacer(minLength: 8)
                                Text(entry.source.displayName)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }

                            if let gameName = entry.gameName, !gameName.isEmpty {
                                Text(gameName)
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }

                            Text("\(entry.fileCount) 个文件 · \(ByteCountFormatter.string(fromByteCount: entry.totalBytes, countStyle: .file))")
                                .font(.footnote)
                                .foregroundStyle(.secondary)

                            Text(entry.completedAt.formatted(date: .numeric, time: .shortened))
                                .font(.caption2)
                                .foregroundStyle(.tertiary)

                            ForEach(Array(entry.relativePaths.prefix(3)), id: \.self) { path in
                                HStack {
                                    Text(URL(fileURLWithPath: path).lastPathComponent)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .textSelection(.enabled)
                                    Spacer(minLength: 8)
                                    if let fileURL = resolvedHistoryFileURL(for: path) {
                                        ShareLink(item: fileURL) {
                                            Label("分享", systemImage: "square.and.arrow.up")
                                                .font(.caption)
                                        }
                                    } else {
                                        Label("文件不可用", systemImage: "exclamationmark.triangle")
                                            .font(.caption)
                                            .foregroundStyle(.tertiary)
                                    }
                                }
                            }
                            if entry.relativePaths.count > 3 {
                                Text("另有 \(entry.relativePaths.count - 3) 个文件")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 5)
                    }
                    .onDelete(perform: deleteDownloadHistory)
                }
            }
        }
        .listStyle(.insetGrouped)
        .refreshable {
            loadDownloadHistory()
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

    private func resolvedHistoryFileURL(for relativePath: String) -> URL? {
        guard let documentsDirectory = try? FileManager.default.url(
            for: .documentDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: false
        ) else {
            return nil
        }
        return DownloadHistoryStore.existingFileURL(
            for: relativePath,
            documentsDirectory: documentsDirectory
        )
    }

    private func loadApplicationState() {
        loadDownloadHistory()
        guard !didRestoreTaskState else { return }
        didRestoreTaskState = true
        do {
            downloadTasks = try taskStore.recoverAfterRelaunch()
            taskStoreError = nil
        } catch {
            taskStoreError = error.localizedDescription
        }
    }

    private func retryDownloadTask(_ record: DownloadTaskRecord) {
        guard activeDownloadTask == nil, !isDownloading, !isLookingUp else { return }
        isDownloading = true
        downloadProgress = nil
        statusMessage = "正在重新查询 Steam 条目；本次会从头下载。"
        activeDownloadTask = Task {
            await performRetry(record)
        }
    }

    @MainActor
    private func performRetry(_ record: DownloadTaskRecord) async {
        do {
            guard record.source == .steamAnonymous,
                  let appID = record.appID,
                  let publishedFileID = record.publishedFileID else {
                throw DownloadRetryError.invalidTask
            }

            _ = try taskStore.transition(id: record.id, to: .queued)
            _ = try taskStore.transition(id: record.id, to: .running)
            downloadTasks = try taskStore.load()
            taskStoreError = nil

            let item = try await steamClient.fetchDetails(
                appID: appID,
                publishedFileID: publishedFileID
            )

            switch record.method {
            case .directFile:
                guard item.fileURL != nil else {
                    throw DownloadRetryError.directFileUnavailable
                }
                await downloadItem(item, existingTaskID: record.id)
            case .steamPipe:
                guard item.manifestID != nil, item.consumerAppID != nil else {
                    throw DownloadRetryError.steamPipeUnavailable
                }
                await downloadWorkshopDepot(item, existingTaskID: record.id)
            case .other:
                throw DownloadRetryError.unsupportedMethod
            }
        } catch {
            let wasCancelled = Task.isCancelled
                || error is CancellationError
                || (error as? URLError)?.code == .cancelled
            if wasCancelled {
                updateDownloadTask(record.id, status: .cancelled)
                statusMessage = "重新下载已取消。"
            } else {
                updateDownloadTask(record.id, status: .failed, errorMessage: error.localizedDescription)
                statusMessage = "重新下载失败：\(error.localizedDescription)"
            }
            downloadProgress = nil
            isDownloading = false
            activeDownloadTask = nil
        }
    }

    private func beginDownloadTask(
        for item: SteamWorkshopItemDetails,
        method: DownloadHistoryMethod
    ) -> UUID? {
        do {
            let record = try taskStore.enqueue(
                source: .steamAnonymous,
                sourceItemID: item.publishedFileID,
                title: item.title,
                appID: item.appID,
                publishedFileID: item.publishedFileID,
                method: method
            )
            _ = try taskStore.transition(id: record.id, to: .running)
            downloadTasks = try taskStore.load()
            taskStoreError = nil
            return record.id
        } catch {
            taskStoreError = error.localizedDescription
            return nil
        }
    }

    private func updateDownloadTask(
        _ id: UUID,
        status: DownloadTaskStatus,
        errorMessage: String? = nil
    ) {
        do {
            _ = try taskStore.transition(id: id, to: status, errorMessage: errorMessage)
            downloadTasks = try taskStore.load()
            taskStoreError = nil
        } catch {
            taskStoreError = error.localizedDescription
        }
    }

    private func loadDownloadHistory() {
        do {
            downloadHistory = try historyStore.load()
            historyLoadError = nil
        } catch {
            historyLoadError = error.localizedDescription
        }
    }

    private func recordCompletedDownload(
        source: WorkshopSourceKind,
        sourceItemID: String,
        title: String,
        appID: String?,
        publishedFileID: String?,
        method: DownloadHistoryMethod,
        fileURLs: [URL]
    ) -> String? {
        do {
            let documentsDirectory = try FileManager.default.url(
                for: .documentDirectory,
                in: .userDomainMask,
                appropriateFor: nil,
                create: true
            )
            downloadHistory = try historyStore.record(
                source: source,
                sourceItemID: sourceItemID,
                title: title,
                appID: appID,
                publishedFileID: publishedFileID,
                method: method,
                fileURLs: fileURLs,
                documentsDirectory: documentsDirectory
            )
            historyLoadError = nil
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    private func deleteDownloadHistory(at offsets: IndexSet) {
        let ids = offsets.compactMap { index in
            downloadHistory.indices.contains(index) ? downloadHistory[index].id : nil
        }
        do {
            for id in ids {
                downloadHistory = try historyStore.remove(id: id)
            }
            historyLoadError = nil
        } catch {
            historyLoadError = error.localizedDescription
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
    private func downloadWorkshopDepot(
        _ item: SteamWorkshopItemDetails,
        existingTaskID: UUID? = nil
    ) async {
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

        let taskID: UUID
        if let existingTaskID {
            taskID = existingTaskID
        } else {
            guard let createdTaskID = beginDownloadTask(for: item, method: .steamPipe) else {
                statusMessage = "无法保存下载任务状态，请重试。"
                return
            }
            taskID = createdTaskID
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
            if let warning = recordCompletedDownload(
                source: .steamAnonymous,
                sourceItemID: item.publishedFileID,
                title: item.title,
                appID: item.appID,
                publishedFileID: item.publishedFileID,
                method: .steamPipe,
                fileURLs: urls
            ) {
                statusMessage = "SteamPipe 下载完成，但历史记录保存失败：\(warning)"
            } else {
                statusMessage = "SteamPipe 下载完成，已保存 \(urls.count) 个文件。"
            }
            updateDownloadTask(taskID, status: .completed)
        } catch {
            let wasCancelled = Task.isCancelled
                || error is CancellationError
                || (error as? URLError)?.code == .cancelled
            if wasCancelled {
                updateDownloadTask(taskID, status: .cancelled)
                downloadProgress = nil
                statusMessage = "下载已取消。"
            } else {
                updateDownloadTask(taskID, status: .failed, errorMessage: error.localizedDescription)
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
    private func downloadItem(
        _ item: SteamWorkshopItemDetails,
        existingTaskID: UUID? = nil
    ) async {
        defer {
            isDownloading = false
            activeDownloadTask = nil
        }

        guard let remoteURL = item.fileURL else {
            downloadProgress = nil
            statusMessage = "Steam 未返回可用的直接下载地址。"
            return
        }

        let taskID: UUID
        if let existingTaskID {
            taskID = existingTaskID
        } else {
            guard let createdTaskID = beginDownloadTask(for: item, method: .directFile) else {
                statusMessage = "无法保存下载任务状态，请重试。"
                return
            }
            taskID = createdTaskID
        }

        isDownloading = true
        downloadProgress = WorkshopDownloadProgress(phase: .downloadingDirectFile)
        statusMessage = nil
        downloadedURL = nil
        downloadedDepotURLs = []
        do {
            let savedURL = try await downloadManager.download(
                from: remoteURL,
                suggestedFileName: item.fileName,
                progress: { value in
                    downloadProgress = value
                }
            )
            downloadedURL = savedURL
            if let warning = recordCompletedDownload(
                source: .steamAnonymous,
                sourceItemID: item.publishedFileID,
                title: item.title,
                appID: item.appID,
                publishedFileID: item.publishedFileID,
                method: .directFile,
                fileURLs: [savedURL]
            ) {
                statusMessage = "下载完成，但历史记录保存失败：\(warning)"
            } else {
                statusMessage = "下载完成，文件已保存到应用 Documents/Downloads。"
            }
            updateDownloadTask(taskID, status: .completed)
        } catch {
            let wasCancelled = Task.isCancelled
                || error is CancellationError
                || (error as? URLError)?.code == .cancelled
            if wasCancelled {
                updateDownloadTask(taskID, status: .cancelled)
                downloadProgress = nil
                statusMessage = "下载已取消。"
            } else {
                updateDownloadTask(taskID, status: .failed, errorMessage: error.localizedDescription)
                downloadProgress = nil
                statusMessage = "下载失败：\(error.localizedDescription)"
            }
        }
    }
}


private enum DownloadRetryError: LocalizedError {
    case invalidTask
    case directFileUnavailable
    case steamPipeUnavailable
    case unsupportedMethod

    var errorDescription: String? {
        switch self {
        case .invalidTask:
            return "任务缺少可重新查询的 Steam 条目标识。"
        case .directFileUnavailable:
            return "Steam 当前未返回可用的直链文件。"
        case .steamPipeUnavailable:
            return "Steam 当前未返回可用的 UGC 清单信息。"
        case .unsupportedMethod:
            return "该任务类型暂不支持自动重试。"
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
