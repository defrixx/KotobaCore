import Foundation

public protocol WordRepository {
    func upsertWord(_ word: Word) throws
    func fetchWord(id: UUID) throws -> Word?
    func fetchWords() throws -> [Word]
}

public enum PersistenceError: Error, CustomStringConvertible {
    case openDatabase(String)
    case execute(String)
    case prepare(String)
    case bind(String)
    case decode(String)

    public var description: String {
        switch self {
        case let .openDatabase(message):
            "Could not open database: \(message)"
        case let .execute(message):
            "Could not execute statement: \(message)"
        case let .prepare(message):
            "Could not prepare statement: \(message)"
        case let .bind(message):
            "Could not bind statement: \(message)"
        case let .decode(message):
            "Could not decode row: \(message)"
        }
    }
}
