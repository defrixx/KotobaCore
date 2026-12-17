import Foundation

public struct AnswerOption: Equatable, Sendable {
    public var text: String
    public var definition: String?
    public var isCorrect: Bool

    public init(text: String, definition: String? = nil, isCorrect: Bool) {
        self.text = text
        self.definition = definition
        self.isCorrect = isCorrect
    }
}

public struct AnswerOptionGenerator: Sendable {
    public init() {}

    public func options(
        for word: Word,
        candidates: [Word],
        requestedCount: Int,
        language: AppLanguage = .ru
    ) -> [AnswerOption] {
        var rng = SystemRandomNumberGenerator()
        return options(for: word, candidates: candidates, requestedCount: requestedCount, language: language, rng: &rng)
    }

    public func options<R: RandomNumberGenerator>(
        for word: Word,
        candidates: [Word],
        requestedCount: Int,
        language: AppLanguage = .ru,
        rng: inout R
    ) -> [AnswerOption] {
        let correctText = Self.studyTranslation(from: word.localizedTranslation(for: language))
        let correct = AnswerOption(text: correctText, definition: word.localizedDefinition(for: language), isCorrect: true)
        guard requestedCount > 1 else { return [correct] }

        var seen = Set([correctText.normalizedOption])
        let eligible = candidates.filter { candidate in
            candidate.id != word.id && !candidate.isArchived && candidate.status != .suspended
        }
        let pools = distractorPools(for: word, candidates: eligible)
        var distractors: [AnswerOption] = []
        let maxDistractors = max(0, requestedCount - 1)

        for pool in pools {
            var shuffledPool = pool
            shuffledPool.shuffle(using: &rng)
            for candidate in shuffledPool where distractors.count < maxDistractors {
                guard let option = option(from: candidate, language: language, seen: &seen) else { continue }
                distractors.append(option)
            }
            if distractors.count == maxDistractors { break }
        }

        var result = [correct] + distractors
        result.shuffle(using: &rng)
        return result
    }

    public func contextualOptions(
        for word: Word,
        candidates: [Word],
        requestedCount: Int,
        language: AppLanguage,
        cue: (Word) -> String,
        response: (Word) -> String,
        accepts: (Word) -> Bool = { _ in true }
    ) -> [AnswerOption] {
        let correctText = response(word).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !correctText.isEmpty else { return [] }
        let currentCue = cue(word)
        var seen = Set([correctText.normalizedOption])
        var choices = [AnswerOption(text: correctText, definition: word.localizedDefinition(for: language), isCorrect: true)]
        let count = max(1, requestedCount)
        for candidate in candidates.shuffled() {
            guard choices.count < count else { break }
            guard candidate.id != word.id, !candidate.isArchived, candidate.status != .suspended,
                  accepts(candidate), !Self.cuesAreEquivalent(currentCue, cue(candidate)) else { continue }
            let text = response(candidate).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty, seen.insert(text.normalizedOption).inserted else { continue }
            choices.append(AnswerOption(text: text, definition: candidate.localizedDefinition(for: language), isCorrect: false))
        }
        return choices.shuffled()
    }

    /// A choice whose cue is identical to the current cue cannot safely be scored as wrong.
    public static func cuesAreEquivalent(_ lhs: String, _ rhs: String) -> Bool {
        func normalize(_ value: String) -> String {
            value.precomposedStringWithCompatibilityMapping
                .split(whereSeparator: { $0.isWhitespace })
                .joined(separator: " ")
                .lowercased()
        }
        return normalize(lhs) == normalize(rhs)
    }

    public static func studyTranslation(from text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let withoutBullet = trimmed.hasPrefix("・")
            ? String(trimmed.dropFirst()).trimmingCharacters(in: .whitespacesAndNewlines)
            : trimmed
        guard let firstRussianIndex = withoutBullet.firstIndex(where: { $0.isCyrillic }) else {
            return withoutBullet
        }
        guard firstRussianIndex != withoutBullet.startIndex else {
            return withoutBullet
        }
        let leadingText = withoutBullet[..<firstRussianIndex]
        guard leadingText.contains(where: { $0.isJapaneseScript }) else {
            return withoutBullet
        }
        return String(withoutBullet[firstRussianIndex...]).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func distractorPools(for word: Word, candidates: [Word]) -> [[Word]] {
        let sameTypeSameLevel = candidates.filter { $0.cardType == word.cardType && $0.level == word.level }
        let sameTypeAdjacentLevel = candidates.filter {
            $0.cardType == word.cardType &&
                $0.level != word.level &&
                abs($0.level.rank - word.level.rank) == 1
        }
        let sameTypeOtherLevel = candidates.filter {
            $0.cardType == word.cardType &&
                $0.level != word.level &&
                abs($0.level.rank - word.level.rank) != 1
        }
        let sameLevelAnyType = candidates.filter { $0.cardType != word.cardType && $0.level == word.level }
        let fallback = candidates.filter { $0.cardType != word.cardType && $0.level != word.level }
        return [sameTypeSameLevel, sameTypeAdjacentLevel, sameTypeOtherLevel, sameLevelAnyType, fallback]
    }

    private func option(from candidate: Word, language: AppLanguage, seen: inout Set<String>) -> AnswerOption? {
        let text = Self.studyTranslation(from: candidate.localizedTranslation(for: language))
        let normalized = text.normalizedOption
        guard !normalized.isEmpty, !seen.contains(normalized) else { return nil }
        seen.insert(normalized)
        return AnswerOption(
            text: text,
            definition: candidate.localizedDefinition(for: language),
            isCorrect: false
        )
    }
}

private extension String {
    var normalizedOption: String {
        trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}

private extension Character {
    var isCyrillic: Bool {
        unicodeScalars.contains { scalar in
            (0x0400...0x052F).contains(Int(scalar.value))
        }
    }

    var isJapaneseScript: Bool {
        unicodeScalars.contains { scalar in
            let value = Int(scalar.value)
            return (0x3040...0x30FF).contains(value) ||
                (0x3400...0x9FFF).contains(value) ||
                (0xFF66...0xFF9F).contains(value)
        }
    }
}
