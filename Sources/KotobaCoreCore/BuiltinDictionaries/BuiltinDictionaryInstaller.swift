import Foundation

public struct BuiltinDictionaryInstallReport: Equatable, Sendable {
    public var dictionaryVersion: String
    public var added: Int
    public var updated: Int
    public var archivedMissing: Int
    public var preservedMissing: Int
    public var skipped: Int

    public init(dictionaryVersion: String, added: Int = 0, updated: Int = 0, archivedMissing: Int = 0, preservedMissing: Int = 0, skipped: Int = 0) {
        self.dictionaryVersion = dictionaryVersion
        self.added = added
        self.updated = updated
        self.archivedMissing = archivedMissing
        self.preservedMissing = preservedMissing
        self.skipped = skipped
    }
}

public enum MissingBuiltinWordPolicy: Sendable {
    case archive
    case preserve
}

public struct BuiltinVocabularyIdentityConflict: Equatable, Sendable {
    public let spelling: String
    public let reading: String
    public let existingIDs: [UUID]
    public let incomingIDs: [UUID]
}

public enum BuiltinVocabularyConflictDetector {
    private struct Key: Hashable {
        let spelling: String
        let reading: String
    }

    // This is a preflight inventory, not evidence of matching meaning or permission to merge.
    public static func detect(existing: [Word], incoming: [Word]) -> [BuiltinVocabularyIdentityConflict] {
        func groups(_ words: [Word]) -> [Key: Set<UUID>] {
            var result: [Key: Set<UUID>] = [:]
            for word in words where word.source == .builtin && !word.isUserAdded && word.cardType == .vocabulary {
                let spelling = word.wordKanji.trimmingCharacters(in: .whitespacesAndNewlines).precomposedStringWithCanonicalMapping
                let reading = word.wordHiragana.trimmingCharacters(in: .whitespacesAndNewlines).precomposedStringWithCanonicalMapping
                guard !spelling.isEmpty, !reading.isEmpty else { continue }
                result[Key(spelling: spelling, reading: reading), default: []].insert(word.id)
            }
            return result
        }
        let old = groups(existing)
        let new = groups(incoming)
        return old.compactMap { key, oldIDs in
            guard let newIDs = new[key], oldIDs != newIDs else { return nil }
            return BuiltinVocabularyIdentityConflict(
                spelling: key.spelling, reading: key.reading,
                existingIDs: oldIDs.sorted { $0.uuidString < $1.uuidString },
                incomingIDs: newIDs.sorted { $0.uuidString < $1.uuidString }
            )
        }.sorted { lhs, rhs in
            if lhs.spelling != rhs.spelling { return lhs.spelling < rhs.spelling }
            return lhs.reading < rhs.reading
        }
    }
}

public enum RetainedKanjiSelector {
    /// Finds locally retained built-in cards with no matching reference character.
    /// This does not equate visually similar kanji or create reference metadata.
    public static func missingDetails(words: [Word], referenceCharacters: Set<String>) -> [Word] {
        let available = Set(referenceCharacters.map(\.precomposedStringWithCanonicalMapping))
        return words.filter { word in
            word.source == .builtin && !word.isUserAdded && word.cardType == .kanji &&
            !word.wordKanji.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            !available.contains(word.wordKanji.precomposedStringWithCanonicalMapping)
        }
    }
}

public enum BuiltinDictionaryInstallError: Error, Equatable, Sendable {
    case userWordIDCollision(UUID)
    case duplicateWordID(UUID)
    case nonBuiltinWord(UUID)
    case emptyDictionary
    case builtinIdentityMismatch(UUID)
    case draftDictionary
}

public enum BuiltinDictionaryInstaller {
    public static func install(
        payload: BuiltinDictionaryPayload,
        into store: SQLiteWordStore,
        force: Bool = false,
        missingWordPolicy: MissingBuiltinWordPolicy = .archive
    ) throws -> BuiltinDictionaryInstallReport {
        guard !payload.dictionaryVersion.split(separator: "+").contains(where: { $0.hasPrefix("draft-") }) else {
            throw BuiltinDictionaryInstallError.draftDictionary
        }
        guard !payload.words.isEmpty else { throw BuiltinDictionaryInstallError.emptyDictionary }
        var ids = Set<UUID>()
        for word in payload.words {
            guard word.source == .builtin, !word.isUserAdded else {
                throw BuiltinDictionaryInstallError.nonBuiltinWord(word.id)
            }
            guard ids.insert(word.id).inserted else {
                throw BuiltinDictionaryInstallError.duplicateWordID(word.id)
            }
        }
        return try store.performTransaction {
            try installAtomically(payload: payload, into: store, force: force, missingWordPolicy: missingWordPolicy)
        }
    }

    private static func installAtomically(
        payload: BuiltinDictionaryPayload,
        into store: SQLiteWordStore,
        force: Bool,
        missingWordPolicy: MissingBuiltinWordPolicy
    ) throws -> BuiltinDictionaryInstallReport {
        if !force, try store.builtinDictionaryVersion() == payload.dictionaryVersion {
            return BuiltinDictionaryInstallReport(
                dictionaryVersion: payload.dictionaryVersion,
                skipped: payload.words.count
            )
        }

        let existingWords = try store.fetchWords()
        let existingByID = Dictionary(uniqueKeysWithValues: existingWords.map { ($0.id, $0) })
        var report = BuiltinDictionaryInstallReport(dictionaryVersion: payload.dictionaryVersion)
        let payloadIDs = Set(payload.words.map(\.id))

        for resourceWord in payload.words {
            if let existing = existingByID[resourceWord.id] {
                guard existing.source == .builtin, !existing.isUserAdded else {
                    throw BuiltinDictionaryInstallError.userWordIDCollision(resourceWord.id)
                }
                guard existing.cardType == resourceWord.cardType,
                      existing.wordKanji == resourceWord.wordKanji,
                      (existing.cardType != .vocabulary || existing.wordHiragana == resourceWord.wordHiragana) else {
                    throw BuiltinDictionaryInstallError.builtinIdentityMismatch(resourceWord.id)
                }
                var merged = resourceWord
                merged.status = existing.status
                merged.reviewCount = existing.reviewCount
                merged.correctCount = existing.correctCount
                merged.wrongCount = existing.wrongCount
                merged.lastReviewedAt = existing.lastReviewedAt
                merged.nextReviewAt = existing.nextReviewAt
                merged.easeFactor = existing.easeFactor
                merged.intervalDays = existing.intervalDays
                merged.lastIntervalDays = existing.lastIntervalDays
                merged.lapses = existing.lapses
                merged.streak = existing.streak
                merged.createdAt = existing.createdAt
                merged.updatedAt = resourceWord.updatedAt
                merged.isArchived = existing.isArchived
                try store.upsertWord(merged)
                report.updated += 1
            } else {
                try store.upsertWord(resourceWord)
                report.added += 1
            }
        }

        for existing in existingWords where existing.source == .builtin && !payloadIDs.contains(existing.id) {
            switch missingWordPolicy {
            case .preserve:
                report.preservedMissing += 1
            case .archive:
                guard !existing.isArchived else { continue }
                var archived = existing
                archived.isArchived = true
                archived.updatedAt = payload.createdAt
                try store.upsertWord(archived)
                report.archivedMissing += 1
            }
        }

        try store.saveBuiltinDictionaryVersion(payload.dictionaryVersion)
        return report
    }
}
