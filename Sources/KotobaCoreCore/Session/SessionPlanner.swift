import Foundation

public struct SessionRequest: Equatable, Sendable {
    public var mode: StudyMode
    public var taskMode: StudyTaskMode
    public var level: JLPTLevel?
    public var size: SessionSize
    public var settings: AppSettings
    public var cardTypes: Set<CardType>

    public init(
        mode: StudyMode,
        taskMode: StudyTaskMode,
        level: JLPTLevel?,
        size: SessionSize,
        settings: AppSettings,
        cardTypes: Set<CardType> = Set(CardType.allCases)
    ) {
        self.mode = mode
        self.taskMode = taskMode
        self.level = level
        self.size = size
        self.settings = settings
        self.cardTypes = cardTypes
    }
}

public struct SessionPlanner: Sendable {
    public init() {}

    public func plan(
        words: [Word],
        request: SessionRequest,
        answers: [AnswerHistory] = [],
        now: Date,
        calendar: Calendar = .current
    ) -> [Word] {
        var rng = SystemRandomNumberGenerator()
        return plan(words: words, request: request, answers: answers, now: now, calendar: calendar, rng: &rng)
    }

    public func plan<R: RandomNumberGenerator>(
        words: [Word],
        request: SessionRequest,
        answers: [AnswerHistory] = [],
        now: Date,
        calendar: Calendar = .current,
        rng: inout R
    ) -> [Word] {
        let eligible = words.filter { word in
            if word.isArchived || word.status == .suspended { return false }
            if !request.cardTypes.contains(word.cardType) { return false }
            if !request.settings.activeLevels.contains(word.level) { return false }
            if let level = request.level, word.level != level { return false }
            switch request.mode {
            case .mix:
                break
            case .builtin:
                if word.source != .builtin { return false }
            case .user:
                if !word.isUserAdded { return false }
            }
            switch request.taskMode {
            case .dueToday:
                return word.status != .new && word.isDue(at: now)
            case .newOnly:
                return word.status == .new
            case .mixedSRS:
                return word.isDue(at: now) || word.status == .new
            case .studied:
                return word.status == .learning || word.status == .review || word.status == .mastered
            case .free:
                return true
            }
        }

        let ordered = order(eligible, request: request, rng: &rng)
        let introducedToday = introducedWordIDsToday(answers: answers, now: now, calendar: calendar)
        let limitedByNewWordPolicy = applyNewWordLimit(
            ordered,
            request: request,
            alreadyIntroducedToday: introducedToday.count
        )

        switch request.size {
        case .all:
            return limitedByNewWordPolicy
        case let .finite(count):
            return Array(limitedByNewWordPolicy.prefix(count))
        }
    }

    private func order<R: RandomNumberGenerator>(_ words: [Word], request: SessionRequest, rng: inout R) -> [Word] {
        if request.settings.newWordOrder == .random {
            var shuffled = words
            shuffled.shuffle(using: &rng)
            return shuffled
        }

        return words.sorted { lhs, rhs in
            if lhs.status == .new || rhs.status == .new {
                let sourcePriority = compareSource(lhs, rhs, priority: request.settings.newWordSourcePriority)
                if let sourcePriority { return sourcePriority }

                switch request.settings.newWordOrder {
                case .jlpt:
                    if lhs.level.rank != rhs.level.rank {
                        return lhs.level.rank > rhs.level.rank
                    }
                case .createdAt:
                    if lhs.createdAt != rhs.createdAt {
                        return lhs.createdAt < rhs.createdAt
                    }
                case .random:
                    break
                }
            }

            return (lhs.nextReviewAt ?? lhs.createdAt) < (rhs.nextReviewAt ?? rhs.createdAt)
        }
    }

    private func compareSource(_ lhs: Word, _ rhs: Word, priority: NewWordSourcePriority) -> Bool? {
        switch priority {
        case .mixed:
            return nil
        case .userFirst:
            if lhs.isUserAdded != rhs.isUserAdded {
                return lhs.isUserAdded
            }
        case .builtinFirst:
            if lhs.source != rhs.source {
                return lhs.source == .builtin
            }
        }
        return nil
    }

    private func introducedWordIDsToday(answers: [AnswerHistory], now: Date, calendar: Calendar) -> Set<UUID> {
        let firstAnswerByWord = Dictionary(grouping: answers, by: \.wordID).compactMapValues {
            $0.map(\.answeredAt).min()
        }
        return Set(firstAnswerByWord.compactMap { wordID, firstAnswer in
            calendar.isDate(firstAnswer, inSameDayAs: now) ? wordID : nil
        })
    }

    private func applyNewWordLimit(_ words: [Word], request: SessionRequest, alreadyIntroducedToday: Int) -> [Word] {
        guard request.taskMode == .newOnly || request.taskMode == .mixedSRS else {
            return words
        }

        let remainingNewWordCount = max(0, request.settings.dailyNewWordLimit - alreadyIntroducedToday)
        var newCount = 0
        return words.filter { word in
            guard word.status == .new else { return true }
            guard newCount < remainingNewWordCount else { return false }
            newCount += 1
            return true
        }
    }
}
