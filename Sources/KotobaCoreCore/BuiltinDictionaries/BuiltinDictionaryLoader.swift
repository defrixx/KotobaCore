import Foundation

public struct BuiltinDictionaryPayload: Codable, Equatable, Sendable {
    public var dictionaryVersion: String
    public var createdAt: Date
    public var words: [Word]

    public init(dictionaryVersion: String, createdAt: Date, words: [Word]) {
        self.dictionaryVersion = dictionaryVersion
        self.createdAt = createdAt
        self.words = words
    }
}

public enum BuiltinDictionaryLoaderError: Error, CustomStringConvertible {
    case invalidDictionary([BuiltinDictionaryIssue])

    public var description: String {
        switch self {
        case let .invalidDictionary(issues):
            "Invalid built-in dictionary: " + issues.map(\.message).joined(separator: "; ")
        }
    }
}

public enum BuiltinDictionaryLoader {
    public static func loadPayload(from data: Data, requiredCountPerLevel: Int = 100, exactCountPerLevel: Bool = false) throws -> BuiltinDictionaryPayload {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let value = try container.decode(String.self)
            guard let date = DateCoding.date(from: value) else {
                throw DecodingError.dataCorruptedError(in: container, debugDescription: "Invalid ISO8601 date.")
            }
            return date
        }
        let payload = try decoder.decode(BuiltinDictionaryPayload.self, from: data)
        let issues = BuiltinDictionaryValidator.validate(words: payload.words, requiredCountPerLevel: requiredCountPerLevel, exactCountPerLevel: exactCountPerLevel)
        guard issues.isEmpty else {
            throw BuiltinDictionaryLoaderError.invalidDictionary(issues)
        }
        return payload
    }

    public static func load(from data: Data, requiredCountPerLevel: Int = 100, exactCountPerLevel: Bool = false) throws -> [Word] {
        try loadPayload(from: data, requiredCountPerLevel: requiredCountPerLevel, exactCountPerLevel: exactCountPerLevel).words
    }

    public static func encode(_ payload: BuiltinDictionaryPayload) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(DateCoding.string(from: date))
        }
        return try encoder.encode(payload)
    }

    public static func encode(_ words: [Word]) throws -> Data {
        try encode(BuiltinDictionaryPayload(dictionaryVersion: "dev", createdAt: Date(timeIntervalSince1970: 0), words: words))
    }
}
