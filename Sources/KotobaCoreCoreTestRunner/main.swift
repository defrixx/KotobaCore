import Foundation
import CryptoKit
import KotobaCoreCore

private let testTemporaryDirectory: URL = {
    guard let path = ProcessInfo.processInfo.environment["KOTOBA_TEST_TMPDIR"] else {
        return FileManager.default.temporaryDirectory
    }
    precondition(path.hasPrefix("/"), "KOTOBA_TEST_TMPDIR must be absolute")
    let url = URL(fileURLWithPath: path, isDirectory: true).resolvingSymlinksInPath()
    var directory: ObjCBool = false
    precondition(FileManager.default.fileExists(atPath: url.path, isDirectory: &directory) && directory.boolValue,
                 "KOTOBA_TEST_TMPDIR must be an existing directory")
    return url
}()

struct KotobaCoreCoreTestRunner {
    static func main() {
        var suite = TestSuite()
        suite.run("System language follows the locale and preserves explicit choices", testSystemLanguage)
        suite.run("WordValidator accepts hiragana reading", testWordValidatorAcceptsHiraganaReading)
        suite.run("WordValidator rejects katakana reading", testWordValidatorRejectsKatakanaReading)
        suite.run("WordValidator allows grammar reading hints", testWordValidatorAllowsGrammarReadingHints)
        suite.run("WordValidator allows phrase and sentence reading hints", testWordValidatorAllowsPhraseAndSentenceReadingHints)
        suite.run("WordValidator rejects empty required fields", testWordValidatorRejectsEmptyRequiredFields)
        suite.run("Japanese sanitizer normalizes resource text", testJapaneseTextSanitizerNormalizesText)
        suite.run("Japanese sanitizer accepts supplementary kanji", testJapaneseTextSanitizerSupplementaryKanji)
        suite.run("WordValidator rejects unsafe resource text", testWordValidatorRejectsUnsafeResourceText)
        suite.run("SRS correct new word moves to learning", testSRSCorrectNewWord)
        suite.run("SRS wrong review word returns to learning", testSRSWrongReviewWord)
        suite.run("SRS correct review word uses ease factor", testSRSCorrectReviewWord)
        suite.run("SRS review ratings map to scheduler behavior", testSRSReviewRatings)
        suite.run("Dictionary searches by fields", testDictionarySearch)
        suite.run("Dictionary filters by status and due date", testDictionaryFilters)
        suite.run("Dictionary bulk operations update allowed fields", testDictionaryBulkOperations)
        suite.run("Builtin override applies only to builtin words", testBuiltinOverride)
        suite.run("Grammar search filters all JLPT levels", testGrammarSearchFiltersAllLevels)
        suite.run("Grammar favorites preserve unavailable identifiers", testGrammarFavoriteAvailability)
        suite.run("Grammar favorite selection is additive and validates suggestions", testGrammarFavoriteSelection)
        suite.run("Grammar resource loader and audit", testGrammarResourceLoaderAndAudit)
        if let candidatePath = ProcessInfo.processInfo.environment["KOTOBA_GRAMMAR_CANDIDATE"] {
            suite.run("Draft grammar candidate loads and passes resource audit") {
                try testDraftGrammarCandidate(at: candidatePath)
            }
            if let previewPath = ProcessInfo.processInfo.environment["KOTOBA_FAVORITE_PREVIEW"] {
                suite.run("Draft favorite preview loads with grammar candidate") {
                    try testDraftFavoritePreview(at: previewPath, candidatePath: candidatePath)
                }
            }
        }
        suite.run("Session planner due today mode", testSessionPlannerDueToday)
        suite.run("Session planner studied mode excludes new cards", testSessionPlannerStudiedMode)
        suite.run("Session planner filters card types", testSessionPlannerCardTypes)
        suite.run("Session planner new limit and user priority", testSessionPlannerNewLimit)
        suite.run("Session planner enforces new limit across the local day", testSessionPlannerDailyNewLimit)
        suite.run("Session planner random order is seeded and shuffled", testSessionPlannerRandomOrder)
        suite.run("Answer options skip duplicates", testAnswerOptionsSkipDuplicates)
        suite.run("Study cue collisions use visible context", testStudyCueCollisions)
        suite.run("Answer options clean leading Japanese hints", testAnswerOptionsCleanLeadingJapaneseHints)
        suite.run("Answer options use localized English fields", testAnswerOptionsUseLocalizedEnglishFields)
        suite.run("Answer options are deterministic with seeded RNG", testAnswerOptionsSeededRandomization)
        suite.run("Answer options distribute correct positions", testAnswerOptionsCorrectPositionDistribution)
        suite.run("SQLite word store round trip", testSQLiteWordStoreRoundTrip)
        suite.run("CSV parser handles quoted comma and newline", testCSVParserQuotedFields)
        suite.run("CSV export import dry-run does not mutate store", testCSVImportDryRun)
        suite.run("CSV import writes valid rows and reports invalid rows", testCSVImportPartial)
        suite.run("CSV user import rejects new builtin records", testCSVUserImportRejectsNewBuiltinRecords)
        suite.run("CSV real import creates backup hook", testCSVImportBackupHook)
        suite.run("Backup service creates archive with metadata", testBackupServiceCreatesArchive)
        suite.run("Backup service restores archive with safety backup", testBackupServiceRestoresArchive)
        suite.run("SQLite stores sessions and answers", testSQLiteSessionAndAnswerHistory)
        suite.run("SQLite stores built-in overrides", testSQLiteBuiltinOverrides)
        suite.run("Statistics snapshot aggregates progress", testStatisticsSnapshot)
        suite.run("SQLite stores app settings", testSQLiteSettings)
        suite.run("SQLite settings updates lock and roll back atomically", testSQLiteAtomicSettings)
        suite.run("Settings saves preserve concurrent grammar favorites", testSettingsFavoriteUpdates)
        suite.run("Builtin dictionary validator checks level sizes", testBuiltinDictionaryValidator)
        suite.run("Builtin dictionary loader decodes and validates payload", testBuiltinDictionaryLoader)
        suite.run("Bundled vocabulary and kanji install into a fresh database", testFreshBundledDictionaryInstall)
        if let candidatePath = ProcessInfo.processInfo.environment["KOTOBA_VOCABULARY_CANDIDATE"] {
            suite.run("Vocabulary preview validates but cannot be installed") {
                let data = try Data(contentsOf: URL(fileURLWithPath: candidatePath))
                let payload = try BuiltinDictionaryLoader.loadPayload(from: data, requiredCountPerLevel: 100)
                try expect(payload.words.count == 500, "expected 100 vocabulary cards per level")
                try expect(payload.words.allSatisfy { $0.cardType == .vocabulary }, "expected vocabulary cards")
                for level in JLPTLevel.allCases {
                    try expect(payload.words.filter { $0.level == level }.count == 100, "wrong level count")
                }
                let url = testTemporaryDirectory
                    .appendingPathComponent("KotobaCoreVocabularyPreview-\(UUID().uuidString)")
                    .appendingPathExtension("sqlite")
                defer { try? FileManager.default.removeItem(at: url) }
                let store = try SQLiteWordStore(path: url.path)
                do {
                    _ = try BuiltinDictionaryInstaller.install(payload: payload, into: store, force: true)
                    throw TestFailure.expectationFailed("expected draft rejection")
                } catch let error as BuiltinDictionaryInstallError {
                    try expect(error == .draftDictionary, "expected draft-specific rejection")
                }
                let stored = try store.fetchWords()
                try expect(stored.isEmpty, "draft installation changed stored words")
            }
        }
        if let path = ProcessInfo.processInfo.environment["KOTOBA_VOCABULARY_REHEARSAL"] {
            suite.run("Vocabulary migration rehearsal preserves matched and unmatched data") {
                try testVocabularyMigrationRehearsal(at: path)
            }
        }
        if let candidatePath = ProcessInfo.processInfo.environment["KOTOBA_KANJI_CANDIDATE"] {
            suite.run("Partial kanji draft decodes and validates") {
                let data = try Data(contentsOf: URL(fileURLWithPath: candidatePath))
                let payload = try BuiltinDictionaryLoader.loadPayload(from: data, requiredCountPerLevel: 0)
                try expect(payload.words.count == 1038, "expected N5 through N2 candidate coverage")
                try expect(Set(payload.words.map(\.level)) == [.n5, .n4, .n3, .n2], "expected only staged levels")
                try expect(payload.words.allSatisfy { $0.cardType == .kanji }, "expected kanji cards")
            }
        }
        if let candidatePath = ProcessInfo.processInfo.environment["KOTOBA_FULL_KANJI_CANDIDATE"] {
            suite.run("Full kanji draft decodes and validates") {
                let data = try Data(contentsOf: URL(fileURLWithPath: candidatePath))
                let payload = try BuiltinDictionaryLoader.loadPayload(from: data, requiredCountPerLevel: 1)
                try expect(payload.words.count == 2383, "expected all staged kanji cards")
                try expect(payload.words.contains { $0.wordKanji == "𠮟" }, "expected supplementary-plane kanji")
                try expect(payload.words.allSatisfy { $0.cardType == .kanji }, "expected kanji cards")
            }
        }
        if let rehearsalPath = ProcessInfo.processInfo.environment["KOTOBA_KANJI_REHEARSAL"] {
            suite.run("Exact kanji migration rehearsal preserves stored state") {
                try testKanjiMigrationRehearsal(at: rehearsalPath)
            }
        }
        suite.run("Kanji resources decode and contain examples", testKanjiResources)
        suite.run("Localization files have matching keys", testLocalizationFilesHaveMatchingKeys)
        suite.run("Reference resources decode", testReferenceResourcesDecode)
        suite.run("Builtin dictionary installer preserves progress", testBuiltinDictionaryInstallerPreservesProgress)
        suite.run("Builtin dictionary install rolls back on user ID collision", testBuiltinDictionaryCollisionRollback)
        suite.run("Builtin dictionary rejects reused IDs for different cards", testBuiltinDictionaryIdentityMismatchRollback)
        suite.run("Builtin dictionary rejects malformed packages", testBuiltinDictionaryRejectsMalformedPackages)
        suite.run("Builtin override survives dictionary resource update", testBuiltinOverrideSurvivesDictionaryUpdate)
        suite.run("Builtin dictionary installer archives missing resource words", testBuiltinDictionaryInstallerArchivesMissingWords)
        suite.run("Builtin dictionary installer can preserve missing words and their history", testBuiltinDictionaryInstallerPreservesMissingWords)
        suite.run("Builtin vocabulary preflight reports competing identities", testBuiltinVocabularyConflictDetector)
        suite.run("Retained kanji without details remain discoverable", testRetainedKanjiSelector)
        suite.finish()
    }
}

KotobaCoreCoreTestRunner.main()

private struct TestSuite {
    private var failures: [String] = []
    private var total = 0

    mutating func run(_ name: String, _ test: () throws -> Void) {
        total += 1
        do {
            try test()
            print("PASS \(name)")
        } catch {
            failures.append("\(name): \(error)")
            print("FAIL \(name): \(error)")
        }
    }

    func finish() -> Never {
        if failures.isEmpty {
            print("All \(total) tests passed.")
            exit(0)
        } else {
            print("\(failures.count) tests failed.")
            failures.forEach { print($0) }
            exit(1)
        }
    }
}

private enum TestFailure: Error, CustomStringConvertible {
    case expectationFailed(String)

    var description: String {
        switch self {
        case let .expectationFailed(message):
            return message
        }
    }
}

private final class FailingSettingsRepository: SettingsRepository {
    let stored: AppSettings

    init(stored: AppSettings) { self.stored = stored }
    func fetchSettings() throws -> AppSettings { stored }
    func saveSettings(_ settings: AppSettings) throws { throw TestFailure.expectationFailed("injected write failure") }
    func updateSettingsAtomically(_ update: (AppSettings) throws -> AppSettings) throws -> AppSettings {
        let result = try update(stored)
        try saveSettings(result)
        return result
    }
}

private struct SeededRandomNumberGenerator: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> UInt64 {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return state
    }
}

private func expect(_ condition: @autoclosure () -> Bool, _ message: String) throws {
    if !condition() {
        throw TestFailure.expectationFailed(message)
    }
}

private func expectNotNil<T>(_ value: T?, _ message: String) throws -> T {
    guard let value else {
        throw TestFailure.expectationFailed(message)
    }
    return value
}

private extension String {
    var removingGenericGrammarMeaningPrefix: String {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        for prefix in ["grammar pattern ", "grammar point: ", "grammar point "] where trimmed.lowercased().hasPrefix(prefix) {
            return String(trimmed.dropFirst(prefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return trimmed
    }

    var containsCyrillic: Bool {
        unicodeScalars.contains { scalar in
            (0x0400...0x052F).contains(Int(scalar.value))
        }
    }
}

private func makeWord(
    id: UUID = UUID(),
    kanji: String = "食べる",
    hiragana: String = "たべる",
    translation: String = "есть",
    definition: String = "принимать пищу",
    level: JLPTLevel = .n5,
    source: WordSource = .builtin,
    status: LearningStatus = .new,
    createdAt: Date = Date(timeIntervalSince1970: 1_700_000_000)
) -> Word {
    Word(
        id: id,
        wordKanji: kanji,
        wordHiragana: hiragana,
        translationRU: translation,
        definitionRU: definition,
        level: level,
        partOfSpeech: .verb,
        exampleJP: "ごはんを食べます。",
        exampleRU: "Я ем рис.",
        tags: ["еда"],
        cardType: .vocabulary,
        isUserAdded: source != .builtin,
        source: source,
        status: status,
        createdAt: createdAt,
        updatedAt: createdAt
    )
}

private func testSystemLanguage() throws {
    let ru = Locale(identifier: "ru_RU")
    let en = Locale(identifier: "en_GB")
    let ja = Locale(identifier: "ja_JP")
    let system = AppLanguage.system
    try expect(system.resolved(systemLocale: ru) == .ru, "Russian system should select Russian")
    try expect(system.resolved(systemLocale: en) == .en, "English system should select English")
    try expect(system.resolved(systemLocale: ja) == .en, "unsupported system language should select English")
    try expect(AppLanguage.en.resolved(systemLocale: ru) == .en, "explicit English should override Russian")
    try expect(AppLanguage.ru.resolved(systemLocale: en) == .ru, "explicit Russian should override English")
    try expect(AppSettings().language == .system, "new profile should use System")
    let legacy = try JSONDecoder().decode(AppSettings.self, from: Data("{}".utf8))
    try expect(legacy.language == .system, "settings with no language should use System")
    for language in AppLanguage.allCases {
        let encoded = try JSONEncoder().encode(AppSettings(language: language))
        let decoded = try JSONDecoder().decode(AppSettings.self, from: encoded)
        try expect(decoded.language == language, "saved language should round-trip without change")
    }

    var word = makeWord(translation: "есть", definition: "принимать пищу")
    word.translationEN = "eat"
    word.definitionEN = "consume food"
    word.exampleRU = "Я ем."
    word.exampleEN = "I eat."
    let japaneseSystem = system.resolved(systemLocale: ja)
    try expect(word.localizedTranslation(for: japaneseSystem) == "eat", "use English card translation")
    try expect(word.localizedDefinition(for: japaneseSystem) == "consume food", "use English card definition")
    try expect(word.localizedExampleTranslation(for: japaneseSystem) == "I eat.", "use English example translation")
    try expect(word.localizedTranslation(for: system.resolved(systemLocale: ru)) == "есть", "use Russian card translation")
}

private func testWordValidatorAcceptsHiraganaReading() throws {
    try expect(WordValidator.validate(makeWord(hiragana: "たべる")).isEmpty, "expected valid word")
}

private func testWordValidatorRejectsKatakanaReading() throws {
    let issues = WordValidator.validate(makeWord(hiragana: "タベル"))
    try expect(issues.contains { $0.field == .wordHiragana }, "expected hiragana issue")
}

private func testWordValidatorAllowsGrammarReadingHints() throws {
    var word = makeWord(kanji: "〜てもいいです", hiragana: "てもいいです / permission", translation: "можно")
    word.cardType = .grammar
    let issues = WordValidator.validate(word)
    try expect(!issues.contains { $0.field == .wordHiragana }, "expected grammar hint to pass")
}

private func testWordValidatorAllowsPhraseAndSentenceReadingHints() throws {
    var phrase = makeWord(kanji: "お世話になっております", hiragana: "business greeting", translation: "благодарю за помощь")
    phrase.cardType = .phrase
    var sentence = makeWord(kanji: "駅までどう行けばいいですか", hiragana: "route question / えきまで", translation: "Как пройти до станции?")
    sentence.cardType = .sentence

    try expect(!WordValidator.validate(phrase).contains { $0.field == .wordHiragana }, "expected phrase hint to pass")
    try expect(!WordValidator.validate(sentence).contains { $0.field == .wordHiragana }, "expected sentence hint to pass")
}

private func testWordValidatorRejectsEmptyRequiredFields() throws {
    let fields = Set(WordValidator.validate(makeWord(kanji: "", translation: "", definition: "")).map(\.field))
    try expect(fields.contains(.wordKanji), "expected kanji issue")
    try expect(fields.contains(.translationRU), "expected translation issue")
    try expect(fields.contains(.definitionRU), "expected definition issue")
}

private func testJapaneseTextSanitizerNormalizesText() throws {
    let normalized = JapaneseTextSanitizer.normalizeStudyText("　食べる\u{200B}   ご飯　")
    try expect(normalized == "食べる ご飯", "expected normalized Japanese study text")
}

private func testJapaneseTextSanitizerSupplementaryKanji() throws {
    try expect(JapaneseTextSanitizer.isSingleKanji("𠮟"), "expected supplementary kanji")
    try expect(JapaneseTextSanitizer.containsJapaneseScript("𠮟る"), "expected Japanese text detection")
    try expect(JapaneseTextSanitizer.isValidJapaneseSide("𠮟る", cardType: .vocabulary), "expected valid vocabulary")
    try expect(JapaneseTextSanitizer.hasGluedJapaneseAndCyrillic("𠮟бранить"), "expected glued text rejection")
    try expect(!JapaneseTextSanitizer.isSingleKanji("𠮟る"), "expected multiple characters rejected")
}

private func testWordValidatorRejectsUnsafeResourceText() throws {
    var html = makeWord(kanji: "<b>食べる</b>")
    var issues = WordValidator.validate(html)
    try expect(issues.contains { $0.field == .wordKanji }, "expected markup in Japanese side rejected")

    html = makeWord(translation: "食べるесть")
    issues = WordValidator.validate(html)
    try expect(issues.contains { $0.field == .translationRU }, "expected glued Japanese/Russian translation rejected")

    var kanji = makeWord(kanji: "食べる", hiragana: "たべる", translation: "есть")
    kanji.cardType = .kanji
    kanji.partOfSpeech = .other
    issues = WordValidator.validate(kanji)
    try expect(issues.contains { $0.field == .wordKanji }, "expected kanji card to require one kanji")
}

private func testSRSCorrectNewWord() throws {
    let now = Date(timeIntervalSince1970: 1_700_000_000)
    let reviewed = SRSScheduler().reviewed(makeWord(status: .new), grade: .correct, now: now)
    try expect(reviewed.status == .learning, "expected learning")
    try expect(reviewed.reviewCount == 1, "expected reviewCount 1")
    try expect(reviewed.correctCount == 1, "expected correctCount 1")
    try expect(reviewed.intervalDays == 1, "expected 1 day interval")
    try expect(reviewed.streak == 1, "expected streak 1")
}

private func testSRSWrongReviewWord() throws {
    let now = Date(timeIntervalSince1970: 1_700_000_000)
    var word = makeWord(status: .review)
    word.intervalDays = 8
    word.easeFactor = 2.5
    let reviewed = SRSScheduler().reviewed(word, grade: .wrong, now: now)
    try expect(reviewed.status == .learning, "expected learning")
    try expect(reviewed.wrongCount == 1, "expected wrongCount 1")
    try expect(reviewed.lapses == 1, "expected lapses 1")
    try expect(reviewed.lastIntervalDays == 8, "expected last interval 8")
    try expect(reviewed.intervalDays == 1, "expected interval 1")
    try expect(abs(reviewed.easeFactor - 2.3) < 0.0001, "expected ease 2.3")
}

private func testSRSCorrectReviewWord() throws {
    let now = Date(timeIntervalSince1970: 1_700_000_000)
    var word = makeWord(status: .review)
    word.intervalDays = 4
    word.easeFactor = 2.5
    let reviewed = SRSScheduler().reviewed(word, grade: .correct, now: now)
    try expect(reviewed.lastIntervalDays == 4, "expected last interval 4")
    try expect(reviewed.intervalDays == 10, "expected interval 10")
}

private func testSRSReviewRatings() throws {
    let now = Date(timeIntervalSince1970: 1_700_000_000)
    var word = makeWord(status: .review)
    word.intervalDays = 4
    word.easeFactor = 2.5

    let again = SRSScheduler().reviewed(word, rating: .again, now: now)
    let hard = SRSScheduler().reviewed(word, rating: .hard, now: now)
    let easy = SRSScheduler().reviewed(word, rating: .easy, now: now)

    try expect(again.status == .learning, "expected again to map to wrong")
    try expect(hard.intervalDays <= 5, "expected hard to keep short interval")
    try expect(easy.easeFactor > word.easeFactor, "expected easy to increase ease")
    try expect(easy.intervalDays > 10, "expected easy to extend interval")
}

private func testDictionarySearch() throws {
    let words = [
        makeWord(kanji: "食べる", hiragana: "たべる", translation: "есть"),
        makeWord(kanji: "学校", hiragana: "がっこう", translation: "школа")
    ]
    try expect(DictionarySearch.filter(words: words, query: "学校").map(\.wordKanji) == ["学校"], "expected kanji match")
    try expect(DictionarySearch.filter(words: words, query: "たべ").map(\.wordKanji) == ["食べる"], "expected hiragana match")
    try expect(DictionarySearch.filter(words: words, query: "школ").map(\.wordKanji) == ["学校"], "expected translation match")
    try expect(DictionarySearch.filter(words: words, query: "еда").count == 0, "expected hidden tags excluded from plain search")
}

private func testDictionaryFilters() throws {
    let now = Date(timeIntervalSince1970: 1_700_000_000)
    var due = makeWord(status: .review)
    due.nextReviewAt = now
    var future = makeWord(kanji: "学校", hiragana: "がっこう", translation: "школа", status: .review)
    future.nextReviewAt = now.addingTimeInterval(86_400)
    var newWord = makeWord(kanji: "母", hiragana: "はは", translation: "мать", status: .new)
    newWord.nextReviewAt = now
    var archived = makeWord(kanji: "父", hiragana: "ちち", translation: "отец", status: .review)
    archived.nextReviewAt = now
    archived.isArchived = true
    let result = DictionarySearch.filter(
        words: [due, future, newWord, archived],
        filters: DictionaryFilters(status: .review, dueToday: true),
        now: now
    )
    try expect(result.map(\.id) == [due.id], "expected only due word")
    let archivedResult = DictionarySearch.filter(
        words: [due, future, newWord, archived],
        filters: DictionaryFilters(archivedOnly: true),
        now: now
    )
    try expect(archivedResult.map(\.id) == [archived.id], "expected archived-only filter")
}

private func testDictionaryBulkOperations() throws {
    let now = Date(timeIntervalSince1970: 1_700_000_000)
    var user = makeWord(source: .userUI, status: .review)
    user.reviewCount = 5
    user.correctCount = 4
    user.intervalDays = 10
    let builtin = makeWord(kanji: "学校", hiragana: "がっこう", translation: "школа", source: .builtin)

    let tagged = WordBulkOperations.addTag("работа", words: [user], now: now)[0]
    try expect(tagged.tags.contains("работа"), "expected added tag")

    let reset = WordBulkOperations.resetProgress(words: [user], now: now)[0]
    try expect(reset.status == .new, "expected reset status")
    try expect(reset.reviewCount == 0, "expected reset review count")
    try expect(reset.intervalDays == 0, "expected reset interval")

    let changed = WordBulkOperations.changeLevel(.n3, words: [user, builtin], now: now)
    try expect(changed[0].level == .n3, "expected user level changed")
    try expect(changed[1].level == builtin.level, "expected builtin level unchanged")
}

private func testBuiltinOverride() throws {
    let builtin = makeWord(source: .builtin)
    let override = BuiltinWordOverride(
        builtinWordID: builtin.id,
        translationRU: "кушать",
        tags: ["еда", "глагол"],
        isArchived: true
    )
    let resolved = BuiltinWordOverrideResolver.apply(override, to: builtin)
    try expect(resolved.translationRU == "кушать", "expected override translation")
    try expect(resolved.tags == ["еда", "глагол"], "expected override tags")
    try expect(resolved.isArchived, "expected archived override")
    try expect(BuiltinWordOverrideResolver.apply([override], to: [builtin]).first?.translationRU == "кушать", "expected array override")

    let user = makeWord(source: .userUI)
    let ignored = BuiltinWordOverrideResolver.apply(
        BuiltinWordOverride(builtinWordID: user.id, translationRU: "кушать"),
        to: user
    )
    try expect(ignored.translationRU == user.translationRU, "expected user word unchanged")
}

private func testGrammarSearchFiltersAllLevels() throws {
    let date = Date(timeIntervalSince1970: 1_700_000_000)
    let points = [
        GrammarPoint(
            id: "n5",
            level: .n5,
            title: "Частица か в вопросе",
            aliases: ["か"],
            meaningRU: "вопрос",
            explanationRU: "Ставит вопрос.",
            exampleJP: "これは本ですか。",
            exampleRU: "Это книга?",
            source: "test",
            createdAt: date,
            updatedAt: date
        ),
        GrammarPoint(
            id: "n3",
            level: .n3,
            title: "〜ばかり",
            aliases: ["ばかり"],
            meaningRU: "только что",
            explanationRU: "Недавнее действие.",
            exampleJP: "食べたばかりです。",
            exampleRU: "Я только что поел.",
            source: "test",
            createdAt: date,
            updatedAt: date
        ),
        GrammarPoint(
            id: "n1",
            level: .n1,
            title: "〜に堪えない",
            aliases: ["にたえない"],
            meaningRU: "невозможно вынести",
            explanationRU: "Формальное выражение.",
            exampleJP: "聞くに堪えない。",
            exampleRU: "Невыносимо слушать.",
            source: "test",
            createdAt: date,
            updatedAt: date
        )
    ]

    try expect(GrammarPointSearch.filter(points, level: .n1).map(\.id) == ["n1"], "expected N1 grammar filtering")
    try expect(GrammarPointSearch.filter(points, query: "ばかり").map(\.id) == ["n3"], "expected alias search")
    try expect(GrammarPointSearch.filter(points, query: "слушать").map(\.id) == ["n1"], "expected example translation search")
}

private func testGrammarFavoriteAvailability() throws {
    let date = Date(timeIntervalSince1970: 1_700_000_000)
    func point(_ id: String) -> GrammarPoint {
        GrammarPoint(
            id: id, level: .n5, title: "test", meaningRU: "test", explanationRU: "test",
            exampleJP: "例", exampleRU: "пример", source: "test", createdAt: date, updatedAt: date
        )
    }
    let favorites: Set<String> = ["available", "missing-b", "missing-a"]
    let unavailable = GrammarFavoriteAvailability.unavailableIDs(
        favorites: favorites, points: [point("available"), point("available")]
    )
    try expect(unavailable == ["missing-a", "missing-b"], "expected stable list of missing IDs")
    try expect(favorites.count == 3, "checking availability must not modify favorites")
    try expect(
        GrammarFavoriteAvailability.unavailableIDs(favorites: favorites, points: []).count == 3,
        "an empty loaded resource must retain all saved IDs as unavailable"
    )
    try expect(
        GrammarFavoriteAvailability.unavailableIDs(
            favorites: favorites, points: [point("available"), point("missing-a"), point("missing-b")]
        ).isEmpty,
        "saved favorites must become available again when their entries return"
    )
    try expect(
        GrammarFavoriteAvailability.unavailableIDs(favorites: [], points: [point("available")]).isEmpty,
        "no favorites means no unavailable favorites"
    )
}

private func testGrammarFavoriteSelection() throws {
    let date = Date(timeIntervalSince1970: 1_700_000_000)
    func data(_ ids: [String]) throws -> Data {
        let points = ids.map { id in GrammarPoint(
            id: id, level: .n5, title: "test", meaningRU: "test", explanationRU: "test",
            exampleJP: "例", exampleRU: "пример", source: "test", createdAt: date, updatedAt: date
        ) }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(GrammarPayload(version: "draft", source: "test", generatedAt: date, points: points))
    }
    func suggestions(_ data: Data) -> GrammarFavoriteSuggestionSet {
        let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        return GrammarFavoriteSuggestionSet(
            status: "draft-suggestions-not-authorized-for-automatic-migration",
            candidateVersion: "draft", candidateSHA256: digest,
            entries: ["old": .init(kind: "suggested", candidateIDs: ["openjlpt-a", "openjlpt-b"])]
        )
    }
    let candidate = try data(["openjlpt-a", "openjlpt-b"])
    let draft = suggestions(candidate)
    let favorites: Set<String> = ["old", "another-old", "openjlpt-a"]
    func select(_ chosen: Set<String>, _ candidateData: Data, _ mapping: GrammarFavoriteSuggestionSet) throws -> Set<String> {
        try GrammarFavoriteSelection.addingSelected(
            chosen, for: "old", favorites: favorites, suggestions: mapping, candidateData: candidateData
        )
    }
    let result = try select(["openjlpt-b"], candidate, draft)
    try expect(result == ["old", "another-old", "openjlpt-a", "openjlpt-b"], "selection must retain old and shared favorites")
    let existing = try select(["openjlpt-a"], candidate, draft)
    try expect(existing == favorites, "adding an existing favorite must be idempotent")

    func expectError(_ expected: GrammarFavoriteSelectionError, _ action: () throws -> Set<String>) throws {
        do {
            _ = try action()
            throw TestFailure.expectationFailed("expected \(expected)")
        } catch let actual as GrammarFavoriteSelectionError {
            try expect(actual == expected, "unexpected selection error: \(actual)")
        }
    }
    let missing = try data(["openjlpt-a"])
    let retained = try data(["openjlpt-a", "openjlpt-b", "old"])
    try expectError(.incompatibleCandidate) { try select(["openjlpt-a"], missing, draft) }
    try expectError(.invalidSelection) { try select([], candidate, draft) }
    try expectError(.invalidSelection) { try select(["openjlpt-unrelated"], candidate, draft) }
    try expectError(.invalidSuggestion) { try select(["openjlpt-a"], missing, suggestions(missing)) }
    try expectError(.legacyFavoriteNotUnavailable) { try select(["openjlpt-a"], retained, suggestions(retained)) }

    let url = testTemporaryDirectory.appendingPathComponent("GrammarSelection-\(UUID().uuidString).sqlite")
    defer { try? FileManager.default.removeItem(at: url) }
    let store = try SQLiteWordStore(path: url.path)
    let original = AppSettings(language: .en, favoriteGrammarIDs: favorites)
    try store.saveSettings(original)
    do {
        _ = try GrammarFavoriteSelection.saveSelected(
            ["openjlpt-a"], for: "old", suggestions: draft, candidateData: missing, repository: store
        )
        throw TestFailure.expectationFailed("expected tampered candidate to be rejected")
    } catch GrammarFavoriteSelectionError.incompatibleCandidate {}
    let afterFailure = try store.fetchSettings()
    try expect(afterFailure == original, "invalid selection must not change persisted settings")
    let saved = try GrammarFavoriteSelection.saveSelected(
        ["openjlpt-b"], for: "old", suggestions: draft, candidateData: candidate, repository: store
    )
    let loaded = try store.fetchSettings()
    try expect(loaded == saved && loaded.language == .en && loaded.favoriteGrammarIDs == result,
               "selection must persist without losing other settings or IDs")
    let failingStore = FailingSettingsRepository(stored: original)
    do {
        _ = try GrammarFavoriteSelection.saveSelected(
            ["openjlpt-b"], for: "old", suggestions: draft, candidateData: candidate, repository: failingStore
        )
        throw TestFailure.expectationFailed("expected injected save failure")
    } catch let error as TestFailure {
        try expect(error.description == "injected write failure", "save error must reach the caller")
    }
    try expect(failingStore.stored == original, "failed save must not replace in-memory settings")
}

private func testGrammarResourceLoaderAndAudit() throws {
    let url = URL(fileURLWithPath: "Sources/KotobaCoreApp/Resources/Grammar/grammar_points.json")
    let payload = try GrammarResourceLoader.load(from: url)
    try expect(payload.points.count == 527, "expected bundled grammar reference")
    try expect(payload.points.contains { $0.id == "kotobacore-te-yokatta" && $0.level == .n4 }, "expected the N4 relief pattern")
    try expect(payload.points.allSatisfy { !$0.meaningRU.isEmpty && !$0.explanationRU.isEmpty && !$0.exampleRU.isEmpty }, "expected populated RU grammar fields")
    try expect(payload.points.allSatisfy { !$0.meaningEN.isEmpty && !$0.explanationEN.isEmpty && !$0.exampleEN.isEmpty }, "expected populated EN grammar fields")
    try expect(payload.points.allSatisfy { !englishDisplayTitle(for: $0).containsCyrillic }, "expected English grammar display titles without Cyrillic")
    try expect(payload.points.allSatisfy { !englishDisplayTitle(for: $0).localizedCaseInsensitiveContains("grammar pattern") }, "expected English grammar display titles without generic grammar pattern labels")

    let report = GrammarResourceAuditor.audit(payload, requireAllLevels: true)
    try expect(report.passed, "expected N5-N1 grammar resource to pass content audit: \(report.issues.prefix(10))")
    let expectedCounts: [JLPTLevel: Int] = [.n5: 81, .n4: 99, .n3: 101, .n2: 123, .n1: 123]
    try expect(report.countsByLevel == expectedCounts, "unexpected grammar level counts")
}

private func testDraftGrammarCandidate(at path: String) throws {
    let payload = try GrammarResourceLoader.load(from: URL(fileURLWithPath: path))
    let report = GrammarResourceAuditor.audit(payload, requireAllLevels: true)
    try expect(payload.version == "draft-not-for-release", "expected an explicitly marked draft")
    try expect(report.passed, "draft grammar audit failed: \(report.issues.prefix(12))")
}

private func testDraftFavoritePreview(at path: String, candidatePath: String) throws {
    let data = try Data(contentsOf: URL(fileURLWithPath: path))
    let suggestions = try JSONDecoder().decode(GrammarFavoriteSuggestionSet.self, from: data)
    let pair = try expectNotNil(suggestions.entries.first(where: { $0.value.kind == "suggested" }), "expected a draft suggestion")
    let target = try expectNotNil(pair.value.candidateIDs.first, "expected a suggested target")
    let selected = try GrammarFavoriteSelection.addingSelected(
        [target], for: pair.key, favorites: [pair.key], suggestions: suggestions,
        candidateData: try Data(contentsOf: URL(fileURLWithPath: candidatePath))
    )
    try expect(selected == [pair.key, target], "expected explicit selection without losing original favorite")
}

private func englishDisplayTitle(for point: GrammarPoint) -> String {
    let pattern = point.aliases.first(where: { !$0.containsCyrillic })
        ?? (!point.formation.trimmingCharacters(in: .whitespacesAndNewlines).containsCyrillic ? point.formation : "")
    let meaning = point.meaningEN.removingGenericGrammarMeaningPrefix
    if !pattern.isEmpty && !meaning.isEmpty && pattern != meaning {
        return "\(pattern) - \(meaning)"
    }
    if !meaning.isEmpty { return meaning }
    if !pattern.isEmpty { return pattern }
    return point.title
}

private func testSessionPlannerDueToday() throws {
    let now = Date(timeIntervalSince1970: 1_700_000_000)
    var due = makeWord(status: .review)
    due.nextReviewAt = now
    var future = makeWord(kanji: "学校", hiragana: "がっこう", translation: "школа", status: .review)
    future.nextReviewAt = now.addingTimeInterval(86_400)
    let new = makeWord(kanji: "水", hiragana: "みず", translation: "вода", status: .new)
    let request = SessionRequest(mode: .mix, taskMode: .dueToday, level: nil, size: .all, settings: AppSettings())
    let planned = SessionPlanner().plan(words: [future, new, due], request: request, now: now)
    try expect(planned.map(\.id) == [due.id], "expected due only")
}

private func testSessionPlannerStudiedMode() throws {
    let now = Date(timeIntervalSince1970: 1_700_000_000)
    let new = makeWord(kanji: "水", hiragana: "みず", translation: "вода", status: .new)
    let learning = makeWord(kanji: "火", hiragana: "ひ", translation: "огонь", status: .learning)
    var review = makeWord(kanji: "学校", hiragana: "がっこう", translation: "школа", status: .review)
    review.nextReviewAt = now.addingTimeInterval(86_400)
    let mastered = makeWord(kanji: "山", hiragana: "やま", translation: "гора", status: .mastered)
    let suspended = makeWord(kanji: "川", hiragana: "かわ", translation: "река", status: .suspended)
    let request = SessionRequest(mode: .mix, taskMode: .studied, level: nil, size: .all, settings: AppSettings())
    let planned = SessionPlanner().plan(words: [new, learning, review, mastered, suspended], request: request, now: now)
    try expect(Set(planned.map(\.id)) == Set([learning.id, review.id, mastered.id]), "expected learning, review, and mastered only")
}

private func testSessionPlannerCardTypes() throws {
    let now = Date(timeIntervalSince1970: 1_700_000_000)
    var vocabulary = makeWord(status: .new)
    vocabulary.cardType = .vocabulary
    var kanji = makeWord(kanji: "食", hiragana: "ー", translation: "еда", status: .new)
    kanji.cardType = .kanji
    kanji.partOfSpeech = .other

    let vocabularyRequest = SessionRequest(
        mode: .mix,
        taskMode: .newOnly,
        level: nil,
        size: .all,
        settings: AppSettings(dailyNewWordLimit: 10),
        cardTypes: [.vocabulary]
    )
    let kanjiRequest = SessionRequest(
        mode: .mix,
        taskMode: .newOnly,
        level: nil,
        size: .all,
        settings: AppSettings(dailyNewWordLimit: 10),
        cardTypes: [.kanji]
    )

    try expect(SessionPlanner().plan(words: [vocabulary, kanji], request: vocabularyRequest, now: now).map(\.id) == [vocabulary.id], "expected vocabulary-only session")
    try expect(SessionPlanner().plan(words: [vocabulary, kanji], request: kanjiRequest, now: now).map(\.id) == [kanji.id], "expected kanji-only session")
}

private func testSessionPlannerNewLimit() throws {
    let settings = AppSettings(dailyNewWordLimit: 1, newWordOrder: .createdAt, newWordSourcePriority: .userFirst)
    let builtin = makeWord(source: .builtin, status: .new)
    let user = makeWord(kanji: "会社", hiragana: "かいしゃ", translation: "компания", source: .userUI, status: .new)
    let request = SessionRequest(mode: .mix, taskMode: .newOnly, level: nil, size: .all, settings: settings)
    let planned = SessionPlanner().plan(words: [builtin, user], request: request, now: Date())
    try expect(planned.map(\.id) == [user.id], "expected user word first and limited")
}

private func testSessionPlannerDailyNewLimit() throws {
    var calendar = Calendar(identifier: .gregorian)
    guard let timeZone = TimeZone(secondsFromGMT: 3_600) else {
        throw TestFailure.expectationFailed("expected fixed time zone")
    }
    calendar.timeZone = timeZone
    let now = Date(timeIntervalSince1970: 1_700_000_000)
    let introducedToday = makeWord(kanji: "水", hiragana: "みず", translation: "вода", status: .learning)
    let introducedYesterday = makeWord(kanji: "火", hiragana: "ひ", translation: "огонь", status: .learning)
    let firstNew = makeWord(kanji: "山", hiragana: "やま", translation: "гора", status: .new)
    let secondNew = makeWord(kanji: "川", hiragana: "かわ", translation: "река", status: .new)
    let sessionID = UUID()
    let answers = [
        AnswerHistory(sessionID: sessionID, wordID: introducedToday.id, selectedAnswer: "", correctAnswer: "", isCorrect: true, answeredAt: now.addingTimeInterval(-60), direction: .mixed),
        AnswerHistory(sessionID: sessionID, wordID: introducedToday.id, selectedAnswer: "", correctAnswer: "", isCorrect: true, answeredAt: now, direction: .mixed),
        AnswerHistory(sessionID: sessionID, wordID: introducedYesterday.id, selectedAnswer: "", correctAnswer: "", isCorrect: true, answeredAt: now.addingTimeInterval(-86_400), direction: .mixed)
    ]
    let settings = AppSettings(dailyNewWordLimit: 2, newWordOrder: .createdAt)
    let request = SessionRequest(mode: .mix, taskMode: .mixedSRS, level: nil, size: .all, settings: settings)

    let planned = SessionPlanner().plan(
        words: [introducedToday, introducedYesterday, firstNew, secondNew],
        request: request,
        answers: answers,
        now: now,
        calendar: calendar
    )
    try expect(planned.filter { $0.status == .new }.count == 1, "expected one remaining new-word slot today")
}

private func testSessionPlannerRandomOrder() throws {
    let words = (0..<8).map { index in
        makeWord(kanji: "語\(index)", hiragana: "ご", translation: "слово \(index)", status: .new)
    }
    let request = SessionRequest(
        mode: .mix,
        taskMode: .newOnly,
        level: nil,
        size: .all,
        settings: AppSettings(dailyNewWordLimit: 20, newWordOrder: .random, newWordSourcePriority: .mixed)
    )
    var firstRNG = SeededRandomNumberGenerator(seed: 42)
    var secondRNG = SeededRandomNumberGenerator(seed: 42)
    let first = SessionPlanner().plan(words: words, request: request, now: Date(), rng: &firstRNG)
    let second = SessionPlanner().plan(words: words, request: request, now: Date(), rng: &secondRNG)

    try expect(first.map(\.id) == second.map(\.id), "expected deterministic order with the same seed")
    try expect(first.map(\.id) != words.map(\.id), "expected random mode to shuffle input")
}

private func testStudyCueCollisions() throws {
    try expect(AnswerOptionGenerator.cuesAreEquivalent("イン", "　ｲﾝ "), "same reading cannot be scored two ways")
    try expect(AnswerOptionGenerator.cuesAreEquivalent("いん  □", "いん　□"), "normalize cue whitespace")
    try expect(!AnswerOptionGenerator.cuesAreEquivalent("てんいん 店□", "びょういん 病□"), "distinguish masked words")
    try expect(!AnswerOptionGenerator.cuesAreEquivalent("いん 店□", "いん 病□"), "distinguish same readings with different visible contexts")
    let employee = makeWord(kanji: "員", hiragana: "いん", translation: "работник", level: .n4)
    let institute = makeWord(kanji: "院", hiragana: "いん", translation: "институт", level: .n4)
    let office = makeWord(kanji: "室", hiragana: "しつ", translation: "комната", level: .n4)
    let generator = AnswerOptionGenerator()
    let candidates = [employee, institute, office, office]
    let ambiguous = generator.contextualOptions(
        for: employee, candidates: candidates, requestedCount: 4, language: .ru,
        cue: { $0.wordHiragana }, response: { $0.wordKanji }
    )
    try expect(Set(ambiguous.map(\.text)) == ["員", "室"], "same visible cue excluded and duplicate option omitted")
    try expect(ambiguous.filter(\.isCorrect).map(\.text) == ["員"], "exactly one justified correct answer")
    let contextual = generator.contextualOptions(
        for: employee, candidates: candidates, requestedCount: 4, language: .ru,
        cue: { $0.id == employee.id ? "てんいん 店□" : $0.id == institute.id ? "びょういん 病□" : "しつ □" },
        response: { $0.wordKanji }, accepts: { $0.id != office.id }
    )
    try expect(Set(contextual.map(\.text)) == ["員", "院"], "distinct contexts remain and incompatible choices are excluded")
}

private func testAnswerOptionsSkipDuplicates() throws {
    let correct = makeWord(translation: "большой")
    let duplicate = makeWord(kanji: "大きな", hiragana: "おおきな", translation: "большой")
    let distractor = makeWord(kanji: "広い", hiragana: "ひろい", translation: "широкий")
    let options = AnswerOptionGenerator().options(for: correct, candidates: [correct, duplicate, distractor], requestedCount: 4)
    try expect(options.count == 2, "expected correct plus one distractor")
    try expect(options.filter(\.isCorrect).count == 1, "expected one correct")
    try expect(options.contains { $0.text == "широкий" }, "expected distractor")
    try expect(!options.contains { !$0.isCorrect && $0.text == "большой" }, "expected duplicate skipped")
}

private func testAnswerOptionsCleanLeadingJapaneseHints() throws {
    let noisy = "（御座居ます）おめでとう（ございます） Поздравляю!"
    let clean = AnswerOptionGenerator.studyTranslation(from: noisy)
    try expect(clean == "Поздравляю!", "expected leading Japanese hint stripped")

    let normal = "горячий (на ощупь)"
    try expect(AnswerOptionGenerator.studyTranslation(from: normal) == normal, "expected Russian translation unchanged")

    let options = AnswerOptionGenerator().options(
        for: makeWord(translation: noisy),
        candidates: [makeWord(kanji: "熱い", hiragana: "あつい", translation: normal)],
        requestedCount: 2
    )
    try expect(options.contains { $0.text == "Поздравляю!" && $0.isCorrect }, "expected clean correct option")
    try expect(options.contains { $0.text == normal && !$0.isCorrect }, "expected normal distractor")
}

private func testAnswerOptionsUseLocalizedEnglishFields() throws {
    var correct = makeWord(kanji: "食べる", hiragana: "たべる", translation: "есть")
    correct.translationEN = "to eat"
    correct.definitionEN = "to eat food"
    var distractor = makeWord(kanji: "飲む", hiragana: "のむ", translation: "пить")
    distractor.translationEN = "to drink"
    distractor.definitionEN = "to drink liquid"

    let options = AnswerOptionGenerator().options(
        for: correct,
        candidates: [correct, distractor],
        requestedCount: 2,
        language: .en
    )

    try expect(options.contains { $0.text == "to eat" && $0.definition == "to eat food" && $0.isCorrect }, "expected English correct option")
    try expect(options.contains { $0.text == "to drink" && $0.definition == "to drink liquid" && !$0.isCorrect }, "expected English distractor")
    try expect(!options.contains { $0.text == "есть" || $0.text == "пить" }, "expected no Russian options in English mode")
}

private func testAnswerOptionsSeededRandomization() throws {
    let correct = makeWord(kanji: "食べる", hiragana: "たべる", translation: "есть")
    let candidates = [
        correct,
        makeWord(kanji: "飲む", hiragana: "のむ", translation: "пить"),
        makeWord(kanji: "読む", hiragana: "よむ", translation: "читать"),
        makeWord(kanji: "書く", hiragana: "かく", translation: "писать"),
        makeWord(kanji: "走る", hiragana: "はしる", translation: "бежать")
    ]
    var firstRNG = SeededRandomNumberGenerator(seed: 42)
    var secondRNG = SeededRandomNumberGenerator(seed: 42)
    let first = AnswerOptionGenerator().options(for: correct, candidates: candidates, requestedCount: 4, rng: &firstRNG)
    let second = AnswerOptionGenerator().options(for: correct, candidates: candidates, requestedCount: 4, rng: &secondRNG)
    try expect(first == second, "expected seeded answer options to be deterministic")
    try expect(Set(first.map(\.text)).count == first.count, "expected no duplicate options")
}

private func testAnswerOptionsCorrectPositionDistribution() throws {
    let correct = makeWord(kanji: "食べる", hiragana: "たべる", translation: "есть")
    let candidates = [
        correct,
        makeWord(kanji: "飲む", hiragana: "のむ", translation: "пить"),
        makeWord(kanji: "読む", hiragana: "よむ", translation: "читать"),
        makeWord(kanji: "書く", hiragana: "かく", translation: "писать"),
        makeWord(kanji: "走る", hiragana: "はしる", translation: "бежать"),
        makeWord(kanji: "泳ぐ", hiragana: "およぐ", translation: "плавать"),
        makeWord(kanji: "見る", hiragana: "みる", translation: "смотреть")
    ]
    var rng = SeededRandomNumberGenerator(seed: 7)
    var counts = Array(repeating: 0, count: 4)
    for _ in 0..<1_000 {
        let options = AnswerOptionGenerator().options(for: correct, candidates: candidates, requestedCount: 4, rng: &rng)
        guard let index = options.firstIndex(where: \.isCorrect) else {
            throw TestFailure.expectationFailed("expected correct option")
        }
        counts[index] += 1
    }
    try expect(counts.allSatisfy { (170...330).contains($0) }, "expected balanced correct answer positions, got \(counts)")
}

private func testSQLiteWordStoreRoundTrip() throws {
    let url = testTemporaryDirectory
        .appendingPathComponent("KotobaCoreCoreTest-\(UUID().uuidString)")
        .appendingPathExtension("sqlite")
    defer { try? FileManager.default.removeItem(at: url) }

    let store = try SQLiteWordStore(path: url.path)
    var word = makeWord(source: .userCSV, status: .review)
    word.correctCount = 3
    word.intervalDays = 10
    word.lastIntervalDays = 4
    word.lapses = 1
    word.streak = 2

    try store.upsertWord(word)
    let fetched = try store.fetchWord(id: word.id)
    let all = try store.fetchWords()

    try expect(fetched == word, "expected fetched word to equal stored word")
    try expect(all == [word], "expected fetch all to return stored word")

    word.translationRU = "кушать"
    try store.upsertWord(word)
    let updated = try store.fetchWord(id: word.id)
    try expect(updated?.translationRU == "кушать", "expected upsert update")
}

private func testCSVParserQuotedFields() throws {
    let rows = try CSVParser.parse("a,b\n\"hello, world\",\"line\nbreak\"")
    try expect(rows == [["a", "b"], ["hello, world", "line\nbreak"]], "expected RFC4180 quoted parsing")
    let written = CSVParser.write(rows: rows)
    try expect(written.contains("\"hello, world\""), "expected comma escaping")
    try expect(written.contains("\"line\nbreak\""), "expected newline escaping")
}

private func testCSVImportDryRun() throws {
    let url = testTemporaryDirectory
        .appendingPathComponent("KotobaCoreCSVDryRun-\(UUID().uuidString)")
        .appendingPathExtension("sqlite")
    defer { try? FileManager.default.removeItem(at: url) }

    let store = try SQLiteWordStore(path: url.path)
    let word = makeWord(source: .userCSV)
    let csv = CSVWordCodec.export(words: [word])
    let report = try CSVImportService(repository: store).importCSV(csv, dryRun: true)
    let words = try store.fetchWords()

    try expect(report.added == 1, "expected one pending addition")
    try expect(words.isEmpty, "expected dry-run to keep store empty")
}

private func testCSVImportPartial() throws {
    let url = testTemporaryDirectory
        .appendingPathComponent("KotobaCoreCSVPartial-\(UUID().uuidString)")
        .appendingPathExtension("sqlite")
    defer { try? FileManager.default.removeItem(at: url) }

    let store = try SQLiteWordStore(path: url.path)
    let valid = makeWord(source: .userCSV)
    var invalidRow = CSVWordCodec.row(from: makeWord(kanji: "学校", hiragana: "がっこう", translation: "школа", source: .userCSV))
    let hiraganaIndex = CSVWordCodec.header.firstIndex(of: "hiragana")!
    invalidRow[hiraganaIndex] = "ガッコウ"
    let csv = CSVParser.write(rows: [CSVWordCodec.header, CSVWordCodec.row(from: valid), invalidRow])

    let report = try CSVImportService(repository: store).importCSV(csv, dryRun: false)
    let words = try store.fetchWords()

    try expect(report.added == 1, "expected one added row")
    try expect(report.skipped == 1, "expected one skipped row")
    try expect(report.errors.count == 1, "expected one import error")
    try expect(report.errors.first?.field == "hiragana", "expected field in import error")
    try expect(report.errors.first?.value == "ガッコウ", "expected invalid value in import error")
    try expect(report.errors.first?.reason.isEmpty == false, "expected reason in import error")
    try expect(words.map(\.id) == [valid.id], "expected only valid word persisted")
}

private func testCSVUserImportRejectsNewBuiltinRecords() throws {
    let url = testTemporaryDirectory
        .appendingPathComponent("KotobaCoreCSVUserImport-\(UUID().uuidString)")
        .appendingPathExtension("sqlite")
    defer { try? FileManager.default.removeItem(at: url) }

    let store = try SQLiteWordStore(path: url.path)
    let builtin = makeWord(source: .builtin)
    let csv = CSVWordCodec.export(words: [builtin])

    let userReport = try CSVImportService(repository: store).importCSV(csv, dryRun: false, mode: .userImport)
    let wordsAfterUserImport = try store.fetchWords()
    try expect(userReport.added == 0, "expected no builtin add in user import")
    try expect(userReport.skipped == 1, "expected skipped builtin row")
    try expect(wordsAfterUserImport.isEmpty, "expected empty store")

    let restoreReport = try CSVImportService(repository: store).importCSV(csv, dryRun: false, mode: .fullRestore)
    let wordsAfterRestore = try store.fetchWords()
    try expect(restoreReport.added == 1, "expected full restore to add builtin row")
    try expect(wordsAfterRestore.map(\.id) == [builtin.id], "expected restored builtin row")
}

private func testCSVImportBackupHook() throws {
    let url = testTemporaryDirectory
        .appendingPathComponent("KotobaCoreCSVBackupHook-\(UUID().uuidString)")
        .appendingPathExtension("sqlite")
    defer { try? FileManager.default.removeItem(at: url) }

    let store = try SQLiteWordStore(path: url.path)
    let word = makeWord()
    let csv = CSVWordCodec.export(words: [word])
    var backupCallCount = 0
    let backupURL = URL(fileURLWithPath: "/tmp/kotobacore-test-backup.zip")
    let service = CSVImportService(repository: store) {
        backupCallCount += 1
        return backupURL
    }

    let dryRunReport = try service.importCSV(csv, dryRun: true)
    let realReport = try service.importCSV(csv, dryRun: false)

    try expect(dryRunReport.backupURL == nil, "expected dry-run without backup")
    try expect(backupCallCount == 1, "expected exactly one backup before real import")
    try expect(realReport.backupURL == backupURL, "expected backup URL in report")
}

private func testBackupServiceCreatesArchive() throws {
    let root = testTemporaryDirectory
        .appendingPathComponent("KotobaCoreBackupTest-\(UUID().uuidString)", isDirectory: true)
    let dbURL = root.appendingPathComponent("kotobacore.sqlite")
    let backupDir = root.appendingPathComponent("backups", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: root) }

    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let store = try SQLiteWordStore(path: dbURL.path)
    try store.upsertWord(makeWord())

    let service = BackupService(stagingRoot: testTemporaryDirectory)
    let archiveURL = try service.createBackup(
        databasePath: dbURL.path,
        destinationDirectory: backupDir,
        appVersion: "0.1-test",
        schemaVersion: SQLiteWordStore.currentSchemaVersion,
        now: Date(timeIntervalSince1970: 1_700_000_000),
        localeIdentifier: "ru_RU"
    )
    let metadata = try service.readMetadata(fromArchive: archiveURL)
    let validatedMetadata = try service.validateBackupArchive(
        archiveURL: archiveURL,
        currentSchemaVersion: SQLiteWordStore.currentSchemaVersion
    )
    let inspection = try service.inspectBackupArchive(
        archiveURL: archiveURL,
        currentSchemaVersion: SQLiteWordStore.currentSchemaVersion
    )

    try expect(FileManager.default.fileExists(atPath: archiveURL.path), "expected backup archive")
    try expect(metadata.backupFormatVersion == BackupService.currentBackupFormatVersion, "expected backup format version")
    try expect(metadata.schemaVersion == SQLiteWordStore.currentSchemaVersion, "expected schema version")
    try expect(metadata.files.contains { $0.path == "database.sqlite" && !$0.sha256.isEmpty }, "expected database checksum")
    try expect(validatedMetadata == metadata, "expected validation to return metadata")
    try expect(inspection.metadata == metadata, "expected inspection metadata")
    try expect(inspection.wordCount == 1, "expected inspection word count")
}

private func testBackupServiceRestoresArchive() throws {
    let root = testTemporaryDirectory
        .appendingPathComponent("KotobaCoreRestoreTest-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: root) }
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)

    let sourceDB = root.appendingPathComponent("source.sqlite")
    let currentDB = root.appendingPathComponent("current.sqlite")
    let backupDir = root.appendingPathComponent("backups", isDirectory: true)

    let sourceWord = makeWord(kanji: "学校", hiragana: "がっこう", translation: "школа")
    do {
        let sourceStore = try SQLiteWordStore(path: sourceDB.path)
        try sourceStore.upsertWord(sourceWord)
    }
    do {
        let currentStore = try SQLiteWordStore(path: currentDB.path)
        try currentStore.upsertWord(makeWord(kanji: "水", hiragana: "みず", translation: "вода"))
    }

    let service = BackupService(stagingRoot: testTemporaryDirectory)
    let archive = try service.createBackup(
        databasePath: sourceDB.path,
        destinationDirectory: backupDir,
        appVersion: "0.1-test",
        schemaVersion: SQLiteWordStore.currentSchemaVersion
    )
    let report = try service.restoreBackup(
        archiveURL: archive,
        currentDatabasePath: currentDB.path,
        safetyBackupDirectory: backupDir,
        appVersion: "0.1-test",
        currentSchemaVersion: SQLiteWordStore.currentSchemaVersion
    )

    let restoredStore = try SQLiteWordStore(path: currentDB.path)
    let restoredWords = try restoredStore.fetchWords()
    try expect(restoredWords.map(\.id) == [sourceWord.id], "expected restored database")
    try expect(FileManager.default.fileExists(atPath: report.safetyBackupURL.path), "expected safety backup")
}

private func testSQLiteSessionAndAnswerHistory() throws {
    let url = testTemporaryDirectory
        .appendingPathComponent("KotobaCoreSessionTest-\(UUID().uuidString)")
        .appendingPathExtension("sqlite")
    defer { try? FileManager.default.removeItem(at: url) }

    let store = try SQLiteWordStore(path: url.path)
    let word = makeWord()
    try store.upsertWord(word)

    let startedAt = Date(timeIntervalSince1970: 1_700_000_000)
    let session = StudySession(
        startedAt: startedAt,
        finishedAt: startedAt.addingTimeInterval(120),
        mode: .mix,
        studyTaskMode: .dueToday,
        levelFilter: .n5,
        direction: .kanjiToRU,
        requestedSize: 10,
        totalQuestions: 1,
        correctAnswers: 1,
        wrongAnswers: 0,
        wasAbandoned: false
    )
    let answer = AnswerHistory(
        sessionID: session.id,
        wordID: word.id,
        selectedAnswer: "есть",
        correctAnswer: "есть",
        isCorrect: true,
        answeredAt: startedAt.addingTimeInterval(10),
        responseTimeMS: 1500,
        direction: .kanjiToRU,
        reviewRating: .good
    )

    try store.saveSession(session)
    try store.saveAnswer(answer)

    let sessions = try store.fetchSessions()
    let sessionAnswers = try store.fetchAnswers(sessionID: session.id)
    let allAnswers = try store.fetchAnswers(sessionID: nil)

    try expect(sessions == [session], "expected stored session")
    try expect(sessionAnswers == [answer], "expected stored answer for session")
    try expect(allAnswers == [answer], "expected stored answer globally")
    try expect(sessionAnswers.first?.reviewRating == .good, "expected stored answer review rating")
}

private func testSQLiteBuiltinOverrides() throws {
    let url = testTemporaryDirectory
        .appendingPathComponent("KotobaCoreOverrideTest-\(UUID().uuidString)")
        .appendingPathExtension("sqlite")
    defer { try? FileManager.default.removeItem(at: url) }

    let store = try SQLiteWordStore(path: url.path)
    let word = makeWord(source: .builtin)
    try store.upsertWord(word)

    let now = Date(timeIntervalSince1970: 1_700_000_000)
    let override = BuiltinWordOverride(
        builtinWordID: word.id,
        translationRU: "кушать",
        tags: ["еда", "часто"],
        isArchived: true,
        createdAt: now,
        updatedAt: now
    )
    try store.upsertOverride(override)

    let fetchedOverride = try store.fetchOverride(builtinWordID: word.id)
    let allOverrides = try store.fetchOverrides()
    try expect(fetchedOverride == override, "expected fetched override")
    try expect(allOverrides == [override], "expected all overrides")

    let resolved = BuiltinWordOverrideResolver.apply(override, to: word)
    try expect(resolved.translationRU == "кушать", "expected resolved override")
    try expect(resolved.isArchived, "expected resolved archive")
}

private func testStatisticsSnapshot() throws {
    let now = Date(timeIntervalSince1970: 1_700_000_000)
    var dueReview = makeWord(status: .review)
    dueReview.nextReviewAt = now
    dueReview.wrongCount = 3
    var mastered = makeWord(kanji: "学校", hiragana: "がっこう", translation: "школа", status: .mastered)
    mastered.nextReviewAt = now.addingTimeInterval(86_400)
    var inactiveDue = makeWord(kanji: "会社", hiragana: "かいしゃ", translation: "компания", level: .n3, status: .review)
    inactiveDue.nextReviewAt = now
    inactiveDue.wrongCount = 7
    var archived = makeWord(kanji: "水", hiragana: "みず", translation: "вода", status: .new)
    archived.isArchived = true
    let session = StudySession(startedAt: now, mode: .mix, studyTaskMode: .free, direction: .mixed)
    let otherSession = StudySession(startedAt: now.addingTimeInterval(-120), mode: .mix, studyTaskMode: .free, direction: .mixed)

    let snapshot = StatisticsService().snapshot(
        words: [dueReview, mastered, inactiveDue, archived],
        sessions: [session],
        now: now,
        activeLevels: [.n5]
    )

    try expect(snapshot.overall.total == 2, "expected archived and inactive-level words excluded")
    try expect(snapshot.overall.review == 1, "expected one review word")
    try expect(snapshot.overall.mastered == 1, "expected one mastered word")
    try expect(snapshot.byLevel[.n5]?.total == 2, "expected N5 total")
    try expect(snapshot.byLevel[.n3]?.total == 0, "expected inactive N3 total excluded")
    try expect(snapshot.dueToday == 1, "expected one due word")
    try expect(snapshot.frequentMistakes.map(\.id) == [dueReview.id], "expected frequent mistake")
    try expect(snapshot.recentSessions == [session], "expected recent session")

    var kanjiWord = makeWord(kanji: "空", hiragana: "そら", translation: "небо", status: .review)
    kanjiWord.cardType = .kanji
    kanjiWord.wrongCount = 2
    let vocabularyAnswer = AnswerHistory(sessionID: session.id, wordID: dueReview.id, selectedAnswer: "", correctAnswer: "есть", isCorrect: false, answeredAt: now, direction: .mixed, reviewRating: .again)
    let kanjiAnswer = AnswerHistory(sessionID: otherSession.id, wordID: kanjiWord.id, selectedAnswer: "", correctAnswer: "небо", isCorrect: false, answeredAt: now, direction: .mixed, reviewRating: .again)
    let kanjiSnapshot = StatisticsService().snapshot(
        words: [dueReview, kanjiWord],
        sessions: [session, otherSession],
        answers: [vocabularyAnswer, kanjiAnswer],
        now: now,
        cardTypes: [.kanji]
    )
    try expect(kanjiSnapshot.frequentMistakes.map(\.id) == [kanjiWord.id], "expected kanji frequent mistake")
    try expect(kanjiSnapshot.recentSessions == [otherSession], "expected recent sessions filtered to kanji answers")
}

private func testSQLiteSettings() throws {
    let url = testTemporaryDirectory
        .appendingPathComponent("KotobaCoreSettingsTest-\(UUID().uuidString)")
        .appendingPathExtension("sqlite")
    defer { try? FileManager.default.removeItem(at: url) }

    let store = try SQLiteWordStore(path: url.path)
    let settings = AppSettings(
        activeLevels: [.n5, .n4],
        showFurigana: false,
        defaultDirection: .kanjiToHiragana,
        answerOptionCount: 6,
        showDefinitionAfterAnswer: true,
        showExampleAfterAnswer: false,
        dailyNewWordLimit: 20,
        newWordOrder: .createdAt,
        newWordSourcePriority: .builtinFirst,
        favoriteGrammarIDs: ["test-grammar-n5-071"]
    )

    let defaults = try store.fetchSettings()
    try expect(defaults == AppSettings(), "expected default settings")
    try store.saveSettings(settings)
    let persisted = try store.fetchSettings()
    try expect(persisted == settings, "expected persisted settings")
}

private func testSettingsFavoriteUpdates() throws {
    let url = testTemporaryDirectory
        .appendingPathComponent("KotobaCoreFavoriteSettings-\(UUID().uuidString)")
        .appendingPathExtension("sqlite")
    defer { try? FileManager.default.removeItem(at: url) }
    let first = try SQLiteWordStore(path: url.path)
    let second = try SQLiteWordStore(path: url.path)
    var initial = AppSettings()
    initial.favoriteGrammarIDs = ["legacy-a"]
    try first.saveSettings(initial)
    var stale = try first.fetchSettings()
    stale.dailyNewWordLimit = 12
    let added = try SettingsMutation.toggleGrammarFavorite("candidate-b", repository: second)
    try expect(added.favoriteGrammarIDs == ["legacy-a", "candidate-b"], "expected additive toggle")
    let saved = try SettingsMutation.savePreferences(stale, repository: first)
    try expect(saved.favoriteGrammarIDs == ["legacy-a", "candidate-b"], "stale preferences must retain latest favorites")
    try expect(saved.dailyNewWordLimit == 12, "ordinary preference change must be saved")
    let removed = try SettingsMutation.toggleGrammarFavorite("candidate-b", repository: second)
    try expect(removed.favoriteGrammarIDs == ["legacy-a"], "explicit toggle must remove only requested favorite")
    let savedAgain = try SettingsMutation.savePreferences(saved, repository: first)
    try expect(savedAgain.favoriteGrammarIDs == ["legacy-a"], "stale snapshot must not re-add removed favorite")
    try expect(savedAgain.dailyNewWordLimit == 12, "favorite toggle must preserve preferences")
}

private func testSQLiteAtomicSettings() throws {
    let url = testTemporaryDirectory
        .appendingPathComponent("KotobaCoreAtomicSettings-\(UUID().uuidString)")
        .appendingPathExtension("sqlite")
    defer { try? FileManager.default.removeItem(at: url) }
    let first = try SQLiteWordStore(path: url.path)
    let second = try SQLiteWordStore(path: url.path)
    let original = AppSettings(language: .en, favoriteGrammarIDs: ["old"])
    try first.saveSettings(original)
    var blockedCompetingWrite = false
    let updated = try first.updateSettingsAtomically { current in
        var competing = current
        competing.favoriteGrammarIDs.insert("competing")
        do {
            try second.saveSettings(competing)
        } catch {
            blockedCompetingWrite = true
        }
        var next = current
        next.favoriteGrammarIDs.insert("new")
        return next
    }
    try expect(blockedCompetingWrite, "other connections must not write during the transaction")
    let persisted = try second.fetchSettings()
    try expect(persisted == updated && persisted.favoriteGrammarIDs == ["old", "new"], "expected atomic update")
    do {
        _ = try first.updateSettingsAtomically { current in
            var modified = current
            modified.favoriteGrammarIDs.removeAll()
            try first.saveSettings(modified)
            throw TestFailure.expectationFailed("injected transaction failure")
        }
        throw TestFailure.expectationFailed("expected rollback")
    } catch let failure as TestFailure {
        try expect(failure.description == "injected transaction failure", "expected original transaction error")
    }
    let afterRollback = try second.fetchSettings()
    try expect(afterRollback == updated, "rollback must undo writes made before an error")
    try second.saveSettings(updated)
}

private func testBuiltinDictionaryValidator() throws {
    var words: [Word] = []
    for level in JLPTLevel.allCases {
        for index in 0..<100 {
            let character = String(UnicodeScalar(0x4E00 + index) ?? "語")
            words.append(makeWord(
                kanji: character,
                hiragana: "たべる",
                translation: "перевод \(level.rawValue)-\(index)",
                level: level,
                source: .builtin
            ))
        }
    }

    try expect(BuiltinDictionaryValidator.validate(words: words).isEmpty, "expected valid generated dictionary")

    let invalid = Array(words.dropLast())
    let issues = BuiltinDictionaryValidator.validate(words: invalid)
    try expect(issues.contains { $0.message.contains("N1 must contain at least 100") }, "expected count issue")
    let extra = words + [makeWord(kanji: "語", hiragana: "ご", translation: "слово", level: .n1, source: .builtin)]
    let exactIssues = BuiltinDictionaryValidator.validate(words: extra, exactCountPerLevel: true)
    try expect(exactIssues.contains { $0.message.contains("N1 must contain exactly 100") }, "expected excess count issue")
}

private func testBuiltinDictionaryLoader() throws {
    var words: [Word] = []
    for (index, level) in JLPTLevel.allCases.enumerated() {
        let character = String(UnicodeScalar(0x4E00 + index) ?? "語")
        words.append(makeWord(
            kanji: character,
            hiragana: "たべる",
            translation: "перевод \(level.rawValue)-0",
            level: level,
            source: .builtin
        ))
    }

    let data = try BuiltinDictionaryLoader.encode(words)
    let decodedPayload = try BuiltinDictionaryLoader.loadPayload(from: data, requiredCountPerLevel: 1)
    let decoded = try BuiltinDictionaryLoader.load(from: data, requiredCountPerLevel: 1)

    try expect(decoded == words, "expected decoded built-in dictionary")
    try expect(decodedPayload.dictionaryVersion == "dev", "expected default dictionary version")
}

private func testFreshBundledDictionaryInstall() throws {
    let root = URL(fileURLWithPath: "Sources/KotobaCoreApp/Resources")
    let vocabulary = try BuiltinDictionaryLoader.loadPayload(
        from: Data(contentsOf: root.appendingPathComponent("BuiltinDictionaries/builtin_dictionary.json"))
    )
    let kanji = try BuiltinDictionaryLoader.loadPayload(
        from: Data(contentsOf: root.appendingPathComponent("Kanji/kanji_cards.json")),
        requiredCountPerLevel: 1
    )
    let combined = BuiltinDictionaryPayload(
        dictionaryVersion: vocabulary.dictionaryVersion + "+" + kanji.dictionaryVersion,
        createdAt: vocabulary.createdAt,
        words: vocabulary.words + kanji.words
    )
    let url = testTemporaryDirectory.appendingPathComponent("FreshBuiltin-\(UUID().uuidString).sqlite")
    defer { try? FileManager.default.removeItem(at: url) }
    let store = try SQLiteWordStore(path: url.path)
    _ = try BuiltinDictionaryInstaller.install(payload: combined, into: store)
    let installed = try store.fetchWords()
    try expect(installed.count == vocabulary.words.count + kanji.words.count, "expected all bundled cards")
    let installedVocabulary = installed.filter { $0.cardType == .vocabulary }
    try expect(installedVocabulary.count == 525, "expected 525 vocabulary cards")
    try expect(installedVocabulary.filter { $0.level == .n5 }.count == 125, "expected 125 N5 cards")
    try expect(installed.filter { $0.cardType == .kanji }.count == 2383, "expected 2383 kanji cards")
}

private func testKanjiResources() throws {
    let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
    let cardsURL = root.appendingPathComponent("Sources/KotobaCoreApp/Resources/Kanji/kanji_cards.json")
    let detailsURL = root.appendingPathComponent("Sources/KotobaCoreApp/Resources/Kanji/kanji_details.json")
    let kanjiWords = try BuiltinDictionaryLoader.load(from: Data(contentsOf: cardsURL), requiredCountPerLevel: 1)
    try expect(!kanjiWords.isEmpty, "expected kanji card resource")
    try expect(kanjiWords.allSatisfy { $0.cardType == .kanji }, "expected only kanji cards")
    try expect(kanjiWords.allSatisfy { $0.exampleJP.contains($0.wordKanji) }, "expected examples containing their kanji")

    struct DetailsPayload: Decodable {
        var details: [Detail]
    }
    struct Detail: Decodable {
        var kanji: String
        var readings: [String]
        var onyomi: [String]
        var kunyomi: [String]
        var examples: [Example]
    }
    struct Example: Decodable {
        var word: String
        var reading: String
    }

    let details = try JSONDecoder().decode(DetailsPayload.self, from: Data(contentsOf: detailsURL)).details
    try expect(details.count == kanjiWords.count, "expected details for every kanji card")
    try expect(details.contains { !$0.readings.isEmpty && !$0.examples.isEmpty }, "expected readings and examples")
    try expect(details.contains { !$0.onyomi.isEmpty && !$0.kunyomi.isEmpty }, "expected formal on/kun readings")
}

private func testLocalizationFilesHaveMatchingKeys() throws {
    let ru = try loadStringsDictionary(path: "Sources/KotobaCoreApp/Resources/ru.lproj/Localizable.strings")
    let en = try loadStringsDictionary(path: "Sources/KotobaCoreApp/Resources/en.lproj/Localizable.strings")
    let ruKeys = Set(ru.keys)
    let enKeys = Set(en.keys)
    try expect(ruKeys == enKeys, "expected RU/EN localization key sets to match")
    for key in ruKeys {
        try expect(!(ru[key] ?? "").isEmpty, "expected non-empty RU localization for \(key)")
        try expect(!(en[key] ?? "").isEmpty, "expected non-empty EN localization for \(key)")
        try expect(localizationPlaceholders(in: ru[key] ?? "") == localizationPlaceholders(in: en[key] ?? ""), "expected matching placeholders for \(key)")
    }
}

private func testReferenceResourcesDecode() throws {
    for filename in ["reference_ru", "reference_en"] {
        let url = URL(fileURLWithPath: "Sources/KotobaCoreApp/Resources/Reference/\(filename).json")
        let data = try Data(contentsOf: url)
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let categories = json?["categories"] as? [[String: Any]]
        try expect(!(categories ?? []).isEmpty, "expected categories in \(filename)")
        for category in categories ?? [] {
            try expect(category["id"] as? String != nil, "expected category id in \(filename)")
            try expect(category["title"] as? String != nil, "expected category title in \(filename)")
            let sections = category["sections"] as? [[String: Any]]
            try expect(!(sections ?? []).isEmpty, "expected sections in \(filename)")
        }
    }
}

private func loadStringsDictionary(path: String) throws -> [String: String] {
    guard let dictionary = NSDictionary(contentsOfFile: path) as? [String: String] else {
        throw TestFailure.expectationFailed("cannot read strings file at \(path)")
    }
    return dictionary
}

private func localizationPlaceholders(in value: String) -> [String] {
    let pattern = "%(?:[0-9]+\\$)?[\\.0-9]*[@df]"
    guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
    let nsValue = value as NSString
    return regex.matches(in: value, range: NSRange(location: 0, length: nsValue.length)).map {
        nsValue.substring(with: $0.range)
    }
}

private func testVocabularyMigrationRehearsal(at path: String) throws {
    let data = try Data(contentsOf: URL(fileURLWithPath: path))
    var payload = try BuiltinDictionaryLoader.loadPayload(from: data, requiredCountPerLevel: 100)
    let legacyURL = URL(fileURLWithPath: "Sources/KotobaCoreApp/Resources/BuiltinDictionaries/builtin_dictionary.json")
    let legacy = try BuiltinDictionaryLoader.load(from: Data(contentsOf: legacyURL))
    let incomingIDs = Set(payload.words.map(\.id))
    var matched = try expectNotNil(legacy.first { incomingIDs.contains($0.id) }, "expected matching legacy word")
    var unmatched = try expectNotNil(legacy.first { !incomingIDs.contains($0.id) }, "expected unmatched legacy word")
    let now = Date(timeIntervalSince1970: 1_700_000_000)
    matched.status = .review
    matched.reviewCount = 7
    matched.correctCount = 5
    matched.wrongCount = 2
    matched.intervalDays = 13
    matched.nextReviewAt = now.addingTimeInterval(400)
    unmatched.status = .learning
    unmatched.reviewCount = 3
    let url = testTemporaryDirectory
        .appendingPathComponent("KotobaCoreVocabularyRehearsal-\(UUID().uuidString)")
        .appendingPathExtension("sqlite")
    defer { try? FileManager.default.removeItem(at: url) }
    let store = try SQLiteWordStore(path: url.path)
    try store.upsertWord(matched)
    try store.upsertWord(unmatched)
    let override = BuiltinWordOverride(builtinWordID: unmatched.id, translationRU: "моё исправление", createdAt: now, updatedAt: now)
    try store.upsertOverride(override)
    let session = StudySession(startedAt: now, mode: .mix, studyTaskMode: .free, direction: .mixed)
    let answer = AnswerHistory(sessionID: session.id, wordID: matched.id, selectedAnswer: "ответ",
                               correctAnswer: "ответ", isCorrect: true, answeredAt: now, direction: .mixed)
    try store.saveSession(session)
    try store.saveAnswer(answer)
    do {
        _ = try BuiltinDictionaryInstaller.install(payload: payload, into: store, force: true, missingWordPolicy: .preserve)
        throw TestFailure.expectationFailed("expected draft installation rejection")
    } catch let error as BuiltinDictionaryInstallError {
        try expect(error == .draftDictionary, "expected draft rejection")
    }
    payload.dictionaryVersion = "test-only-vocabulary-rehearsal"
    let report = try BuiltinDictionaryInstaller.install(payload: payload, into: store, missingWordPolicy: .preserve)
    let updated = try expectNotNil(try store.fetchWord(id: matched.id), "expected matched card")
    let retained = try expectNotNil(try store.fetchWord(id: unmatched.id), "expected unmatched card")
    let storedAnswers = try store.fetchAnswers(sessionID: session.id)
    let storedSessions = try store.fetchSessions()
    let overrides = try store.fetchOverrides()
    try expect(report.updated == 1 && report.preservedMissing == 1, "expected one update and one preserved card")
    try expect(updated.status == matched.status && updated.reviewCount == matched.reviewCount &&
               updated.correctCount == matched.correctCount && updated.wrongCount == matched.wrongCount &&
               updated.intervalDays == matched.intervalDays && updated.nextReviewAt == matched.nextReviewAt,
               "matched SRS fields must survive")
    try expect(retained == unmatched, "unmatched word and progress must remain unchanged")
    try expect(storedSessions == [session] && storedAnswers == [answer], "history must remain linked to the old UUID")
    try expect(overrides == [override], "unmatched personal correction must survive")
}

private func testKanjiMigrationRehearsal(at path: String) throws {
    let draftData = try Data(contentsOf: URL(fileURLWithPath: path))
    let draft = try BuiltinDictionaryLoader.loadPayload(from: draftData, requiredCountPerLevel: 0)
    let originalData = try Data(contentsOf: URL(fileURLWithPath: "Sources/KotobaCoreApp/Resources/Kanji/kanji_cards.json"))
    let original = try BuiltinDictionaryLoader.loadPayload(from: originalData, requiredCountPerLevel: 1)
    let originals = Dictionary(uniqueKeysWithValues: original.words.map { ($0.id, $0) })
    let changed = try expectNotNil(draft.words.first { candidate in
        guard let old = originals[candidate.id] else { return false }
        return old.wordKanji == candidate.wordKanji && old.level != candidate.level
    }, "expected a matching card whose level changes")
    var old = try expectNotNil(originals[changed.id], "expected old card")
    old.status = .review
    old.reviewCount = 7
    old.correctCount = 5
    old.wrongCount = 2
    old.lastReviewedAt = Date(timeIntervalSince1970: 1_700_000_000)
    old.nextReviewAt = Date(timeIntervalSince1970: 1_700_100_000)
    old.easeFactor = 2.1
    old.intervalDays = 12
    old.lastIntervalDays = 5
    old.lapses = 2
    old.streak = 3
    old.isArchived = true

    let url = testTemporaryDirectory
        .appendingPathComponent("KotobaCoreKanjiRehearsal-\(UUID().uuidString)")
        .appendingPathExtension("sqlite")
    defer { try? FileManager.default.removeItem(at: url) }
    let store = try SQLiteWordStore(path: url.path)
    try store.upsertWord(old)
    let correction = BuiltinWordOverride(
        builtinWordID: old.id, translationRU: "личное значение",
        createdAt: Date(timeIntervalSince1970: 1_700_000_000),
        updatedAt: Date(timeIntervalSince1970: 1_700_000_000)
    )
    try store.upsertOverride(correction)
    let session = StudySession(startedAt: Date(timeIntervalSince1970: 1_700_000_000), mode: .mix,
                               studyTaskMode: .dueToday, direction: .kanjiToRU, totalQuestions: 1, correctAnswers: 1)
    let answer = AnswerHistory(sessionID: session.id, wordID: old.id, selectedAnswer: "ответ",
                               correctAnswer: "ответ", isCorrect: true,
                               answeredAt: Date(timeIntervalSince1970: 1_700_000_010), direction: .kanjiToRU)
    try store.saveSession(session)
    try store.saveAnswer(answer)
    try store.saveBuiltinDictionaryVersion("previous")
    do {
        _ = try BuiltinDictionaryInstaller.install(payload: draft, into: store, force: true)
        throw TestFailure.expectationFailed("expected incomplete draft to be rejected")
    } catch let error as BuiltinDictionaryInstallError {
        try expect(error == .draftDictionary, "expected draft safety guard")
    }
    let before = try store.fetchWord(id: old.id)
    try expect(before == old, "rejected draft must not change the card")

    // Only this temporary database uses a test version to exercise the mapping.
    var testPayload = draft
    testPayload.dictionaryVersion = "temporary-rehearsal-test"
    _ = try BuiltinDictionaryInstaller.install(payload: testPayload, into: store)
    let updated = try expectNotNil(try store.fetchWord(id: old.id), "expected mapped card")
    try expect(updated.id == old.id && updated.wordKanji == old.wordKanji && updated.level == changed.level,
               "expected exact character with new level")
    try expect(updated.status == old.status && updated.reviewCount == old.reviewCount &&
               updated.correctCount == old.correctCount && updated.wrongCount == old.wrongCount,
               "expected SRS status and counters")
    try expect(updated.lastReviewedAt == old.lastReviewedAt && updated.nextReviewAt == old.nextReviewAt &&
               updated.easeFactor == old.easeFactor && updated.intervalDays == old.intervalDays &&
               updated.lastIntervalDays == old.lastIntervalDays && updated.lapses == old.lapses &&
               updated.streak == old.streak && updated.createdAt == old.createdAt && updated.isArchived == old.isArchived,
               "expected SRS dates, intervals, and archive state")
    let sessions = try store.fetchSessions()
    let answers = try store.fetchAnswers(sessionID: session.id)
    let overrides = try store.fetchOverrides()
    try expect(sessions == [session] && answers == [answer] && overrides == [correction],
               "expected sessions, answer history, and correction")
}

private func testBuiltinDictionaryRejectsMalformedPackages() throws {
    let url = testTemporaryDirectory
        .appendingPathComponent("KotobaCoreMalformedBuiltin-\(UUID().uuidString)")
        .appendingPathExtension("sqlite")
    defer { try? FileManager.default.removeItem(at: url) }
    let store = try SQLiteWordStore(path: url.path)
    let existing = makeWord(translation: "сохранить", source: .builtin, status: .review)
    try store.upsertWord(existing)
    try store.saveBuiltinDictionaryVersion("old")
    let invalid = makeWord(translation: "не встроенное", source: .userUI)
    let cases: [([Word], BuiltinDictionaryInstallError)] = [
        ([], .emptyDictionary),
        ([existing, existing], .duplicateWordID(existing.id)),
        ([existing, invalid], .nonBuiltinWord(invalid.id))
    ]
    for (words, expected) in cases {
        let payload = BuiltinDictionaryPayload(dictionaryVersion: "new", createdAt: Date(), words: words)
        do {
            _ = try BuiltinDictionaryInstaller.install(payload: payload, into: store)
            throw TestFailure.expectationFailed("expected malformed package to fail")
        } catch let error as BuiltinDictionaryInstallError {
            try expect(error == expected, "expected specific malformed package error")
        }
        let persistedWords = try store.fetchWords()
        let persistedVersion = try store.builtinDictionaryVersion()
        try expect(persistedWords == [existing], "failed install must preserve words and progress")
        try expect(persistedVersion == "old", "failed install must preserve version")
    }
    for version in ["draft-openjlpt", "vocab-v1+draft-exact-kanji"] {
        let draft = BuiltinDictionaryPayload(dictionaryVersion: version, createdAt: Date(), words: [existing])
        do {
            _ = try BuiltinDictionaryInstaller.install(payload: draft, into: store, force: true)
            throw TestFailure.expectationFailed("expected draft version to be rejected")
        } catch let error as BuiltinDictionaryInstallError {
            try expect(error == .draftDictionary, "expected draft dictionary error")
        }
        let persistedWords = try store.fetchWords()
        let persistedVersion = try store.builtinDictionaryVersion()
        try expect(persistedWords == [existing] && persistedVersion == "old", "draft must not change stored data")
    }
}

private func testBuiltinDictionaryIdentityMismatchRollback() throws {
    let url = testTemporaryDirectory
        .appendingPathComponent("KotobaCoreBuiltinIdentity-\(UUID().uuidString)")
        .appendingPathExtension("sqlite")
    defer { try? FileManager.default.removeItem(at: url) }
    let store = try SQLiteWordStore(path: url.path)
    var existing = makeWord(translation: "исходное слово", source: .builtin, status: .review)
    existing.reviewCount = 5
    existing.isArchived = true
    let other = makeWord(kanji: "水", hiragana: "みず", translation: "вода", source: .builtin)
    try store.upsertWord(existing)
    try store.upsertWord(other)
    try store.saveBuiltinDictionaryVersion("old")
    let override = BuiltinWordOverride(
        builtinWordID: existing.id, translationRU: "моё исправление",
        createdAt: Date(timeIntervalSince1970: 1_700_000_000),
        updatedAt: Date(timeIntervalSince1970: 1_700_000_000)
    )
    try store.upsertOverride(override)
    let firstChange = makeWord(id: other.id, kanji: "水", hiragana: "みず", translation: "обновлено", source: .builtin)
    var changedText = makeWord(id: existing.id, kanji: "山", hiragana: "やま", translation: "гора", source: .builtin)
    var changedType = makeWord(id: existing.id, translation: "новое значение", source: .builtin)
    changedType.cardType = .kanji
    var changedReading = existing
    changedReading.wordHiragana = "ちがう"
    let timestamp = Date(timeIntervalSince1970: 1_700_000_001)
    for conflict in [changedText, changedType, changedReading] {
        let payload = BuiltinDictionaryPayload(dictionaryVersion: "new", createdAt: timestamp, words: [firstChange, conflict])
        do {
            _ = try BuiltinDictionaryInstaller.install(payload: payload, into: store, force: true)
            throw TestFailure.expectationFailed("expected identity conflict")
        } catch let error as BuiltinDictionaryInstallError {
            try expect(error == .builtinIdentityMismatch(existing.id), "expected conflicting ID")
        }
        let stored = try store.fetchWords()
        let storedOverrides = try store.fetchOverrides()
        let version = try store.builtinDictionaryVersion()
        try expect(stored.first(where: { $0.id == existing.id }) == existing, "conflicting card and SRS must survive")
        try expect(stored.first(where: { $0.id == other.id }) == other, "earlier update must roll back")
        try expect(storedOverrides == [override] && version == "old", "override and version must survive")
    }
    changedText.wordKanji = existing.wordKanji
    changedText.wordHiragana = existing.wordHiragana
    let valid = BuiltinDictionaryPayload(dictionaryVersion: "valid", createdAt: timestamp, words: [firstChange, changedText])
    _ = try BuiltinDictionaryInstaller.install(payload: valid, into: store)
    let installed = try expectNotNil(try store.fetchWord(id: existing.id), "expected installed card")
    try expect(installed.reviewCount == 5 && installed.isArchived, "same identity must retain progress and archive")
}

private func testBuiltinDictionaryCollisionRollback() throws {
    let url = testTemporaryDirectory
        .appendingPathComponent("KotobaCoreBuiltinCollision-\(UUID().uuidString)")
        .appendingPathExtension("sqlite")
    defer { try? FileManager.default.removeItem(at: url) }
    let store = try SQLiteWordStore(path: url.path)
    let builtin = makeWord(translation: "исходное встроенное", source: .builtin, status: .review)
    let user = makeWord(translation: "личное слово", source: .userUI)
    try store.upsertWord(builtin)
    try store.upsertWord(user)
    try store.saveBuiltinDictionaryVersion("old")

    let changed = makeWord(id: builtin.id, translation: "обновление", source: .builtin)
    let added = makeWord(id: UUID(), translation: "новое", source: .builtin)
    let collision = makeWord(id: user.id, translation: "не перезаписывать", source: .builtin)
    let payload = BuiltinDictionaryPayload(
        dictionaryVersion: "new", createdAt: Date(timeIntervalSince1970: 1_700_000_001),
        words: [changed, added, collision]
    )
    do {
        _ = try BuiltinDictionaryInstaller.install(payload: payload, into: store)
        throw TestFailure.expectationFailed("expected collision to stop installation")
    } catch let error as BuiltinDictionaryInstallError {
        try expect(error == .userWordIDCollision(user.id), "expected the conflicting user ID")
    }
    let words = try store.fetchWords()
    let version = try store.builtinDictionaryVersion()
    try expect(words.count == 2, "new card must be rolled back")
    try expect(words.first(where: { $0.id == builtin.id }) == builtin, "earlier built-in update must be rolled back")
    try expect(words.first(where: { $0.id == user.id }) == user, "user word must remain unchanged")
    try expect(version == "old", "failed installation must not change the installed version")
}

private func testBuiltinDictionaryInstallerPreservesProgress() throws {
    let url = testTemporaryDirectory
        .appendingPathComponent("KotobaCoreBuiltinInstallTest-\(UUID().uuidString)")
        .appendingPathExtension("sqlite")
    defer { try? FileManager.default.removeItem(at: url) }

    let store = try SQLiteWordStore(path: url.path)
    let wordID = UUID()
    var existing = makeWord(id: wordID, translation: "старый перевод", source: .builtin, status: .review)
    existing.reviewCount = 4
    existing.correctCount = 3
    existing.wrongCount = 1
    existing.intervalDays = 7
    existing.lastIntervalDays = 3
    existing.lapses = 1
    existing.streak = 2
    existing.easeFactor = 2.2
    existing.lastReviewedAt = Date(timeIntervalSince1970: 1_700_000_000)
    existing.nextReviewAt = Date(timeIntervalSince1970: 1_700_100_000)
    try store.upsertWord(existing)
    let personalOverride = BuiltinWordOverride(
        builtinWordID: wordID, translationRU: "мой перевод",
        createdAt: Date(timeIntervalSince1970: 1_700_000_000),
        updatedAt: Date(timeIntervalSince1970: 1_700_000_000)
    )
    try store.upsertOverride(personalOverride)
    let session = StudySession(
        startedAt: Date(timeIntervalSince1970: 1_700_000_000),
        mode: .mix, studyTaskMode: .dueToday, levelFilter: .n5, direction: .kanjiToRU,
        requestedSize: 1, totalQuestions: 1, correctAnswers: 1, wrongAnswers: 0, wasAbandoned: false
    )
    let answer = AnswerHistory(
        sessionID: session.id, wordID: wordID, selectedAnswer: "старый перевод",
        correctAnswer: "старый перевод", isCorrect: true,
        answeredAt: Date(timeIntervalSince1970: 1_700_000_010), direction: .kanjiToRU,
        reviewRating: .good
    )
    try store.saveSession(session)
    try store.saveAnswer(answer)

    let updated = makeWord(id: wordID, translation: "новый перевод", source: .builtin)
    let added = makeWord(id: UUID(), kanji: "水", hiragana: "みず", translation: "вода", source: .builtin)
    let payload = BuiltinDictionaryPayload(
        dictionaryVersion: "2026.05",
        createdAt: Date(timeIntervalSince1970: 1_700_000_000),
        words: [updated, added]
    )

    let report = try BuiltinDictionaryInstaller.install(payload: payload, into: store)
    let words = try store.fetchWords()
    let installed = try expectNotNil(words.first { $0.id == wordID }, "expected updated built-in word")

    try expect(report.added == 1, "expected one added built-in word")
    try expect(report.updated == 1, "expected one updated built-in word")
    let persistedVersion = try store.builtinDictionaryVersion()
    try expect(persistedVersion == "2026.05", "expected persisted dictionary version")
    try expect(installed.translationRU == "новый перевод", "expected resource fields updated")
    try expect(installed.status == .review, "expected progress status preserved")
    try expect(installed.reviewCount == 4, "expected review count preserved")
    try expect(installed.intervalDays == 7, "expected interval preserved")
    try expect(installed.correctCount == existing.correctCount && installed.wrongCount == existing.wrongCount,
               "expected answer counters preserved")
    try expect(installed.lastReviewedAt == existing.lastReviewedAt && installed.nextReviewAt == existing.nextReviewAt,
               "expected review dates preserved")
    try expect(installed.easeFactor == existing.easeFactor && installed.lastIntervalDays == existing.lastIntervalDays,
               "expected SRS parameters preserved")
    try expect(installed.lapses == existing.lapses && installed.streak == existing.streak && installed.createdAt == existing.createdAt,
               "expected learning history and creation date preserved")
    let storedSessions = try store.fetchSessions()
    let storedAnswers = try store.fetchAnswers(sessionID: session.id)
    let storedOverrides = try store.fetchOverrides()
    try expect(storedSessions == [session] && storedAnswers == [answer], "expected session and answer history preserved")
    try expect(storedOverrides == [personalOverride], "expected personal correction preserved")
}

private func testBuiltinOverrideSurvivesDictionaryUpdate() throws {
    let url = testTemporaryDirectory
        .appendingPathComponent("KotobaCoreBuiltinOverrideUpdateTest-\(UUID().uuidString)")
        .appendingPathExtension("sqlite")
    defer { try? FileManager.default.removeItem(at: url) }

    let store = try SQLiteWordStore(path: url.path)
    let wordID = UUID()
    let existing = makeWord(id: wordID, translation: "resource v1", source: .builtin)
    try store.upsertWord(existing)
    try store.upsertOverride(BuiltinWordOverride(
        builtinWordID: wordID,
        translationRU: "мой перевод",
        definitionRU: "мое определение"
    ))

    let updated = makeWord(id: wordID, translation: "resource v2", definition: "resource definition v2", source: .builtin)
    let payload = BuiltinDictionaryPayload(
        dictionaryVersion: "2026.06",
        createdAt: Date(timeIntervalSince1970: 1_700_000_000),
        words: [updated]
    )
    _ = try BuiltinDictionaryInstaller.install(payload: payload, into: store)

    let base = try expectNotNil(try store.fetchWord(id: wordID), "expected updated base word")
    let overrides = try store.fetchOverrides()
    let displayed = BuiltinWordOverrideResolver.apply(overrides, to: [base])

    try expect(base.translationRU == "resource v2", "expected resource update on base word")
    try expect(displayed.first?.translationRU == "мой перевод", "expected personal override after resource update")
    try expect(displayed.first?.definitionRU == "мое определение", "expected personal override definition after resource update")
}

private func testRetainedKanjiSelector() throws {
    var retained = makeWord(kanji: "叱", hiragana: "しかる", translation: "бранить", source: .builtin)
    retained.cardType = .kanji
    retained.isArchived = true
    var available = makeWord(kanji: "山", hiragana: "やま", translation: "гора", source: .builtin)
    available.cardType = .kanji
    var userCard = makeWord(kanji: "川", hiragana: "かわ", translation: "река", source: .userUI)
    userCard.cardType = .kanji
    let vocabulary = makeWord(kanji: "水", hiragana: "みず", translation: "вода", source: .builtin)
    let missing = RetainedKanjiSelector.missingDetails(
        words: [retained, available, userCard, vocabulary], referenceCharacters: ["𠮟", "山"]
    )
    try expect(missing == [retained], "distinct variants and archived local built-ins must remain available")
    let alreadyAvailable = RetainedKanjiSelector.missingDetails(words: [retained], referenceCharacters: ["叱"])
    try expect(alreadyAvailable.isEmpty, "existing reference character must not be duplicated")
}

private func testBuiltinVocabularyConflictDetector() throws {
    let oldOne = makeWord(kanji: "生", hiragana: "なま", translation: "сырой", source: .builtin)
    var oldTwo = makeWord(kanji: "生", hiragana: "なま", translation: "сырой", source: .builtin)
    oldTwo.isArchived = true
    let otherReading = makeWord(kanji: "生", hiragana: "せい", translation: "жизнь", source: .builtin)
    let userWord = makeWord(kanji: "生", hiragana: "なま", translation: "личное", source: .userUI)
    let newCard = makeWord(kanji: "生", hiragana: "なま", translation: "сырой", source: .builtin)
    let conflicts = BuiltinVocabularyConflictDetector.detect(
        existing: [oldOne, oldTwo, otherReading, userWord], incoming: [newCard]
    )
    try expect(conflicts.count == 1, "expected one spelling and reading conflict")
    let conflict = try expectNotNil(conflicts.first, "expected conflict")
    try expect(Set(conflict.existingIDs) == Set([oldOne.id, oldTwo.id]), "include archived built-ins, exclude user words and other readings")
    try expect(conflict.incomingIDs == [newCard.id], "expected incoming identity")
    let unchanged = BuiltinVocabularyConflictDetector.detect(existing: [oldOne], incoming: [oldOne])
    try expect(unchanged.isEmpty, "same identity is not a conflict")
    let oneRetained = BuiltinVocabularyConflictDetector.detect(existing: [oldOne, oldTwo], incoming: [oldOne])
    try expect(oneRetained.count == 1, "retaining one of multiple old IDs still requires resolution")
    let different = BuiltinVocabularyConflictDetector.detect(existing: [otherReading], incoming: [newCard])
    try expect(different.isEmpty, "different readings are not exact-key candidates")
}

private func testBuiltinDictionaryInstallerPreservesMissingWords() throws {
    let url = testTemporaryDirectory
        .appendingPathComponent("KotobaCoreBuiltinPreserveMissing-\(UUID().uuidString)")
        .appendingPathExtension("sqlite")
    defer { try? FileManager.default.removeItem(at: url) }
    let store = try SQLiteWordStore(path: url.path)
    let now = Date(timeIntervalSince1970: 1_700_000_000)
    var missing = makeWord(kanji: "叱", hiragana: "しかる", translation: "ругать", source: .builtin, status: .review)
    missing.cardType = .kanji
    missing.reviewCount = 5
    missing.correctCount = 4
    missing.wrongCount = 1
    missing.intervalDays = 12
    missing.nextReviewAt = now.addingTimeInterval(300)
    var archived = makeWord(kanji: "水", hiragana: "みず", translation: "вода", source: .builtin)
    archived.isArchived = true
    let userWord = makeWord(kanji: "私", hiragana: "わたし", translation: "я", source: .userUI)
    try store.upsertWord(missing)
    try store.upsertWord(archived)
    try store.upsertWord(userWord)
    let override = BuiltinWordOverride(builtinWordID: missing.id, translationRU: "моё значение", createdAt: now, updatedAt: now)
    try store.upsertOverride(override)
    let session = StudySession(startedAt: now, mode: .mix, studyTaskMode: .free, direction: .mixed)
    let answer = AnswerHistory(sessionID: session.id, wordID: missing.id, selectedAnswer: "ответ",
                               correctAnswer: "ответ", isCorrect: true, answeredAt: now, direction: .mixed)
    try store.saveSession(session)
    try store.saveAnswer(answer)
    let newWord = makeWord(kanji: "山", hiragana: "やま", translation: "гора", source: .builtin)
    let payload = BuiltinDictionaryPayload(dictionaryVersion: "preserve-test", createdAt: now, words: [newWord])
    let report = try BuiltinDictionaryInstaller.install(payload: payload, into: store, missingWordPolicy: .preserve)
    let words = try store.fetchWords()
    let storedSessions = try store.fetchSessions()
    let storedAnswers = try store.fetchAnswers(sessionID: session.id)
    let storedOverrides = try store.fetchOverrides()
    try expect(report.added == 1 && report.preservedMissing == 2 && report.archivedMissing == 0,
               "expected both missing built-ins reported as preserved")
    try expect(words.first(where: { $0.id == missing.id }) == missing, "missing word and SRS must remain unchanged")
    try expect(words.first(where: { $0.id == archived.id }) == archived, "archived state must remain unchanged")
    try expect(words.first(where: { $0.id == userWord.id }) == userWord, "user word must remain unchanged")
    try expect(storedSessions == [session] && storedAnswers == [answer], "history must remain linked")
    try expect(storedOverrides == [override], "personal correction must remain linked")
    var changed = newWord
    changed.translationRU = "изменённый перевод"
    let collision = makeWord(id: userWord.id, kanji: "川", hiragana: "かわ", translation: "река", source: .builtin)
    let failing = BuiltinDictionaryPayload(dictionaryVersion: "preserve-failing", createdAt: now, words: [changed, collision])
    do {
        _ = try BuiltinDictionaryInstaller.install(payload: failing, into: store, missingWordPolicy: .preserve)
        throw TestFailure.expectationFailed("expected collision to stop installation")
    } catch let error as BuiltinDictionaryInstallError {
        try expect(error == .userWordIDCollision(userWord.id), "expected conflicting user ID")
    }
    let afterFailure = try store.fetchWords()
    let versionAfterFailure = try store.builtinDictionaryVersion()
    try expect(afterFailure == words && versionAfterFailure == "preserve-test", "failed preservation must roll back")
}

private func testBuiltinDictionaryInstallerArchivesMissingWords() throws {
    let url = testTemporaryDirectory
        .appendingPathComponent("KotobaCoreBuiltinArchiveMissingTest-\(UUID().uuidString)")
        .appendingPathExtension("sqlite")
    defer { try? FileManager.default.removeItem(at: url) }

    let store = try SQLiteWordStore(path: url.path)
    let kept = makeWord(id: UUID(), kanji: "学校", hiragana: "がっこう", translation: "школа", source: .builtin)
    let removed = makeWord(id: UUID(), kanji: "水", hiragana: "みず", translation: "вода", source: .builtin, status: .review)
    let userWord = makeWord(id: UUID(), kanji: "私", hiragana: "わたし", translation: "я", source: .userUI)
    try store.upsertWord(kept)
    try store.upsertWord(removed)
    try store.upsertWord(userWord)

    let payload = BuiltinDictionaryPayload(
        dictionaryVersion: "2026.07",
        createdAt: Date(timeIntervalSince1970: 1_700_000_000),
        words: [kept]
    )
    let report = try BuiltinDictionaryInstaller.install(payload: payload, into: store)
    let words = try store.fetchWords()

    try expect(report.archivedMissing == 1, "expected one missing built-in archived")
    try expect(words.first { $0.id == removed.id }?.isArchived == true, "expected removed built-in archived")
    try expect(words.first { $0.id == removed.id }?.status == .review, "expected removed built-in progress preserved")
    try expect(words.first { $0.id == userWord.id }?.isArchived == false, "expected user word not archived")
}
