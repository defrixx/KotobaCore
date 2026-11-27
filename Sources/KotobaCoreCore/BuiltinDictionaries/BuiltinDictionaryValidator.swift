import Foundation

public struct BuiltinDictionaryIssue: Equatable, Sendable {
    public var message: String

    public init(message: String) {
        self.message = message
    }
}

public enum BuiltinDictionaryValidator {
    public static func validate(words: [Word], requiredCountPerLevel: Int = 100, exactCountPerLevel: Bool = false) -> [BuiltinDictionaryIssue] {
        var issues: [BuiltinDictionaryIssue] = []

        for level in JLPTLevel.allCases {
            let levelWords = words.filter { $0.level == level }
            if exactCountPerLevel && levelWords.count != requiredCountPerLevel {
                issues.append(.init(message: "\(level.rawValue) must contain exactly \(requiredCountPerLevel) words, got \(levelWords.count)."))
            } else if !exactCountPerLevel && levelWords.count < requiredCountPerLevel {
                issues.append(.init(message: "\(level.rawValue) must contain at least \(requiredCountPerLevel) words, got \(levelWords.count)."))
            }

            let grouped = Dictionary(grouping: levelWords, by: { $0.deduplicationKeyForBuiltinValidation })
            for (key, duplicates) in grouped where duplicates.count > 1 {
                issues.append(.init(message: "Duplicate built-in word in \(level.rawValue): \(key)."))
            }
        }

        for word in words {
            if word.source != .builtin || word.isUserAdded {
                issues.append(.init(message: "Built-in dictionary contains non-built-in word \(word.id)."))
            }
            let validationIssues = WordValidator.validate(word)
            issues.append(contentsOf: validationIssues.map { .init(message: "\(word.id) \($0.field.rawValue): \($0.message)") })
        }

        return issues
    }
}

private extension Word {
    var deduplicationKeyForBuiltinValidation: String {
        [
            wordKanji.trimmingCharacters(in: .whitespacesAndNewlines),
            wordHiragana.trimmingCharacters(in: .whitespacesAndNewlines),
            translationRU.trimmingCharacters(in: .whitespacesAndNewlines),
            translationEN.trimmingCharacters(in: .whitespacesAndNewlines)
        ].joined(separator: "\u{1F}")
    }
}
