import Foundation

public enum CSVWordCodec {
    public static let header = [
        "id",
        "kanji",
        "hiragana",
        "translation",
        "translation_en",
        "definition",
        "definition_en",
        "level",
        "part_of_speech",
        "example_jp",
        "example_ru",
        "example_en",
        "tags",
        "card_type",
        "is_user_added",
        "source",
        "status",
        "review_count",
        "correct_count",
        "wrong_count",
        "last_reviewed_at",
        "next_review_at",
        "ease_factor",
        "interval_days",
        "last_interval_days",
        "lapses",
        "streak",
        "created_at",
        "updated_at",
        "is_archived"
    ]

    public static let requiredImportHeader = header.filter {
        !["translation_en", "definition_en", "example_en"].contains($0)
    }

    public static func template() -> String {
        CSVParser.write(rows: [header])
    }

    public static func export(words: [Word]) -> String {
        CSVParser.write(rows: [header] + words.map(row(from:)))
    }

    public static func row(from word: Word) -> [String] {
        [
            word.id.uuidString,
            word.wordKanji,
            word.wordHiragana,
            word.translationRU,
            word.translationEN,
            word.definitionRU,
            word.definitionEN,
            word.level.rawValue,
            word.partOfSpeech.rawValue,
            word.exampleJP,
            word.exampleRU,
            word.exampleEN,
            word.tags.joined(separator: ";"),
            word.cardType.rawValue,
            String(word.isUserAdded),
            word.source.rawValue,
            word.status.rawValue,
            String(word.reviewCount),
            String(word.correctCount),
            String(word.wrongCount),
            word.lastReviewedAt.map(DateCoding.string(from:)) ?? "",
            word.nextReviewAt.map(DateCoding.string(from:)) ?? "",
            String(word.easeFactor),
            String(word.intervalDays),
            String(word.lastIntervalDays),
            String(word.lapses),
            String(word.streak),
            DateCoding.string(from: word.createdAt),
            DateCoding.string(from: word.updatedAt),
            String(word.isArchived)
        ]
    }

    public static func word(from dictionary: [String: String], fallbackNow: Date = Date()) throws -> Word {
        guard let id = UUID(uuidString: try required("id", in: dictionary)) else {
            throw CSVRowDecodeError.invalidField("id")
        }
        guard let level = JLPTLevel(rawValue: try required("level", in: dictionary)) else {
            throw CSVRowDecodeError.invalidField("level")
        }
        guard let partOfSpeech = PartOfSpeech(rawValue: try required("part_of_speech", in: dictionary)) else {
            throw CSVRowDecodeError.invalidField("part_of_speech")
        }
        guard let cardType = CardType(rawValue: try required("card_type", in: dictionary)) else {
            throw CSVRowDecodeError.invalidField("card_type")
        }
        guard let source = WordSource(rawValue: try required("source", in: dictionary)) else {
            throw CSVRowDecodeError.invalidField("source")
        }
        guard let status = LearningStatus(rawValue: try required("status", in: dictionary)) else {
            throw CSVRowDecodeError.invalidField("status")
        }
        guard let createdAt = DateCoding.date(from: try required("created_at", in: dictionary)) else {
            throw CSVRowDecodeError.invalidField("created_at")
        }
        guard let updatedAt = DateCoding.date(from: try required("updated_at", in: dictionary)) else {
            throw CSVRowDecodeError.invalidField("updated_at")
        }

        let translation = try required("translation", in: dictionary)
        let definition = try required("definition", in: dictionary)
        let exampleRU = try required("example_ru", in: dictionary)

        let word = Word(
            id: id,
            wordKanji: try required("kanji", in: dictionary),
            wordHiragana: try required("hiragana", in: dictionary),
            translationRU: translation,
            translationEN: optional("translation_en", in: dictionary) ?? translation,
            definitionRU: definition,
            definitionEN: optional("definition_en", in: dictionary) ?? definition,
            level: level,
            partOfSpeech: partOfSpeech,
            exampleJP: try required("example_jp", in: dictionary),
            exampleRU: exampleRU,
            exampleEN: optional("example_en", in: dictionary) ?? exampleRU,
            tags: dictionary["tags", default: ""].split(separator: ";").map(String.init),
            cardType: cardType,
            isUserAdded: try bool("is_user_added", in: dictionary),
            source: source,
            status: status,
            reviewCount: try int("review_count", in: dictionary),
            correctCount: try int("correct_count", in: dictionary),
            wrongCount: try int("wrong_count", in: dictionary),
            lastReviewedAt: try optionalDate("last_reviewed_at", in: dictionary),
            nextReviewAt: try optionalDate("next_review_at", in: dictionary) ?? fallbackNow,
            easeFactor: try double("ease_factor", in: dictionary),
            intervalDays: try int("interval_days", in: dictionary),
            lastIntervalDays: try int("last_interval_days", in: dictionary),
            lapses: try int("lapses", in: dictionary),
            streak: try int("streak", in: dictionary),
            createdAt: createdAt,
            updatedAt: updatedAt,
            isArchived: try bool("is_archived", in: dictionary)
        )

        let issues = WordValidator.validate(word)
        if let firstIssue = issues.first {
            throw CSVRowDecodeError.validation(csvColumn(for: firstIssue.field))
        }

        return word
    }

    private static func csvColumn(for field: ValidationIssue.Field) -> String {
        switch field {
        case .wordKanji:
            "kanji"
        case .wordHiragana:
            "hiragana"
        case .translationRU:
            "translation"
        case .translationEN:
            "translation_en"
        case .definitionRU:
            "definition"
        case .definitionEN:
            "definition_en"
        case .exampleJP:
            "example_jp"
        case .exampleRU:
            "example_ru"
        case .exampleEN:
            "example_en"
        case .easeFactor:
            "ease_factor"
        case .counters:
            "review_count"
        }
    }

    private static func required(_ field: String, in dictionary: [String: String]) throws -> String {
        guard let value = dictionary[field], !value.isEmpty else {
            throw CSVRowDecodeError.missingField(field)
        }
        return value
    }

    private static func optional(_ field: String, in dictionary: [String: String]) -> String? {
        guard let value = dictionary[field], !value.isEmpty else {
            return nil
        }
        return value
    }

    private static func int(_ field: String, in dictionary: [String: String]) throws -> Int {
        guard let value = Int(try required(field, in: dictionary)) else {
            throw CSVRowDecodeError.invalidField(field)
        }
        return value
    }

    private static func double(_ field: String, in dictionary: [String: String]) throws -> Double {
        guard let value = Double(try required(field, in: dictionary)) else {
            throw CSVRowDecodeError.invalidField(field)
        }
        return value
    }

    private static func bool(_ field: String, in dictionary: [String: String]) throws -> Bool {
        switch try required(field, in: dictionary).lowercased() {
        case "true", "1":
            true
        case "false", "0":
            false
        default:
            throw CSVRowDecodeError.invalidField(field)
        }
    }

    private static func optionalDate(_ field: String, in dictionary: [String: String]) throws -> Date? {
        guard let value = dictionary[field], !value.isEmpty else {
            return nil
        }
        guard let date = DateCoding.date(from: value) else {
            throw CSVRowDecodeError.invalidField(field)
        }
        return date
    }
}

public enum CSVRowDecodeError: Error, CustomStringConvertible, Equatable {
    case missingField(String)
    case invalidField(String)
    case validation(String)

    public var description: String {
        switch self {
        case let .missingField(field):
            "Missing field \(field)."
        case let .invalidField(field):
            "Invalid field \(field)."
        case let .validation(field):
            "Validation failed for \(field)."
        }
    }
}
