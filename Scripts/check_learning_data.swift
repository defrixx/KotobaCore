import Foundation
import CryptoKit

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let resources = root.appendingPathComponent("Sources/KotobaCoreApp/Resources")

func object(_ path: String) throws -> Any {
    try JSONSerialization.jsonObject(with: Data(contentsOf: resources.appendingPathComponent(path)))
}

func text(_ object: [String: Any], _ key: String) -> String {
    object[key] as? String ?? ""
}

func hasCyrillic(_ value: String) -> Bool {
    value.unicodeScalars.contains { (0x0400...0x052F).contains(Int($0.value)) }
}

func hasHiraganaReading(_ value: String) -> Bool {
    let scalars = value.trimmingCharacters(in: .whitespacesAndNewlines).unicodeScalars
    return scalars.contains { (0x3041...0x3096).contains($0.value) } &&
        scalars.allSatisfy { (0x3041...0x309F).contains($0.value) || [0x20, 0x3000, 0x30FC].contains($0.value) }
}

func hasJapanese(_ value: String) -> Bool {
    value.unicodeScalars.contains {
        (0x3040...0x30FF).contains(Int($0.value)) ||
        (0x3400...0x9FFF).contains(Int($0.value)) ||
        (0x20000...0x2FA1F).contains(Int($0.value)) ||
        (0xFF66...0xFF9F).contains(Int($0.value))
    }
}

func normalized(_ value: String) -> String {
    value.lowercased().filter { $0.isLetter || $0.isNumber }
}

func shape(_ value: Any) -> String {
    if let dictionary = value as? [String: Any] {
        return "{" + dictionary.keys.sorted().map { "\($0):\(shape(dictionary[$0] as Any))" }.joined(separator: ",") + "}"
    }
    if let array = value as? [Any] {
        return "[" + array.map(shape).joined(separator: ",") + "]"
    }
    return "value"
}

func strings(_ value: Any) -> [String] {
    if let value = value as? String { return [value] }
    if let array = value as? [Any] { return array.flatMap(strings) }
    if let dictionary = value as? [String: Any] { return dictionary.values.flatMap(strings) }
    return []
}

func japaneseTokens(_ value: String) -> [String] {
    guard let regex = try? NSRegularExpression(pattern: "[ぁ-んァ-ン一-龯々ー～・]+") else { return [] }
    let nsValue = value as NSString
    return regex.matches(in: value, range: NSRange(location: 0, length: nsValue.length)).map { nsValue.substring(with: $0.range) }
}

func compareJapaneseAnchors(_ lhs: Any, _ rhs: Any, path: String) {
    if let left = lhs as? String, let right = rhs as? String {
        if japaneseTokens(left) != japaneseTokens(right) { fail("reference Japanese anchors differ at \(path)") }
    } else if let left = lhs as? [Any], let right = rhs as? [Any], left.count == right.count {
        for index in left.indices { compareJapaneseAnchors(left[index], right[index], path: "\(path)[\(index)]") }
    } else if let left = lhs as? [String: Any], let right = rhs as? [String: Any] {
        for key in left.keys.sorted() where right[key] != nil { compareJapaneseAnchors(left[key] as Any, right[key] as Any, path: "\(path).\(key)") }
    }
}

let iso8601 = ISO8601DateFormatter()
let iso8601Fractional = ISO8601DateFormatter()
iso8601Fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
func isISO8601(_ value: String) -> Bool {
    iso8601.date(from: value) != nil || iso8601Fractional.date(from: value) != nil
}
var failures: [String] = []
func fail(_ value: String) { failures.append(value) }

let dictionary = try object("BuiltinDictionaries/builtin_dictionary.json") as? [String: Any] ?? [:]
let words = dictionary["words"] as? [[String: Any]] ?? []
let levels = Set(["N5", "N4", "N3", "N2", "N1"])
let vocabularyData = try Data(contentsOf: resources.appendingPathComponent("BuiltinDictionaries/builtin_dictionary.json"))
let manifest = try object("BuiltinDictionaries/resources_manifest.json") as? [String: Any] ?? [:]
let manifestFiles = manifest["files"] as? [[String: Any]] ?? []
let actualVocabularyCounts = Dictionary(grouping: words, by: { text($0, "level") }).mapValues(\.count)
let vocabularyDigest = SHA256.hash(data: vocabularyData).map { String(format: "%02x", $0) }.joined()
if let entry = manifestFiles.first(where: { text($0, "path") == "builtin_dictionary.json" }) {
    if entry["byteCount"] as? Int != vocabularyData.count ||
        entry["wordCount"] as? Int != words.count || text(entry, "sha256") != vocabularyDigest {
        fail("built-in vocabulary content does not match its manifest")
    }
} else {
    fail("built-in vocabulary manifest entry missing")
}
if manifest["levelCounts"] as? [String: Int] != actualVocabularyCounts ||
    text(manifest, "dictionaryVersion") != text(dictionary, "dictionaryVersion") {
    fail("built-in vocabulary levels or version do not match its manifest")
}
let requiredWordKeys = Set([
    "id", "wordKanji", "wordHiragana", "translationRU", "translationEN", "definitionRU", "definitionEN",
    "level", "partOfSpeech", "exampleJP", "exampleRU", "exampleEN", "tags", "cardType", "isUserAdded",
    "source", "status", "reviewCount", "correctCount", "wrongCount", "nextReviewAt", "easeFactor",
    "intervalDays", "lastIntervalDays", "lapses", "streak", "createdAt", "updatedAt", "isArchived"
])
var wordIDs = Set<String>()
var wordsByLexeme: [String: [[String: Any]]] = [:]
let allowedExampleOrthographyVariants = Set([
    "N5|家|うち", "N5|〜位|くらい", "N5|〜頃|ころ", "N5|直ぐに|すぐに",
    "N4|御帰りなさい|おかえりなさい", "N4|暫く|しばらく", "N4|直ぐに|すぐに",
    "N4|偶に|たまに", "N4|吃驚する|びっくりする"
])
for word in words {
    let id = text(word, "id")
    if UUID(uuidString: id) == nil { fail("dictionary \(id): invalid UUID") }
    if !wordIDs.insert(id).inserted { fail("dictionary \(id): duplicate UUID") }
    let missing = requiredWordKeys.subtracting(word.keys)
    if !missing.isEmpty { fail("dictionary \(id): missing keys \(missing.sorted())") }
    if !levels.contains(text(word, "level")) { fail("dictionary \(id): invalid level") }
    if text(word, "cardType") != "vocabulary" { fail("dictionary \(id): expected vocabulary cardType") }
    if !hasHiraganaReading(text(word, "wordHiragana")) { fail("dictionary \(id): invalid hiragana reading") }
    if word["isUserAdded"] as? Bool != false || word["isArchived"] as? Bool != false { fail("dictionary \(id): invalid builtin flags") }
    if text(word, "status") != "new" || (word["reviewCount"] as? Int) != 0 || (word["correctCount"] as? Int) != 0 || (word["wrongCount"] as? Int) != 0 { fail("dictionary \(id): non-pristine SRS state") }
    if (word["easeFactor"] as? Double) != 2.5 || (word["intervalDays"] as? Int) != 0 || (word["lastIntervalDays"] as? Int) != 0 || (word["lapses"] as? Int) != 0 || (word["streak"] as? Int) != 0 { fail("dictionary \(id): invalid SRS defaults") }
    for key in ["createdAt", "updatedAt", "nextReviewAt"] where !isISO8601(text(word, key)) { fail("dictionary \(id): invalid ISO date \(key)") }
    for key in ["translationRU", "definitionRU", "exampleRU"] where !hasCyrillic(text(word, key)) { fail("dictionary \(id): no Russian text in \(key)") }
    for key in ["translationEN", "definitionEN", "exampleEN"] where hasCyrillic(text(word, key)) { fail("dictionary \(id): Cyrillic in \(key)") }
    if !hasJapanese(text(word, "exampleJP")) { fail("dictionary \(id): no Japanese script in exampleJP") }
    let head = String(text(word, "wordKanji").drop(while: { $0 == "～" || $0 == "〜" }).prefix(1))
    let orthographyKey = "\(text(word, "level"))|\(text(word, "wordKanji"))|\(text(word, "wordHiragana"))"
    if !head.isEmpty && !text(word, "exampleJP").contains(head) && !allowedExampleOrthographyVariants.contains(orthographyKey) {
        fail("dictionary \(id): exampleJP does not demonstrate target spelling")
    }
    let lexemeKey = "\(text(word, "wordKanji"))\u{1F}\(text(word, "wordHiragana"))"
    wordsByLexeme[lexemeKey, default: []].append(word)
}
for (lexeme, entries) in wordsByLexeme {
    let entryLevels = Set(entries.map { text($0, "level") })
    if entryLevels.count > 1 {
        for entry in entries where !(entry["tags"] as? [String] ?? []).contains("cross-level-source-overlap") {
            fail("dictionary \(text(entry, "id")): undocumented cross-level overlap \(lexeme)")
        }
    }
}

let grammar = try object("Grammar/grammar_points.json") as? [String: Any] ?? [:]
let points = grammar["points"] as? [[String: Any]] ?? []
var grammarIDs = Set<String>()
var grammarByTitle: [String: [[String: Any]]] = [:]
for point in points {
    let id = text(point, "id")
    if !grammarIDs.insert(id).inserted { fail("grammar \(id): duplicate id") }
    if !levels.contains(text(point, "level")) { fail("grammar \(id): invalid level") }
    for key in ["created_at", "updated_at"] where !isISO8601(text(point, key)) { fail("grammar \(id): invalid ISO date \(key)") }
    for key in ["explanation_ru", "example_ru"] where !hasCyrillic(text(point, key)) { fail("grammar \(id): no Russian text in \(key)") }
    for key in ["meaning_en", "explanation_en", "example_en"] where hasCyrillic(text(point, key)) { fail("grammar \(id): Cyrillic in \(key)") }
    if !hasJapanese(text(point, "example_jp")) { fail("grammar \(id): no Japanese script in example_jp") }
    grammarByTitle[text(point, "title"), default: []].append(point)
}
for (title, entries) in grammarByTitle where Set(entries.map { text($0, "level") }).count > 1 {
    for entry in entries where !text(entry, "notes").contains("Cross-level source overlap:") {
        fail("grammar \(text(entry, "id")): undocumented cross-level title overlap \(title)")
    }
}

let detailsPayload = try object("Kanji/kanji_details.json") as? [String: Any] ?? [:]
let details = detailsPayload["details"] as? [[String: Any]] ?? []
let cardsPayload = try object("Kanji/kanji_cards.json") as? [String: Any] ?? [:]
let cards = cardsPayload["words"] as? [[String: Any]] ?? []
let cardsByID = Dictionary(grouping: cards, by: { text($0, "id") })
var detailIDs = Set<String>()
for detail in details {
    let id = text(detail, "id")
    if UUID(uuidString: id) == nil || !detailIDs.insert(id).inserted { fail("kanji detail \(id): invalid or duplicate UUID") }
    guard let matches = cardsByID[id], matches.count == 1, let card = matches.first else { fail("kanji detail \(id): missing or duplicate card"); continue }
    if text(card, "wordKanji") != text(detail, "kanji") || text(card, "level") != text(detail, "level") || text(card, "translationRU") != text(detail, "meaning_ru") { fail("kanji \(id): detail/card identity mismatch") }
    if !hasHiraganaReading(text(card, "wordHiragana")) { fail("kanji \(id): invalid card reading") }
    let examples = detail["examples"] as? [[String: Any]] ?? []
    if examples.isEmpty { fail("kanji \(id): empty examples") }
    let expectedJP = examples.prefix(3).map { text($0, "word") }.joined(separator: "、")
    let expectedRU = examples.prefix(3).map { text($0, "meaning_ru") }.joined(separator: "; ")
    if text(card, "exampleJP") != expectedJP || text(card, "exampleRU") != expectedRU { fail("kanji \(id): examples out of sync") }
    for example in examples {
        if !text(example, "word").contains(text(detail, "kanji")) { fail("kanji \(id): example does not contain target character") }
        if !hasHiraganaReading(text(example, "reading")) { fail("kanji \(id): invalid hiragana example reading") }
        if !hasCyrillic(text(example, "meaning_ru")) { fail("kanji \(id): untranslated Russian example") }
        if hasCyrillic(text(example, "meaning_en")) { fail("kanji \(id): Cyrillic in English example") }
    }
}
if cards.count != details.count || Set(cardsByID.keys) != detailIDs { fail("kanji detail/card ID sets differ") }

let referenceRU = try object("Reference/reference_ru.json")
let referenceEN = try object("Reference/reference_en.json")
if shape(referenceRU) != shape(referenceEN) { fail("reference RU/EN structures differ") }
compareJapaneseAnchors(referenceRU, referenceEN, path: "reference")
if strings(referenceEN).contains(where: hasCyrillic) { fail("reference EN contains Cyrillic") }

let forbidden = ["adsbygoogle", "lorem ipsum", "значение требует проверки", "source reference:", "this example demonstrates", "встроенная карточка уровня"]
for (name, value) in [("dictionary", dictionary as Any), ("grammar", grammar as Any), ("kanjiDetails", detailsPayload as Any), ("kanjiCards", cardsPayload as Any), ("referenceRU", referenceRU), ("referenceEN", referenceEN)] {
    let flattened = strings(value)
    for marker in forbidden where flattened.contains(where: { $0.lowercased().contains(marker) }) { fail("\(name): forbidden marker \(marker)") }
}

if failures.isEmpty {
    let counts = Dictionary(grouping: words, by: { text($0, "level") }).mapValues(\.count)
    print("PASS learning data check: vocabulary=\(words.count) \(counts), grammar=\(points.count), kanji=\(details.count), references=\(strings(referenceRU).count)/\(strings(referenceEN).count)")
} else {
    print("Release content audit failed: \(failures.count) issue(s)")
    failures.prefix(200).forEach { print("FAIL \($0)") }
    if failures.count > 200 { print("... and \(failures.count - 200) more") }
    exit(1)
}
