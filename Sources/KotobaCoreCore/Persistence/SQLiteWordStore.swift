import Foundation
import SQLite3

public final class SQLiteWordStore: WordRepository, SessionRepository, SettingsRepository, BuiltinWordOverrideRepository {
    public static let currentSchemaVersion = 3

    private let database: OpaquePointer?

    public init(path: String) throws {
        var db: OpaquePointer?
        if sqlite3_open(path, &db) != SQLITE_OK {
            let message = db.map { String(cString: sqlite3_errmsg($0)) } ?? "unknown error"
            throw PersistenceError.openDatabase(message)
        }
        database = db
        try execute("PRAGMA foreign_keys = ON;")
        try migrateIfNeeded()
    }

    deinit {
        sqlite3_close(database)
    }

    public func upsertWord(_ word: Word) throws {
        let sql = """
        INSERT INTO words (
            id, word_kanji, word_hiragana, translation_ru, translation_en, definition_ru, definition_en, level,
            part_of_speech, example_jp, example_ru, example_en, tags, card_type, is_user_added,
            source, status, review_count, correct_count, wrong_count, last_reviewed_at,
            next_review_at, ease_factor, interval_days, last_interval_days, lapses,
            streak, created_at, updated_at, is_archived
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        ON CONFLICT(id) DO UPDATE SET
            word_kanji = excluded.word_kanji,
            word_hiragana = excluded.word_hiragana,
            translation_ru = excluded.translation_ru,
            translation_en = excluded.translation_en,
            definition_ru = excluded.definition_ru,
            definition_en = excluded.definition_en,
            level = excluded.level,
            part_of_speech = excluded.part_of_speech,
            example_jp = excluded.example_jp,
            example_ru = excluded.example_ru,
            example_en = excluded.example_en,
            tags = excluded.tags,
            card_type = excluded.card_type,
            is_user_added = excluded.is_user_added,
            source = excluded.source,
            status = excluded.status,
            review_count = excluded.review_count,
            correct_count = excluded.correct_count,
            wrong_count = excluded.wrong_count,
            last_reviewed_at = excluded.last_reviewed_at,
            next_review_at = excluded.next_review_at,
            ease_factor = excluded.ease_factor,
            interval_days = excluded.interval_days,
            last_interval_days = excluded.last_interval_days,
            lapses = excluded.lapses,
            streak = excluded.streak,
            created_at = excluded.created_at,
            updated_at = excluded.updated_at,
            is_archived = excluded.is_archived;
        """

        try withStatement(sql) { statement in
            try bind(word, to: statement)
            guard sqlite3_step(statement) == SQLITE_DONE else {
                throw PersistenceError.execute(lastErrorMessage)
            }
        }
    }

    public func fetchWord(id: UUID) throws -> Word? {
        let sql = "SELECT * FROM words WHERE id = ? LIMIT 1;"
        return try withStatement(sql) { statement in
            try bindText(id.uuidString, at: 1, to: statement)
            guard sqlite3_step(statement) == SQLITE_ROW else {
                return nil
            }
            return try decodeWord(from: statement)
        }
    }

    public func fetchWords() throws -> [Word] {
        let sql = "SELECT * FROM words ORDER BY created_at ASC;"
        return try withStatement(sql) { statement in
            var words: [Word] = []
            while sqlite3_step(statement) == SQLITE_ROW {
                words.append(try decodeWord(from: statement))
            }
            return words
        }
    }

    public func builtinDictionaryVersion() throws -> String? {
        try metadataValue(for: "builtin_dictionary_version")
    }

    public func saveBuiltinDictionaryVersion(_ version: String) throws {
        try setMetadata(key: "builtin_dictionary_version", value: version)
    }

    public func saveSession(_ session: StudySession) throws {
        let sql = """
        INSERT INTO sessions (
            id, started_at, finished_at, mode, study_task_mode, level_filter,
            direction, requested_size, total_questions, correct_answers,
            wrong_answers, was_abandoned
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        ON CONFLICT(id) DO UPDATE SET
            started_at = excluded.started_at,
            finished_at = excluded.finished_at,
            mode = excluded.mode,
            study_task_mode = excluded.study_task_mode,
            level_filter = excluded.level_filter,
            direction = excluded.direction,
            requested_size = excluded.requested_size,
            total_questions = excluded.total_questions,
            correct_answers = excluded.correct_answers,
            wrong_answers = excluded.wrong_answers,
            was_abandoned = excluded.was_abandoned;
        """

        try withStatement(sql) { statement in
            try bindText(session.id.uuidString, at: 1, to: statement)
            try bindText(DateCoding.string(from: session.startedAt), at: 2, to: statement)
            try bindOptionalDate(session.finishedAt, at: 3, to: statement)
            try bindText(session.mode.rawValue, at: 4, to: statement)
            try bindText(session.studyTaskMode.rawValue, at: 5, to: statement)
            if let levelFilter = session.levelFilter {
                try bindText(levelFilter.rawValue, at: 6, to: statement)
            } else {
                try bindNull(at: 6, to: statement)
            }
            try bindText(session.direction.rawValue, at: 7, to: statement)
            if let requestedSize = session.requestedSize {
                try bindInt(requestedSize, at: 8, to: statement)
            } else {
                try bindNull(at: 8, to: statement)
            }
            try bindInt(session.totalQuestions, at: 9, to: statement)
            try bindInt(session.correctAnswers, at: 10, to: statement)
            try bindInt(session.wrongAnswers, at: 11, to: statement)
            try bindBool(session.wasAbandoned, at: 12, to: statement)
            guard sqlite3_step(statement) == SQLITE_DONE else {
                throw PersistenceError.execute(lastErrorMessage)
            }
        }
    }

    public func fetchSessions() throws -> [StudySession] {
        let sql = "SELECT * FROM sessions ORDER BY started_at DESC;"
        return try withStatement(sql) { statement in
            var sessions: [StudySession] = []
            while sqlite3_step(statement) == SQLITE_ROW {
                sessions.append(try decodeSession(from: statement))
            }
            return sessions
        }
    }

    public func saveAnswer(_ answer: AnswerHistory) throws {
        let sql = """
        INSERT INTO answer_history (
            id, session_id, word_id, selected_answer, correct_answer,
            is_correct, answered_at, response_time_ms, direction, review_rating
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        ON CONFLICT(id) DO UPDATE SET
            session_id = excluded.session_id,
            word_id = excluded.word_id,
            selected_answer = excluded.selected_answer,
            correct_answer = excluded.correct_answer,
            is_correct = excluded.is_correct,
            answered_at = excluded.answered_at,
            response_time_ms = excluded.response_time_ms,
            direction = excluded.direction,
            review_rating = excluded.review_rating;
        """

        try withStatement(sql) { statement in
            try bindText(answer.id.uuidString, at: 1, to: statement)
            try bindText(answer.sessionID.uuidString, at: 2, to: statement)
            try bindText(answer.wordID.uuidString, at: 3, to: statement)
            try bindText(answer.selectedAnswer, at: 4, to: statement)
            try bindText(answer.correctAnswer, at: 5, to: statement)
            try bindBool(answer.isCorrect, at: 6, to: statement)
            try bindText(DateCoding.string(from: answer.answeredAt), at: 7, to: statement)
            if let responseTimeMS = answer.responseTimeMS {
                try bindInt(responseTimeMS, at: 8, to: statement)
            } else {
                try bindNull(at: 8, to: statement)
            }
            try bindText(answer.direction.rawValue, at: 9, to: statement)
            try bindOptionalText(answer.reviewRating?.rawValue, at: 10, to: statement)
            guard sqlite3_step(statement) == SQLITE_DONE else {
                throw PersistenceError.execute(lastErrorMessage)
            }
        }
    }

    public func fetchAnswers(sessionID: UUID? = nil) throws -> [AnswerHistory] {
        let sql: String
        if sessionID == nil {
            sql = "SELECT * FROM answer_history ORDER BY answered_at ASC;"
        } else {
            sql = "SELECT * FROM answer_history WHERE session_id = ? ORDER BY answered_at ASC;"
        }

        return try withStatement(sql) { statement in
            if let sessionID {
                try bindText(sessionID.uuidString, at: 1, to: statement)
            }
            var answers: [AnswerHistory] = []
            while sqlite3_step(statement) == SQLITE_ROW {
                answers.append(try decodeAnswer(from: statement))
            }
            return answers
        }
    }

    public func saveSettings(_ settings: AppSettings) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(settings)
        guard let json = String(data: data, encoding: .utf8) else {
            throw PersistenceError.decode("Could not encode settings as UTF-8 JSON.")
        }
        try setMetadata(key: "app_settings", value: json)
    }

    public func fetchSettings() throws -> AppSettings {
        guard let json = try metadataValue(for: "app_settings") else {
            return AppSettings()
        }
        guard let data = json.data(using: .utf8) else {
            throw PersistenceError.decode("Settings metadata is not UTF-8.")
        }
        return try JSONDecoder().decode(AppSettings.self, from: data)
    }

    public func updateSettingsAtomically(_ update: (AppSettings) throws -> AppSettings) throws -> AppSettings {
        try performTransaction {
            let previous = try fetchSettings()
            let updated = try update(previous)
            if updated != previous {
                try saveSettings(updated)
            }
            return updated
        }
    }

    /// The caller must serialize use of this connection and must not nest transactions.
    public func performTransaction<T>(_ operation: () throws -> T) throws -> T {
        try execute("BEGIN IMMEDIATE TRANSACTION;")
        do {
            let result = try operation()
            try execute("COMMIT;")
            return result
        } catch {
            let originalError = error
            if sqlite3_get_autocommit(database) == 0 {
                do {
                    try execute("ROLLBACK;")
                } catch {
                    throw PersistenceError.execute("Transaction failed: \(originalError); rollback also failed: \(error)")
                }
            }
            throw originalError
        }
    }

    public func resetApplicationData(now: Date) throws {
        try execute("DELETE FROM answer_history;")
        try execute("DELETE FROM sessions;")
        try execute("DELETE FROM builtin_word_overrides;")
        try execute("DELETE FROM words WHERE source != 'builtin';")
        let nowString = DateCoding.string(from: now)
        try execute("""
        UPDATE words SET
            status = 'new',
            review_count = 0,
            correct_count = 0,
            wrong_count = 0,
            last_reviewed_at = NULL,
            next_review_at = '\(nowString)',
            ease_factor = 2.5,
            interval_days = 0,
            last_interval_days = 0,
            lapses = 0,
            streak = 0,
            updated_at = '\(nowString)',
            is_archived = 0;
        """)
        let settings = AppSettings()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(settings)
        guard let json = String(data: data, encoding: .utf8) else {
            throw PersistenceError.decode("Could not encode settings as UTF-8 JSON.")
        }
        try setMetadata(key: "app_settings", value: json)
    }

    public func upsertOverride(_ override: BuiltinWordOverride) throws {
        let sql = """
        INSERT INTO builtin_word_overrides (
            id, builtin_word_id, word_hiragana, translation_ru, translation_en, definition_ru, definition_en,
            part_of_speech, example_jp, example_ru, example_en, tags, is_archived,
            created_at, updated_at
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        ON CONFLICT(builtin_word_id) DO UPDATE SET
            word_hiragana = excluded.word_hiragana,
            translation_ru = excluded.translation_ru,
            translation_en = excluded.translation_en,
            definition_ru = excluded.definition_ru,
            definition_en = excluded.definition_en,
            part_of_speech = excluded.part_of_speech,
            example_jp = excluded.example_jp,
            example_ru = excluded.example_ru,
            example_en = excluded.example_en,
            tags = excluded.tags,
            is_archived = excluded.is_archived,
            updated_at = excluded.updated_at;
        """

        try withStatement(sql) { statement in
            try bindText(override.id.uuidString, at: 1, to: statement)
            try bindText(override.builtinWordID.uuidString, at: 2, to: statement)
            try bindOptionalText(override.wordHiragana, at: 3, to: statement)
            try bindOptionalText(override.translationRU, at: 4, to: statement)
            try bindOptionalText(override.translationEN, at: 5, to: statement)
            try bindOptionalText(override.definitionRU, at: 6, to: statement)
            try bindOptionalText(override.definitionEN, at: 7, to: statement)
            try bindOptionalText(override.partOfSpeech?.rawValue, at: 8, to: statement)
            try bindOptionalText(override.exampleJP, at: 9, to: statement)
            try bindOptionalText(override.exampleRU, at: 10, to: statement)
            try bindOptionalText(override.exampleEN, at: 11, to: statement)
            try bindOptionalText(override.tags?.joined(separator: ";"), at: 12, to: statement)
            try bindOptionalBool(override.isArchived, at: 13, to: statement)
            try bindText(DateCoding.string(from: override.createdAt), at: 14, to: statement)
            try bindText(DateCoding.string(from: override.updatedAt), at: 15, to: statement)
            guard sqlite3_step(statement) == SQLITE_DONE else {
                throw PersistenceError.execute(lastErrorMessage)
            }
        }
    }

    public func fetchOverride(builtinWordID: UUID) throws -> BuiltinWordOverride? {
        let sql = "SELECT * FROM builtin_word_overrides WHERE builtin_word_id = ? LIMIT 1;"
        return try withStatement(sql) { statement in
            try bindText(builtinWordID.uuidString, at: 1, to: statement)
            guard sqlite3_step(statement) == SQLITE_ROW else {
                return nil
            }
            return try decodeOverride(from: statement)
        }
    }

    public func deleteOverride(builtinWordID: UUID) throws {
        let sql = "DELETE FROM builtin_word_overrides WHERE builtin_word_id = ?;"
        try withStatement(sql) { statement in
            try bindText(builtinWordID.uuidString, at: 1, to: statement)
            guard sqlite3_step(statement) == SQLITE_DONE else {
                throw PersistenceError.execute(lastErrorMessage)
            }
        }
    }

    public func fetchOverrides() throws -> [BuiltinWordOverride] {
        let sql = "SELECT * FROM builtin_word_overrides ORDER BY updated_at DESC;"
        return try withStatement(sql) { statement in
            var overrides: [BuiltinWordOverride] = []
            while sqlite3_step(statement) == SQLITE_ROW {
                overrides.append(try decodeOverride(from: statement))
            }
            return overrides
        }
    }

    private func migrateIfNeeded() throws {
        try execute("""
        CREATE TABLE IF NOT EXISTS metadata (
            key TEXT PRIMARY KEY NOT NULL,
            value TEXT NOT NULL
        );
        """)

        try execute("""
        CREATE TABLE IF NOT EXISTS words (
            id TEXT PRIMARY KEY NOT NULL,
            word_kanji TEXT NOT NULL,
            word_hiragana TEXT NOT NULL,
            translation_ru TEXT NOT NULL,
            translation_en TEXT NOT NULL DEFAULT '',
            definition_ru TEXT NOT NULL,
            definition_en TEXT NOT NULL DEFAULT '',
            level TEXT NOT NULL,
            part_of_speech TEXT NOT NULL,
            example_jp TEXT NOT NULL,
            example_ru TEXT NOT NULL,
            example_en TEXT NOT NULL DEFAULT '',
            tags TEXT NOT NULL,
            card_type TEXT NOT NULL,
            is_user_added INTEGER NOT NULL,
            source TEXT NOT NULL,
            status TEXT NOT NULL,
            review_count INTEGER NOT NULL,
            correct_count INTEGER NOT NULL,
            wrong_count INTEGER NOT NULL,
            last_reviewed_at TEXT,
            next_review_at TEXT,
            ease_factor REAL NOT NULL,
            interval_days INTEGER NOT NULL,
            last_interval_days INTEGER NOT NULL,
            lapses INTEGER NOT NULL,
            streak INTEGER NOT NULL,
            created_at TEXT NOT NULL,
            updated_at TEXT NOT NULL,
            is_archived INTEGER NOT NULL
        );
        """)

        if try !tableColumnExists(table: "words", column: "translation_en") {
            try execute("ALTER TABLE words ADD COLUMN translation_en TEXT NOT NULL DEFAULT '';")
            try execute("UPDATE words SET translation_en = translation_ru WHERE translation_en = '';")
        }
        if try !tableColumnExists(table: "words", column: "definition_en") {
            try execute("ALTER TABLE words ADD COLUMN definition_en TEXT NOT NULL DEFAULT '';")
            try execute("UPDATE words SET definition_en = definition_ru WHERE definition_en = '';")
        }
        if try !tableColumnExists(table: "words", column: "example_en") {
            try execute("ALTER TABLE words ADD COLUMN example_en TEXT NOT NULL DEFAULT '';")
            try execute("UPDATE words SET example_en = example_ru WHERE example_en = '';")
        }

        try execute("""
        CREATE TABLE IF NOT EXISTS sessions (
            id TEXT PRIMARY KEY NOT NULL,
            started_at TEXT NOT NULL,
            finished_at TEXT,
            mode TEXT NOT NULL,
            study_task_mode TEXT NOT NULL,
            level_filter TEXT,
            direction TEXT NOT NULL,
            requested_size INTEGER,
            total_questions INTEGER NOT NULL,
            correct_answers INTEGER NOT NULL,
            wrong_answers INTEGER NOT NULL,
            was_abandoned INTEGER NOT NULL
        );
        """)

        try execute("""
        CREATE TABLE IF NOT EXISTS answer_history (
            id TEXT PRIMARY KEY NOT NULL,
            session_id TEXT NOT NULL,
            word_id TEXT NOT NULL,
            selected_answer TEXT NOT NULL,
            correct_answer TEXT NOT NULL,
            is_correct INTEGER NOT NULL,
            answered_at TEXT NOT NULL,
            response_time_ms INTEGER,
            direction TEXT NOT NULL,
            review_rating TEXT,
            FOREIGN KEY(session_id) REFERENCES sessions(id) ON DELETE CASCADE,
            FOREIGN KEY(word_id) REFERENCES words(id) ON DELETE NO ACTION
        );
        """)

        if try !tableColumnExists(table: "answer_history", column: "review_rating") {
            try execute("ALTER TABLE answer_history ADD COLUMN review_rating TEXT;")
        }

        try execute("""
        CREATE TABLE IF NOT EXISTS builtin_word_overrides (
            id TEXT PRIMARY KEY NOT NULL,
            builtin_word_id TEXT UNIQUE NOT NULL,
            word_hiragana TEXT,
            translation_ru TEXT,
            translation_en TEXT,
            definition_ru TEXT,
            definition_en TEXT,
            part_of_speech TEXT,
            example_jp TEXT,
            example_ru TEXT,
            example_en TEXT,
            tags TEXT,
            is_archived INTEGER,
            created_at TEXT NOT NULL,
            updated_at TEXT NOT NULL,
            FOREIGN KEY(builtin_word_id) REFERENCES words(id) ON DELETE CASCADE
        );
        """)

        if try !tableColumnExists(table: "builtin_word_overrides", column: "translation_en") {
            try execute("ALTER TABLE builtin_word_overrides ADD COLUMN translation_en TEXT;")
        }
        if try !tableColumnExists(table: "builtin_word_overrides", column: "definition_en") {
            try execute("ALTER TABLE builtin_word_overrides ADD COLUMN definition_en TEXT;")
        }
        if try !tableColumnExists(table: "builtin_word_overrides", column: "example_en") {
            try execute("ALTER TABLE builtin_word_overrides ADD COLUMN example_en TEXT;")
        }

        try execute("""
        INSERT INTO metadata (key, value)
        VALUES ('schema_version', '\(Self.currentSchemaVersion)')
        ON CONFLICT(key) DO UPDATE SET value = excluded.value;
        """)
    }

    private func bind(_ word: Word, to statement: OpaquePointer?) throws {
        try bindText(word.id.uuidString, at: 1, to: statement)
        try bindText(word.wordKanji, at: 2, to: statement)
        try bindText(word.wordHiragana, at: 3, to: statement)
        try bindText(word.translationRU, at: 4, to: statement)
        try bindText(word.translationEN, at: 5, to: statement)
        try bindText(word.definitionRU, at: 6, to: statement)
        try bindText(word.definitionEN, at: 7, to: statement)
        try bindText(word.level.rawValue, at: 8, to: statement)
        try bindText(word.partOfSpeech.rawValue, at: 9, to: statement)
        try bindText(word.exampleJP, at: 10, to: statement)
        try bindText(word.exampleRU, at: 11, to: statement)
        try bindText(word.exampleEN, at: 12, to: statement)
        try bindText(word.tags.joined(separator: ";"), at: 13, to: statement)
        try bindText(word.cardType.rawValue, at: 14, to: statement)
        try bindBool(word.isUserAdded, at: 15, to: statement)
        try bindText(word.source.rawValue, at: 16, to: statement)
        try bindText(word.status.rawValue, at: 17, to: statement)
        try bindInt(word.reviewCount, at: 18, to: statement)
        try bindInt(word.correctCount, at: 19, to: statement)
        try bindInt(word.wrongCount, at: 20, to: statement)
        try bindOptionalDate(word.lastReviewedAt, at: 21, to: statement)
        try bindOptionalDate(word.nextReviewAt, at: 22, to: statement)
        try bindDouble(word.easeFactor, at: 23, to: statement)
        try bindInt(word.intervalDays, at: 24, to: statement)
        try bindInt(word.lastIntervalDays, at: 25, to: statement)
        try bindInt(word.lapses, at: 26, to: statement)
        try bindInt(word.streak, at: 27, to: statement)
        try bindText(DateCoding.string(from: word.createdAt), at: 28, to: statement)
        try bindText(DateCoding.string(from: word.updatedAt), at: 29, to: statement)
        try bindBool(word.isArchived, at: 30, to: statement)
    }

    private func decodeWord(from statement: OpaquePointer?) throws -> Word {
        guard
            let id = UUID(uuidString: try text("id", from: statement)),
            let level = JLPTLevel(rawValue: try text("level", from: statement)),
            let partOfSpeech = PartOfSpeech(rawValue: try text("part_of_speech", from: statement)),
            let cardType = CardType(rawValue: try text("card_type", from: statement)),
            let source = WordSource(rawValue: try text("source", from: statement)),
            let status = LearningStatus(rawValue: try text("status", from: statement)),
            let createdAt = DateCoding.date(from: try text("created_at", from: statement)),
            let updatedAt = DateCoding.date(from: try text("updated_at", from: statement))
        else {
            throw PersistenceError.decode("Invalid enum, UUID, or date value.")
        }

        return Word(
            id: id,
            wordKanji: try text("word_kanji", from: statement),
            wordHiragana: try text("word_hiragana", from: statement),
            translationRU: try text("translation_ru", from: statement),
            translationEN: try text("translation_en", from: statement),
            definitionRU: try text("definition_ru", from: statement),
            definitionEN: try text("definition_en", from: statement),
            level: level,
            partOfSpeech: partOfSpeech,
            exampleJP: try text("example_jp", from: statement),
            exampleRU: try text("example_ru", from: statement),
            exampleEN: try text("example_en", from: statement),
            tags: try text("tags", from: statement).split(separator: ";").map(String.init),
            cardType: cardType,
            isUserAdded: try bool("is_user_added", from: statement),
            source: source,
            status: status,
            reviewCount: try int("review_count", from: statement),
            correctCount: try int("correct_count", from: statement),
            wrongCount: try int("wrong_count", from: statement),
            lastReviewedAt: try optionalDate("last_reviewed_at", from: statement),
            nextReviewAt: try optionalDate("next_review_at", from: statement),
            easeFactor: try double("ease_factor", from: statement),
            intervalDays: try int("interval_days", from: statement),
            lastIntervalDays: try int("last_interval_days", from: statement),
            lapses: try int("lapses", from: statement),
            streak: try int("streak", from: statement),
            createdAt: createdAt,
            updatedAt: updatedAt,
            isArchived: try bool("is_archived", from: statement)
        )
    }

    private func decodeSession(from statement: OpaquePointer?) throws -> StudySession {
        guard
            let id = UUID(uuidString: try text("id", from: statement)),
            let startedAt = DateCoding.date(from: try text("started_at", from: statement)),
            let mode = StudyMode(rawValue: try text("mode", from: statement)),
            let studyTaskMode = StudyTaskMode(rawValue: try text("study_task_mode", from: statement)),
            let direction = CardDirection(rawValue: try text("direction", from: statement))
        else {
            throw PersistenceError.decode("Invalid session row.")
        }

        return StudySession(
            id: id,
            startedAt: startedAt,
            finishedAt: try optionalDate("finished_at", from: statement),
            mode: mode,
            studyTaskMode: studyTaskMode,
            levelFilter: try optionalLevel("level_filter", from: statement),
            direction: direction,
            requestedSize: try optionalInt("requested_size", from: statement),
            totalQuestions: try int("total_questions", from: statement),
            correctAnswers: try int("correct_answers", from: statement),
            wrongAnswers: try int("wrong_answers", from: statement),
            wasAbandoned: try bool("was_abandoned", from: statement)
        )
    }

    private func decodeAnswer(from statement: OpaquePointer?) throws -> AnswerHistory {
        guard
            let id = UUID(uuidString: try text("id", from: statement)),
            let sessionID = UUID(uuidString: try text("session_id", from: statement)),
            let wordID = UUID(uuidString: try text("word_id", from: statement)),
            let answeredAt = DateCoding.date(from: try text("answered_at", from: statement)),
            let direction = CardDirection(rawValue: try text("direction", from: statement))
        else {
            throw PersistenceError.decode("Invalid answer row.")
        }

        return AnswerHistory(
            id: id,
            sessionID: sessionID,
            wordID: wordID,
            selectedAnswer: try text("selected_answer", from: statement),
            correctAnswer: try text("correct_answer", from: statement),
            isCorrect: try bool("is_correct", from: statement),
            answeredAt: answeredAt,
            responseTimeMS: try optionalInt("response_time_ms", from: statement),
            direction: direction,
            reviewRating: try optionalReviewRating("review_rating", from: statement)
        )
    }

    private func decodeOverride(from statement: OpaquePointer?) throws -> BuiltinWordOverride {
        guard
            let id = UUID(uuidString: try text("id", from: statement)),
            let builtinWordID = UUID(uuidString: try text("builtin_word_id", from: statement)),
            let createdAt = DateCoding.date(from: try text("created_at", from: statement)),
            let updatedAt = DateCoding.date(from: try text("updated_at", from: statement))
        else {
            throw PersistenceError.decode("Invalid built-in override row.")
        }

        let partOfSpeech: PartOfSpeech?
        if let rawPartOfSpeech = try optionalText("part_of_speech", from: statement) {
            guard let decoded = PartOfSpeech(rawValue: rawPartOfSpeech) else {
                throw PersistenceError.decode("Invalid override part_of_speech.")
            }
            partOfSpeech = decoded
        } else {
            partOfSpeech = nil
        }

        return BuiltinWordOverride(
            id: id,
            builtinWordID: builtinWordID,
            wordHiragana: try optionalText("word_hiragana", from: statement),
            translationRU: try optionalText("translation_ru", from: statement),
            translationEN: try optionalText("translation_en", from: statement),
            definitionRU: try optionalText("definition_ru", from: statement),
            definitionEN: try optionalText("definition_en", from: statement),
            partOfSpeech: partOfSpeech,
            exampleJP: try optionalText("example_jp", from: statement),
            exampleRU: try optionalText("example_ru", from: statement),
            exampleEN: try optionalText("example_en", from: statement),
            tags: try optionalText("tags", from: statement)?.split(separator: ";").map(String.init),
            isArchived: try optionalBool("is_archived", from: statement),
            createdAt: createdAt,
            updatedAt: updatedAt
        )
    }

    private func execute(_ sql: String) throws {
        var error: UnsafeMutablePointer<CChar>?
        if sqlite3_exec(database, sql, nil, nil, &error) != SQLITE_OK {
            let message = error.map { String(cString: $0) } ?? lastErrorMessage
            sqlite3_free(error)
            throw PersistenceError.execute(message)
        }
    }

    private func setMetadata(key: String, value: String) throws {
        let sql = """
        INSERT INTO metadata (key, value) VALUES (?, ?)
        ON CONFLICT(key) DO UPDATE SET value = excluded.value;
        """
        try withStatement(sql) { statement in
            try bindText(key, at: 1, to: statement)
            try bindText(value, at: 2, to: statement)
            guard sqlite3_step(statement) == SQLITE_DONE else {
                throw PersistenceError.execute(lastErrorMessage)
            }
        }
    }

    private func metadataValue(for key: String) throws -> String? {
        try withStatement("SELECT value FROM metadata WHERE key = ? LIMIT 1;") { statement in
            try bindText(key, at: 1, to: statement)
            guard sqlite3_step(statement) == SQLITE_ROW else {
                return nil
            }
            guard let value = sqlite3_column_text(statement, 0) else {
                return nil
            }
            return String(cString: value)
        }
    }

    private func withStatement<T>(_ sql: String, _ body: (OpaquePointer?) throws -> T) throws -> T {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK else {
            throw PersistenceError.prepare(lastErrorMessage)
        }
        defer { sqlite3_finalize(statement) }
        return try body(statement)
    }

    private var lastErrorMessage: String {
        database.map { String(cString: sqlite3_errmsg($0)) } ?? "unknown sqlite error"
    }

    private func columnIndex(_ name: String, in statement: OpaquePointer?) throws -> Int32 {
        for index in 0..<sqlite3_column_count(statement) {
            if String(cString: sqlite3_column_name(statement, index)) == name {
                return index
            }
        }
        throw PersistenceError.decode("Missing column \(name).")
    }

    private func text(_ name: String, from statement: OpaquePointer?) throws -> String {
        let index = try columnIndex(name, in: statement)
        guard let value = sqlite3_column_text(statement, index) else {
            throw PersistenceError.decode("Missing text for \(name).")
        }
        return String(cString: value)
    }

    private func int(_ name: String, from statement: OpaquePointer?) throws -> Int {
        Int(sqlite3_column_int64(statement, try columnIndex(name, in: statement)))
    }

    private func double(_ name: String, from statement: OpaquePointer?) throws -> Double {
        sqlite3_column_double(statement, try columnIndex(name, in: statement))
    }

    private func bool(_ name: String, from statement: OpaquePointer?) throws -> Bool {
        try int(name, from: statement) != 0
    }

    private func optionalDate(_ name: String, from statement: OpaquePointer?) throws -> Date? {
        let index = try columnIndex(name, in: statement)
        guard sqlite3_column_type(statement, index) != SQLITE_NULL else {
            return nil
        }
        guard let value = sqlite3_column_text(statement, index) else {
            return nil
        }
        return DateCoding.date(from: String(cString: value))
    }

    private func optionalText(_ name: String, from statement: OpaquePointer?) throws -> String? {
        let index = try columnIndex(name, in: statement)
        guard sqlite3_column_type(statement, index) != SQLITE_NULL else {
            return nil
        }
        guard let value = sqlite3_column_text(statement, index) else {
            return nil
        }
        return String(cString: value)
    }

    private func optionalInt(_ name: String, from statement: OpaquePointer?) throws -> Int? {
        let index = try columnIndex(name, in: statement)
        guard sqlite3_column_type(statement, index) != SQLITE_NULL else {
            return nil
        }
        return Int(sqlite3_column_int64(statement, index))
    }

    private func optionalLevel(_ name: String, from statement: OpaquePointer?) throws -> JLPTLevel? {
        let index = try columnIndex(name, in: statement)
        guard sqlite3_column_type(statement, index) != SQLITE_NULL else {
            return nil
        }
        guard let value = sqlite3_column_text(statement, index) else {
            return nil
        }
        return JLPTLevel(rawValue: String(cString: value))
    }

    private func optionalBool(_ name: String, from statement: OpaquePointer?) throws -> Bool? {
        let index = try columnIndex(name, in: statement)
        guard sqlite3_column_type(statement, index) != SQLITE_NULL else {
            return nil
        }
        return sqlite3_column_int64(statement, index) != 0
    }

    private func optionalReviewRating(_ name: String, from statement: OpaquePointer?) throws -> ReviewRating? {
        guard let value = try optionalText(name, from: statement) else {
            return nil
        }
        return ReviewRating(rawValue: value)
    }

    private func tableColumnExists(table: String, column: String) throws -> Bool {
        try withStatement("PRAGMA table_info(\(table));") { statement in
            while sqlite3_step(statement) == SQLITE_ROW {
                guard let value = sqlite3_column_text(statement, 1) else {
                    continue
                }
                if String(cString: value) == column {
                    return true
                }
            }
            return false
        }
    }

    private func bindText(_ value: String, at index: Int32, to statement: OpaquePointer?) throws {
        guard sqlite3_bind_text(statement, index, value, -1, SQLITE_TRANSIENT) == SQLITE_OK else {
            throw PersistenceError.bind(lastErrorMessage)
        }
    }

    private func bindInt(_ value: Int, at index: Int32, to statement: OpaquePointer?) throws {
        guard sqlite3_bind_int64(statement, index, sqlite3_int64(value)) == SQLITE_OK else {
            throw PersistenceError.bind(lastErrorMessage)
        }
    }

    private func bindDouble(_ value: Double, at index: Int32, to statement: OpaquePointer?) throws {
        guard sqlite3_bind_double(statement, index, value) == SQLITE_OK else {
            throw PersistenceError.bind(lastErrorMessage)
        }
    }

    private func bindBool(_ value: Bool, at index: Int32, to statement: OpaquePointer?) throws {
        try bindInt(value ? 1 : 0, at: index, to: statement)
    }

    private func bindOptionalDate(_ value: Date?, at index: Int32, to statement: OpaquePointer?) throws {
        guard let value else {
            try bindNull(at: index, to: statement)
            return
        }
        try bindText(DateCoding.string(from: value), at: index, to: statement)
    }

    private func bindOptionalText(_ value: String?, at index: Int32, to statement: OpaquePointer?) throws {
        guard let value else {
            try bindNull(at: index, to: statement)
            return
        }
        try bindText(value, at: index, to: statement)
    }

    private func bindOptionalBool(_ value: Bool?, at index: Int32, to statement: OpaquePointer?) throws {
        guard let value else {
            try bindNull(at: index, to: statement)
            return
        }
        try bindBool(value, at: index, to: statement)
    }

    private func bindNull(at index: Int32, to statement: OpaquePointer?) throws {
        guard sqlite3_bind_null(statement, index) == SQLITE_OK else {
            throw PersistenceError.bind(lastErrorMessage)
        }
    }
}

private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
