import Foundation

struct DownloadTaskExecutionResult {
    let fileURLs: [URL]
    let method: DownloadHistoryMethod
    let statusMessage: String
}

enum DownloadTaskExecutionError: LocalizedError {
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

/// Owns source-specific resolution, transfer, and completed-history persistence.
/// The UI supplies only a progress callback and consumes the resulting file URLs.
@MainActor
struct DownloadTaskExecutor {
    private let steamClient: SteamWorkshopClient
    private let downloadManager: DownloadManager
    private let historyStore: DownloadHistoryStore
    private let fileManager: FileManager

    init(
        steamClient: SteamWorkshopClient = SteamWorkshopClient(),
        downloadManager: DownloadManager = DownloadManager(),
        historyStore: DownloadHistoryStore = DownloadHistoryStore(),
        fileManager: FileManager = .default
    ) {
        self.steamClient = steamClient
        self.downloadManager = downloadManager
        self.historyStore = historyStore
        self.fileManager = fileManager
    }

    func execute(
        _ record: DownloadTaskRecord,
        progress: @escaping @MainActor @Sendable (WorkshopDownloadProgress) -> Void
    ) async throws -> DownloadTaskExecutionResult {
        let appID: String
        let publishedFileID: String
        switch DownloadTaskSourceRouter.route(for: record.source) {
        case .steamAnonymous:
            guard let storedAppID = record.appID,
                  let storedPublishedFileID = record.publishedFileID,
                  record.sourceItemID == storedPublishedFileID else {
                throw DownloadTaskExecutionError.invalidTask
            }
            appID = storedAppID
            publishedFileID = storedPublishedFileID
        case .unavailable(let source):
            throw DownloadTaskExecutionError.sourceUnavailable(source)
        }

        progress(.init(phase: .resolvingItemDetails))
        let item = try await steamClient.fetchDetails(
            appID: appID,
            publishedFileID: publishedFileID
        )
        try Task.checkCancellation()

        let fileURLs: [URL]
        let completionMessage: String
        switch record.method {
        case .directFile:
            guard let remoteURL = item.fileURL else {
                throw DownloadTaskExecutionError.directFileUnavailable
            }
            progress(.init(phase: .downloadingDirectFile))
            let outputDirectoryName = WorkshopOutputDirectoryName.make(
                title: item.title,
                publishedFileID: item.publishedFileID
            )
            let savedURL = try await downloadManager.download(
                from: remoteURL,
                suggestedFileName: item.fileName,
                outputDirectoryName: outputDirectoryName,
                progress: progress
            )
            try Task.checkCancellation()
            fileURLs = [savedURL]
            completionMessage = "下载完成，文件已保存到 Documents/Downloads/\(outputDirectoryName)/。"

        case .steamPipe:
            guard let consumerAppID = item.consumerAppID,
                  let manifestID = item.manifestID else {
                throw DownloadTaskExecutionError.steamPipeUnavailable
            }

            let requestedAppID = UInt32(item.appID)
            let appIDMatchesConsumer = requestedAppID != nil && requestedAppID == consumerAppID
            SteamDiagnosticLog.shared.append(
                "SteamPipe task: starting PublishedFileID=\(item.publishedFileID), requestedAppID=\(item.appID), consumerAppID=\(consumerAppID), appIDMatchesConsumer=\(appIDMatchesConsumer), manifestID=\(manifestID)."
            )
            progress(.init(phase: .resolvingWorkshopDepot))
            SteamDiagnosticLog.shared.append("SteamPipe task: resolving Workshop depot through public AppInfo.")
            let resolvedWorkshopDepotID = try await SteamCMAnonymousClient()
                .requestWorkshopDepotID(appID: consumerAppID)
            try Task.checkCancellation()
            let workshopDepotID = resolvedWorkshopDepotID ?? consumerAppID
            SteamDiagnosticLog.shared.append(
                "SteamPipe UGC request mapping: requestedAppID=\(item.appID), consumerAppID=\(consumerAppID), resolvedWorkshopDepotID=\(resolvedWorkshopDepotID.map(String.init) ?? "fallback"), effectiveDepotID=\(workshopDepotID), manifestID=\(manifestID), appIDMatchesConsumer=\(appIDMatchesConsumer), depotMatchesConsumer=\(workshopDepotID == consumerAppID)."
            )

            let documentsDirectory = try fileManager.url(
                for: .documentDirectory,
                in: .userDomainMask,
                appropriateFor: nil,
                create: true
            )
            let downloadsDirectory = documentsDirectory.appendingPathComponent(
                "Downloads",
                isDirectory: true
            )
            try fileManager.createDirectory(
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
            if fileManager.fileExists(atPath: itemDirectory.path) {
                itemDirectory = downloadsDirectory.appendingPathComponent(
                    "\(outputDirectoryName)-\(UUID().uuidString)",
                    isDirectory: true
                )
            }

            fileURLs = try await SteamContentDirectoryClient().downloadAndSaveDepot(
                appID: consumerAppID,
                depotID: workshopDepotID,
                manifestID: manifestID,
                to: itemDirectory,
                progress: progress
            )
            try Task.checkCancellation()
            completionMessage = "SteamPipe 下载完成，已保存 \(fileURLs.count) 个文件。目录：Downloads/\(itemDirectory.lastPathComponent)"

        case .other:
            throw DownloadTaskExecutionError.unsupportedMethod
        }

        let historyWarning = recordCompletedDownload(for: item, method: record.method, fileURLs: fileURLs)
        let statusMessage: String
        if let historyWarning {
            let prefix = record.method == .steamPipe ? "SteamPipe 下载完成" : "下载完成"
            statusMessage = "\(prefix)，但历史记录保存失败：\(historyWarning)"
        } else {
            statusMessage = completionMessage
        }

        return DownloadTaskExecutionResult(
            fileURLs: fileURLs,
            method: record.method,
            statusMessage: statusMessage
        )
    }

    private func recordCompletedDownload(
        for item: SteamWorkshopItemDetails,
        method: DownloadHistoryMethod,
        fileURLs: [URL]
    ) -> String? {
        do {
            let documentsDirectory = try fileManager.url(
                for: .documentDirectory,
                in: .userDomainMask,
                appropriateFor: nil,
                create: true
            )
            _ = try historyStore.record(
                source: .steamAnonymous,
                sourceItemID: item.publishedFileID,
                title: item.title,
                appID: item.appID,
                publishedFileID: item.publishedFileID,
                method: method,
                fileURLs: fileURLs,
                documentsDirectory: documentsDirectory
            )
            return nil
        } catch {
            return error.localizedDescription
        }
    }
}
