import Foundation

public enum AnswerGrade: Equatable, Sendable {
    case correct
    case wrong
}

public enum ReviewRating: String, Codable, CaseIterable, Sendable {
    case again
    case hard
    case good
    case easy

    public var answerGrade: AnswerGrade {
        switch self {
        case .again:
            .wrong
        case .hard, .good, .easy:
            .correct
        }
    }
}

public struct SRSScheduler: Sendable {
    public init() {}

    public func reviewed(_ word: Word, rating: ReviewRating, now: Date) -> Word {
        var reviewed = reviewed(word, grade: rating.answerGrade, now: now)
        switch rating {
        case .again:
            break
        case .hard:
            reviewed.easeFactor = max(1.3, reviewed.easeFactor - 0.15)
            reviewed.intervalDays = max(1, min(reviewed.intervalDays, max(word.intervalDays + 1, 1)))
            reviewed.nextReviewAt = Calendar(identifier: .gregorian).date(byAdding: .day, value: reviewed.intervalDays, to: now)
        case .good:
            break
        case .easy:
            reviewed.easeFactor += 0.15
            reviewed.intervalDays = max(reviewed.intervalDays + 1, Int((Double(max(reviewed.intervalDays, 1)) * 1.3).rounded()))
            reviewed.nextReviewAt = Calendar(identifier: .gregorian).date(byAdding: .day, value: reviewed.intervalDays, to: now)
        }
        return reviewed
    }

    public func reviewed(_ word: Word, grade: AnswerGrade, now: Date) -> Word {
        var updated = word
        updated.reviewCount += 1
        updated.lastReviewedAt = now
        updated.updatedAt = now

        switch grade {
        case .correct:
            applyCorrectAnswer(to: &updated)
        case .wrong:
            applyWrongAnswer(to: &updated)
        }

        if updated.intervalDays > 0 {
            updated.nextReviewAt = Calendar(identifier: .gregorian).date(
                byAdding: .day,
                value: updated.intervalDays,
                to: now
            )
        } else {
            updated.nextReviewAt = Calendar(identifier: .gregorian).date(
                byAdding: .minute,
                value: 10,
                to: now
            )
        }

        return updated
    }

    private func applyCorrectAnswer(to word: inout Word) {
        word.correctCount += 1
        word.streak += 1

        switch word.status {
        case .new:
            word.status = .learning
            word.lastIntervalDays = word.intervalDays
            word.intervalDays = 1
        case .learning:
            word.lastIntervalDays = word.intervalDays
            word.intervalDays = 3
            if word.streak >= 2 {
                word.status = .review
            }
        case .review:
            word.lastIntervalDays = word.intervalDays
            word.intervalDays = max(word.intervalDays + 1, Int((Double(max(word.intervalDays, 1)) * word.easeFactor).rounded()))
            if word.correctCount >= 5 && word.streak >= 5 {
                word.status = .mastered
            }
        case .mastered:
            word.lastIntervalDays = word.intervalDays
            word.intervalDays = max(30, Int((Double(max(word.intervalDays, 30)) * word.easeFactor).rounded()))
        case .suspended:
            word.nextReviewAt = nil
        }
    }

    private func applyWrongAnswer(to word: inout Word) {
        word.wrongCount += 1
        word.lapses += 1
        word.streak = 0
        word.easeFactor = max(1.3, word.easeFactor - 0.2)

        switch word.status {
        case .new:
            word.status = .learning
            word.lastIntervalDays = word.intervalDays
            word.intervalDays = 0
        case .learning:
            word.lastIntervalDays = word.intervalDays
            word.intervalDays = 0
        case .review:
            word.status = .learning
            word.lastIntervalDays = word.intervalDays
            word.intervalDays = 1
        case .mastered:
            word.status = .review
            word.lastIntervalDays = word.intervalDays
            word.intervalDays = 3
        case .suspended:
            word.nextReviewAt = nil
        }
    }
}
