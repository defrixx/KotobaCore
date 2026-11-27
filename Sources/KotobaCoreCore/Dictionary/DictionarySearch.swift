import Foundation

public struct DictionaryFilters: Equatable, Sendable {
    public var level: JLPTLevel?
    public var source: WordSource?
    public var status: LearningStatus?
    public var archivedOnly: Bool
    public var requiredTags: Set<String>
    public var dueToday: Bool

    public init(
        level: JLPTLevel? = nil,
        source: WordSource? = nil,
        status: LearningStatus? = nil,
        archivedOnly: Bool = false,
        requiredTags: Set<String> = [],
        dueToday: Bool = false
    ) {
        self.level = level
        self.source = source
        self.status = status
        self.archivedOnly = archivedOnly
        self.requiredTags = requiredTags
        self.dueToday = dueToday
    }
}

public enum DictionarySearch {
    public static func filter(
        words: [Word],
        query: String = "",
        filters: DictionaryFilters = DictionaryFilters(),
        now: Date = Date()
    ) -> [Word] {
        let normalizedQuery = query.normalizedForSearch
        return words.filter { word in
            if filters.archivedOnly {
                if !word.isArchived { return false }
            } else if word.isArchived {
                return false
            }
            if let level = filters.level, word.level != level { return false }
            if let source = filters.source, word.source != source { return false }
            if let status = filters.status, word.status != status { return false }
            if filters.dueToday, (word.status == .new || !word.isDue(at: now)) { return false }
            if !filters.requiredTags.isEmpty {
                let wordTags = Set(word.tags.map(\.normalizedForSearch))
                if !filters.requiredTags.map(\.normalizedForSearch).allSatisfy({ wordTags.contains($0) }) {
                    return false
                }
            }
            guard !normalizedQuery.isEmpty else { return true }
            return [
                word.wordKanji,
                word.wordHiragana,
                word.translationRU,
                word.translationEN,
                word.definitionRU,
                word.definitionEN
            ].contains { $0.normalizedForSearch.contains(normalizedQuery) }
        }
    }
}

extension Word {
    public func isDue(at now: Date) -> Bool {
        guard status != .suspended, !isArchived else { return false }
        guard let nextReviewAt else { return status == .new }
        return nextReviewAt <= now
    }
}

private extension String {
    var normalizedForSearch: String {
        folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
    }
}
