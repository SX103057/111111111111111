import Foundation

@main
enum ManifestParserSmokeTests {
    static func main() async throws {
        try testValidManifestAndUnknownFields()
        try testUnsafePathsAreRejected()
        try testTruncatedManifestIsRejected()
        try testCDNManifestCandidateURLs()
        try testCDNDirectoryResponseDecoding()
        try testManifestZIPStoredAndDeflated()
        try testManifestZIPRejectsCorruptCRC()
        try testManifestZIPRejectsMultipleEntries()
        print("SteamDepotManifestParser, CDN directory selection, URL builder and ZIP archive: 8 smoke tests passed")

        if CommandLine.arguments.contains("--live-directory-probe") {
            try await runLiveDirectoryProbe()
        }
        if CommandLine.arguments.contains("--live-workshop-manifest-probe") {
            try await runLiveWorkshopManifestProbe()
        }
    }

    private static func testValidManifestAndUnknownFields() throws {
        let chunkID = (0..<20).map { UInt8($0) }
        let chunk = fieldBytes(1, chunkID)
            + fieldFixed32(2, 0x12345678)
            + fieldVarint(3, 0)
            + fieldVarint(4, 4)
            + fieldVarint(5, 4)

        let fileSHA = [UInt8](repeating: 0xAB, count: 20)
        let firstFile = fieldBytes(1, Array("folder/mod.bin".utf8))
            + fieldVarint(2, 4)
            + fieldVarint(3, 0)
            + fieldBytes(5, fileSHA)
            + fieldBytes(6, chunk)

        let secondFile = fieldBytes(1, Array("copy/mod.bin".utf8))
            + fieldVarint(2, 4)
            + fieldVarint(3, 0)
            + fieldBytes(5, fileSHA)
            + fieldBytes(6, chunk)

        let payload = fieldBytes(1, firstFile)
            + fieldBytes(1, secondFile)
            // Unknown field 99, varint wire type. A forward-compatible parser must skip it.
            + fieldVarint(99, 7)

        let metadata = fieldVarint(1, 123)
            + fieldVarint(2, 987654321)
            + fieldVarint(3, 1700000000)
            + fieldVarint(4, 0)
            + fieldVarint(8, 0)

        var container: [UInt8] = []
        appendSection(magic: 0x71F617D0, bytes: payload, to: &container)
        appendSection(magic: 0x1F4812BE, bytes: metadata, to: &container)
        appendSection(magic: 0x1B81B817, bytes: [0x01, 0x02], to: &container)
        appendUInt32LE(0x32C415AB, to: &container)

        let manifest = try SteamDepotManifestParser.parse(Data(container))
        precondition(manifest.depotID == 123)
        precondition(manifest.manifestID == 987654321)
        precondition(manifest.files.count == 2)
        precondition(manifest.uniqueChunks.count == 1)
        precondition(manifest.files[0].chunks[0].idHex == "000102030405060708090A0B0C0D0E0F10111213")
        let safePath = try manifest.files[0].safeRelativePath()
        precondition(safePath == "folder/mod.bin")
    }

    private static func testUnsafePathsAreRejected() throws {
        let chunkID = Data(repeating: 0x01, count: 20)
        let file = SteamDepotManifestFile(
            path: "../outside.txt",
            size: 0,
            flags: 0,
            contentSHA1: Data(),
            linkTarget: nil,
            chunks: []
        )
        do {
            _ = try file.safeRelativePath()
            preconditionFailure("path traversal was not rejected")
        } catch SteamDepotManifestError.unsafePath(_) {
            // Expected.
        }

        let absolute = SteamDepotManifestFile(
            path: "/absolute/file.txt",
            size: 0,
            flags: 0,
            contentSHA1: Data(),
            linkTarget: nil,
            chunks: []
        )
        do {
            _ = try absolute.safeRelativePath()
            preconditionFailure("absolute path was not rejected")
        } catch SteamDepotManifestError.unsafePath {
            // Expected.
        }

        precondition(chunkID.count == 20)
    }



    private static func testManifestZIPStoredAndDeflated() throws {
        let storedBase64 = "UEsDBBQAAAAAAEIpgV3Dk2G3HAAAABwAAAAMAAAAbWFuaWZlc3QuYmluc3RlYW0tZGVwb3QtbWFuaWZlc3QtcGF5bG9hZFBLAQIUAxQAAAAAAEIpgV3Dk2G3HAAAABwAAAAMAAAAAAAAAAAAAACAAQAAAABtYW5pZmVzdC5iaW5QSwUGAAAAAAEAAQA6AAAARgAAAAAA"
        let deflatedBase64 = "UEsDBBQAAAAIAEIpgV3Dk2G3HgAAABwAAAAMAAAAbWFuaWZlc3QuYmluKy5JTczVTUktyC/RzU3My0xLLS7RLUiszMlPTAEAUEsBAhQDFAAAAAgAQimBXcOTYbceAAAAHAAAAAwAAAAAAAAAAAAAAIABAAAAAG1hbmlmZXN0LmJpblBLBQYAAAAAAQABADoAAABIAAAAAAA="
        guard
            let stored = Data(base64Encoded: storedBase64),
            let deflated = Data(base64Encoded: deflatedBase64)
        else {
            preconditionFailure("ZIP test fixtures are invalid base64")
        }

        let expected = Data("steam-depot-manifest-payload".utf8)
        let storedOutput = try SteamDepotManifestArchive.extractSinglePayload(stored)
        let deflatedOutput = try SteamDepotManifestArchive.extractSinglePayload(deflated)
        precondition(storedOutput == expected)
        precondition(deflatedOutput == expected)
    }

    private static func testManifestZIPRejectsCorruptCRC() throws {
        let deflatedBase64 = "UEsDBBQAAAAIAEIpgV3Dk2G3HgAAABwAAAAMAAAAbWFuaWZlc3QuYmluKy5JTczVTUktyC/RzU3My0xLLS7RLUiszMlPTAEAUEsBAhQDFAAAAAgAQimBXcOTYbceAAAAHAAAAAwAAAAAAAAAAAAAAIABAAAAAG1hbmlmZXN0LmJpblBLBQYAAAAAAQABADoAAABIAAAAAAA="
        guard var archive = Data(base64Encoded: deflatedBase64) else {
            preconditionFailure("ZIP test fixture is invalid base64")
        }
        let bytes = [UInt8](archive)
        guard let centralOffset = bytes.indices.dropLast(4).first(where: { index in
            bytes[index] == 0x50
                && bytes[index + 1] == 0x4B
                && bytes[index + 2] == 0x01
                && bytes[index + 3] == 0x02
        }) else {
            preconditionFailure("ZIP central directory not found")
        }
        archive[centralOffset + 16] ^= 0x01

        do {
            _ = try SteamDepotManifestArchive.extractSinglePayload(archive)
            preconditionFailure("corrupt ZIP CRC was not rejected")
        } catch is SteamDepotManifestArchiveError {
            // Expected.
        }
    }

    private static func testManifestZIPRejectsMultipleEntries() throws {
        let storedBase64 = "UEsDBBQAAAAAAEIpgV3Dk2G3HAAAABwAAAAMAAAAbWFuaWZlc3QuYmluc3RlYW0tZGVwb3QtbWFuaWZlc3QtcGF5bG9hZFBLAQIUAxQAAAAAAEIpgV3Dk2G3HAAAABwAAAAMAAAAAAAAAAAAAACAAQAAAABtYW5pZmVzdC5iaW5QSwUGAAAAAAEAAQA6AAAARgAAAAAA"
        guard var archive = Data(base64Encoded: storedBase64) else {
            preconditionFailure("ZIP test fixture is invalid base64")
        }
        let bytes = [UInt8](archive)
        guard let endOffset = bytes.indices.dropLast(4).first(where: { index in
            bytes[index] == 0x50
                && bytes[index + 1] == 0x4B
                && bytes[index + 2] == 0x05
                && bytes[index + 3] == 0x06
        }) else {
            preconditionFailure("ZIP end record not found")
        }
        archive[endOffset + 8] = 2
        archive[endOffset + 9] = 0
        archive[endOffset + 10] = 2
        archive[endOffset + 11] = 0

        do {
            _ = try SteamDepotManifestArchive.extractSinglePayload(archive)
            preconditionFailure("multi-entry ZIP was not rejected")
        } catch SteamDepotManifestArchiveError.entryCount(2) {
            // Expected.
        }
    }

    private static func testCDNDirectoryResponseDecoding() throws {
        let json = #"""
        {
          "response": {
            "servers": [
              {
                "type": "CDN",
                "source_id": 1,
                "cell_id": 10,
                "host": "cache-a.example.test",
                "vhost": "cache-a.example.test",
                "weighted_load": 0.20,
                "https_support": "mandatory",
                "allowed_app_ids": [570],
                "use_as_proxy": false
              },
              {
                "type": "SteamCache",
                "source_id": 2,
                "cell_id": 10,
                "host": "cache-b.example.test",
                "vhost": "cache-b.example.test",
                "weighted_load": 0.10,
                "https_support": "optional",
                "allowed_app_ids": [],
                "use_as_proxy": false
              },
              {
                "type": "CDN",
                "source_id": 3,
                "cell_id": 10,
                "host": "proxy.example.test",
                "vhost": "proxy.example.test",
                "weighted_load": 0.01,
                "https_support": "mandatory",
                "allowed_app_ids": [570],
                "use_as_proxy": true
              },
              {
                "type": "CDN",
                "source_id": 4,
                "cell_id": 10,
                "host": "restricted.example.test",
                "vhost": "restricted.example.test",
                "weighted_load": 0.02,
                "https_support": "mandatory",
                "allowed_app_ids": [730],
                "use_as_proxy": false
              },
              {
                "type": "Media",
                "source_id": 5,
                "cell_id": 10,
                "host": "media.example.test",
                "vhost": "media.example.test",
                "weighted_load": 0.03,
                "https_support": "mandatory",
                "allowed_app_ids": [570],
                "use_as_proxy": false
              },
              {
                "type": "CDN",
                "source_id": 6,
                "cell_id": 10,
                "host": "invalid.example.test",
                "vhost": "   ",
                "weighted_load": 0.04,
                "https_support": "mandatory",
                "allowed_app_ids": [570],
                "use_as_proxy": false
              }
            ]
          }
        }
        """#
        let selected = try SteamContentDirectoryClient.decodeServers(
            from: Data(json.utf8),
            appID: 570,
            maximumServers: 20
        )
        precondition(selected.count == 2)
        precondition(selected.map(\.vHost) == ["cache-b.example.test", "cache-a.example.test"])
        precondition(selected[0].directRequestEndpoints.map(\.scheme) == ["https", "http"])
        precondition(selected[1].directRequestEndpoints.map(\.scheme) == ["https"])

        let limited = try SteamContentDirectoryClient.decodeServers(
            from: Data(json.utf8),
            appID: 570,
            maximumServers: 1
        )
        precondition(limited.count == 1)
        precondition(limited[0].vHost == "cache-b.example.test")
    }

    private static func runLiveWorkshopManifestProbe() async throws {
        // Public test sample referenced by the upstream project's own ADB smoke-test instructions.
        let appID: UInt32 = 646570
        let publishedFileID = "3677098410"
        let endpoint = URL(string: "https://api.steampowered.com/ISteamRemoteStorage/GetPublishedFileDetails/v1/")!

        var form = URLComponents()
        form.queryItems = [
            URLQueryItem(name: "itemcount", value: "1"),
            URLQueryItem(name: "publishedfileids[0]", value: publishedFileID),
            URLQueryItem(name: "appid", value: String(appID)),
            URLQueryItem(name: "includechildren", value: "true")
        ]
        guard let body = form.percentEncodedQuery?.data(using: .utf8) else {
            print("LIVE WORKSHOP probe failed: could not encode request")
            return
        }

        var request = URLRequest(url: endpoint, timeoutInterval: 25)
        request.httpMethod = "POST"
        request.httpBody = body
        request.setValue("application/x-www-form-urlencoded; charset=utf-8", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("WorkshopDownloader-iOS/0.1", forHTTPHeaderField: "User-Agent")

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                print("LIVE WORKSHOP probe failed: no HTTP response")
                return
            }
            guard (200..<300).contains(http.statusCode) else {
                print("LIVE WORKSHOP details HTTP status=\(http.statusCode)")
                return
            }
            guard
                let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                let responseObject = root["response"] as? [String: Any],
                let details = responseObject["publishedfiledetails"] as? [[String: Any]],
                let item = details.first
            else {
                print("LIVE WORKSHOP details probe failed: response JSON shape mismatch")
                return
            }

            let result = integerValue(item["result"]) ?? 0
            let hcontentRaw = stringValue(item["hcontent_file"])
            let consumerRaw = stringValue(item["consumer_app_id"])
            let fileURL = stringValue(item["file_url"])
            let titlePresent = !(stringValue(item["title"]) ?? "").isEmpty
            let visibility = integerValue(item["visibility"])
            let banned = integerValue(item["banned"]) ?? 0
            print("LIVE WORKSHOP details: appID=\(appID), publishedFileID=\(publishedFileID), result=\(result), visibility=\(visibility.map(String.init) ?? "missing"), banned=\(banned), titlePresent=\(titlePresent), fileURLPresent=\(!(fileURL ?? "").isEmpty), hcontentFilePresent=\(!(hcontentRaw ?? "").isEmpty), consumerAppIDPresent=\(!(consumerRaw ?? "").isEmpty)")

            guard result == 1 else {
                print("LIVE WORKSHOP manifest probe stopped: Steam item result was not OK")
                return
            }
            guard visibility == 0 && banned == 0 else {
                print("LIVE WORKSHOP manifest probe stopped: item is not confirmed public and unbanned")
                return
            }
            guard (fileURL ?? "").isEmpty, let hcontentRaw, let manifestID = UInt64(hcontentRaw), manifestID > 0 else {
                print("LIVE WORKSHOP manifest probe stopped: sample is not a usable hcontent_file item")
                return
            }
            let consumerAppID = UInt32(consumerRaw ?? "") ?? appID
            print("LIVE WORKSHOP mapping: consumerAppID=\(consumerAppID), manifestIDPresent=true")

            do {
                let archive = try await SteamContentDirectoryClient().downloadManifestPayload(
                    appID: consumerAppID,
                    depotID: consumerAppID,
                    manifestID: manifestID
                )
                let prefix = archive.prefix(12).map { String(format: "%02X", $0) }.joined()
                print("LIVE MANIFEST HTTP probe succeeded: bytes=\(archive.count), prefixHex=\(prefix)")

                do {
                    let unwrapped = try SteamDepotManifestArchive.extractSinglePayload(archive)
                    let parsed = try SteamDepotManifestParser.parse(unwrapped)
                    guard parsed.depotID == consumerAppID && parsed.manifestID == manifestID else {
                        print("LIVE MANIFEST format recognized but IDs did not match request")
                        return
                    }
                    print("LIVE MANIFEST parse succeeded: depotID=\(parsed.depotID), manifestID=\(parsed.manifestID), files=\(parsed.files.count), uniqueChunks=\(parsed.uniqueChunks.count), zipWrapped=true")
                } catch {
                    do {
                        let parsed = try SteamDepotManifestParser.parse(archive)
                        guard parsed.depotID == consumerAppID && parsed.manifestID == manifestID else {
                            print("LIVE MANIFEST raw parse succeeded but IDs did not match request")
                            return
                        }
                        print("LIVE MANIFEST parse succeeded: depotID=\(parsed.depotID), manifestID=\(parsed.manifestID), files=\(parsed.files.count), uniqueChunks=\(parsed.uniqueChunks.count), zipWrapped=false")
                    } catch {
                        print("LIVE MANIFEST downloaded but current ZIP/raw parser rejected the payload; firstError=\(error.localizedDescription)")
                    }
                }
            } catch SteamContentDirectoryError.manifestAuthorizationRequired {
                print("LIVE MANIFEST request denied: HTTP 401/403; anonymous CM request-code or CDN authorization flow is required; no bypass attempted")
            } catch SteamContentDirectoryError.httpStatus(let status) {
                print("LIVE MANIFEST request ended with HTTP status=\(status)")
            } catch {
                print("LIVE MANIFEST request failed: \(error.localizedDescription)")
            }
        } catch {
            print("LIVE WORKSHOP details request failed: \(error.localizedDescription)")
        }
    }

    private static func stringValue(_ value: Any?) -> String? {
        if let string = value as? String {
            return string
        }
        if let number = value as? NSNumber {
            return number.stringValue
        }
        return nil
    }

    private static func integerValue(_ value: Any?) -> Int? {
        guard let raw = stringValue(value) else { return nil }
        return Int(raw)
    }

    private static func runLiveDirectoryProbe() async throws {
        let servers = try await SteamContentDirectoryClient().loadServers(
            for: 570,
            cellID: 0,
            maximumServers: 20
        )
        let typeSummary = Dictionary(grouping: servers, by: \.type)
            .map { "\($0.key)=\($0.value.count)" }
            .sorted()
            .joined(separator: ",")
        let httpsSummary = Dictionary(grouping: servers) { server in
            server.httpsSupport.lowercased()
        }
        .map { "\($0.key.isEmpty ? "unspecified" : $0.key)=\($0.value.count)" }
        .sorted()
        .joined(separator: ",")
        print("LIVE Steam directory probe succeeded: appID=570, cellID=0, eligibleServers=\(servers.count), types=[\(typeSummary)], httpsSupport=[\(httpsSummary)]")
    }

    private static func testCDNManifestCandidateURLs() throws {
        let server = SteamCDNServer(
            type: "CDN",
            sourceID: 1,
            cellID: 0,
            host: "cache.example.invalid",
            vHost: "cache.example.invalid",
            weightedLoad: 0.2,
            httpsSupport: "optional",
            allowedAppIDs: [123]
        )
        let urls = SteamContentDirectoryClient.manifestCandidateURLs(
            server: server,
            depotID: 456,
            manifestID: 789,
            requestCode: 999
        )
        precondition(urls.count == 2)
        precondition(urls[0].absoluteString == "https://cache.example.invalid/depot/456/manifest/789/5/999")
        precondition(urls[1].absoluteString == "http://cache.example.invalid/depot/456/manifest/789/5/999")

        let appLimitedServer = SteamCDNServer(
            type: "CDN",
            host: "other.example.invalid",
            vHost: "other.example.invalid",
            httpsSupport: "mandatory",
            allowedAppIDs: [999]
        )
        precondition(!appLimitedServer.supports(appID: 123))
    }

    private static func testTruncatedManifestIsRejected() throws {
        let container = Data([0xD0, 0x17, 0xF6, 0x71, 0x10, 0x00])
        do {
            _ = try SteamDepotManifestParser.parse(container)
            preconditionFailure("truncated section was not rejected")
        } catch is SteamDepotManifestError {
            // Expected.
        }
    }

    private static func encodeVarint(_ value: UInt64) -> [UInt8] {
        var value = value
        var bytes: [UInt8] = []
        while value >= 0x80 {
            bytes.append(UInt8(value & 0x7F) | 0x80)
            value >>= 7
        }
        bytes.append(UInt8(value))
        return bytes
    }

    private static func fieldVarint(_ number: Int, _ value: UInt64) -> [UInt8] {
        encodeVarint(UInt64(number << 3)) + encodeVarint(value)
    }

    private static func fieldBytes(_ number: Int, _ bytes: [UInt8]) -> [UInt8] {
        encodeVarint(UInt64((number << 3) | 2))
            + encodeVarint(UInt64(bytes.count))
            + bytes
    }

    private static func fieldFixed32(_ number: Int, _ value: UInt32) -> [UInt8] {
        encodeVarint(UInt64((number << 3) | 5))
            + [
                UInt8(value & 0xFF),
                UInt8((value >> 8) & 0xFF),
                UInt8((value >> 16) & 0xFF),
                UInt8((value >> 24) & 0xFF)
            ]
    }

    private static func appendSection(magic: UInt32, bytes: [UInt8], to output: inout [UInt8]) {
        appendUInt32LE(magic, to: &output)
        appendUInt32LE(UInt32(bytes.count), to: &output)
        output.append(contentsOf: bytes)
    }

    private static func appendUInt32LE(_ value: UInt32, to output: inout [UInt8]) {
        output.append(UInt8(value & 0xFF))
        output.append(UInt8((value >> 8) & 0xFF))
        output.append(UInt8((value >> 16) & 0xFF))
        output.append(UInt8((value >> 24) & 0xFF))
    }
}
