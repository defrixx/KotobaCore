import Foundation

public enum JLPTLevel: String, Codable, CaseIterable, Sendable {
    case n5 = "N5"
    case n4 = "N4"
    case n3 = "N3"
    case n2 = "N2"
    case n1 = "N1"

    public var rank: Int {
        switch self {
        case .n5: 5
        case .n4: 4
        case .n3: 3
        case .n2: 2
        case .n1: 1
        }
    }
}

public enum PartOfSpeech: String, Codable, CaseIterable, Sendable {
    case noun
    case verb
    case iAdjective = "i_adjective"
    case naAdjective = "na_adjective"
    case adverb
    case particle
    case expression
    case counter
    case other
}

public enum CardType: String, Codable, CaseIterable, Sendable {
    case vocabulary
    case kanji
    case grammar
    case phrase
    case sentence
}

public enum WordSource: String, Codable, CaseIterable, Sendable {
    case builtin
    case userUI = "user_ui"
    case userCSV = "user_csv"
}

public enum LearningStatus: String, Codable, CaseIterable, Sendable {
    case new
    case learning
    case review
    case mastered
    case suspended
}

public enum StudyMode: String, Codable, CaseIterable, Sendable {
    case mix
    case builtin
    case user
}

public enum StudyTaskMode: String, Codable, CaseIterable, Sendable {
    case dueToday = "due_today"
    case newOnly = "new_only"
    case mixedSRS = "mixed_srs"
    case studied
    case free
}

public enum CardDirection: String, Codable, CaseIterable, Sendable {
    case kanjiToRU = "kanji_to_ru"
    case hiraganaToRU = "hiragana_to_ru"
    case ruToKanji = "ru_to_kanji"
    case kanjiToHiragana = "kanji_to_hiragana"
    case readingToKanji = "reading_to_kanji"
    case mixed
}

public enum SessionSize: Equatable, Sendable {
    case finite(Int)
    case all
}

public enum NewWordOrder: String, Codable, CaseIterable, Sendable {
    case jlpt
    case createdAt = "created_at"
    case random
}

public enum NewWordSourcePriority: String, Codable, CaseIterable, Sendable {
    case userFirst = "user_first"
    case builtinFirst = "builtin_first"
    case mixed
}

public enum AppTheme: String, Codable, CaseIterable, Sendable {
    case system
    case light
    case dark
}

public enum AppLanguage: String, Codable, CaseIterable, Sendable {
    case system
    case ru
    case en

    /// Resolves the saved preference without losing the user's explicit choice.
    public func resolved(systemLocale: Locale = Locale(identifier: Locale.preferredLanguages.first ?? Locale.current.identifier)) -> AppLanguage {
        guard self == .system else { return self }
        return systemLocale.language.languageCode?.identifier == "ru" ? .ru : .en
    }
}

public struct Word: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var wordKanji: String
    public var wordHiragana: String
    public var translationRU: String
    public var translationEN: String
    public var definitionRU: String
    public var definitionEN: String
    public var level: JLPTLevel
    public var partOfSpeech: PartOfSpeech
    public var exampleJP: String
    public var exampleRU: String
    public var exampleEN: String
    public var tags: [String]
    public var cardType: CardType
    public var isUserAdded: Bool
    public var source: WordSource
    public var status: LearningStatus
    public var reviewCount: Int
    public var correctCount: Int
    public var wrongCount: Int
    public var lastReviewedAt: Date?
    public var nextReviewAt: Date?
    public var easeFactor: Double
    public var intervalDays: Int
    public var lastIntervalDays: Int
    public var lapses: Int
    public var streak: Int
    public var createdAt: Date
    public var updatedAt: Date
    public var isArchived: Bool

    enum CodingKeys: String, CodingKey {
        case id
        case wordKanji
        case wordHiragana
        case translationRU
        case translationEN
        case definitionRU
        case definitionEN
        case level
        case partOfSpeech
        case exampleJP
        case exampleRU
        case exampleEN
        case tags
        case cardType
        case isUserAdded
        case source
        case status
        case reviewCount
        case correctCount
        case wrongCount
        case lastReviewedAt
        case nextReviewAt
        case easeFactor
        case intervalDays
        case lastIntervalDays
        case lapses
        case streak
        case createdAt
        case updatedAt
        case isArchived
    }

    public init(
        id: UUID = UUID(),
        wordKanji: String,
        wordHiragana: String,
        translationRU: String,
        translationEN: String = "",
        definitionRU: String,
        definitionEN: String = "",
        level: JLPTLevel,
        partOfSpeech: PartOfSpeech,
        exampleJP: String,
        exampleRU: String,
        exampleEN: String = "",
        tags: [String] = [],
        cardType: CardType = .vocabulary,
        isUserAdded: Bool,
        source: WordSource,
        status: LearningStatus = .new,
        reviewCount: Int = 0,
        correctCount: Int = 0,
        wrongCount: Int = 0,
        lastReviewedAt: Date? = nil,
        nextReviewAt: Date? = nil,
        easeFactor: Double = 2.5,
        intervalDays: Int = 0,
        lastIntervalDays: Int = 0,
        lapses: Int = 0,
        streak: Int = 0,
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        isArchived: Bool = false
    ) {
        self.id = id
        self.wordKanji = wordKanji
        self.wordHiragana = wordHiragana
        self.translationRU = translationRU
        self.translationEN = translationEN.isEmpty ? translationRU : translationEN
        self.definitionRU = definitionRU
        self.definitionEN = definitionEN.isEmpty ? definitionRU : definitionEN
        self.level = level
        self.partOfSpeech = partOfSpeech
        self.exampleJP = exampleJP
        self.exampleRU = exampleRU
        self.exampleEN = exampleEN.isEmpty ? exampleRU : exampleEN
        self.tags = tags
        self.cardType = cardType
        self.isUserAdded = isUserAdded
        self.source = source
        self.status = status
        self.reviewCount = reviewCount
        self.correctCount = correctCount
        self.wrongCount = wrongCount
        self.lastReviewedAt = lastReviewedAt
        self.nextReviewAt = nextReviewAt ?? createdAt
        self.easeFactor = easeFactor
        self.intervalDays = intervalDays
        self.lastIntervalDays = lastIntervalDays
        self.lapses = lapses
        self.streak = streak
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.isArchived = isArchived
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let translationRU = try container.decode(String.self, forKey: .translationRU)
        let definitionRU = try container.decode(String.self, forKey: .definitionRU)
        let exampleRU = try container.decode(String.self, forKey: .exampleRU)
        self.init(
            id: try container.decode(UUID.self, forKey: .id),
            wordKanji: try container.decode(String.self, forKey: .wordKanji),
            wordHiragana: try container.decode(String.self, forKey: .wordHiragana),
            translationRU: translationRU,
            translationEN: try container.decodeIfPresent(String.self, forKey: .translationEN) ?? translationRU,
            definitionRU: definitionRU,
            definitionEN: try container.decodeIfPresent(String.self, forKey: .definitionEN) ?? definitionRU,
            level: try container.decode(JLPTLevel.self, forKey: .level),
            partOfSpeech: try container.decode(PartOfSpeech.self, forKey: .partOfSpeech),
            exampleJP: try container.decode(String.self, forKey: .exampleJP),
            exampleRU: exampleRU,
            exampleEN: try container.decodeIfPresent(String.self, forKey: .exampleEN) ?? exampleRU,
            tags: try container.decodeIfPresent([String].self, forKey: .tags) ?? [],
            cardType: try container.decode(CardType.self, forKey: .cardType),
            isUserAdded: try container.decode(Bool.self, forKey: .isUserAdded),
            source: try container.decode(WordSource.self, forKey: .source),
            status: try container.decodeIfPresent(LearningStatus.self, forKey: .status) ?? .new,
            reviewCount: try container.decodeIfPresent(Int.self, forKey: .reviewCount) ?? 0,
            correctCount: try container.decodeIfPresent(Int.self, forKey: .correctCount) ?? 0,
            wrongCount: try container.decodeIfPresent(Int.self, forKey: .wrongCount) ?? 0,
            lastReviewedAt: try container.decodeIfPresent(Date.self, forKey: .lastReviewedAt),
            nextReviewAt: try container.decodeIfPresent(Date.self, forKey: .nextReviewAt),
            easeFactor: try container.decodeIfPresent(Double.self, forKey: .easeFactor) ?? 2.5,
            intervalDays: try container.decodeIfPresent(Int.self, forKey: .intervalDays) ?? 0,
            lastIntervalDays: try container.decodeIfPresent(Int.self, forKey: .lastIntervalDays) ?? 0,
            lapses: try container.decodeIfPresent(Int.self, forKey: .lapses) ?? 0,
            streak: try container.decodeIfPresent(Int.self, forKey: .streak) ?? 0,
            createdAt: try container.decode(Date.self, forKey: .createdAt),
            updatedAt: try container.decode(Date.self, forKey: .updatedAt),
            isArchived: try container.decodeIfPresent(Bool.self, forKey: .isArchived) ?? false
        )
    }
}

public extension Word {
    func localizedTranslation(for language: AppLanguage) -> String {
        switch language.resolved() {
        case .en:
            translationEN.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? translationRU : translationEN
        case .system, .ru:
            translationRU
        }
    }

    func localizedDefinition(for language: AppLanguage) -> String {
        switch language.resolved() {
        case .en:
            definitionEN.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? definitionRU : definitionEN
        case .system, .ru:
            definitionRU
        }
    }

    func localizedExampleTranslation(for language: AppLanguage) -> String {
        switch language.resolved() {
        case .en:
            exampleEN.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? exampleRU : exampleEN
        case .system, .ru:
            exampleRU
        }
    }
}

public struct BuiltinWordOverride: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var builtinWordID: UUID
    public var wordHiragana: String?
    public var translationRU: String?
    public var translationEN: String?
    public var definitionRU: String?
    public var definitionEN: String?
    public var partOfSpeech: PartOfSpeech?
    public var exampleJP: String?
    public var exampleRU: String?
    public var exampleEN: String?
    public var tags: [String]?
    public var isArchived: Bool?
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        builtinWordID: UUID,
        wordHiragana: String? = nil,
        translationRU: String? = nil,
        translationEN: String? = nil,
        definitionRU: String? = nil,
        definitionEN: String? = nil,
        partOfSpeech: PartOfSpeech? = nil,
        exampleJP: String? = nil,
        exampleRU: String? = nil,
        exampleEN: String? = nil,
        tags: [String]? = nil,
        isArchived: Bool? = nil,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.builtinWordID = builtinWordID
        self.wordHiragana = wordHiragana
        self.translationRU = translationRU
        self.translationEN = translationEN
        self.definitionRU = definitionRU
        self.definitionEN = definitionEN
        self.partOfSpeech = partOfSpeech
        self.exampleJP = exampleJP
        self.exampleRU = exampleRU
        self.exampleEN = exampleEN
        self.tags = tags
        self.isArchived = isArchived
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

public struct StudySession: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var startedAt: Date
    public var finishedAt: Date?
    public var mode: StudyMode
    public var studyTaskMode: StudyTaskMode
    public var levelFilter: JLPTLevel?
    public var direction: CardDirection
    public var requestedSize: Int?
    public var totalQuestions: Int
    public var correctAnswers: Int
    public var wrongAnswers: Int
    public var wasAbandoned: Bool

    public init(
        id: UUID = UUID(),
        startedAt: Date,
        finishedAt: Date? = nil,
        mode: StudyMode,
        studyTaskMode: StudyTaskMode,
        levelFilter: JLPTLevel? = nil,
        direction: CardDirection,
        requestedSize: Int? = nil,
        totalQuestions: Int = 0,
        correctAnswers: Int = 0,
        wrongAnswers: Int = 0,
        wasAbandoned: Bool = false
    ) {
        self.id = id
        self.startedAt = startedAt
        self.finishedAt = finishedAt
        self.mode = mode
        self.studyTaskMode = studyTaskMode
        self.levelFilter = levelFilter
        self.direction = direction
        self.requestedSize = requestedSize
        self.totalQuestions = totalQuestions
        self.correctAnswers = correctAnswers
        self.wrongAnswers = wrongAnswers
        self.wasAbandoned = wasAbandoned
    }
}

public struct AnswerHistory: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var sessionID: UUID
    public var wordID: UUID
    public var selectedAnswer: String
    public var correctAnswer: String
    public var isCorrect: Bool
    public var answeredAt: Date
    public var responseTimeMS: Int?
    public var direction: CardDirection
    public var reviewRating: ReviewRating?

    public init(
        id: UUID = UUID(),
        sessionID: UUID,
        wordID: UUID,
        selectedAnswer: String,
        correctAnswer: String,
        isCorrect: Bool,
        answeredAt: Date,
        responseTimeMS: Int? = nil,
        direction: CardDirection,
        reviewRating: ReviewRating? = nil
    ) {
        self.id = id
        self.sessionID = sessionID
        self.wordID = wordID
        self.selectedAnswer = selectedAnswer
        self.correctAnswer = correctAnswer
        self.isCorrect = isCorrect
        self.answeredAt = answeredAt
        self.responseTimeMS = responseTimeMS
        self.direction = direction
        self.reviewRating = reviewRating
    }
}

public struct AppSettings: Codable, Equatable, Sendable {
    public var activeLevels: Set<JLPTLevel>
    public var onboardingCompleted: Bool
    public var onboardingLevel: JLPTLevel?
    public var showFurigana: Bool
    public var defaultDirection: CardDirection
    public var answerOptionCount: Int
    public var autoRateAnswers: Bool
    public var answerSoundsEnabled: Bool
    public var showDefinitionAfterAnswer: Bool
    public var showExampleAfterAnswer: Bool
    public var dailyNewWordLimit: Int
    public var newWordOrder: NewWordOrder
    public var newWordSourcePriority: NewWordSourcePriority
    public var theme: AppTheme
    public var language: AppLanguage
    public var favoriteGrammarIDs: Set<String>

    public init(
        activeLevels: Set<JLPTLevel> = Set(JLPTLevel.allCases),
        onboardingCompleted: Bool = false,
        onboardingLevel: JLPTLevel? = nil,
        showFurigana: Bool = true,
        defaultDirection: CardDirection = .mixed,
        answerOptionCount: Int = 4,
        autoRateAnswers: Bool = false,
        answerSoundsEnabled: Bool = true,
        showDefinitionAfterAnswer: Bool = true,
        showExampleAfterAnswer: Bool = true,
        dailyNewWordLimit: Int = 10,
        newWordOrder: NewWordOrder = .jlpt,
        newWordSourcePriority: NewWordSourcePriority = .userFirst,
        theme: AppTheme = .system,
        language: AppLanguage = .system,
        favoriteGrammarIDs: Set<String> = []
    ) {
        self.activeLevels = activeLevels
        self.onboardingCompleted = onboardingCompleted
        self.onboardingLevel = onboardingLevel
        self.showFurigana = showFurigana
        self.defaultDirection = defaultDirection
        self.answerOptionCount = answerOptionCount
        self.autoRateAnswers = autoRateAnswers
        self.answerSoundsEnabled = answerSoundsEnabled
        self.showDefinitionAfterAnswer = showDefinitionAfterAnswer
        self.showExampleAfterAnswer = showExampleAfterAnswer
        self.dailyNewWordLimit = dailyNewWordLimit
        self.newWordOrder = newWordOrder
        self.newWordSourcePriority = newWordSourcePriority
        self.theme = theme
        self.language = language
        self.favoriteGrammarIDs = favoriteGrammarIDs
    }

    private enum CodingKeys: String, CodingKey {
        case activeLevels
        case onboardingCompleted
        case onboardingLevel
        case showFurigana
        case defaultDirection
        case answerOptionCount
        case autoRateAnswers
        case answerSoundsEnabled
        case showDefinitionAfterAnswer
        case showExampleAfterAnswer
        case dailyNewWordLimit
        case newWordOrder
        case newWordSourcePriority
        case theme
        case language
        case favoriteGrammarIDs
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        activeLevels = try container.decodeIfPresent(Set<JLPTLevel>.self, forKey: .activeLevels) ?? Set(JLPTLevel.allCases)
        onboardingCompleted = try container.decodeIfPresent(Bool.self, forKey: .onboardingCompleted) ?? false
        onboardingLevel = try container.decodeIfPresent(JLPTLevel.self, forKey: .onboardingLevel)
        showFurigana = try container.decodeIfPresent(Bool.self, forKey: .showFurigana) ?? true
        defaultDirection = try container.decodeIfPresent(CardDirection.self, forKey: .defaultDirection) ?? .mixed
        answerOptionCount = try container.decodeIfPresent(Int.self, forKey: .answerOptionCount) ?? 4
        autoRateAnswers = try container.decodeIfPresent(Bool.self, forKey: .autoRateAnswers) ?? false
        answerSoundsEnabled = try container.decodeIfPresent(Bool.self, forKey: .answerSoundsEnabled) ?? true
        showDefinitionAfterAnswer = try container.decodeIfPresent(Bool.self, forKey: .showDefinitionAfterAnswer) ?? true
        showExampleAfterAnswer = try container.decodeIfPresent(Bool.self, forKey: .showExampleAfterAnswer) ?? true
        dailyNewWordLimit = try container.decodeIfPresent(Int.self, forKey: .dailyNewWordLimit) ?? 10
        newWordOrder = try container.decodeIfPresent(NewWordOrder.self, forKey: .newWordOrder) ?? .jlpt
        newWordSourcePriority = try container.decodeIfPresent(NewWordSourcePriority.self, forKey: .newWordSourcePriority) ?? .userFirst
        theme = try container.decodeIfPresent(AppTheme.self, forKey: .theme) ?? .system
        language = try container.decodeIfPresent(AppLanguage.self, forKey: .language) ?? .system
        favoriteGrammarIDs = try container.decodeIfPresent(Set<String>.self, forKey: .favoriteGrammarIDs) ?? []
    }
}
