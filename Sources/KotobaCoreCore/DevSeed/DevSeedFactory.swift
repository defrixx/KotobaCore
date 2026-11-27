import Foundation

#if DEBUG
public enum DevSeedFactory {
    public static func sampleWords(now: Date = Date(timeIntervalSince1970: 1_700_000_000)) -> [Word] {
        [
            Word(
                wordKanji: "食べる",
                wordHiragana: "たべる",
                translationRU: "есть",
                definitionRU: "принимать пищу",
                level: .n5,
                partOfSpeech: .verb,
                exampleJP: "朝ごはんを食べます。",
                exampleRU: "Я ем завтрак.",
                tags: ["dev", "еда"],
                cardType: .vocabulary,
                isUserAdded: true,
                source: .userUI,
                createdAt: now,
                updatedAt: now
            ),
            Word(
                wordKanji: "静か",
                wordHiragana: "しずか",
                translationRU: "тихий",
                definitionRU: "спокойный, нешумный",
                level: .n5,
                partOfSpeech: .naAdjective,
                exampleJP: "この部屋は静かです。",
                exampleRU: "Эта комната тихая.",
                tags: ["dev", "прилагательные"],
                cardType: .vocabulary,
                isUserAdded: true,
                source: .userUI,
                createdAt: now.addingTimeInterval(1),
                updatedAt: now.addingTimeInterval(1)
            ),
            Word(
                wordKanji: "〜てもいいです",
                wordHiragana: "てもいいです / permission",
                translationRU: "можно сделать",
                definitionRU: "грамматическая конструкция разрешения",
                level: .n5,
                partOfSpeech: .expression,
                exampleJP: "ここで写真を撮ってもいいです。",
                exampleRU: "Здесь можно фотографировать.",
                tags: ["dev", "grammar"],
                cardType: .grammar,
                isUserAdded: true,
                source: .userUI,
                createdAt: now.addingTimeInterval(2),
                updatedAt: now.addingTimeInterval(2)
            )
        ]
    }
}
#endif
