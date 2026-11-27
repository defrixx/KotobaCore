import Foundation

public struct StatusCounts: Equatable, Sendable {
    public var total: Int
    public var new: Int
    public var learning: Int
    public var review: Int
    public var mastered: Int
    public var suspended: Int

    public init(total: Int, new: Int, learning: Int, review: Int, mastered: Int, suspended: Int) {
        self.total = total
        self.new = new
        self.learning = learning
        self.review = review
        self.mastered = mastered
        self.suspended = suspended
    }
}

public struct StatisticsSnapshot: Equatable, Sendable {
    public var overall: StatusCounts
    public var byLevel: [JLPTLevel: StatusCounts]
    public var dueToday: Int
    public var frequentMistakes: [Word]
    public var recentSessions: [StudySession]
    public var userUIWords: Int
    public var userCSVWords: Int
    public var builtinWords: Int
}

public struct StatisticsService: Sendable {
    public init() {}

    public func snapshot(
        words: [Word],
        sessions: [StudySession],
        answers: [AnswerHistory] = [],
        now: Date,
        activeLevels: Set<JLPTLevel> = Set(JLPTLevel.allCases),
        cardTypes: Set<CardType> = Set(CardType.allCases),
        mistakeLimit: Int = 15,
        recentSessionLimit: Int = 10
    ) -> StatisticsSnapshot {
        let activeWords = words.filter { !$0.isArchived && activeLevels.contains($0.level) && cardTypes.contains($0.cardType) }
        let byLevel = Dictionary(uniqueKeysWithValues: JLPTLevel.allCases.map { level in
            (level, counts(for: activeWords.filter { $0.level == level }))
        })

        let mistakes = activeWords
            .filter { $0.wrongCount > 0 }
            .sorted {
                if $0.wrongCount != $1.wrongCount {
                    return $0.wrongCount > $1.wrongCount
                }
                return $0.updatedAt > $1.updatedAt
            }
            .prefix(mistakeLimit)

        let activeWordIDs = Set(activeWords.map(\.id))
        let filteredSessions: [StudySession]
        if answers.isEmpty {
            filteredSessions = sessions
        } else {
            let sessionIDs = Set(answers.filter { activeWordIDs.contains($0.wordID) }.map(\.sessionID))
            filteredSessions = sessions.filter { sessionIDs.contains($0.id) }
        }

        let recentSessions = filteredSessions
            .sorted { $0.startedAt > $1.startedAt }
            .prefix(recentSessionLimit)

        return StatisticsSnapshot(
            overall: counts(for: activeWords),
            byLevel: byLevel,
            dueToday: activeWords.filter { $0.isDue(at: now) }.count,
            frequentMistakes: Array(mistakes),
            recentSessions: Array(recentSessions),
            userUIWords: activeWords.filter { $0.source == .userUI }.count,
            userCSVWords: activeWords.filter { $0.source == .userCSV }.count,
            builtinWords: activeWords.filter { $0.source == .builtin }.count
        )
    }

    private func counts(for words: [Word]) -> StatusCounts {
        StatusCounts(
            total: words.count,
            new: words.filter { $0.status == .new }.count,
            learning: words.filter { $0.status == .learning }.count,
            review: words.filter { $0.status == .review }.count,
            mastered: words.filter { $0.status == .mastered }.count,
            suspended: words.filter { $0.status == .suspended }.count
        )
    }
}
