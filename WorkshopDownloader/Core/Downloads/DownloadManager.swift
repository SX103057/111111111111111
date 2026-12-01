import Foundation

enum WorkshopDownloadPhase: Equatable, Sendable {
    case resolvingWorkshopDepot
    case requestingManifestAuthorization
    case downloadingManifest
    case requestingDepotKey
    case decryptingManifest
    case downloadingChunks
    case downloadingDirectFile
    case assemblingFiles
    case completed

    var title: String {
        switch self {
        case .resolvingWorkshopDepot: return "正在读取 Steam Workshop depot 配置"
        case .requestingManifestAuthorization: return "正在请求 Steam 下载授权"
        case .downloadingManifest: return "正在获取下载清单"
        case .requestingDepotKey: return "正在请求内容解密密钥"
        case .decryptingManifest: return "正在处理文件清单"
        case .downloadingChunks: return "正在下载并校验数据块"
        case .downloadingDirectFile: return "正在下载文件"
        case .assemblingFiles: return "正在组装文件并验证 SHA-1"
        case .completed: return "下载完成"
        }
    }
}

struct WorkshopDownloadProgress: Equatable, Sendable {
    let phase: WorkshopDownloadPhase
    var completedUnits: Int = 0
    var totalUnits: Int = 0
    var bytesReceived: Int64 = 0
    var expectedBytes: Int64?

    var fractionCompleted: Double? {
        if phase == .completed { return 1 }
        if phase == .assemblingFiles { return nil }
        if phase == .downloadingDirectFile {
            guard let expectedBytes, expectedBytes > 0 else { return nil }
            return min(1, max(0, Double(bytesReceived) / Double(expectedBytes)))
        }
        guard totalUnits > 0 else { return nil }
        return min(1, max(0, Double(completedUnits) / Double(totalUnits)))
    }

    var detail: String {
        switch phase {
        case .downloadingChunks:
            return totalUnits > 0
                ? "已完成 \(completedUnits) / \(totalUnits) 个数据块"
                : "清单中没有需要下载的数据块"
        case .downloadingDirectFile:
            let received = ByteCountFormatter.string(fromByteCount: bytesReceived, countStyle: .file)
            if let expectedBytes, expectedBytes > 0 {
                let expected = ByteCountFormatter.string(fromByteCount: expectedBytes, countStyle: .file)
                return "已接收 \(received) / \(expected)"
            }
            return "已接收 \(received)；服务器未提供总大小"
        case .assemblingFiles:
            return "正在安全组装并校验 \(totalUnits) 个文件；此阶段显示处理状态而非估算百分比"
        case .completed:
            return "所有文件已完成校验并保存"
        default:
            return phase.title
        }
    }
}

enum DirectDownloadError: Error, LocalizedError {
    case sizeLimitExceeded(maximumBytes: Int64)

    var errorDescription: String? {
        switch self {
        case .sizeLimitExceeded(let maximumBytes):
            return "Direct download exceeded the \(maximumBytes)-byte limit"
        }
    }
}

private final class DownloadProgressDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let handler: @MainActor @Sendable (Int64, Int64?) -> Void
    private let fileManager: FileManager
    private let downloadsDirectory: URL
    private let suggestedFileName: String?
    private let fallbackFileName: String
    private let maximumBytes: Int64
    private let lock = NSLock()

    private var continuation: CheckedContinuation<URL, Error>?
    private var completedResult: Result<URL, Error>?
    private var completedFileURL: URL?
    private var storedError: Error?

    init(
        fileManager: FileManager,
        downloadsDirectory: URL,
        suggestedFileName: String?,
        fallbackFileName: String,
        maximumBytes: Int64,
        handler: @escaping @MainActor @Sendable (Int64, Int64?) -> Void
    ) {
        self.fileManager = fileManager
        self.downloadsDirectory = downloadsDirectory
        self.suggestedFileName = suggestedFileName
        self.fallbackFileName = fallbackFileName
        self.maximumBytes = maximumBytes
        self.handler = handler
        super.init()
    }

    func install(_ continuation: CheckedContinuation<URL, Error>) {
        lock.lock()
        let result = completedResult
        if result != nil {
            completedResult = nil
        } else {
            self.continuation = continuation
        }
        lock.unlock()

        // The task may finish (including cancellation) before the continuation is installed.
        // Deliver a saved result now rather than losing the callback and suspending forever.
        if let result {
            continuation.resume(with: result)
        }
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        let expected = totalBytesExpectedToWrite > 0 ? totalBytesExpectedToWrite : nil
        if totalBytesWritten > maximumBytes || (expected.map { $0 > maximumBytes } ?? false) {
            lock.lock()
            if storedError == nil {
                storedError = DirectDownloadError.sizeLimitExceeded(maximumBytes: maximumBytes)
            }
            lock.unlock()
            downloadTask.cancel()
            return
        }
        Task { @MainActor [handler] in
            handler(totalBytesWritten, expected)
        }
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        do {
            guard let httpResponse = downloadTask.response as? HTTPURLResponse else {
                throw WorkshopSourceError.invalidResponse
            }
            guard (200..<300).contains(httpResponse.statusCode) else {
                throw WorkshopSourceError.httpStatus(httpResponse.statusCode)
            }

            // Delegate progress callbacks are best-effort; verify the completed temporary file too.
            let attributes = try fileManager.attributesOfItem(atPath: location.path)
            guard let fileSize = attributes[.size] as? NSNumber, fileSize.int64Value >= 0 else {
                throw WorkshopSourceError.invalidResponse
            }
            guard fileSize.int64Value <= maximumBytes else {
                throw DirectDownloadError.sizeLimitExceeded(maximumBytes: maximumBytes)
            }

            try fileManager.createDirectory(
                at: downloadsDirectory,
                withIntermediateDirectories: true
            )

            let candidateName = suggestedFileName
                ?? httpResponse.suggestedFilename
                ?? fallbackFileName
            let safeName = URL(fileURLWithPath: candidateName)
                .lastPathComponent
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let finalName = safeName.isEmpty ? UUID().uuidString : safeName
            let destinationURL = Self.uniqueDestination(
                for: finalName,
                in: downloadsDirectory,
                fileManager: fileManager
            )

            try fileManager.moveItem(at: location, to: destinationURL)

            lock.lock()
            completedFileURL = destinationURL
            lock.unlock()
        } catch {
            try? fileManager.removeItem(at: location)
            lock.lock()
            if storedError == nil { storedError = error }
            lock.unlock()
        }
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didCompleteWithError error: Error?
    ) {
        lock.lock()
        let fileURL = completedFileURL
        completedFileURL = nil
        let failure = storedError ?? error
        storedError = nil
        lock.unlock()

        let result: Result<URL, Error>
        if let failure {
            if let fileURL {
                try? fileManager.removeItem(at: fileURL)
            }
            result = .failure(failure)
        } else if let fileURL {
            result = .success(fileURL)
        } else {
            result = .failure(WorkshopSourceError.invalidResponse)
        }

        lock.lock()
        let continuation = self.continuation
        self.continuation = nil
        if continuation == nil {
            completedResult = result
        }
        lock.unlock()

        continuation?.resume(with: result)
    }

    private static func uniqueDestination(
        for fileName: String,
        in directory: URL,
        fileManager: FileManager
    ) -> URL {
        var candidate = directory.appendingPathComponent(fileName)
        guard fileManager.fileExists(atPath: candidate.path) else {
            return candidate
        }

        let baseName = candidate.deletingPathExtension().lastPathComponent
        let fileExtension = candidate.pathExtension
        let uniqueName = fileExtension.isEmpty
            ? "\(baseName)-\(UUID().uuidString)"
            : "\(baseName)-\(UUID().uuidString).\(fileExtension)"
        candidate = directory.appendingPathComponent(uniqueName)
        return candidate
    }
}

struct DownloadManager {
    private let session: URLSession
    private let fileManager: FileManager
    private let maximumDirectDownloadBytes: Int64

    init(
        session: URLSession = .shared,
        fileManager: FileManager = .default,
        maximumDirectDownloadBytes: Int64 = 256 * 1024 * 1024
    ) {
        self.session = session
        self.fileManager = fileManager
        self.maximumDirectDownloadBytes = max(0, maximumDirectDownloadBytes)
    }

    /// Downloads a resolved file URL into the app's Documents/Downloads directory.
    /// This method does not bypass source authentication, access controls, or rate limits.
    func download(
        from remoteURL: URL,
        suggestedFileName: String? = nil,
        progress: (@MainActor @Sendable (WorkshopDownloadProgress) -> Void)? = nil
    ) async throws -> URL {
        try Task.checkCancellation()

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

        let progressDelegate = DownloadProgressDelegate(
            fileManager: fileManager,
            downloadsDirectory: downloadsDirectory,
            suggestedFileName: suggestedFileName,
            fallbackFileName: remoteURL.lastPathComponent,
            maximumBytes: maximumDirectDownloadBytes
        ) { received, expected in
            progress?(.init(
                phase: .downloadingDirectFile,
                bytesReceived: received,
                expectedBytes: expected
            ))
        }

        // Keep the task-specific delegate alive until the completion continuation resolves.
        defer { withExtendedLifetime(progressDelegate) {} }

        let task = session.downloadTask(with: URLRequest(url: remoteURL))
        task.delegate = progressDelegate

        let destinationURL = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                progressDelegate.install(continuation)
                task.resume()
            }
        } onCancel: {
            task.cancel()
        }

        do {
            try Task.checkCancellation()
            await progress?(.init(
                phase: .completed,
                completedUnits: 1,
                totalUnits: 1
            ))
            return destinationURL
        } catch {
            try? fileManager.removeItem(at: destinationURL)
            throw error
        }
    }
}
