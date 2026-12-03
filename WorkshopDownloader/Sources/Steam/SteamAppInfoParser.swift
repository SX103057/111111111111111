import Foundation

enum SteamAppInfoParserError: LocalizedError {
    case payloadTooLarge
    case invalidUTF8
    case embeddedNull
    case malformedKeyValues

    var errorDescription: String? {
        switch self {
        case .payloadTooLarge:
            return "Steam AppInfo exceeds the configured parsing limit."
        case .invalidUTF8:
            return "Steam AppInfo is not valid UTF-8 text."
        case .embeddedNull:
            return "Steam AppInfo contains an unexpected NUL byte."
        case .malformedKeyValues:
            return "Steam AppInfo KeyValues data is malformed or ambiguous."
        }
    }
}

struct SteamAppInfoMetadata {
    let workshopDepotID: UInt32?
    let freeToDownload: Bool?
}

enum SteamAppInfoParser {
    private static let maximumPayloadBytes = 8 * 1024 * 1024
    private static let maximumTokens = 200_000
    private static let maximumDepth = 48
    private static let maximumTokenLength = 16 * 1024

    private enum Node {
        case scalar(String)
        case object([String: Node])
    }

    private enum Token {
        case value(String)
        case openBrace
        case closeBrace
    }

    static func workshopDepotID(from buffer: Data) throws -> UInt32? {
        try metadata(from: buffer).workshopDepotID
    }

    static func metadata(from buffer: Data) throws -> SteamAppInfoMetadata {
        guard !buffer.isEmpty, buffer.count <= maximumPayloadBytes else {
            throw SteamAppInfoParserError.payloadTooLarge
        }

        var payload = buffer
        if payload.last == 0 {
            payload.removeLast()
        }
        guard !payload.contains(0) else {
            throw SteamAppInfoParserError.embeddedNull
        }
        guard !payload.isEmpty else {
            throw SteamAppInfoParserError.malformedKeyValues
        }
        guard let text = String(data: payload, encoding: .utf8) else {
            throw SteamAppInfoParserError.invalidUTF8
        }

        var parser = Parser(
            text: text,
            maximumTokens: maximumTokens,
            maximumDepth: maximumDepth,
            maximumTokenLength: maximumTokenLength
        )
        let root = try parser.parse()

        let appInfoValues: [String: Node]
        if let wrapped = root["appinfo"] {
            guard case .object(let values) = wrapped else {
                throw SteamAppInfoParserError.malformedKeyValues
            }
            appInfoValues = values
        } else {
            appInfoValues = root
        }

        var workshopDepotID: UInt32?
        if let depotsNode = appInfoValues["depots"] {
            guard case .object(let depots) = depotsNode else {
                throw SteamAppInfoParserError.malformedKeyValues
            }
            if let workshopNode = depots["workshopdepot"] {
                guard case .scalar(let rawValue) = workshopNode,
                      let value = UInt32(rawValue) else {
                    throw SteamAppInfoParserError.malformedKeyValues
                }
                workshopDepotID = value == 0 ? nil : value
            }
        }

        var freeToDownload: Bool?
        if let commonNode = appInfoValues["common"] {
            guard case .object(let common) = commonNode else {
                throw SteamAppInfoParserError.malformedKeyValues
            }
            if let freeNode = common["freetodownload"] {
                guard case .scalar(let rawValue) = freeNode else {
                    throw SteamAppInfoParserError.malformedKeyValues
                }
                switch rawValue.lowercased() {
                case "1", "true": freeToDownload = true
                case "0", "false": freeToDownload = false
                default: throw SteamAppInfoParserError.malformedKeyValues
                }
            }
        }

        return SteamAppInfoMetadata(
            workshopDepotID: workshopDepotID,
            freeToDownload: freeToDownload
        )
    }

    static func anonymousPackageAccess(
        from buffer: Data,
        appID: UInt32,
        depotID: UInt32
    ) throws -> (containsAppID: Bool, containsDepotID: Bool, appIDCount: Int, depotIDCount: Int) {
        guard !buffer.isEmpty, buffer.count <= maximumPayloadBytes else {
            throw SteamAppInfoParserError.payloadTooLarge
        }
        var payload = buffer
        if payload.last == 0 { payload.removeLast() }
        guard !payload.contains(0), !payload.isEmpty else {
            throw SteamAppInfoParserError.embeddedNull
        }
        guard let text = String(data: payload, encoding: .utf8) else {
            throw SteamAppInfoParserError.invalidUTF8
        }
        var parser = Parser(
            text: text,
            maximumTokens: maximumTokens,
            maximumDepth: maximumDepth,
            maximumTokenLength: maximumTokenLength
        )
        let root = try parser.parse()
        let values: [String: Node]
        if let wrapped = root["packageinfo"] {
            guard case .object(let object) = wrapped else {
                throw SteamAppInfoParserError.malformedKeyValues
            }
            values = object
        } else {
            values = root
        }
        func identifiers(_ key: String) throws -> Set<UInt32> {
            guard let node = values[key] else { return [] }
            guard case .object(let children) = node else {
                throw SteamAppInfoParserError.malformedKeyValues
            }
            var result = Set<UInt32>()
            for child in children.values {
                guard case .scalar(let raw) = child, let id = UInt32(raw) else {
                    throw SteamAppInfoParserError.malformedKeyValues
                }
                result.insert(id)
            }
            return result
        }
        let appIDs = try identifiers("appids")
        let depotIDs = try identifiers("depotids")
        return (appIDs.contains(appID), depotIDs.contains(depotID), appIDs.count, depotIDs.count)
    }

    private struct Parser {
        private let characters: [Character]
        private let maximumTokens: Int
        private let maximumDepth: Int
        private let maximumTokenLength: Int
        private var offset = 0
        private var tokenCount = 0

        init(
            text: String,
            maximumTokens: Int,
            maximumDepth: Int,
            maximumTokenLength: Int
        ) {
            self.characters = Array(text)
            self.maximumTokens = maximumTokens
            self.maximumDepth = maximumDepth
            self.maximumTokenLength = maximumTokenLength
        }

        mutating func parse() throws -> [String: Node] {
            let result = try parseObject(depth: 0, expectsClosingBrace: false)
            skipWhitespaceAndComments()
            guard offset == characters.count else {
                throw SteamAppInfoParserError.malformedKeyValues
            }
            return result
        }

        private mutating func parseObject(
            depth: Int,
            expectsClosingBrace: Bool
        ) throws -> [String: Node] {
            guard depth <= maximumDepth else {
                throw SteamAppInfoParserError.malformedKeyValues
            }

            var values: [String: Node] = [:]
            while true {
                skipWhitespaceAndComments()
                guard offset < characters.count else {
                    if expectsClosingBrace {
                        throw SteamAppInfoParserError.malformedKeyValues
                    }
                    return values
                }

                if characters[offset] == "}" {
                    guard expectsClosingBrace else {
                        throw SteamAppInfoParserError.malformedKeyValues
                    }
                    offset += 1
                    return values
                }

                guard case .value(let key) = try nextToken() else {
                    throw SteamAppInfoParserError.malformedKeyValues
                }
                let normalizedKey = key.lowercased()
                guard !normalizedKey.isEmpty, values[normalizedKey] == nil else {
                    throw SteamAppInfoParserError.malformedKeyValues
                }

                switch try nextToken() {
                case .openBrace:
                    let nested = try parseObject(
                        depth: depth + 1,
                        expectsClosingBrace: true
                    )
                    values[normalizedKey] = .object(nested)
                case .value(let value):
                    values[normalizedKey] = .scalar(value)
                case .closeBrace:
                    throw SteamAppInfoParserError.malformedKeyValues
                }
            }
        }

        private mutating func nextToken() throws -> Token {
            skipWhitespaceAndComments()
            guard offset < characters.count else {
                throw SteamAppInfoParserError.malformedKeyValues
            }

            let character = characters[offset]
            if character == "{" {
                offset += 1
                try recordToken()
                return .openBrace
            }
            if character == "}" {
                offset += 1
                try recordToken()
                return .closeBrace
            }

            let value: String
            if character == "\"" {
                value = try readQuotedString()
            } else {
                value = try readUnquotedString()
            }

            try recordToken()
            guard value.utf8.count <= maximumTokenLength else {
                throw SteamAppInfoParserError.malformedKeyValues
            }
            return .value(value)
        }

        private mutating func recordToken() throws {
            tokenCount += 1
            guard tokenCount <= maximumTokens else {
                throw SteamAppInfoParserError.malformedKeyValues
            }
        }

        private mutating func readQuotedString() throws -> String {
            guard characters[offset] == "\"" else {
                throw SteamAppInfoParserError.malformedKeyValues
            }
            offset += 1
            var result = ""
            while offset < characters.count {
                let character = characters[offset]
                offset += 1
                if character == "\"" {
                    return result
                }
                if character == "\\" {
                    guard offset < characters.count else {
                        throw SteamAppInfoParserError.malformedKeyValues
                    }
                    let escaped = characters[offset]
                    offset += 1
                    switch escaped {
                    case "\"": result.append("\"")
                    case "\\": result.append("\\")
                    case "n": result.append("\n")
                    case "r": result.append("\r")
                    case "t": result.append("\t")
                    default: result.append(escaped)
                    }
                } else {
                    result.append(character)
                }
                guard result.utf8.count <= maximumTokenLength else {
                    throw SteamAppInfoParserError.malformedKeyValues
                }
            }
            throw SteamAppInfoParserError.malformedKeyValues
        }

        private mutating func readUnquotedString() throws -> String {
            let start = offset
            while offset < characters.count {
                let character = characters[offset]
                if character.isWhitespace || character == "{" || character == "}" {
                    break
                }
                offset += 1
                guard offset - start <= maximumTokenLength else {
                    throw SteamAppInfoParserError.malformedKeyValues
                }
            }
            guard offset > start else {
                throw SteamAppInfoParserError.malformedKeyValues
            }
            return String(characters[start..<offset])
        }

        private mutating func skipWhitespaceAndComments() {
            while offset < characters.count {
                if characters[offset].isWhitespace {
                    offset += 1
                    continue
                }
                if offset + 1 < characters.count,
                   characters[offset] == "/",
                   characters[offset + 1] == "/" {
                    offset += 2
                    while offset < characters.count,
                          characters[offset] != "\n" {
                        offset += 1
                    }
                    continue
                }
                break
            }
        }
    }
}
