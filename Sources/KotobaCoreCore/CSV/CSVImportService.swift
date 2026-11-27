import Foundation

public struct CSVImportError: Equatable, Sendable {
    public var rowNumber: Int
    public var field: String?
    public var value: String?
    public var reason: String
    public var message: String

    public init(rowNumber: Int, field: String? = nil, value: String? = nil, reason: String? = nil, message: String) {
        self.rowNumber = rowNumber
        self.field = field
        self.value = value
        self.reason = reason ?? message
        self.message = message
    }
}

public struct CSVImportWarning: Equatable, Sendable {
    public var message: String

    public init(message: String) {
        self.message = message
    }
}

public struct CSVImportReport: Equatable, Sendable {
    public var added: Int
    public var updated: Int
    public var skipped: Int
    public var errors: [CSVImportError]
    public var warnings: [CSVImportWarning]
    public var dryRun: Bool
    public var backupURL: URL?

    public init(
        added: Int = 0,
        updated: Int = 0,
        skipped: Int = 0,
        errors: [CSVImportError] = [],
        warnings: [CSVImportWarning] = [],
        dryRun: Bool,
        backupURL: URL? = nil
    ) {
        self.added = added
        self.updated = updated
        self.skipped = skipped
        self.errors = errors
        self.warnings = warnings
        self.dryRun = dryRun
        self.backupURL = backupURL
    }
}

public enum CSVImportMode: Sendable {
    case userImport
    case fullRestore
}

public final class CSVImportService {
    private let repository: WordRepository
    private let beforeWriteBackup: (() throws -> URL?)?

    public init(repository: WordRepository, beforeWriteBackup: (() throws -> URL?)? = nil) {
        self.repository = repository
        self.beforeWriteBackup = beforeWriteBackup
    }

    public func importCSV(_ csv: String, dryRun: Bool, mode: CSVImportMode = .userImport, now: Date = Date()) throws -> CSVImportReport {
        let rows = try CSVParser.parse(csv)
        guard let header = rows.first else {
            throw CSVError.emptyInput
        }

        let missing = CSVWordCodec.requiredImportHeader.filter { !header.contains($0) }
        if !missing.isEmpty {
            return CSVImportReport(
                skipped: max(0, rows.count - 1),
                errors: missing.map { CSVImportError(rowNumber: 1, field: $0, message: "Missing required column.") },
                dryRun: dryRun
            )
        }

        let extraColumns = header.filter { !CSVWordCodec.header.contains($0) }
        var report = CSVImportReport(
            warnings: extraColumns.map { CSVImportWarning(message: "Extra column ignored: \($0)") },
            dryRun: dryRun
        )

        let existingWords = try repository.fetchWords()
        var existingByID = Dictionary(uniqueKeysWithValues: existingWords.map { ($0.id, $0) })
        var existingByDedupKey = Dictionary(uniqueKeysWithValues: existingWords.map { ($0.deduplicationKey, $0) })
        var pendingByID: [UUID: Word] = [:]

        for (offset, row) in rows.dropFirst().enumerated() {
            let rowNumber = offset + 2
            let dictionary: [String: String] = Dictionary(uniqueKeysWithValues: header.enumerated().compactMap { index, column -> (String, String)? in
                guard index < row.count else { return nil }
                return (column, row[index])
            })

            do {
                let word = try CSVWordCodec.word(from: dictionary, fallbackNow: now)
                if mode == .userImport, word.source == .builtin, existingByID[word.id] == nil {
                    report.skipped += 1
                    report.errors.append(CSVImportError(
                        rowNumber: rowNumber,
                        field: "source",
                        message: "User import cannot create new builtin records."
                    ))
                    continue
                }
                let wasExisting = existingByID[word.id] != nil || existingByDedupKey[word.deduplicationKey] != nil
                pendingByID[word.id] = word
                existingByID[word.id] = word
                existingByDedupKey[word.deduplicationKey] = word
                if wasExisting {
                    report.updated += 1
                } else {
                    report.added += 1
                }
            } catch let error as CSVRowDecodeError {
                report.skipped += 1
                report.errors.append(CSVImportError(
                    rowNumber: rowNumber,
                    field: error.fieldName,
                    value: error.fieldName.flatMap { dictionary[$0] },
                    reason: error.description,
                    message: error.description
                ))
            } catch {
                report.skipped += 1
                let message = String(describing: error)
                report.errors.append(CSVImportError(rowNumber: rowNumber, reason: message, message: message))
            }
        }

        guard dryRun else {
            report.backupURL = try beforeWriteBackup?()
            for word in pendingByID.values {
                try repository.upsertWord(word)
            }
            return report
        }

        return report
    }
}

private extension CSVRowDecodeError {
    var fieldName: String? {
        switch self {
        case let .missingField(field), let .invalidField(field), let .validation(field):
            field
        }
    }
}

private extension Word {
    var deduplicationKey: String {
        [
            wordKanji.trimmingCharacters(in: .whitespacesAndNewlines),
            wordHiragana.trimmingCharacters(in: .whitespacesAndNewlines),
            translationRU.trimmingCharacters(in: .whitespacesAndNewlines)
        ].joined(separator: "\u{1F}")
    }
}
