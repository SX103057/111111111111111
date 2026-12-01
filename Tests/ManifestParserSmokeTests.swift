import Foundation

@main
enum ManifestParserSmokeTests {
    static func main() throws {
        try testValidManifestAndUnknownFields()
        try testUnsafePathsAreRejected()
        try testTruncatedManifestIsRejected()
        try testCDNManifestCandidateURLs()
        print("SteamDepotManifestParser and CDN URL builder: 4 smoke tests passed")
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
