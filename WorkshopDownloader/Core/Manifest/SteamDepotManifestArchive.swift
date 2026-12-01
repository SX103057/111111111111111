import Foundation
import CZlibZip

enum SteamDepotManifestArchiveError: LocalizedError, Equatable {
    case truncatedArchive
    case invalidArchive(String)
    case entryCount(Int)
    case encryptedEntry
    case unsupportedCompression(UInt16)
    case sizeLimitExceeded(UInt64)
    case sizeMismatch
    case crcMismatch(expected: UInt32, actual: UInt32)
    case decompressionFailed(Int32)

    var errorDescription: String? {
        switch self {
        case .truncatedArchive:
            return "Steam manifest ZIP 数据不完整。"
        case .invalidArchive(let detail):
            return "Steam manifest ZIP 格式无效：\(detail)"
        case .entryCount(let count):
            return "Steam manifest ZIP 应当只有一个文件条目，实际为 \(count)。"
        case .encryptedEntry:
            return "Steam manifest ZIP 条目已加密，当前版本不会尝试绕过加密。"
        case .unsupportedCompression(let method):
            return "Steam manifest ZIP 使用了不支持的压缩方法：\(method)。"
        case .sizeLimitExceeded(let size):
            return "Steam manifest ZIP 解压大小超过限制：\(size) bytes。"
        case .sizeMismatch:
            return "Steam manifest ZIP 解压后的大小与目录记录不一致。"
        case .crcMismatch(let expected, let actual):
            return "Steam manifest ZIP CRC32 校验失败：预期 \(expected)，实际 \(actual)。"
        case .decompressionFailed(let code):
            return "Steam manifest ZIP DEFLATE 解压失败（zlib=\(code)）。"
        }
    }
}

/// Extracts one in-memory payload from a regular ZIP archive.
///
/// Supported methods are stored (0) and raw DEFLATE (8). ZIP64, encrypted
/// entries, multi-disk archives, and multi-entry archives are rejected.
/// No ZIP entry path is written to the filesystem.
enum SteamDepotManifestArchive {
    private static let endSignature: UInt32 = 0x06054B50
    private static let centralSignature: UInt32 = 0x02014B50
    private static let localSignature: UInt32 = 0x04034B50
    private static let maximumCommentLength = 65_535

    static func extractSinglePayload(
        _ archive: Data,
        maximumUncompressedBytes: Int = 64 * 1024 * 1024
    ) throws -> Data {
        guard maximumUncompressedBytes > 0 else {
            throw SteamDepotManifestArchiveError.invalidArchive("maximumUncompressedBytes must be positive")
        }

        let bytes = [UInt8](archive)
        guard bytes.count >= 22 else {
            throw SteamDepotManifestArchiveError.truncatedArchive
        }

        guard let endOffset = findEndOfCentralDirectory(in: bytes) else {
            throw SteamDepotManifestArchiveError.invalidArchive("end-of-central-directory record is missing")
        }

        let diskNumber = try readUInt16(bytes, at: endOffset + 4)
        let centralDirectoryDisk = try readUInt16(bytes, at: endOffset + 6)
        let entriesOnDisk = try readUInt16(bytes, at: endOffset + 8)
        let totalEntries = try readUInt16(bytes, at: endOffset + 10)
        let centralDirectorySize = try readUInt32(bytes, at: endOffset + 12)
        let centralDirectoryOffset = try readUInt32(bytes, at: endOffset + 16)
        let commentLength = try readUInt16(bytes, at: endOffset + 20)

        guard endOffset + 22 + Int(commentLength) == bytes.count else {
            throw SteamDepotManifestArchiveError.invalidArchive("unexpected trailing bytes")
        }
        guard diskNumber == 0 && centralDirectoryDisk == 0 && entriesOnDisk == totalEntries else {
            throw SteamDepotManifestArchiveError.invalidArchive("multi-disk ZIP archives are not supported")
        }
        guard totalEntries != 0xFFFF,
              centralDirectorySize != UInt32.max,
              centralDirectoryOffset != UInt32.max else {
            throw SteamDepotManifestArchiveError.invalidArchive("ZIP64 archives are not supported")
        }
        guard totalEntries == 1 else {
            throw SteamDepotManifestArchiveError.entryCount(Int(totalEntries))
        }

        let directoryStart = Int(centralDirectoryOffset)
        let directorySize = Int(centralDirectorySize)
        guard directoryStart >= 0,
              directoryStart <= endOffset,
              directorySize <= endOffset - directoryStart,
              directoryStart + directorySize == endOffset else {
            throw SteamDepotManifestArchiveError.invalidArchive("central directory bounds are invalid")
        }
        guard try readUInt32(bytes, at: directoryStart) == centralSignature else {
            throw SteamDepotManifestArchiveError.invalidArchive("central directory signature is invalid")
        }
        guard directorySize >= 46 else {
            throw SteamDepotManifestArchiveError.truncatedArchive
        }

        let centralFlags = try readUInt16(bytes, at: directoryStart + 8)
        let centralMethod = try readUInt16(bytes, at: directoryStart + 10)
        let expectedCRC = try readUInt32(bytes, at: directoryStart + 16)
        let compressedSizeRaw = try readUInt32(bytes, at: directoryStart + 20)
        let uncompressedSizeRaw = try readUInt32(bytes, at: directoryStart + 24)
        let fileNameLength = Int(try readUInt16(bytes, at: directoryStart + 28))
        let extraLength = Int(try readUInt16(bytes, at: directoryStart + 30))
        let entryCommentLength = Int(try readUInt16(bytes, at: directoryStart + 32))
        let diskStart = try readUInt16(bytes, at: directoryStart + 34)
        let localHeaderOffsetRaw = try readUInt32(bytes, at: directoryStart + 42)

        guard diskStart == 0 else {
            throw SteamDepotManifestArchiveError.invalidArchive("entry resides on another disk")
        }
        guard compressedSizeRaw != UInt32.max,
              uncompressedSizeRaw != UInt32.max,
              localHeaderOffsetRaw != UInt32.max else {
            throw SteamDepotManifestArchiveError.invalidArchive("ZIP64 entry metadata is not supported")
        }
        guard fileNameLength > 0,
              46 + fileNameLength + extraLength + entryCommentLength <= directorySize else {
            throw SteamDepotManifestArchiveError.truncatedArchive
        }

        let centralNameStart = directoryStart + 46
        let centralNameEnd = centralNameStart + fileNameLength
        guard bytes[centralNameEnd - 1] != 0x2F else {
            throw SteamDepotManifestArchiveError.invalidArchive("manifest entry is a directory")
        }

        if centralFlags & 0x0001 != 0 || centralFlags & 0x0040 != 0 {
            throw SteamDepotManifestArchiveError.encryptedEntry
        }

        let compressedSize = Int(compressedSizeRaw)
        let uncompressedSize = Int(uncompressedSizeRaw)
        guard uncompressedSize <= maximumUncompressedBytes else {
            throw SteamDepotManifestArchiveError.sizeLimitExceeded(UInt64(uncompressedSize))
        }
        guard compressedSize <= maximumUncompressedBytes else {
            throw SteamDepotManifestArchiveError.sizeLimitExceeded(UInt64(compressedSize))
        }

        let localOffset = Int(localHeaderOffsetRaw)
        guard localOffset >= 0,
              localOffset <= bytes.count,
              bytes.count - localOffset >= 30,
              try readUInt32(bytes, at: localOffset) == localSignature else {
            throw SteamDepotManifestArchiveError.truncatedArchive
        }

        let localFlags = try readUInt16(bytes, at: localOffset + 6)
        let localMethod = try readUInt16(bytes, at: localOffset + 8)
        let localNameLength = Int(try readUInt16(bytes, at: localOffset + 26))
        let localExtraLength = Int(try readUInt16(bytes, at: localOffset + 28))

        if localFlags & 0x0001 != 0 || localFlags & 0x0040 != 0 {
            throw SteamDepotManifestArchiveError.encryptedEntry
        }
        guard localMethod == centralMethod else {
            throw SteamDepotManifestArchiveError.invalidArchive("local and central compression methods differ")
        }
        guard localNameLength == fileNameLength,
              localOffset + 30 + localNameLength + localExtraLength <= bytes.count else {
            throw SteamDepotManifestArchiveError.truncatedArchive
        }

        let localNameStart = localOffset + 30
        let localNameEnd = localNameStart + localNameLength
        guard Array(bytes[localNameStart..<localNameEnd]) == Array(bytes[centralNameStart..<centralNameEnd]) else {
            throw SteamDepotManifestArchiveError.invalidArchive("local and central filenames differ")
        }

        let compressedStart = localNameEnd + localExtraLength
        guard compressedStart <= directoryStart,
              compressedSize <= directoryStart - compressedStart else {
            throw SteamDepotManifestArchiveError.truncatedArchive
        }
        let compressedBytes = Array(bytes[compressedStart..<(compressedStart + compressedSize)])
        let uncompressed: Data

        switch centralMethod {
        case 0:
            guard compressedSize == uncompressedSize else {
                throw SteamDepotManifestArchiveError.sizeMismatch
            }
            uncompressed = Data(compressedBytes)

        case 8:
            guard uncompressedSize > 0 else {
                throw SteamDepotManifestArchiveError.sizeMismatch
            }
            var output = [UInt8](repeating: 0, count: uncompressedSize)
            let result = compressedBytes.withUnsafeBufferPointer { inputBuffer in
                output.withUnsafeMutableBufferPointer { outputBuffer in
                    workshop_zip_inflate_raw(
                        inputBuffer.baseAddress,
                        inputBuffer.count,
                        outputBuffer.baseAddress,
                        outputBuffer.count
                    )
                }
            }
            guard result == 0 else {
                throw SteamDepotManifestArchiveError.decompressionFailed(result)
            }
            uncompressed = Data(output)

        default:
            throw SteamDepotManifestArchiveError.unsupportedCompression(centralMethod)
        }

        guard uncompressed.count == uncompressedSize else {
            throw SteamDepotManifestArchiveError.sizeMismatch
        }

        let actualCRC = crc32(uncompressed)
        guard actualCRC == expectedCRC else {
            throw SteamDepotManifestArchiveError.crcMismatch(expected: expectedCRC, actual: actualCRC)
        }

        return uncompressed
    }

    private static func findEndOfCentralDirectory(in bytes: [UInt8]) -> Int? {
        let earliest = max(0, bytes.count - 22 - maximumCommentLength)
        var position = bytes.count - 22
        while position >= earliest {
            if let signature = try? readUInt32(bytes, at: position),
               signature == endSignature {
                return position
            }
            if position == 0 { break }
            position -= 1
        }
        return nil
    }

    private static func readUInt16(_ bytes: [UInt8], at offset: Int) throws -> UInt16 {
        guard offset >= 0, offset <= bytes.count, bytes.count - offset >= 2 else {
            throw SteamDepotManifestArchiveError.truncatedArchive
        }
        return UInt16(bytes[offset]) | (UInt16(bytes[offset + 1]) << 8)
    }

    private static func readUInt32(_ bytes: [UInt8], at offset: Int) throws -> UInt32 {
        guard offset >= 0, offset <= bytes.count, bytes.count - offset >= 4 else {
            throw SteamDepotManifestArchiveError.truncatedArchive
        }
        return UInt32(bytes[offset])
            | (UInt32(bytes[offset + 1]) << 8)
            | (UInt32(bytes[offset + 2]) << 16)
            | (UInt32(bytes[offset + 3]) << 24)
    }

    private static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in data {
            crc ^= UInt32(byte)
            for _ in 0..<8 {
                crc = (crc & 1) == 1
                    ? (crc >> 1) ^ 0xEDB88320
                    : crc >> 1
            }
        }
        return ~crc
    }
}
