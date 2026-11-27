import Foundation

public enum WordBulkOperations {
    public static func setArchived(_ isArchived: Bool, words: [Word], now: Date) -> [Word] {
        words.map { word in
            var updated = word
            updated.isArchived = isArchived
            updated.updatedAt = now
            return updated
        }
    }

    public static func addTag(_ tag: String, words: [Word], now: Date) -> [Word] {
        let normalizedTag = tag.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalizedTag.isEmpty else { return words }
        return words.map { word in
            var updated = word
            if !updated.tags.contains(normalizedTag) {
                updated.tags.append(normalizedTag)
            }
            updated.updatedAt = now
            return updated
        }
    }

    public static func removeTag(_ tag: String, words: [Word], now: Date) -> [Word] {
        let normalizedTag = tag.trimmingCharacters(in: .whitespacesAndNewlines)
        return words.map { word in
            var updated = word
            updated.tags.removeAll { $0 == normalizedTag }
            updated.updatedAt = now
            return updated
        }
    }

    public static func resetProgress(words: [Word], now: Date) -> [Word] {
        words.map { word in
            var updated = word
            updated.status = .new
            updated.reviewCount = 0
            updated.correctCount = 0
            updated.wrongCount = 0
            updated.lastReviewedAt = nil
            updated.nextReviewAt = now
            updated.easeFactor = 2.5
            updated.intervalDays = 0
            updated.lastIntervalDays = 0
            updated.lapses = 0
            updated.streak = 0
            updated.updatedAt = now
            return updated
        }
    }

    public static func setSuspended(_ isSuspended: Bool, words: [Word], now: Date) -> [Word] {
        words.map { word in
            var updated = word
            updated.status = isSuspended ? .suspended : .new
            updated.updatedAt = now
            return updated
        }
    }

    public static func changeLevel(_ level: JLPTLevel, words: [Word], now: Date) -> [Word] {
        words.map { word in
            guard word.isUserAdded else { return word }
            var updated = word
            updated.level = level
            updated.updatedAt = now
            return updated
        }
    }
}
