import Foundation

/// Executes tasks authorized by a Supply Station descriptor.
/// Steam anonymous tasks remain isolated in SteamAnonymousDownloadTaskHandler.
@MainActor
struct SupplyStationDownloadTaskHandler: DownloadTaskSourceHandler {
    let sourceKind: WorkshopSourceKind = .supplyStation
    private let apiClient: SupplyStationAPIClient
    private let downloadManager: DownloadManager
    private let historyStore: DownloadHistoryStore
    private let fileManager: FileManager
    private let cdnSessionConfiguration: URLSessionConfiguration?

    init(
        apiClient: SupplyStationAPIClient = SupplyStationAPIClient(),
        downloadManager: DownloadManager = DownloadManager(),
        historyStore: DownloadHistoryStore = DownloadHistoryStore(),
        fileManager: FileManager = .default,
        cdnSessionConfiguration: URLSessionConfiguration? = nil
    ) {
        self.apiClient = apiClient
        self.downloadManager = downloadManager
        self.historyStore = historyStore
        self.fileManager = fileManager
        self.cdnSessionConfiguration = cdnSessionConfiguration
    }

    func execute(
        _ record: DownloadTaskRecord,
        progress: @escaping @MainActor @Sendable (WorkshopDownloadProgress) -> Void
    ) async throws -> DownloadTaskExecutionResult {
        let identity = try Self.validatedIdentity(for: record)
        try historyStore.ensureCanRecord()
        let appIDString = String(identity.appID)
        let appID = identity.appID
        let publishedFileID = identity.publishedFileID

        SteamDiagnosticLog.shared.append(
            "Supply Station download: started, appID=\(appID), publishedFileID=\(publishedFileID)."
        )
        try Task.checkCancellation()
        progress(.init(phase: .resolvingItemDetails))
        let descriptor: ValidatedSupplyStationDescriptor
        do {
            descriptor = try await apiClient.fetchDescriptor(
                appID: appID,
                publishedFileID: publishedFileID
            )
            let suppliedEndpointCount = descriptor.source.endpoints.count
            let usableEndpointCount = descriptor.endpoints.count
            let rejectedEndpointCount = max(0, suppliedEndpointCount - usableEndpointCount)
            SteamDiagnosticLog.shared.append(
                "Supply Station descriptor: validated, mode=\(descriptor.mode == .direct ? "DIRECT" : "UGC"), endpoints=\(suppliedEndpointCount), usableHTTPS=\(usableEndpointCount), rejected=\(rejectedEndpointCount)."
            )
        } catch {
            let safeReason: String
            if let descriptorError = error as? SupplyStationDescriptorError {
                safeReason = descriptorError.localizedDescription
            } else {
                safeReason = String(describing: type(of: error))
            }
            SteamDiagnosticLog.shared.append(
                "Supply Station descriptor: failed, appID=\(appID), publishedFileID=\(publishedFileID), reason=\(safeReason)."
            )
            throw error
        }
        try Task.checkCancellation()

        let title = descriptor.source.title.isEmpty ? record.title : descriptor.source.title
        let outputDirectoryName = try uniqueOutputDirectoryName(
            title: title,
            publishedFileID: publishedFileID
        )
        let documentsDirectory = try fileManager.url(
            for: .documentDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )

        let fileURLs: [URL]
        let method: DownloadHistoryMethod
        let completionMessage: String

        switch descriptor.mode {
        case .direct:
            guard let remoteURL = descriptor.directURL else {
                throw DownloadTaskExecutionError.directFileUnavailable
            }
            method = .directFile
            progress(.init(phase: .downloadingDirectFile))
            let savedURL: URL
            do {
                savedURL = try await downloadManager.download(
                    from: remoteURL,
                    suggestedFileName: descriptor.source.fileName,
                    outputDirectoryName: outputDirectoryName,
                    expectedFileSizeBytes: descriptor.source.fileSizeBytes,
                    redirectPolicy: .sameOriginHTTPS,
                    progress: progress
                )
            } catch {
                removeEmptyOutputDirectory(named: outputDirectoryName)
                throw error
            }
            fileURLs = [savedURL]
            completionMessage = "补给站直链下载完成，文件已保存到 Downloads/\(outputDirectoryName)/。"

        case .ugc:
            guard let depotID = descriptor.depotID,
                  let manifestID = descriptor.manifestID else {
                throw DownloadTaskExecutionError.steamPipeUnavailable
            }
            method = .steamPipe
            let selection = SupplyStationDownloadSelection(
                appID: appID,
                publishedFileID: publishedFileID,
                gameBranch: nil,
                selectedManifestID: manifestID
            )
            let session = try SupplyStationDownloadSession(
                descriptor: descriptor,
                selection: selection,
                apiClient: apiClient,
                cdnSessionConfiguration: cdnSessionConfiguration
            )
            let resourceSource = try await session.makeResourceSource()
            try Task.checkCancellation()
            let outputDirectory = try createOutputDirectory(named: outputDirectoryName)
            progress(.init(phase: .resolvingWorkshopDepot))
            do {
                fileURLs = try await SteamContentDirectoryClient().downloadAndSaveDepot(
                    appID: appID,
                    depotID: depotID,
                    manifestID: manifestID,
                    to: outputDirectory,
                    resourceSource: resourceSource,
                    progress: progress
                )
            } catch {
                try? fileManager.removeItem(at: outputDirectory)
                throw error
            }
            completionMessage = "补给站 UGC 下载完成，已保存 \(fileURLs.count) 个文件。目录：Downloads/\(outputDirectoryName)"

        }

        let historyWarning: String?
        do {
            _ = try historyStore.record(
                source: .supplyStation,
                sourceItemID: publishedFileID,
                title: title,
                version: DownloadHistoryRevisionToken.supplyStation(
                    contentVersion: descriptor.source.contentVersion,
                    manifestID: descriptor.manifestID,
                    versionID: descriptor.source.versionID
                ),
                appID: appIDString,
                publishedFileID: publishedFileID,
                method: method,
                fileURLs: fileURLs,
                documentsDirectory: documentsDirectory
            )
            historyWarning = nil
        } catch {
            historyWarning = error.localizedDescription
        }

        let statusMessage: String
        if let historyWarning {
            statusMessage = "\(completionMessage)，但历史记录保存失败：\(historyWarning)"
        } else {
            statusMessage = completionMessage
        }
        return DownloadTaskExecutionResult(
            fileURLs: fileURLs,
            method: method,
            statusMessage: statusMessage
        )
    }

    /// A Supply Station task may use .other as an auto mode: the descriptor decides UGC vs DIRECT.
    /// This method validates only stable task identity and performs no network requests.
    nonisolated static func validatedIdentity(
        for record: DownloadTaskRecord
    ) throws -> (appID: UInt32, publishedFileID: String) {
        guard record.source == .supplyStation,
              let appIDString = record.appID,
              let appID = UInt32(appIDString), appID > 0,
              let publishedFileID = record.publishedFileID,
              SupplyStationDescriptor.isPositiveDecimal(publishedFileID),
              record.sourceItemID == publishedFileID else {
            throw DownloadTaskExecutionError.invalidTask
        }
        return (appID, publishedFileID)
    }

    private func uniqueOutputDirectoryName(
        title: String,
        publishedFileID: String
    ) throws -> String {
        let base = WorkshopOutputDirectoryName.make(
            title: title,
            publishedFileID: publishedFileID
        )
        let documents = try fileManager.url(
            for: .documentDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        let downloads = documents.appendingPathComponent("Downloads", isDirectory: true)
        try fileManager.createDirectory(at: downloads, withIntermediateDirectories: true)
        let candidate = downloads.appendingPathComponent(base, isDirectory: true)
        guard fileManager.fileExists(atPath: candidate.path) else { return base }
        return "\(base)-\(UUID().uuidString)"
    }

    private func removeEmptyOutputDirectory(named name: String) {
        guard let documents = try? fileManager.url(
            for: .documentDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: false
        ) else {
            return
        }
        let downloads = documents.appendingPathComponent("Downloads", isDirectory: true)
        let directory = downloads.appendingPathComponent(name, isDirectory: true)
        guard let entries = try? fileManager.contentsOfDirectory(atPath: directory.path),
              entries.isEmpty else {
            return
        }
        try? fileManager.removeItem(at: directory)
    }

    private func createOutputDirectory(named name: String) throws -> URL {
        let documents = try fileManager.url(
            for: .documentDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        let downloads = documents.appendingPathComponent("Downloads", isDirectory: true)
        try fileManager.createDirectory(at: downloads, withIntermediateDirectories: true)
        let output = downloads.appendingPathComponent(name, isDirectory: true)
        try fileManager.createDirectory(at: output, withIntermediateDirectories: false)
        return output
    }
}
