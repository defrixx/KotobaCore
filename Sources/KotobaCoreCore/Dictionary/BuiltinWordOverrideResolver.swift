import Foundation

public enum BuiltinWordOverrideResolver {
    public static func apply(_ overrides: [BuiltinWordOverride], to words: [Word]) -> [Word] {
        let overridesByWordID = Dictionary(uniqueKeysWithValues: overrides.map { ($0.builtinWordID, $0) })
        return words.map { word in
            guard let override = overridesByWordID[word.id] else {
                return word
            }
            return apply(override, to: word)
        }
    }

    public static func apply(_ override: BuiltinWordOverride, to word: Word) -> Word {
        guard word.source == .builtin, override.builtinWordID == word.id else {
            return word
        }

        var resolved = word
        if let wordHiragana = override.wordHiragana {
            resolved.wordHiragana = wordHiragana
        }
        if let translationRU = override.translationRU {
            resolved.translationRU = translationRU
        }
        if let translationEN = override.translationEN {
            resolved.translationEN = translationEN
        }
        if let definitionRU = override.definitionRU {
            resolved.definitionRU = definitionRU
        }
        if let definitionEN = override.definitionEN {
            resolved.definitionEN = definitionEN
        }
        if let partOfSpeech = override.partOfSpeech {
            resolved.partOfSpeech = partOfSpeech
        }
        if let exampleJP = override.exampleJP {
            resolved.exampleJP = exampleJP
        }
        if let exampleRU = override.exampleRU {
            resolved.exampleRU = exampleRU
        }
        if let exampleEN = override.exampleEN {
            resolved.exampleEN = exampleEN
        }
        if let tags = override.tags {
            resolved.tags = tags
        }
        if let isArchived = override.isArchived {
            resolved.isArchived = isArchived
        }
        resolved.updatedAt = max(word.updatedAt, override.updatedAt)
        return resolved
    }
}
