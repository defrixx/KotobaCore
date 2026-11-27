import CryptoKit
import Foundation

public struct GrammarPayload: Codable, Equatable, Sendable {
    public var version: String
    public var source: String
    public var generatedAt: Date
    public var points: [GrammarPoint]

    public init(version: String, source: String, generatedAt: Date, points: [GrammarPoint]) {
        self.version = version
        self.source = source
        self.generatedAt = generatedAt
        self.points = points
    }
}

public struct GrammarPoint: Identifiable, Codable, Equatable, Sendable {
    public var id: String
    public var level: JLPTLevel
    public var title: String
    public var aliases: [String]
    public var meaningRU: String
    public var meaningEN: String
    public var explanationRU: String
    public var explanationEN: String
    public var formation: String
    public var exampleJP: String
    public var exampleRU: String
    public var exampleEN: String
    public var notes: String
    public var source: String
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: String,
        level: JLPTLevel,
        title: String,
        aliases: [String] = [],
        meaningRU: String,
        meaningEN: String = "",
        explanationRU: String,
        explanationEN: String = "",
        formation: String = "",
        exampleJP: String,
        exampleRU: String,
        exampleEN: String = "",
        notes: String = "",
        source: String,
        createdAt: Date,
        updatedAt: Date
    ) {
        self.id = id
        self.level = level
        self.title = title
        self.aliases = aliases
        self.meaningRU = meaningRU
        self.meaningEN = meaningEN
        self.explanationRU = explanationRU
        self.explanationEN = explanationEN
        self.formation = formation
        self.exampleJP = exampleJP
        self.exampleRU = exampleRU
        self.exampleEN = exampleEN
        self.notes = notes
        self.source = source
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    enum CodingKeys: String, CodingKey {
        case id
        case level
        case title
        case aliases
        case meaningRU = "meaning_ru"
        case meaningEN = "meaning_en"
        case explanationRU = "explanation_ru"
        case explanationEN = "explanation_en"
        case formation
        case exampleJP = "example_jp"
        case exampleRU = "example_ru"
        case exampleEN = "example_en"
        case notes
        case source
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        level = try container.decode(JLPTLevel.self, forKey: .level)
        title = try container.decode(String.self, forKey: .title)
        aliases = try container.decodeIfPresent([String].self, forKey: .aliases) ?? []
        meaningRU = try container.decode(String.self, forKey: .meaningRU)
        meaningEN = try container.decodeIfPresent(String.self, forKey: .meaningEN) ?? ""
        explanationRU = try container.decode(String.self, forKey: .explanationRU)
        explanationEN = try container.decodeIfPresent(String.self, forKey: .explanationEN) ?? ""
        formation = try container.decodeIfPresent(String.self, forKey: .formation) ?? ""
        exampleJP = try container.decode(String.self, forKey: .exampleJP)
        exampleRU = try container.decode(String.self, forKey: .exampleRU)
        exampleEN = try container.decodeIfPresent(String.self, forKey: .exampleEN) ?? ""
        notes = try container.decodeIfPresent(String.self, forKey: .notes) ?? ""
        source = try container.decode(String.self, forKey: .source)
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        updatedAt = try container.decode(Date.self, forKey: .updatedAt)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(level, forKey: .level)
        try container.encode(title, forKey: .title)
        try container.encode(aliases, forKey: .aliases)
        try container.encode(meaningRU, forKey: .meaningRU)
        try container.encode(meaningEN, forKey: .meaningEN)
        try container.encode(explanationRU, forKey: .explanationRU)
        try container.encode(explanationEN, forKey: .explanationEN)
        try container.encode(formation, forKey: .formation)
        try container.encode(exampleJP, forKey: .exampleJP)
        try container.encode(exampleRU, forKey: .exampleRU)
        try container.encode(exampleEN, forKey: .exampleEN)
        try container.encode(notes, forKey: .notes)
        try container.encode(source, forKey: .source)
        try container.encode(createdAt, forKey: .createdAt)
        try container.encode(updatedAt, forKey: .updatedAt)
    }
}

public enum GrammarFavoriteAvailability {
    /// Returns saved identifiers that cannot be displayed using the loaded resource.
    /// The caller retains the original favorites, including unknown identifiers.
    public static func unavailableIDs(favorites: Set<String>, points: [GrammarPoint]) -> [String] {
        let availableIDs = Set(points.map(\.id))
        return favorites.subtracting(availableIDs).sorted()
    }
}

public struct GrammarFavoriteSuggestionSet: Decodable, Equatable, Sendable {
    public struct Entry: Decodable, Equatable, Sendable {
        public let kind: String
        public let candidateIDs: [String]

        public init(kind: String, candidateIDs: [String]) {
            self.kind = kind
            self.candidateIDs = candidateIDs
        }

        enum CodingKeys: String, CodingKey {
            case kind
            case candidateIDs = "candidate_ids"
        }
    }

    public let status: String
    public let candidateVersion: String
    public let candidateSHA256: String
    public let entries: [String: Entry]

    public init(status: String, candidateVersion: String, candidateSHA256: String, entries: [String: Entry]) {
        self.status = status
        self.candidateVersion = candidateVersion
        self.candidateSHA256 = candidateSHA256
        self.entries = entries
    }

    enum CodingKeys: String, CodingKey {
        case status, entries
        case candidateVersion = "candidate_version"
        case candidateSHA256 = "candidate_sha256"
    }
}

public enum GrammarFavoriteSelectionError: Error, Equatable, Sendable {
    case incompatibleCandidate
    case legacyFavoriteNotUnavailable
    case invalidSuggestion
    case invalidSelection
}

public enum GrammarFavoriteSelection {
    /// Verifies that suggestions belong to the exact resource bytes before displaying or applying them.
    public static func verifyCandidate(
        suggestions: GrammarFavoriteSuggestionSet,
        candidateData: Data
    ) throws -> GrammarPayload {
        let hexadecimal = CharacterSet(charactersIn: "0123456789abcdef")
        let digest = SHA256.hash(data: candidateData).map { String(format: "%02x", $0) }.joined()
        guard suggestions.status == "draft-suggestions-not-authorized-for-automatic-migration",
              suggestions.candidateSHA256.count == 64,
              suggestions.candidateSHA256.unicodeScalars.allSatisfy(hexadecimal.contains),
              suggestions.candidateSHA256 == digest,
              let candidate = try? GrammarResourceLoader.decode(candidateData),
              suggestions.candidateVersion == candidate.version,
              Set(candidate.points.map(\.id)).count == candidate.points.count else {
            throw GrammarFavoriteSelectionError.incompatibleCandidate
        }
        return candidate
    }

    /// Prepares an additive selection only; persistence and user confirmation belong to the caller.
    /// The original ID is always retained so shared and split suggestions cannot erase other favorites.
    public static func addingSelected(
        _ selectedIDs: Set<String>,
        for legacyID: String,
        favorites: Set<String>,
        suggestions: GrammarFavoriteSuggestionSet,
        candidateData: Data
    ) throws -> Set<String> {
        let candidate = try verifyCandidate(suggestions: suggestions, candidateData: candidateData)
        let availableIDs = Set(candidate.points.map(\.id))
        guard favorites.contains(legacyID), !availableIDs.contains(legacyID) else {
            throw GrammarFavoriteSelectionError.legacyFavoriteNotUnavailable
        }
        guard let entry = suggestions.entries[legacyID], entry.kind == "suggested",
              !entry.candidateIDs.isEmpty,
              Set(entry.candidateIDs).count == entry.candidateIDs.count,
              entry.candidateIDs.allSatisfy({ $0.hasPrefix("openjlpt-") && availableIDs.contains($0) }) else {
            throw GrammarFavoriteSelectionError.invalidSuggestion
        }
        guard !selectedIDs.isEmpty, selectedIDs.isSubset(of: Set(entry.candidateIDs)) else {
            throw GrammarFavoriteSelectionError.invalidSelection
        }
        return favorites.union(selectedIDs)
    }

    /// Validates and updates the latest settings in one repository transaction.
    public static func saveSelected(
        _ selectedIDs: Set<String>,
        for legacyID: String,
        suggestions: GrammarFavoriteSuggestionSet,
        candidateData: Data,
        repository: any SettingsRepository
    ) throws -> AppSettings {
        try repository.updateSettingsAtomically { current in
            var settings = current
            settings.favoriteGrammarIDs = try addingSelected(
                selectedIDs, for: legacyID, favorites: current.favoriteGrammarIDs,
                suggestions: suggestions, candidateData: candidateData
            )
            return settings
        }
    }
}

public enum GrammarPointSearch {
    public static func filter(_ points: [GrammarPoint], query: String = "", level: JLPTLevel? = nil) -> [GrammarPoint] {
        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return points
            .filter { point in
                guard let level else { return true }
                return point.level == level
            }
            .filter { point in
                guard !trimmedQuery.isEmpty else { return true }
                return searchableText(for: point).contains(trimmedQuery)
            }
            .sorted { lhs, rhs in
                if lhs.level == rhs.level { return lhs.title < rhs.title }
                return lhs.level.rank > rhs.level.rank
            }
    }

    private static func searchableText(for point: GrammarPoint) -> String {
        [
            point.level.rawValue,
            point.title,
            point.aliases.joined(separator: " "),
            point.meaningRU,
            point.meaningEN,
            point.explanationRU,
            point.explanationEN,
            point.formation,
            point.exampleJP,
            point.exampleRU,
            point.exampleEN,
            point.notes
        ]
        .joined(separator: " ")
        .lowercased()
    }
}

public enum GrammarResourceLoader {
    public static func load(from url: URL) throws -> GrammarPayload {
        let data = try Data(contentsOf: url)
        return try decode(data)
    }

    public static func decode(_ data: Data) throws -> GrammarPayload {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(GrammarPayload.self, from: data)
    }
}

public struct GrammarResourceAuditReport: Equatable, Sendable {
    public var totalCount: Int
    public var countsByLevel: [JLPTLevel: Int]
    public var issues: [GrammarResourceAuditIssue]

    public var passed: Bool {
        issues.isEmpty
    }
}

public struct GrammarResourceAuditIssue: Equatable, Sendable {
    public enum Kind: String, Equatable, Sendable {
        case duplicateID
        case missingLevel
        case emptyRequiredField
        case unsafeStudyText
        case genericExample
    }

    public var kind: Kind
    public var pointID: String
    public var field: String
    public var message: String
}

public enum GrammarResourceAuditor {
    public static func audit(_ payload: GrammarPayload, requireAllLevels: Bool = true) -> GrammarResourceAuditReport {
        var issues: [GrammarResourceAuditIssue] = []
        var seenIDs = Set<String>()
        var countsByLevel = Dictionary(uniqueKeysWithValues: JLPTLevel.allCases.map { ($0, 0) })

        for point in payload.points {
            countsByLevel[point.level, default: 0] += 1

            if !seenIDs.insert(point.id).inserted {
                issues.append(issue(.duplicateID, point, "id", "Duplicate grammar point id."))
            }

            checkRequired(point.title, point, "title", &issues)
            checkRequired(point.meaningRU, point, "meaning_ru", &issues)
            checkRequired(point.meaningEN, point, "meaning_en", &issues)
            checkRequired(point.explanationRU, point, "explanation_ru", &issues)
            checkRequired(point.explanationEN, point, "explanation_en", &issues)
            checkRequired(point.exampleJP, point, "example_jp", &issues)
            checkRequired(point.exampleRU, point, "example_ru", &issues)
            checkRequired(point.exampleEN, point, "example_en", &issues)
            checkRequired(point.source, point, "source", &issues)

            checkSafeStudyText(point.title, point, "title", &issues)
            checkSafeStudyText(point.meaningRU, point, "meaning_ru", &issues)
            checkSafeStudyText(point.explanationRU, point, "explanation_ru", &issues)
            checkSafeStudyText(point.exampleJP, point, "example_jp", &issues)
            checkSafeStudyText(point.exampleRU, point, "example_ru", &issues)
            checkSafeNonLocalizedText(point.meaningEN, point, "meaning_en", &issues)
            checkSafeNonLocalizedText(point.explanationEN, point, "explanation_en", &issues)
            checkSafeNonLocalizedText(point.exampleEN, point, "example_en", &issues)

            if point.exampleJP.trimmingCharacters(in: .whitespacesAndNewlines) == "毎日日本語を勉強します。" {
                issues.append(issue(.genericExample, point, "example_jp", "Generic placeholder example is not allowed."))
            }
        }

        if requireAllLevels {
            for level in JLPTLevel.allCases where countsByLevel[level, default: 0] == 0 {
                issues.append(GrammarResourceAuditIssue(
                    kind: .missingLevel,
                    pointID: "",
                    field: "level",
                    message: "Missing grammar points for \(level.rawValue)."
                ))
            }
        }

        return GrammarResourceAuditReport(
            totalCount: payload.points.count,
            countsByLevel: countsByLevel,
            issues: issues
        )
    }

    private static func checkRequired(
        _ value: String,
        _ point: GrammarPoint,
        _ field: String,
        _ issues: inout [GrammarResourceAuditIssue]
    ) {
        if value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            issues.append(issue(.emptyRequiredField, point, field, "Required grammar field is empty."))
        }
    }

    private static func checkSafeStudyText(
        _ value: String,
        _ point: GrammarPoint,
        _ field: String,
        _ issues: inout [GrammarResourceAuditIssue]
    ) {
        guard !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        if JapaneseTextSanitizer.containsControlCharacters(value)
            || JapaneseTextSanitizer.containsMarkup(value)
            || JapaneseTextSanitizer.hasGluedJapaneseAndCyrillic(value) {
            issues.append(issue(.unsafeStudyText, point, field, "Unsafe or malformed study text."))
        }
    }

    private static func checkSafeNonLocalizedText(
        _ value: String,
        _ point: GrammarPoint,
        _ field: String,
        _ issues: inout [GrammarResourceAuditIssue]
    ) {
        guard !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        if JapaneseTextSanitizer.containsControlCharacters(value)
            || JapaneseTextSanitizer.containsMarkup(value)
            || JapaneseTextSanitizer.containsCyrillic(value) {
            issues.append(issue(.unsafeStudyText, point, field, "Unsafe or malformed study text."))
        }
    }

    private static func issue(
        _ kind: GrammarResourceAuditIssue.Kind,
        _ point: GrammarPoint,
        _ field: String,
        _ message: String
    ) -> GrammarResourceAuditIssue {
        GrammarResourceAuditIssue(kind: kind, pointID: point.id, field: field, message: message)
    }
}
