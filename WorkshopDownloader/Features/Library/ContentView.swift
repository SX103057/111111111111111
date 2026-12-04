import SwiftUI

struct ContentView: View {
    @State private var appID = "2868840"
    @State private var publishedFileID = ""
    @State private var browseQuery = ""
    @State private var browseSort: SteamWorkshopBrowseSort = .trending7Days
    @State private var browseItems: [SteamWorkshopBrowseItem] = []
    @State private var browsePage = 1
    @State private var browseHasNextPage = false
    @State private var isBrowsing = false
    @State private var browseError: String?

    @State private var itemDetails: SteamWorkshopItemDetails?
    @State private var statusMessage: String?
    @State private var downloadedURL: URL?
    @State private var downloadedDepotURLs: [URL] = []
    @State private var isLookingUp = false
    @State private var isDownloading = false
    @State private var downloadProgress: WorkshopDownloadProgress?
    @State private var activeDownloadTask: Task<Void, Never>?
    @State private var activeTransferTask: Task<Void, Never>?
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
                    .sheet(item: $itemDetails) { item in
                        NavigationStack {
                            ScrollView { itemCard(item).padding() }
                                .navigationTitle("工坊条目")
                                .navigationBarTitleDisplayMode(.inline)
                                .toolbar {
                                    ToolbarItem(placement: .topBarTrailing) {
                                        Button("完成") { itemDetails = nil }
                                    }
                                }
                        }
                    }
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
                    Text("STS2 工坊下载")
                        .font(.headline)

                    Text("默认使用 Slay the Spire 2 的 AppID 2868840。输入 Steam 工坊条目的 PublishedFileID 查询并下载；也可以修改 AppID 下载其他游戏的公开条目。现在可直接搜索公开工坊条目，也可继续粘贴工坊链接或输入 ID。")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                VStack(spacing: 12) {
                    TextField("游戏 AppID（STS2：2868840）", text: $appID)
                        .keyboardType(.numberPad)
                        .textFieldStyle(.roundedBorder)
                        .disabled(isBrowsing || isLookingUp)

                    TextField("粘贴工坊链接或 PublishedFileID", text: $publishedFileID)
                        .keyboardType(.URL)
                        .textFieldStyle(.roundedBorder)
                        .disabled(isLookingUp)

                    Picker("排序", selection: $browseSort) {
                        ForEach(SteamWorkshopBrowseSort.allCases) { option in
                            Text(option.title).tag(option)
                        }
                    }
                    .pickerStyle(.menu)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .disabled(isBrowsing)
                    .onChange(of: browseSort) { _ in
                        if !browseItems.isEmpty {
                            Task { await searchWorkshop(reset: true) }
                        }
                    }

                    HStack(spacing: 8) {
                        TextField("搜索公开工坊条目（STS2）", text: $browseQuery)
                            .textFieldStyle(.roundedBorder)
                            .submitLabel(.search)
                            .disabled(isBrowsing)
                            .onSubmit { Task { await searchWorkshop(reset: true) } }
                        Button {
                            Task { await searchWorkshop(reset: true) }
                        } label: {
                            if isBrowsing { ProgressView() } else { Image(systemName: "magnifyingglass") }
                        }
                        .buttonStyle(.bordered)
                        .disabled(isBrowsing || UInt32(appID) == nil)
                    }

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
                    .disabled(isLookingUp || UInt32(appID.trimmingCharacters(in: .whitespacesAndNewlines)) == nil || normalizedPublishedFileID == nil)
                }


                if let browseError {
                    Text(browseError)
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
                if !browseItems.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("公开工坊结果 · 第 \(browsePage) 页")
                            .font(.headline)
                        ForEach(browseItems) { item in
                            HStack(spacing: 10) {
                                if let previewURL = item.previewURL {
                                    AsyncImage(url: previewURL) { phase in
                                        if let image = phase.image {
                                            image.resizable().scaledToFill()
                                        } else {
                                            RoundedRectangle(cornerRadius: 8).fill(.quaternary)
                                                .overlay(Image(systemName: "photo").foregroundStyle(.secondary))
                                        }
                                    }
                                    .frame(width: 76, height: 58)
                                    .clipShape(RoundedRectangle(cornerRadius: 8))
                                }
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(item.title).font(.subheadline.weight(.semibold)).lineLimit(2)
                                    Text(item.authorName.isEmpty ? "作者信息未提供" : item.authorName)
                                        .font(.caption).foregroundStyle(.secondary)
                                    if !item.description.isEmpty {
                                        Text(item.description)
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                    if let metrics = item.metrics {
                                        let metricLabels = [
                                            metrics.lifetimeSubscriptions.map { "累计订阅 \(NumberFormatter.localizedString(from: NSNumber(value: $0), number: .decimal))" },
                                            metrics.lifetimeFavorited.map { "累计收藏 \(NumberFormatter.localizedString(from: NSNumber(value: $0), number: .decimal))" },
                                            metrics.views.map { "浏览 \(NumberFormatter.localizedString(from: NSNumber(value: $0), number: .decimal))" }
                                        ].compactMap { $0 }
                                        if !metricLabels.isEmpty {
                                            Text(metricLabels.joined(separator: " · "))
                                                .font(.caption2)
                                                .foregroundStyle(.secondary)
                                                .lineLimit(2)
                                                .fixedSize(horizontal: false, vertical: true)
                                        }
                                    }
                                }
                                Spacer(minLength: 4)
                                Button("查看") {
                                    Task {
                                        appID = item.appID
                                        publishedFileID = item.publishedFileID
                                        await lookupItem(preferredSummary: item.description)
                                    }
                                }
                                .buttonStyle(.bordered)
                                .disabled(isBrowsing || isLookingUp)
                            }
                            .padding(.vertical, 4)
                        }
                        HStack(spacing: 12) {
                            Button {
                                Task { await searchWorkshop(page: browsePage - 1) }
                            } label: {
                                Label("上一页", systemImage: "chevron.left")
                            }
                            .buttonStyle(.bordered)
                            .disabled(isBrowsing || browsePage <= 1)

                            Spacer(minLength: 8)

                            Text("第 \(browsePage) 页")
                                .font(.footnote.weight(.medium))
                                .foregroundStyle(.secondary)

                            Spacer(minLength: 8)

                            Button {
                                Task { await searchWorkshop(page: browsePage + 1) }
                            } label: {
                                HStack(spacing: 4) {
                                    Text(isBrowsing ? "加载中" : "下一页")
                                    Image(systemName: "chevron.right")
                                }
                            }
                            .buttonStyle(.bordered)
                            .disabled(isBrowsing || !browseHasNextPage)
                        }
                        .padding(.top, 8)
                        .overlay(alignment: .top) {
                            Divider()
                        }
                    }
                    .padding(.top, 4)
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
                                activeTransferTask?.cancel()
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

            }
            .padding()
        }
    }

    private func itemCard(_ item: SteamWorkshopItemDetails) -> some View {
        let matchingTask = downloadTasks.first {
            $0.appID == item.appID && $0.publishedFileID == item.publishedFileID
        }
        let taskStatus = matchingTask?.status
        let hasActiveTask = taskStatus == .queued || taskStatus == .running
        return VStack(alignment: .leading, spacing: 12) {
            Text(item.title)
                .font(.title3.weight(.semibold))

            Text("AppID \(item.appID) · ID \(item.publishedFileID)")
                .font(.caption)
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 8) {
                Text("完整简介")
                    .font(.headline)
                if item.summary.isEmpty {
                    Text("Steam 没有提供简介内容。")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    Text(item.summary)
                        .font(.subheadline)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
            }

            if let fileSize = item.fileSize, fileSize > 0 {
                LabeledContent("文件大小", value: ByteCountFormatter.string(fromByteCount: fileSize, countStyle: .file))
            }

            if item.fileURL != nil {
                Button {
                    startDirectDownload(item)
                } label: {
                    Label(
                        hasActiveTask ? (taskStatus == .running ? "正在下载" : "已加入队列")
                            : (taskStatus == .failed || taskStatus == .cancelled || taskStatus == .interrupted ? "再次下载" : "开始下载"),
                        systemImage: taskStatus == .running ? "arrow.down.circle.fill" : "arrow.down.circle"
                    )
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(isLookingUp || hasActiveTask)
            } else if item.manifestID != nil, item.consumerAppID != nil {
                Button {
                    startWorkshopDepotDownload(item)
                } label: {
                    Label(
                        hasActiveTask ? (taskStatus == .running ? "正在下载" : "已加入队列")
                            : (taskStatus == .failed || taskStatus == .cancelled || taskStatus == .interrupted ? "再次下载工坊内容" : "开始下载工坊内容"),
                        systemImage: taskStatus == .running ? "arrow.down.circle.fill" : "arrow.down.circle"
                    )
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(isLookingUp || hasActiveTask)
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

            if let matchingTask {
                taskFeedback(for: matchingTask)
            }
            if let matchingTask, matchingTask.status == .running,
               isDownloading, let downloadProgress {
                VStack(alignment: .leading, spacing: 8) {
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
                    Button("取消当前下载") {
                        activeTransferTask?.cancel()
                    }
                    .font(.footnote)
                    .tint(.red)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 10))
            }
            if let taskStoreError {
                Label("任务状态保存失败：\\(taskStoreError)", systemImage: "exclamationmark.triangle")
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14))
    }

    @ViewBuilder
    private func taskFeedback(for task: DownloadTaskRecord) -> some View {
        switch task.status {
        case .queued:
            Label("任务已加入下载队列", systemImage: "clock")
                .font(.footnote)
                .foregroundStyle(.secondary)
        case .running:
            Label("任务已开始执行", systemImage: "arrow.down.circle.fill")
                .font(.footnote)
                .foregroundStyle(.green)
        case .completed:
            Label("下载任务已完成", systemImage: "checkmark.circle.fill")
                .font(.footnote)
                .foregroundStyle(.green)
        case .failed:
            VStack(alignment: .leading, spacing: 4) {
                if task.failureKind == .steamAuthorizationDenied {
                    Label("Steam 拒绝了匿名下载授权（AccessDenied）", systemImage: "lock.fill")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.red)
                    Text("这不是网络或解析错误。当前匿名访问权限未获 Steam 授权；重复重试通常不会改变结果。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    Label("上次下载失败", systemImage: "exclamationmark.circle.fill")
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
                if let errorMessage = task.errorMessage {
                    Text(errorMessage)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
            }
        case .cancelled:
            Label("上次下载已取消，可再次尝试", systemImage: "xmark.circle")
                .font(.footnote)
                .foregroundStyle(.secondary)
        case .interrupted:
            Label("上次任务已中断，可重新下载", systemImage: "pause.circle")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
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
                                Text(task.failureKind == .steamAuthorizationDenied ? "Steam 拒绝匿名授权" : task.status.title)
                                    .font(.caption)
                                    .foregroundColor(task.status == .failed ? .red : .secondary)
                            }
                            Text("\(task.source.displayName) · 第 \(task.attempt) 次")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text(task.updatedAt.formatted(date: .numeric, time: .shortened))
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                            if task.failureKind == .steamAuthorizationDenied {
                                Label("Steam 已明确返回 AccessDenied（EResult=15）", systemImage: "lock.fill")
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(.red)
                                Text("这是 Steam 的匿名内容访问授权拒绝，不是网络故障。重复重试通常不会改变结果；只有 Steam 授权状态发生变化后，重新检查才可能成功。")
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                            if let errorMessage = task.errorMessage {
                                Text(errorMessage)
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                            if task.status == .failed || task.status == .cancelled || task.status == .interrupted {
                                HStack(spacing: 16) {
                                    if task.source == .steamAnonymous {
                                        Button(task.failureKind == .steamAuthorizationDenied ? "重新检查授权" : "从头重试") {
                                            retryDownloadTask(task)
                                        }
                                        .font(.caption)
                                        .buttonStyle(.borderless)
                                        .disabled(isLookingUp)
                                    }
                                    Button("删除任务", role: .destructive) {
                                        deleteDownloadTask(task)
                                    }
                                    .font(.caption)
                                    .buttonStyle(.borderless)
                                }
                            }
                        }
                        .padding(.vertical, 4)
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            if task.status == .failed || task.status == .cancelled || task.status == .interrupted {
                                Button(role: .destructive) {
                                    deleteDownloadTask(task)
                                } label: {
                                    Label("删除", systemImage: "trash")
                                }
                            }
                        }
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
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button(role: .destructive) {
                                deleteDownloadHistory(entry)
                            } label: {
                                Label("删除文件和记录", systemImage: "trash")
                            }
                        }
                    }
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
                LabeledContent("Steam 公开条目详情", value: "已接入（搜索/链接/ID）")
                LabeledContent("Steam 公开工坊浏览", value: "已接入（待 iPad 真机验证）")
                LabeledContent("Steam file_url 直链", value: "已接入")
                LabeledContent("Steam UGC 清单/CDN", value: "已接入（单样本端到端验证）")
                LabeledContent("补给站", value: "待核实接入")
            }

            Section("诊断") {
                Text("自动记录 Steam 连接、PICS、WebSocket 和错误阶段。日志保存在本机，最多约 1 MB；导出前会过滤常见令牌和密钥字段。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                if let logURL = SteamDiagnosticLog.shared.exportURL() {
                    ShareLink(item: logURL) {
                        Label("导出诊断日志", systemImage: "square.and.arrow.up")
                    }
                } else {
                    Label("日志文件暂不可用", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.secondary)
                }
                Button("清除诊断日志", role: .destructive) {
                    SteamDiagnosticLog.shared.clear()
                }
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
            reconcileCompletedTasksWithHistory()
        } catch {
            taskStoreError = error.localizedDescription
        }
    }

    /// Completed history is the source of truth for completed-download status.
    /// This also cleans orphaned records left by older app versions after history deletion.
    private func reconcileCompletedTasksWithHistory() {
        guard historyLoadError == nil else { return }
        let historyKeys = Set(downloadHistory.compactMap { entry -> String? in
            guard let appID = entry.appID, let publishedFileID = entry.publishedFileID else {
                return nil
            }
            return "\(appID):\(publishedFileID)"
        })
        let orphaned = downloadTasks.filter { record in
            guard record.status == .completed,
                  let appID = record.appID,
                  let publishedFileID = record.publishedFileID else {
                return false
            }
            return !historyKeys.contains("\(appID):\(publishedFileID)")
        }
        do {
            for record in orphaned {
                downloadTasks = try taskStore.removeCompleted(id: record.id)
            }
            taskStoreError = nil
        } catch {
            taskStoreError = error.localizedDescription
        }
    }

    private func deleteDownloadTask(_ record: DownloadTaskRecord) {
        do {
            downloadTasks = try taskStore.remove(id: record.id)
            taskStoreError = nil
            statusMessage = "已删除失败任务：\(record.title)"
        } catch {
            taskStoreError = error.localizedDescription
        }
    }

    private func retryDownloadTask(_ record: DownloadTaskRecord) {
        do {
            _ = try taskStore.transition(id: record.id, to: .queued)
            downloadTasks = try taskStore.load()
            taskStoreError = nil
            statusMessage = "已重新加入队列；执行时会重新查询条目并从头下载。"
            startQueueWorker()
        } catch {
            taskStoreError = error.localizedDescription
        }
    }

    @MainActor
    private func startQueueWorker() {
        guard activeDownloadTask == nil else { return }
        activeDownloadTask = Task {
            await drainDownloadQueue()
        }
    }

    @MainActor
    private func drainDownloadQueue() async {
        defer {
            activeTransferTask = nil
            isDownloading = false
            downloadProgress = nil
            activeDownloadTask = nil
            if let records = try? taskStore.load() {
                downloadTasks = records
            }
        }

        while !Task.isCancelled {
            let next: DownloadTaskRecord
            do {
                guard let queued = try taskStore.nextQueuedTask() else { break }
                next = queued
            } catch {
                taskStoreError = error.localizedDescription
                break
            }

            isDownloading = true
            downloadProgress = WorkshopDownloadProgress(phase: .resolvingItemDetails)
            statusMessage = "正在准备：\(next.title)"
            let transfer = Task {
                await executeQueuedTask(next)
            }
            activeTransferTask = transfer
            await transfer.value
            activeTransferTask = nil
            isDownloading = false
            downloadProgress = nil
            if taskStoreError != nil {
                statusMessage = "任务状态无法保存，队列已停止；检查存储后可重新尝试。"
                break
            }
        }
    }

    @MainActor
    private func executeQueuedTask(_ record: DownloadTaskRecord) async {
        do {
            _ = try taskStore.transition(id: record.id, to: .running)
            downloadTasks = try taskStore.load()
            taskStoreError = nil

            let appID: String
            let publishedFileID: String
            switch DownloadTaskSourceRouter.route(for: record.source) {
            case .steamAnonymous:
                guard let storedAppID = record.appID,
                      let storedPublishedFileID = record.publishedFileID else {
                    throw DownloadRetryError.invalidTask
                }
                appID = storedAppID
                publishedFileID = storedPublishedFileID
            case .unavailable(let source):
                throw DownloadRetryError.sourceUnavailable(source)
            }

            let item = try await steamClient.fetchDetails(
                appID: appID,
                publishedFileID: publishedFileID
            )
            try Task.checkCancellation()

            switch record.method {
            case .directFile:
                guard item.fileURL != nil else {
                    throw DownloadRetryError.directFileUnavailable
                }
                await downloadItem(item, taskID: record.id)
            case .steamPipe:
                guard item.manifestID != nil, item.consumerAppID != nil else {
                    throw DownloadRetryError.steamPipeUnavailable
                }
                await downloadWorkshopDepot(item, taskID: record.id)
            case .other:
                throw DownloadRetryError.unsupportedMethod
            }
        } catch {
            let wasCancelled = Task.isCancelled
                || error is CancellationError
                || (error as? URLError)?.code == .cancelled
            if wasCancelled {
                updateDownloadTask(record.id, status: .cancelled)
                statusMessage = "当前任务已取消；后续排队任务将继续。"
            } else {
                updateDownloadTask(record.id, status: .failed, errorMessage: error.localizedDescription)
                statusMessage = "任务失败：\(error.localizedDescription)"
            }
            downloadProgress = nil
        }
    }

    private func enqueueDownloadTask(
        for item: SteamWorkshopItemDetails,
        method: DownloadHistoryMethod
    ) {
        do {
            _ = try taskStore.enqueue(
                source: .steamAnonymous,
                sourceItemID: item.publishedFileID,
                title: item.title,
                appID: item.appID,
                publishedFileID: item.publishedFileID,
                method: method
            )
            downloadTasks = try taskStore.load()
            taskStoreError = nil
            statusMessage = isDownloading
                ? "已加入下载队列，当前任务完成后开始。"
                : "已加入下载队列，准备开始。"
            startQueueWorker()
        } catch {
            taskStoreError = error.localizedDescription
        }
    }

    private func updateDownloadTask(
        _ id: UUID,
        status: DownloadTaskStatus,
        errorMessage: String? = nil,
        failureKind: DownloadTaskFailureKind? = nil
    ) {
        do {
            _ = try taskStore.transition(
                id: id,
                to: status,
                errorMessage: errorMessage,
                failureKind: failureKind
            )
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

    private func deleteDownloadHistory(_ entry: DownloadHistoryEntry) {
        guard let documentsDirectory = try? FileManager.default.url(
            for: .documentDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: false
        ) else {
            historyLoadError = "无法访问应用下载目录，未删除历史记录。"
            return
        }

        do {
            downloadHistory = try historyStore.remove(
                id: entry.id,
                documentsDirectory: documentsDirectory
            )
            historyLoadError = nil
            reconcileCompletedTasksWithHistory()
            statusMessage = "已删除本地文件和下载记录：\(entry.title)"
        } catch {
            historyLoadError = error.localizedDescription
        }
    }

    private var normalizedPublishedFileID: String? {
        SteamWorkshopItemInput.publishedFileID(from: publishedFileID)
    }


    @MainActor
    private func searchWorkshop(reset: Bool) async {
        await searchWorkshop(page: reset ? 1 : browsePage + 1)
    }

    @MainActor
    private func searchWorkshop(page targetPage: Int) async {
        // The search field can still submit from the keyboard while a request is active.
        // Ignore overlapping requests so an older response cannot overwrite a newer query.
        guard !isBrowsing else { return }

        let normalizedAppID = appID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard UInt32(normalizedAppID) != nil, targetPage > 0 else {
            browseError = "AppID 或页码无效。"
            return
        }
        if targetPage == 1 {
            // Do not leave results from a previous query visible if the new search fails.
            browseItems = []
            browsePage = 1
            browseHasNextPage = false
        }
        isBrowsing = true
        browseError = nil
        defer { isBrowsing = false }
        do {
            let result = try await steamClient.searchWorkshop(
                appID: normalizedAppID,
                query: browseQuery.trimmingCharacters(in: .whitespacesAndNewlines),
                page: targetPage,
                sort: browseSort
            )
            // A page is a separate result set. Keep the server ranking intact.
            browseItems = result.items
            browsePage = result.page
            browseHasNextPage = result.hasNextPage
            if result.items.isEmpty {
                browseError = "这一页没有解析到公开条目。Steam 页面结构或网络响应可能已变化；可改用工坊链接或 ID 查询。"
            }
        } catch {
            browseError = "工坊搜索失败：\(error.localizedDescription)"
            SteamDiagnosticLog.shared.append("Workshop browse failed: \(SteamDiagnosticLog.describe(error)).")
        }
    }

    @MainActor
    private func lookupItem(preferredSummary: String? = nil) async {
        // Ignore secondary entry points (such as a result-row tap) while a lookup is active.
        guard !isLookingUp else { return }
        guard let normalizedID = normalizedPublishedFileID else {
            statusMessage = "请输入有效的 Steam 工坊条目 ID 或 steamcommunity.com 工坊链接。"
            return
        }
        publishedFileID = normalizedID
        isLookingUp = true
        itemDetails = nil
        downloadedURL = nil
        downloadedDepotURLs = []
        statusMessage = nil
        defer { isLookingUp = false }

        SteamDiagnosticLog.shared.append("Lookup: started for AppID=\(appID), PublishedFileID=\(publishedFileID).")
        do {
            itemDetails = try await steamClient.fetchDetails(
                appID: appID,
                publishedFileID: publishedFileID,
                preferredSummary: preferredSummary
            )
            SteamDiagnosticLog.shared.append("Lookup: Steam returned item details successfully.")
            if let details = itemDetails {
                let requestedAppID = UInt32(details.appID)
                let consumerAppID = details.consumerAppID
                let manifestID = details.manifestID
                SteamDiagnosticLog.shared.append(
                    "Workshop UGC mapping: requestedAppID=\(details.appID), consumerAppID=\(consumerAppID.map(String.init) ?? "missing"), appIDMatchesConsumer=\(requestedAppID != nil && requestedAppID == consumerAppID), hcontentFilePresent=\(details.hcontentFile != nil), manifestIDValid=\(manifestID != nil), directFileURLAvailable=\(details.fileURL != nil)."
                )
            }
            if !isDownloading {
                statusMessage = "查询成功。可直接下载，或加入等待队列。"
            }
        } catch {
            SteamDiagnosticLog.shared.append("Lookup: failed: \(SteamDiagnosticLog.describe(error)).")
            statusMessage = error.localizedDescription
        }
    }

    @MainActor
    private func startWorkshopDepotDownload(_ item: SteamWorkshopItemDetails) {
        enqueueDownloadTask(for: item, method: .steamPipe)
    }

    @MainActor
    private func downloadWorkshopDepot(
        _ item: SteamWorkshopItemDetails,
        taskID: UUID
    ) async {
        guard let consumerAppID = item.consumerAppID,
              let manifestID = item.manifestID else {
            updateDownloadTask(taskID, status: .failed, errorMessage: "Steam 返回的 UGC 标识不完整。")
            statusMessage = "Steam 返回的 UGC 标识不完整，无法开始下载。"
            return
        }

        let requestedAppID = UInt32(item.appID)
        let appIDMatchesConsumer = requestedAppID != nil && requestedAppID == consumerAppID
        SteamDiagnosticLog.shared.append(
            "SteamPipe task: starting PublishedFileID=\(item.publishedFileID), requestedAppID=\(item.appID), consumerAppID=\(consumerAppID), appIDMatchesConsumer=\(appIDMatchesConsumer), manifestID=\(manifestID)."
        )
        downloadProgress = WorkshopDownloadProgress(phase: .resolvingWorkshopDepot)
        downloadedURL = nil
        downloadedDepotURLs = []
        do {
            SteamDiagnosticLog.shared.append("SteamPipe task: resolving Workshop depot through public AppInfo.")
            let resolvedWorkshopDepotID = try await SteamCMAnonymousClient()
                .requestWorkshopDepotID(appID: consumerAppID)
            let workshopDepotID = resolvedWorkshopDepotID ?? consumerAppID
            SteamDiagnosticLog.shared.append(
                "SteamPipe UGC request mapping: requestedAppID=\(item.appID), consumerAppID=\(consumerAppID), resolvedWorkshopDepotID=\(resolvedWorkshopDepotID.map(String.init) ?? "fallback"), effectiveDepotID=\(workshopDepotID), manifestID=\(manifestID), appIDMatchesConsumer=\(appIDMatchesConsumer), depotMatchesConsumer=\(workshopDepotID == consumerAppID)."
            )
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

            let outputDirectoryName = WorkshopOutputDirectoryName.make(
                title: item.title,
                publishedFileID: item.publishedFileID
            )
            var itemDirectory = downloadsDirectory.appendingPathComponent(
                outputDirectoryName,
                isDirectory: true
            )
            if FileManager.default.fileExists(atPath: itemDirectory.path) {
                itemDirectory = downloadsDirectory.appendingPathComponent(
                    "\(outputDirectoryName)-\(UUID().uuidString)",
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
                statusMessage = "SteamPipe 下载完成，已保存 \(urls.count) 个文件。目录：Downloads/\(itemDirectory.lastPathComponent)"
            }
            updateDownloadTask(taskID, status: .completed)
        } catch {
            SteamDiagnosticLog.shared.append("SteamPipe task: failed: \(SteamDiagnosticLog.describe(error)).")
            let wasCancelled = Task.isCancelled
                || error is CancellationError
                || (error as? URLError)?.code == .cancelled
            if wasCancelled {
                updateDownloadTask(taskID, status: .cancelled)
                downloadProgress = nil
                statusMessage = "当前任务已取消；后续排队任务将继续。"
            } else {
                let failureKind: DownloadTaskFailureKind? = (error as? SteamCMProtocolError)?.isManifestAccessDenied == true
                    ? .steamAuthorizationDenied
                    : nil
                updateDownloadTask(
                    taskID,
                    status: .failed,
                    errorMessage: error.localizedDescription,
                    failureKind: failureKind
                )
                downloadProgress = nil
                statusMessage = "SteamPipe 下载失败：\(error.localizedDescription)"
            }
        }
    }

    @MainActor
    private func startDirectDownload(_ item: SteamWorkshopItemDetails) {
        enqueueDownloadTask(for: item, method: .directFile)
    }

    @MainActor
    private func downloadItem(
        _ item: SteamWorkshopItemDetails,
        taskID: UUID
    ) async {
        guard let remoteURL = item.fileURL else {
            updateDownloadTask(taskID, status: .failed, errorMessage: "Steam 未返回可用的直接下载地址。")
            downloadProgress = nil
            statusMessage = "Steam 未返回可用的直接下载地址。"
            return
        }

        downloadProgress = WorkshopDownloadProgress(phase: .downloadingDirectFile)
        downloadedURL = nil
        downloadedDepotURLs = []
        do {
            let outputDirectoryName = WorkshopOutputDirectoryName.make(
                title: item.title,
                publishedFileID: item.publishedFileID
            )
            let savedURL = try await downloadManager.download(
                from: remoteURL,
                suggestedFileName: item.fileName,
                outputDirectoryName: outputDirectoryName,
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
                statusMessage = "下载完成，文件已保存到 Documents/Downloads/\(outputDirectoryName)/。"
            }
            updateDownloadTask(taskID, status: .completed)
        } catch {
            SteamDiagnosticLog.shared.append("Direct download task: failed: \(SteamDiagnosticLog.describe(error)).")
            let wasCancelled = Task.isCancelled
                || error is CancellationError
                || (error as? URLError)?.code == .cancelled
            if wasCancelled {
                updateDownloadTask(taskID, status: .cancelled)
                downloadProgress = nil
                statusMessage = "当前任务已取消；后续排队任务将继续。"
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
    case sourceUnavailable(WorkshopSourceKind)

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
        case .sourceUnavailable(let source):
            return "\(source.displayName) 数据源尚未接入下载执行器；任务未发送给 Steam。"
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
