import Foundation

struct DownloadManager {
    private let session: URLSession
    private let fileManager: FileManager

    init(session: URLSession = .shared, fileManager: FileManager = .default) {
        self.session = session
        self.fileManager = fileManager
    }

    /// Downloads a resolved file URL into the app's Documents/Downloads directory.
    /// This method does not bypass source authentication, access controls, or rate limits.
    func download(from remoteURL: URL, suggestedFileName: String? = nil) async throws -> URL {
        let request = URLRequest(url: remoteURL)
        let (temporaryURL, response) = try await session.download(for: request)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw WorkshopSourceError.invalidResponse
        }
        guard (200..<300).contains(httpResponse.statusCode) else {
            throw WorkshopSourceError.httpStatus(httpResponse.statusCode)
        }

        let documentsDirectory = try fileManager.url(
            for: .documentDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        let downloadsDirectory = documentsDirectory.appendingPathComponent("Downloads", isDirectory: true)

        try fileManager.createDirectory(
            at: downloadsDirectory,
            withIntermediateDirectories: true
        )

        let candidateName = suggestedFileName
            ?? response.suggestedFilename
            ?? remoteURL.lastPathComponent
        let safeName = URL(fileURLWithPath: candidateName)
            .lastPathComponent
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = safeName.isEmpty ? UUID().uuidString : safeName

        var destinationURL = downloadsDirectory.appendingPathComponent(finalName)
        if fileManager.fileExists(atPath: destinationURL.path) {
            let name = destinationURL.deletingPathExtension().lastPathComponent
            let ext = destinationURL.pathExtension
            let uniqueName = ext.isEmpty
                ? "\(name)-\(UUID().uuidString)"
                : "\(name)-\(UUID().uuidString).\(ext)"
            destinationURL = downloadsDirectory.appendingPathComponent(uniqueName)
        }

        try fileManager.moveItem(at: temporaryURL, to: destinationURL)
        return destinationURL
    }
}
