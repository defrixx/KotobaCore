import CryptoKit
import Foundation

public struct BackupMetadata: Codable, Equatable, Sendable {
    public var backupFormatVersion: Int
    public var appVersion: String
    public var schemaVersion: Int
    public var createdAt: Date
    public var locale: String
    public var files: [BackupFileMetadata]
    public var datasets: [String]

    public init(
        backupFormatVersion: Int,
        appVersion: String,
        schemaVersion: Int,
        createdAt: Date,
        locale: String,
        files: [BackupFileMetadata],
        datasets: [String]
    ) {
        self.backupFormatVersion = backupFormatVersion
        self.appVersion = appVersion
        self.schemaVersion = schemaVersion
        self.createdAt = createdAt
        self.locale = locale
        self.files = files
        self.datasets = datasets
    }
}

public struct BackupFileMetadata: Codable, Equatable, Sendable {
    public var path: String
    public var sha256: String
    public var byteCount: UInt64

    public init(path: String, sha256: String, byteCount: UInt64) {
        self.path = path
        self.sha256 = sha256
        self.byteCount = byteCount
    }
}

public enum BackupError: Error, CustomStringConvertible {
    case missingDatabase
    case createDirectory(String)
    case copyDatabase(String)
    case encodeMetadata(String)
    case archiveFailed(String)
    case checksum(String)
    case incompatibleBackup(String)
    case missingBackupFile(String)

    public var description: String {
        switch self {
        case .missingDatabase:
            "Database file does not exist."
        case let .createDirectory(message):
            "Could not create backup directory: \(message)"
        case let .copyDatabase(message):
            "Could not copy database: \(message)"
        case let .encodeMetadata(message):
            "Could not encode backup metadata: \(message)"
        case let .archiveFailed(message):
            "Could not create backup archive: \(message)"
        case let .checksum(message):
            "Could not calculate checksum: \(message)"
        case let .incompatibleBackup(message):
            "Incompatible backup: \(message)"
        case let .missingBackupFile(message):
            "Missing backup file: \(message)"
        }
    }
}

public struct BackupRestoreReport: Equatable, Sendable {
    public var safetyBackupURL: URL
    public var restoredSchemaVersion: Int
    public var restoredAt: Date

    public init(safetyBackupURL: URL, restoredSchemaVersion: Int, restoredAt: Date) {
        self.safetyBackupURL = safetyBackupURL
        self.restoredSchemaVersion = restoredSchemaVersion
        self.restoredAt = restoredAt
    }
}

public struct BackupInspectionReport: Equatable, Sendable {
    public var metadata: BackupMetadata
    public var wordCount: Int
    public var sessionCount: Int
    public var answerCount: Int
    public var wordIDs: Set<UUID>
    public var sessionIDs: Set<UUID>
    public var answerIDs: Set<UUID>

    public init(
        metadata: BackupMetadata,
        wordCount: Int,
        sessionCount: Int,
        answerCount: Int,
        wordIDs: Set<UUID> = [],
        sessionIDs: Set<UUID> = [],
        answerIDs: Set<UUID> = []
    ) {
        self.metadata = metadata
        self.wordCount = wordCount
        self.sessionCount = sessionCount
        self.answerCount = answerCount
        self.wordIDs = wordIDs
        self.sessionIDs = sessionIDs
        self.answerIDs = answerIDs
    }
}

public final class BackupService {
    public static let currentBackupFormatVersion = 1

    private let fileManager: FileManager
    private let stagingRoot: URL

    public init(fileManager: FileManager = .default, stagingRoot: URL? = nil) {
        self.fileManager = fileManager
        self.stagingRoot = stagingRoot ?? fileManager.temporaryDirectory
    }

    public func createBackup(
        databasePath: String,
        destinationDirectory: URL,
        appVersion: String,
        schemaVersion: Int,
        now: Date = Date(),
        localeIdentifier: String = Locale.current.identifier
    ) throws -> URL {
        guard fileManager.fileExists(atPath: databasePath) else {
            throw BackupError.missingDatabase
        }

        try fileManager.createDirectory(at: destinationDirectory, withIntermediateDirectories: true)
        let stamp = backupStamp(from: now)
        let stagingDirectory = stagingRoot
            .appendingPathComponent("KotobaCoreBackup-\(UUID().uuidString)", isDirectory: true)
        let payloadDirectory = stagingDirectory.appendingPathComponent("KotobaCoreBackup", isDirectory: true)
        let databaseURL = payloadDirectory.appendingPathComponent("database.sqlite")
        let metadataURL = payloadDirectory.appendingPathComponent("metadata.json")
        let manifestURL = payloadDirectory.appendingPathComponent("resources_manifest.json")
        var archiveURL = destinationDirectory
            .appendingPathComponent("KotobaCoreBackup_\(stamp)")
            .appendingPathExtension("kotobacore-backup.zip")
        if fileManager.fileExists(atPath: archiveURL.path) {
            archiveURL = destinationDirectory
                .appendingPathComponent("KotobaCoreBackup_\(stamp)_\(UUID().uuidString)")
                .appendingPathExtension("kotobacore-backup.zip")
        }

        do {
            try fileManager.createDirectory(at: payloadDirectory, withIntermediateDirectories: true)
            try fileManager.copyItem(at: URL(fileURLWithPath: databasePath), to: databaseURL)
            try "{}".data(using: .utf8)?.write(to: manifestURL)

            let files = try [
                fileMetadata(for: databaseURL, relativePath: "database.sqlite"),
                fileMetadata(for: manifestURL, relativePath: "resources_manifest.json")
            ]
            let metadata = BackupMetadata(
                backupFormatVersion: Self.currentBackupFormatVersion,
                appVersion: appVersion,
                schemaVersion: schemaVersion,
                createdAt: now,
                locale: localeIdentifier,
                files: files,
                datasets: ["words", "settings", "srs_progress", "sessions", "answer_history"]
            )
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .custom { date, encoder in
                var container = encoder.singleValueContainer()
                try container.encode(DateCoding.string(from: date))
            }
            try encoder.encode(metadata).write(to: metadataURL)

            try createZipArchive(from: payloadDirectory, to: archiveURL)
            try fileManager.removeItem(at: stagingDirectory)
            return archiveURL
        } catch let error as BackupError {
            try? fileManager.removeItem(at: stagingDirectory)
            throw error
        } catch {
            try? fileManager.removeItem(at: stagingDirectory)
            throw BackupError.archiveFailed(String(describing: error))
        }
    }

    public func readMetadata(fromArchive archiveURL: URL) throws -> BackupMetadata {
        let stagingDirectory = stagingRoot
            .appendingPathComponent("KotobaCoreBackupRead-\(UUID().uuidString)", isDirectory: true)
        defer { try? fileManager.removeItem(at: stagingDirectory) }
        try fileManager.createDirectory(at: stagingDirectory, withIntermediateDirectories: true)
        try extractZipArchive(archiveURL, to: stagingDirectory)

        let metadataURL = stagingDirectory
            .appendingPathComponent("KotobaCoreBackup", isDirectory: true)
            .appendingPathComponent("metadata.json")
        let data = try Data(contentsOf: metadataURL)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let value = try container.decode(String.self)
            guard let date = DateCoding.date(from: value) else {
                throw BackupError.encodeMetadata("Invalid date \(value)")
            }
            return date
        }
        return try decoder.decode(BackupMetadata.self, from: data)
    }

    public func validateBackupArchive(
        archiveURL: URL,
        currentSchemaVersion: Int
    ) throws -> BackupMetadata {
        try inspectBackupArchive(archiveURL: archiveURL, currentSchemaVersion: currentSchemaVersion).metadata
    }

    public func inspectBackupArchive(
        archiveURL: URL,
        currentSchemaVersion: Int
    ) throws -> BackupInspectionReport {
        let stagingDirectory = stagingRoot
            .appendingPathComponent("KotobaCoreBackupValidate-\(UUID().uuidString)", isDirectory: true)
        defer { try? fileManager.removeItem(at: stagingDirectory) }
        try fileManager.createDirectory(at: stagingDirectory, withIntermediateDirectories: true)
        try extractZipArchive(archiveURL, to: stagingDirectory)

        let payloadDirectory = stagingDirectory.appendingPathComponent("KotobaCoreBackup", isDirectory: true)
        let metadataURL = payloadDirectory.appendingPathComponent("metadata.json")
        let databaseURL = payloadDirectory.appendingPathComponent("database.sqlite")

        guard fileManager.fileExists(atPath: metadataURL.path) else {
            throw BackupError.missingBackupFile("metadata.json")
        }
        guard fileManager.fileExists(atPath: databaseURL.path) else {
            throw BackupError.missingBackupFile("database.sqlite")
        }

        let metadata = try decodeMetadata(from: metadataURL)
        guard metadata.backupFormatVersion == Self.currentBackupFormatVersion else {
            throw BackupError.incompatibleBackup("backup_format_version \(metadata.backupFormatVersion)")
        }
        guard metadata.schemaVersion <= currentSchemaVersion else {
            throw BackupError.incompatibleBackup("schema_version \(metadata.schemaVersion)")
        }

        try validateChecksums(metadata: metadata, payloadDirectory: payloadDirectory)
        let store = try SQLiteWordStore(path: databaseURL.path)
        let words = try store.fetchWords()
        let sessions = try store.fetchSessions()
        let answers = try store.fetchAnswers(sessionID: nil)
        return BackupInspectionReport(
            metadata: metadata,
            wordCount: words.count,
            sessionCount: sessions.count,
            answerCount: answers.count,
            wordIDs: Set(words.map(\.id)),
            sessionIDs: Set(sessions.map(\.id)),
            answerIDs: Set(answers.map(\.id))
        )
    }

    public func restoreBackup(
        archiveURL: URL,
        currentDatabasePath: String,
        safetyBackupDirectory: URL,
        appVersion: String,
        currentSchemaVersion: Int,
        now: Date = Date()
    ) throws -> BackupRestoreReport {
        let safetyBackupURL = try createBackup(
            databasePath: currentDatabasePath,
            destinationDirectory: safetyBackupDirectory,
            appVersion: appVersion,
            schemaVersion: currentSchemaVersion,
            now: now
        )

        let stagingDirectory = stagingRoot
            .appendingPathComponent("KotobaCoreRestore-\(UUID().uuidString)", isDirectory: true)
        defer { try? fileManager.removeItem(at: stagingDirectory) }
        try fileManager.createDirectory(at: stagingDirectory, withIntermediateDirectories: true)
        try extractZipArchive(archiveURL, to: stagingDirectory)

        let payloadDirectory = stagingDirectory.appendingPathComponent("KotobaCoreBackup", isDirectory: true)
        let metadataURL = payloadDirectory.appendingPathComponent("metadata.json")
        let databaseURL = payloadDirectory.appendingPathComponent("database.sqlite")

        guard fileManager.fileExists(atPath: metadataURL.path) else {
            throw BackupError.missingBackupFile("metadata.json")
        }
        guard fileManager.fileExists(atPath: databaseURL.path) else {
            throw BackupError.missingBackupFile("database.sqlite")
        }

        let metadata = try decodeMetadata(from: metadataURL)
        guard metadata.backupFormatVersion == Self.currentBackupFormatVersion else {
            throw BackupError.incompatibleBackup("backup_format_version \(metadata.backupFormatVersion)")
        }
        guard metadata.schemaVersion <= currentSchemaVersion else {
            throw BackupError.incompatibleBackup("schema_version \(metadata.schemaVersion)")
        }

        try validateChecksums(metadata: metadata, payloadDirectory: payloadDirectory)
        _ = try SQLiteWordStore(path: databaseURL.path).fetchWords()

        let currentURL = URL(fileURLWithPath: currentDatabasePath)
        if fileManager.fileExists(atPath: currentURL.path) {
            try fileManager.removeItem(at: currentURL)
        }
        try fileManager.copyItem(at: databaseURL, to: currentURL)

        return BackupRestoreReport(
            safetyBackupURL: safetyBackupURL,
            restoredSchemaVersion: metadata.schemaVersion,
            restoredAt: now
        )
    }

    private func decodeMetadata(from metadataURL: URL) throws -> BackupMetadata {
        let data = try Data(contentsOf: metadataURL)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let value = try container.decode(String.self)
            guard let date = DateCoding.date(from: value) else {
                throw BackupError.encodeMetadata("Invalid date \(value)")
            }
            return date
        }
        return try decoder.decode(BackupMetadata.self, from: data)
    }

    private func fileMetadata(for url: URL, relativePath: String) throws -> BackupFileMetadata {
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            throw BackupError.checksum(String(describing: error))
        }
        let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        let attributes = try fileManager.attributesOfItem(atPath: url.path)
        let byteCount = attributes[.size] as? UInt64 ?? UInt64(data.count)
        return BackupFileMetadata(path: relativePath, sha256: digest, byteCount: byteCount)
    }

    private func validateChecksums(metadata: BackupMetadata, payloadDirectory: URL) throws {
        for file in metadata.files {
            let url = payloadDirectory.appendingPathComponent(file.path)
            guard fileManager.fileExists(atPath: url.path) else {
                throw BackupError.missingBackupFile(file.path)
            }
            let actual = try fileMetadata(for: url, relativePath: file.path)
            guard actual.sha256 == file.sha256, actual.byteCount == file.byteCount else {
                throw BackupError.checksum("Checksum mismatch for \(file.path).")
            }
        }
    }

    private func createZipArchive(from sourceDirectory: URL, to archiveURL: URL) throws {
        try runDitto(arguments: ["-c", "-k", "--sequesterRsrc", "--keepParent", sourceDirectory.path, archiveURL.path])
    }

    private func extractZipArchive(_ archiveURL: URL, to destinationDirectory: URL) throws {
        try runDitto(arguments: ["-x", "-k", archiveURL.path, destinationDirectory.path])
    }

    private func runDitto(arguments: [String]) throws {
        #if os(macOS)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        process.arguments = arguments

        let errorPipe = Pipe()
        process.standardError = errorPipe
        try process.run()
        process.waitUntilExit()

        guard process.terminationStatus == 0 else {
            let data = errorPipe.fileHandleForReading.readDataToEndOfFile()
            let message = String(data: data, encoding: .utf8) ?? "ditto failed"
            throw BackupError.archiveFailed(message)
        }
        #else
        _ = arguments
        throw BackupError.archiveFailed("Backup archives are not available on this platform yet.")
        #endif
    }

    private func backupStamp(from date: Date) -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd_HHmmss"
        return formatter.string(from: date)
    }
}
