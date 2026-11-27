import Foundation

public struct ValidationIssue: Equatable, Sendable {
    public enum Field: String, Sendable {
        case wordKanji
        case wordHiragana
        case translationRU
        case translationEN
        case definitionRU
        case definitionEN
        case exampleJP
        case exampleRU
        case exampleEN
        case easeFactor
        case counters
    }

    public var field: Field
    public var message: String

    public init(field: Field, message: String) {
        self.field = field
        self.message = message
    }
}

public enum WordValidator {
    public static func validate(_ word: Word) -> [ValidationIssue] {
        var issues: [ValidationIssue] = []

        if word.wordKanji.trimmedForValidation.isEmpty {
            issues.append(.init(field: .wordKanji, message: "Japanese side must not be empty."))
        } else if !JapaneseTextSanitizer.isValidJapaneseSide(word.wordKanji, cardType: word.cardType) {
            issues.append(.init(field: .wordKanji, message: "Japanese side contains unsupported characters or markup."))
        } else if word.cardType == .kanji && !JapaneseTextSanitizer.isSingleKanji(word.wordKanji) {
            issues.append(.init(field: .wordKanji, message: "Kanji cards must use one kanji as the Japanese side."))
        }
        if word.wordHiragana.trimmedForValidation.isEmpty {
            issues.append(.init(field: .wordHiragana, message: "Reading must not be empty."))
        } else if requiresStrictHiragana(word.cardType), !isValidHiraganaReading(word.wordHiragana) {
            issues.append(.init(field: .wordHiragana, message: "Reading must contain only hiragana, long vowel mark, or spaces."))
        }
        if word.translationRU.trimmedForValidation.isEmpty {
            issues.append(.init(field: .translationRU, message: "Translation must not be empty."))
        } else if hasUnsafeStudyText(word.translationRU) {
            issues.append(.init(field: .translationRU, message: "Translation contains unsupported markup, controls, or glued Japanese/Russian text."))
        }
        if word.translationEN.trimmedForValidation.isEmpty {
            issues.append(.init(field: .translationEN, message: "English translation must not be empty."))
        } else if hasUnsafePlainText(word.translationEN) {
            issues.append(.init(field: .translationEN, message: "English translation contains unsupported markup or controls."))
        }
        if word.definitionRU.trimmedForValidation.isEmpty {
            issues.append(.init(field: .definitionRU, message: "Definition must not be empty."))
        } else if hasUnsafeStudyText(word.definitionRU) {
            issues.append(.init(field: .definitionRU, message: "Definition contains unsupported markup, controls, or glued Japanese/Russian text."))
        }
        if word.definitionEN.trimmedForValidation.isEmpty {
            issues.append(.init(field: .definitionEN, message: "English definition must not be empty."))
        } else if hasUnsafePlainText(word.definitionEN) {
            issues.append(.init(field: .definitionEN, message: "English definition contains unsupported markup or controls."))
        }
        if word.exampleJP.trimmedForValidation.isEmpty {
            issues.append(.init(field: .exampleJP, message: "Japanese example must not be empty."))
        } else if JapaneseTextSanitizer.containsControlCharacters(word.exampleJP) || JapaneseTextSanitizer.containsMarkup(word.exampleJP) {
            issues.append(.init(field: .exampleJP, message: "Japanese example contains unsupported markup or control characters."))
        }
        if word.exampleRU.trimmedForValidation.isEmpty {
            issues.append(.init(field: .exampleRU, message: "Russian example must not be empty."))
        } else if hasUnsafeStudyText(word.exampleRU) {
            issues.append(.init(field: .exampleRU, message: "Russian example contains unsupported markup, controls, or glued Japanese/Russian text."))
        }
        if word.exampleEN.trimmedForValidation.isEmpty {
            issues.append(.init(field: .exampleEN, message: "English example must not be empty."))
        } else if hasUnsafePlainText(word.exampleEN) {
            issues.append(.init(field: .exampleEN, message: "English example contains unsupported markup or controls."))
        }
        if word.easeFactor < 1.3 {
            issues.append(.init(field: .easeFactor, message: "Ease factor must be at least 1.3."))
        }
        if [word.reviewCount, word.correctCount, word.wrongCount, word.intervalDays, word.lastIntervalDays, word.lapses, word.streak].contains(where: { $0 < 0 }) {
            issues.append(.init(field: .counters, message: "Progress counters must not be negative."))
        }

        return issues
    }

    public static func isValidHiraganaReading(_ value: String) -> Bool {
        value.unicodeScalars.allSatisfy { scalar in
            scalar.value == 0x20 ||
            scalar.value == 0x3000 ||
            scalar.value == 0x30FC ||
            (0x3040...0x309F).contains(scalar.value)
        }
    }

    public static func requiresStrictHiragana(_ cardType: CardType) -> Bool {
        switch cardType {
        case .vocabulary, .kanji:
            true
        case .grammar, .phrase, .sentence:
            false
        }
    }

    private static func hasUnsafeStudyText(_ value: String) -> Bool {
        JapaneseTextSanitizer.containsControlCharacters(value) ||
            JapaneseTextSanitizer.containsMarkup(value) ||
            JapaneseTextSanitizer.hasGluedJapaneseAndCyrillic(value)
    }

    private static func hasUnsafePlainText(_ value: String) -> Bool {
        JapaneseTextSanitizer.containsControlCharacters(value) ||
            JapaneseTextSanitizer.containsMarkup(value)
    }
}

private extension String {
    var trimmedForValidation: String {
        trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
