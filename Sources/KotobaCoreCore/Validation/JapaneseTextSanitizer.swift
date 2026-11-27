import Foundation

public enum JapaneseTextSanitizer {
    public static func normalizeStudyText(_ value: String) -> String {
        value
            .precomposedStringWithCanonicalMapping
            .replacingOccurrences(of: "\u{00A0}", with: " ")
            .replacingOccurrences(of: "\u{200B}", with: "")
            .replacingOccurrences(of: "\u{200C}", with: "")
            .replacingOccurrences(of: "\u{200D}", with: "")
            .replacingOccurrences(of: "\u{FEFF}", with: "")
            .replacingOccurrences(of: #"[ \t　]+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func containsControlCharacters(_ value: String) -> Bool {
        value.unicodeScalars.contains { scalar in
            CharacterSet.controlCharacters.contains(scalar) &&
                scalar.value != 0x09 &&
                scalar.value != 0x0A &&
                scalar.value != 0x0D
        }
    }

    public static func containsMarkup(_ value: String) -> Bool {
        value.range(of: #"</?[A-Za-z][A-Za-z0-9-]*(\s+[^>]*)?>"#, options: .regularExpression) != nil
    }

    public static func containsCyrillic(_ value: String) -> Bool {
        value.unicodeScalars.contains { scalar in
            (0x0400...0x052F).contains(Int(scalar.value))
        }
    }

    public static func containsJapaneseScript(_ value: String) -> Bool {
        value.unicodeScalars.contains { scalar in
            let scalarValue = Int(scalar.value)
            return (0x3040...0x309F).contains(scalarValue) ||
                (0x30A0...0x30FF).contains(scalarValue) ||
                isKanjiScalar(scalar) ||
                (0xFF66...0xFF9F).contains(scalarValue)
        }
    }

    public static func hasGluedJapaneseAndCyrillic(_ value: String) -> Bool {
        value.range(
            of: #"[ぁ-んァ-ン\p{Han}々ヶ][А-Яа-яЁё]|[А-Яа-яЁё][ぁ-んァ-ン\p{Han}々ヶ]"#,
            options: .regularExpression
        ) != nil
    }

    public static func isValidJapaneseSide(_ value: String, cardType: CardType) -> Bool {
        let normalized = normalizeStudyText(value)
        guard !normalized.isEmpty else { return false }
        if containsControlCharacters(normalized) || containsMarkup(normalized) {
            return false
        }
        guard cardType == .vocabulary || cardType == .kanji else {
            return true
        }
        return normalized.unicodeScalars.allSatisfy { scalar in
            isAllowedJapaneseSideScalar(scalar)
        }
    }

    public static func isSingleKanji(_ value: String) -> Bool {
        let scalars = normalizeStudyText(value).unicodeScalars.filter { !CharacterSet.whitespacesAndNewlines.contains($0) }
        return scalars.count == 1 && scalars.allSatisfy { scalar in
            isKanjiScalar(scalar)
        }
    }

    private static func isKanjiScalar(_ scalar: UnicodeScalar) -> Bool {
        let value = Int(scalar.value)
        return (0x3400...0x9FFF).contains(value) ||
            (0xF900...0xFAFF).contains(value) ||
            (0x20000...0x2FA1F).contains(value) ||
            (0x30000...0x323AF).contains(value)
    }

    private static func isAllowedJapaneseSideScalar(_ scalar: UnicodeScalar) -> Bool {
        let value = Int(scalar.value)
        if CharacterSet.whitespacesAndNewlines.contains(scalar) {
            return true
        }
        if (0x3040...0x309F).contains(value) ||
            (0x30A0...0x30FF).contains(value) ||
            isKanjiScalar(scalar) ||
            (0xFF66...0xFF9F).contains(value) {
            return true
        }
        switch scalar {
        case "々", "ヶ", "ー", "〜", "～", "・", "。", "、", "（", "）", "(", ")", "-", "－":
            return true
        default:
            return false
        }
    }
}
