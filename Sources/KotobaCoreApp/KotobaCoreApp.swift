import OSLog
import KotobaCoreCore
import SwiftUI
import UniformTypeIdentifiers
#if os(macOS)
import AppKit
#elseif os(iOS)
import AudioToolbox
import UIKit
#endif

private enum AppLog {
    static let lifecycle = Logger(subsystem: "com.example.KotobaCore", category: "lifecycle")
    static let loading = Logger(subsystem: "com.example.KotobaCore", category: "loading")
    static let study = Logger(subsystem: "com.example.KotobaCore", category: "study")
    static let persistence = Logger(subsystem: "com.example.KotobaCore", category: "persistence")
    static let navigation = Logger(subsystem: "com.example.KotobaCore", category: "navigation")
    private static let diagnosticLog = OSLog(subsystem: "com.example.KotobaCore", category: "diagnostic")

    static func diagnostic(_ message: String) {
        #if os(iOS)
        _ = message
        #else
        os_log("%{private}@", log: diagnosticLog, type: .default, "[KotobaCore] \(message)")
        #endif
    }
}

private enum AppResourceBundles {
    nonisolated static var candidates: [Bundle] {
        var bundles = [Bundle.main]

        if let resourceBundleURL = Bundle.main.resourceURL?
            .appendingPathComponent("KotobaCore_KotobaCoreApp.bundle", isDirectory: true),
           let resourceBundle = Bundle(url: resourceBundleURL) {
            bundles.append(resourceBundle)
        }

        #if SWIFT_PACKAGE
        // Locate the SwiftPM bundle relative to the executable, not through
        // Bundle.module, whose generated accessor embeds the build machine's path.
        if let executableURL = Bundle.main.executableURL,
           let resourceBundle = Bundle(url: executableURL
               .deletingLastPathComponent()
               .appendingPathComponent("KotobaCore_KotobaCoreApp.bundle", isDirectory: true)),
           !bundles.contains(where: { $0.bundleURL == resourceBundle.bundleURL }) {
            bundles.append(resourceBundle)
        }
        #endif

        return bundles
    }
}

@MainActor
private enum AnswerSoundPlayer {
    #if os(macOS)
    private static let successSound = NSSound(named: NSSound.Name("Glass"))
    private static let failureSound = NSSound(named: NSSound.Name("Basso"))
    #elseif os(iOS)
    private static let audioPlayer = IOSAnswerAudioPlayer()
    #endif

    @MainActor
    static func warmUp() {
        #if os(macOS)
        _ = successSound
        _ = failureSound
        #elseif os(iOS)
        audioPlayer.prepareAsync()
        #endif
    }

    @MainActor
    static func play(isCorrect: Bool, enabled: Bool) {
        guard enabled else { return }
        #if os(macOS)
        (isCorrect ? successSound : failureSound)?.play()
        #elseif os(iOS)
        audioPlayer.play(isCorrect: isCorrect)
        #endif
    }
}

#if os(iOS)
private final class IOSAnswerAudioPlayer: @unchecked Sendable {
    private let lock = NSLock()
    private var successSoundID: SystemSoundID = 0
    private var failureSoundID: SystemSoundID = 0
    private var didLoad = false

    init() {}

    deinit {
        lock.lock()
        defer { lock.unlock() }
        if successSoundID != 0 {
            AudioServicesDisposeSystemSoundID(successSoundID)
        }
        if failureSoundID != 0 {
            AudioServicesDisposeSystemSoundID(failureSoundID)
        }
    }

    func prepareAsync() {
        Task.detached(priority: .utility) { [weak self] in
            self?.loadIfNeeded()
        }
    }

    func play(isCorrect: Bool) {
        loadIfNeeded()
        lock.lock()
        let soundID = isCorrect ? successSoundID : failureSoundID
        lock.unlock()
        guard soundID != 0 else { return }
        AudioServicesPlaySystemSound(soundID)
    }

    private func loadIfNeeded() {
        lock.lock()
        if didLoad {
            lock.unlock()
            return
        }
        lock.unlock()

        let loadedSuccessSoundID = makeSoundID(named: "answer_success")
        let loadedFailureSoundID = makeSoundID(named: "answer_failure")

        lock.lock()
        if !didLoad {
            successSoundID = loadedSuccessSoundID
            failureSoundID = loadedFailureSoundID
            didLoad = true
        } else {
            if loadedSuccessSoundID != 0 {
                AudioServicesDisposeSystemSoundID(loadedSuccessSoundID)
            }
            if loadedFailureSoundID != 0 {
                AudioServicesDisposeSystemSoundID(loadedFailureSoundID)
            }
        }
        lock.unlock()
    }

    private func makeSoundID(named name: String) -> SystemSoundID {
        guard let url = soundURL(named: name) else {
            AppLog.diagnostic("answerAudio.missingResource \(name)")
            return 0
        }
        var soundID: SystemSoundID = 0
        let status = AudioServicesCreateSystemSoundID(url as CFURL, &soundID)
        if status != kAudioServicesNoError {
            AppLog.diagnostic("answerAudio.createSound.failed \(name) status=\(status)")
            return 0
        }
        return soundID
    }

    private func soundURL(named name: String) -> URL? {
        let bundles = AppResourceBundles.candidates

        for bundle in bundles {
            if let url = bundle.url(forResource: name, withExtension: "wav", subdirectory: "Sounds") {
                return url
            }
            if let url = bundle.url(forResource: name, withExtension: "wav") {
                return url
            }
            if let resourceURL = bundle.resourceURL {
                let candidates = [
                    resourceURL.appendingPathComponent("Sounds/\(name).wav"),
                    resourceURL.appendingPathComponent("Resources/Sounds/\(name).wav"),
                    resourceURL.appendingPathComponent("Sources/KotobaCoreApp/Resources/Sounds/\(name).wav")
                ]
                if let existing = candidates.first(where: { FileManager.default.fileExists(atPath: $0.path) }) {
                    return existing
                }
            }
        }
        return nil
    }
}
#endif

#if os(macOS)
struct WindowStartupConfigurator: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            guard let window = view.window, !context.coordinator.didApply else { return }
            context.coordinator.didApply = true
            window.setFrame(NSScreen.main?.visibleFrame ?? window.frame, display: true)
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    final class Coordinator {
        var didApply = false
    }
}
#endif

struct DataExportDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.data] }
    var data: Data

    init(data: Data = Data()) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

struct PendingFileExport: Identifiable {
    enum Kind {
        case csv(fileName: String, wordCount: Int, fullRestore: Bool)
        case csvTemplate(fileName: String)
        case backup(fileName: String)
    }

    let id = UUID()
    var data: Data
    var contentType: UTType
    var defaultFilename: String
    var kind: Kind
}

enum PendingFileImport: Equatable {
    case csv(CSVImportMode)
    case backupRestore

    var allowedContentTypes: [UTType] {
        switch self {
        case .csv:
            [.commaSeparatedText, .plainText, .text]
        case .backupRestore:
            [.zip, .archive, .data]
        }
    }
}

private extension View {
    @ViewBuilder
    func kotobaCoreWindowConfiguration() -> some View {
        #if os(macOS)
        self
            .frame(minWidth: 980, minHeight: 680)
            .background(WindowStartupConfigurator())
        #else
        self
        #endif
    }

    @ViewBuilder
    func kotobaCoreIOSTypographyTuning() -> some View {
        #if os(iOS)
        self
            .font(.system(size: 15))
            .dynamicTypeSize(.small ... .accessibility1)
        #else
        self
        #endif
    }

    @ViewBuilder
    func kotobaCoreSheetFrame(minWidth: CGFloat, minHeight: CGFloat) -> some View {
        #if os(macOS)
        self.frame(minWidth: minWidth, minHeight: minHeight)
        #else
        self.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        #endif
    }

    @ViewBuilder
    func kotobaCoreEditorFrame() -> some View {
        #if os(macOS)
        self.frame(width: 520)
        #else
        self.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        #endif
    }
}

#if os(iOS)
private struct IOSLargeTapTarget: ViewModifier {
    var minHeight: CGFloat = 48
    var cornerRadius: CGFloat = 12

    func body(content: Content) -> some View {
        content
            .frame(minHeight: minHeight)
            .contentShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}

private struct IOSSessionButtonChrome: ViewModifier {
    let isEnabled: Bool

    func body(content: Content) -> some View {
        content
            .buttonStyle(.plain)
            .frame(maxWidth: .infinity, minHeight: 56)
            .foregroundStyle(isEnabled ? .blue : .secondary)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color(uiColor: .secondarySystemBackground))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(isEnabled ? Color.blue.opacity(0.35) : Color.secondary.opacity(0.16), lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

private struct IOSNextSwipeGesture: ViewModifier {
    let isEnabled: Bool
    let action: () -> Void

    func body(content: Content) -> some View {
        content
            .simultaneousGesture(
                DragGesture(minimumDistance: 88)
                    .onEnded { value in
                        guard isEnabled else { return }
                        let horizontal = value.translation.width
                        let vertical = value.translation.height
                        guard horizontal < -96, abs(horizontal) > abs(vertical) * 1.6 else { return }
                        action()
                    }
            )
    }
}
#endif

private extension View {
    @ViewBuilder
    func iosLargeTapTarget(minHeight: CGFloat = 48, cornerRadius: CGFloat = 12) -> some View {
        #if os(iOS)
        self.modifier(IOSLargeTapTarget(minHeight: minHeight, cornerRadius: cornerRadius))
        #else
        self
        #endif
    }

    @ViewBuilder
    func iosBorderedButtonStyle() -> some View {
        #if os(iOS)
        self.buttonStyle(.bordered)
        #else
        self
        #endif
    }

    @ViewBuilder
    func iosSessionButtonChrome(isEnabled: Bool = true) -> some View {
        #if os(iOS)
        self.modifier(IOSSessionButtonChrome(isEnabled: isEnabled))
        #else
        self
        #endif
    }

    @ViewBuilder
    func iosNextSwipeGesture(isEnabled: Bool, action: @escaping () -> Void) -> some View {
        #if os(iOS)
        self.modifier(IOSNextSwipeGesture(isEnabled: isEnabled, action: action))
        #else
        self
        #endif
    }

    @ViewBuilder
    func iosNavigationBackHidden(_ hidden: Bool) -> some View {
        #if os(iOS)
        self.navigationBarBackButtonHidden(hidden)
        #else
        self
        #endif
    }
}

enum L10n {
    nonisolated(unsafe) private static var languageCode = resolvedLanguageCode(for: .system)
    nonisolated(unsafe) private static var cache: [String: [String: String]] = [:]

    static func setLanguage(_ language: AppLanguage) {
        languageCode = resolvedLanguageCode(for: language)
    }

    static func text(_ key: String) -> String {
        localizedStrings(for: languageCode)[key]
            ?? localizedStrings(for: "en")[key]
            ?? key
    }

    static func format(_ key: String, _ arguments: CVarArg...) -> String {
        String(format: text(key), locale: Locale(identifier: languageCode), arguments: arguments)
    }

    private static func resolvedLanguageCode(for language: AppLanguage) -> String {
        switch language {
        case .system:
            Locale.current.language.languageCode?.identifier == "en" ? "en" : "ru"
        case .ru:
            "ru"
        case .en:
            "en"
        }
    }

    private static func localizedStrings(for languageCode: String) -> [String: String] {
        if let cached = cache[languageCode] {
            return cached
        }
        let loaded = loadStrings(languageCode: languageCode)
        cache[languageCode] = loaded
        return loaded
    }

    private static func loadStrings(languageCode: String) -> [String: String] {
        for bundle in candidateBundles {
            if let url = bundle.url(
                forResource: "Localizable",
                withExtension: "strings",
                subdirectory: nil,
                localization: languageCode
            ), let strings = NSDictionary(contentsOf: url) as? [String: String] {
                return strings
            }
        }
        let sourceURL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("Sources/KotobaCoreApp/Resources/\(languageCode).lproj/Localizable.strings")
        if let strings = NSDictionary(contentsOf: sourceURL) as? [String: String] {
            return strings
        }
        return [:]
    }

    private static var candidateBundles: [Bundle] {
        AppResourceBundles.candidates
    }
}

@main
struct KotobaCoreApp: App {
    @StateObject private var model = AppModel()

    init() {
        #if os(macOS)
        NSWindow.allowsAutomaticWindowTabbing = false
        #endif
        L10n.setLanguage(AppSettings().normalizedForUserInterface.language)
        AnswerSoundPlayer.warmUp()
        AppLog.diagnostic("app.init marker=diagnostics-2026-05-21-1215")
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(model)
                .environment(\.locale, model.settings.language.locale)
                .kotobaCoreWindowConfiguration()
                .kotobaCoreIOSTypographyTuning()
                .task {
                    await Task.yield()
                    try? await Task.sleep(nanoseconds: 150_000_000)
                    await model.load()
                }
                .preferredColorScheme(model.settings.theme.colorScheme)
        }
        #if os(macOS)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button(L10n.text("action.new_word")) { model.showNewWordEditor() }
                .keyboardShortcut("n", modifiers: [.command])
            }
        }
        #endif
    }
}

@MainActor
final class AppModel: ObservableObject {
    @Published var words: [Word] = []
    @Published var sessions: [StudySession] = []
    @Published var answers: [AnswerHistory] = []
    @Published var overrides: [BuiltinWordOverride] = []
    @Published var grammarPoints: [GrammarPoint] = []
    @Published private(set) var hasLoadedGrammarResource = false
    @Published private(set) var grammarFavoriteSuggestions: GrammarFavoriteSuggestionSet?
    @Published var kanjiDetails: [KanjiDetail] = []
    @Published private(set) var hasLoadedKanjiResource = false
    @Published var settings = AppSettings().normalizedForUserInterface
    @Published var selectedSection: AppSection = .study
    @Published var isShowingWordEditor = false
    @Published var editingWord: Word?
    @Published var focusedDictionaryWordID: Word.ID?
    @Published var focusedDictionaryLevel: JLPTLevel?
    @Published var sessionAnswersBox: SessionAnswersBox?
    @Published var csvReportBox: CSVReportBox?
    @Published var pendingCSVImport: PendingCSVImport?
    @Published var backupReportBox: BackupReportBox?
    @Published var pendingBackupRestore: PendingBackupRestore?
    @Published var pendingFileImport: PendingFileImport?
    @Published var pendingFileExport: PendingFileExport?
    @Published var persistedReports: [PersistedReport] = []
    @Published var errorMessage: String?
    @Published private(set) var isLoading = false
    @Published private(set) var isLoaded = false
    @Published private(set) var loadingStatusKey = "loading.starting"

    private(set) var store: SQLiteWordStore?
    let databaseURL: URL
    let reportsURL: URL
    private let scheduler = SRSScheduler()

    init() {
        let supportDirectory = Self.applicationSupportDirectory()
        L10n.setLanguage(AppSettings().normalizedForUserInterface.language)
        databaseURL = supportDirectory
            .appendingPathComponent("KotobaCore.sqlite")
        reportsURL = supportDirectory
            .appendingPathComponent("Reports", isDirectory: true)
            .appendingPathComponent("reports.json")
    }

    func load() async {
        guard !isLoading, !isLoaded else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            let store = try openStoreIfNeeded()
            let loadedSettings = try store.fetchSettings().normalizedForUserInterface
            L10n.setLanguage(loadedSettings.language)
            settings = loadedSettings

            AppLog.loading.info("load.begin database=\(self.databaseURL.path, privacy: .private)")
            AppLog.diagnostic("load.begin marker=diagnostics-2026-05-21-1215 database=\(self.databaseURL.path)")
            loadingStatusKey = "loading.dictionaries"
            AppLog.loading.info("load.step installBundledDictionaryIfNeeded.begin")
            do {
                try installBundledDictionaryIfNeeded(into: store)
            } catch BuiltinDictionaryInstallError.builtinIdentityMismatch(_) {
                // The transaction rolled back; continue with the previously installed cards.
                errorMessage = L10n.text("error.builtin_identity_mismatch")
            }
            AppLog.loading.info("load.step installBundledDictionaryIfNeeded.end")
            loadingStatusKey = "loading.words"
            AppLog.loading.info("load.step words.begin")
            let rawWords = try store.fetchWords()
            let loadedOverrides = try store.fetchOverrides()
            let loadedWords = BuiltinWordOverrideResolver.apply(loadedOverrides, to: rawWords)
            let loadedSessions = try store.fetchSessions()
            let loadedAnswers = try store.fetchAnswers(sessionID: nil)
            let loadedReports = (try? PersistedReportStore(url: reportsURL).load()) ?? []
            AppLog.loading.info("load.step words.end raw=\(rawWords.count, privacy: .private) visible=\(loadedWords.count, privacy: .private) overrides=\(loadedOverrides.count, privacy: .private) sessions=\(loadedSessions.count, privacy: .private) answers=\(loadedAnswers.count, privacy: .private)")

            loadingStatusKey = "loading.ui"
            overrides = loadedOverrides
            words = loadedWords
            sessions = loadedSessions
            answers = loadedAnswers
            persistedReports = loadedReports
            isLoaded = true
            loadSupplementaryResourcesAfterLaunch()
            let activeLevels = loadedSettings.activeLevels.map(\.rawValue).sorted().joined(separator: ",")
            AppLog.loading.info("load.end success selectedSection=\(self.selectedSection.rawValue, privacy: .private) activeLevels=\(activeLevels, privacy: .private)")
            AppLog.diagnostic("load.end selectedSection=\(self.selectedSection.rawValue) activeLevels=\(activeLevels) words=\(loadedWords.count)")
        } catch {
            AppLog.loading.error("load.error \(String(describing: error), privacy: .private)")
            AppLog.diagnostic("load.error \(String(describing: error))")
            errorMessage = String(describing: error)
            isLoaded = true
        }
    }

    private func openStoreIfNeeded() throws -> SQLiteWordStore {
        if let store {
            return store
        }
        try FileManager.default.createDirectory(
            at: databaseURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let openedStore = try SQLiteWordStore(path: databaseURL.path)
        store = openedStore
        return openedStore
    }

    func showNewWordEditor() {
        editingWord = nil
        isShowingWordEditor = true
    }

    func showEditor(for word: Word) {
        editingWord = word
        isShowingWordEditor = true
    }

    func showDictionaryWord(_ wordID: Word.ID) {
        focusedDictionaryWordID = wordID
        selectedSection = .dictionary
    }

    func showDictionaryLevel(_ level: JLPTLevel) {
        focusedDictionaryLevel = level
        selectedSection = .dictionary
    }

    func showSessionAnswers(_ session: StudySession) {
        guard let store else { return }
        do {
            sessionAnswersBox = SessionAnswersBox(session: session, answers: try store.fetchAnswers(sessionID: session.id))
        } catch {
            errorMessage = String(describing: error)
        }
    }

    func addWord(_ draft: WordDraft) {
        saveWord(draft, existing: nil)
    }

    func saveWord(_ draft: WordDraft, existing: Word?) {
        guard let store else { return }
        do {
            let now = Date()
            let parsedTags = draft.tags.split(separator: ";").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            let translationEN = draft.translationEN.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? draft.translation : draft.translationEN
            let definitionEN = draft.definitionEN.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? draft.definition : draft.definitionEN
            let exampleEN = draft.exampleEN.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? draft.exampleRU : draft.exampleEN
            let word: Word
            if var existing {
                if !existing.isUserAdded {
                    var validationWord = existing
                    validationWord.wordHiragana = draft.hiragana
                    validationWord.translationRU = draft.translation
                    validationWord.translationEN = translationEN
                    validationWord.definitionRU = draft.definition
                    validationWord.definitionEN = definitionEN
                    validationWord.partOfSpeech = draft.partOfSpeech
                    validationWord.exampleJP = draft.exampleJP
                    validationWord.exampleRU = draft.exampleRU
                    validationWord.exampleEN = exampleEN
                    validationWord.tags = parsedTags
                    let issues = WordValidator.validate(validationWord)
                    guard issues.isEmpty else {
                        errorMessage = issues.map(\.message).joined(separator: "\n")
                        return
                    }
                    try store.upsertOverride(BuiltinWordOverride(
                        builtinWordID: existing.id,
                        wordHiragana: draft.hiragana,
                        translationRU: draft.translation,
                        translationEN: translationEN,
                        definitionRU: draft.definition,
                        definitionEN: definitionEN,
                        partOfSpeech: draft.partOfSpeech,
                        exampleJP: draft.exampleJP,
                        exampleRU: draft.exampleRU,
                        exampleEN: exampleEN,
                        tags: parsedTags,
                        isArchived: existing.isArchived,
                        createdAt: overrides.first(where: { $0.builtinWordID == existing.id })?.createdAt ?? now,
                        updatedAt: now
                    ))
                    try reloadWords()
                    isShowingWordEditor = false
                    editingWord = nil
                    return
                }
                existing.wordKanji = draft.kanji
                existing.wordHiragana = draft.hiragana
                existing.translationRU = draft.translation
                existing.translationEN = translationEN
                existing.definitionRU = draft.definition
                existing.definitionEN = definitionEN
                existing.level = draft.level
                existing.partOfSpeech = draft.partOfSpeech
                existing.exampleJP = draft.exampleJP
                existing.exampleRU = draft.exampleRU
                existing.exampleEN = exampleEN
                existing.tags = parsedTags
                existing.cardType = draft.cardType
                existing.updatedAt = now
                word = existing
            } else {
                word = Word(
                    wordKanji: draft.kanji,
                    wordHiragana: draft.hiragana,
                    translationRU: draft.translation,
                    translationEN: translationEN,
                    definitionRU: draft.definition,
                    definitionEN: definitionEN,
                    level: draft.level,
                    partOfSpeech: draft.partOfSpeech,
                    exampleJP: draft.exampleJP,
                    exampleRU: draft.exampleRU,
                    exampleEN: exampleEN,
                    tags: parsedTags,
                    cardType: draft.cardType,
                    isUserAdded: true,
                    source: .userUI,
                    createdAt: now,
                    updatedAt: now
                )
            }
            let issues = WordValidator.validate(word)
            guard issues.isEmpty else {
                errorMessage = issues.map(\.message).joined(separator: "\n")
                return
            }
            try store.upsertWord(word)
            try reloadWords()
            isShowingWordEditor = false
            editingWord = nil
        } catch {
            errorMessage = String(describing: error)
        }
    }

    func resetOverride(for word: Word) {
        guard let store else { return }
        do {
            try store.deleteOverride(builtinWordID: word.id)
            try reloadWords()
            isShowingWordEditor = false
            editingWord = nil
        } catch {
            errorMessage = String(describing: error)
        }
    }

    func resetOverrides(for wordIDs: Set<Word.ID>) {
        guard let store else { return }
        do {
            for wordID in wordIDs {
                try store.deleteOverride(builtinWordID: wordID)
            }
            try reloadWords()
        } catch {
            errorMessage = String(describing: error)
        }
    }

    func createBackup() {
        guard let store else { return }
        do {
            _ = store
            let backupURL = try BackupService().createBackup(
                databasePath: databaseURL.path,
                destinationDirectory: databaseURL.deletingLastPathComponent().appendingPathComponent("Backups", isDirectory: true),
                appVersion: "1.0",
                schemaVersion: SQLiteWordStore.currentSchemaVersion
            )
            appendPersistedReport(.backupCreated(fileName: backupURL.lastPathComponent, createdAt: Date()))
            errorMessage = "Backup created: \(backupURL.lastPathComponent)"
            #if os(iOS)
            pendingFileExport = PendingFileExport(
                data: try Data(contentsOf: backupURL),
                contentType: .zip,
                defaultFilename: backupURL.lastPathComponent,
                kind: .backup(fileName: backupURL.lastPathComponent)
            )
            #endif
        } catch {
            errorMessage = String(describing: error)
        }
    }

    func previewBackupRestore() {
        #if os(macOS)
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.zip]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let archiveURL = panel.url else { return }

        do {
            let inspection = try BackupService().inspectBackupArchive(
                archiveURL: archiveURL,
                currentSchemaVersion: SQLiteWordStore.currentSchemaVersion
            )
            let currentWords = try store?.fetchWords() ?? words
            let currentSessions = try store?.fetchSessions() ?? sessions
            let currentAnswers = try store?.fetchAnswers(sessionID: nil) ?? []
            let currentInspection = CurrentDatabaseInspection(
                wordCount: currentWords.count,
                sessionCount: currentSessions.count,
                answerCount: currentAnswers.count,
                wordIDs: Set(currentWords.map(\.id)),
                sessionIDs: Set(currentSessions.map(\.id)),
                answerIDs: Set(currentAnswers.map(\.id))
            )
            let pending = PendingBackupRestore(archiveURL: archiveURL, inspection: inspection, currentInspection: currentInspection)
            pendingBackupRestore = pending
            backupReportBox = BackupReportBox(preview: pending)
            appendPersistedReport(.backupPreview(pending))
        } catch {
            pendingBackupRestore = nil
            errorMessage = String(describing: error)
        }
        #else
        pendingFileImport = .backupRestore
        #endif
    }

    func confirmBackupRestore() {
        guard let pendingBackupRestore else { return }

        do {
            store = nil
            let report = try BackupService().restoreBackup(
                archiveURL: pendingBackupRestore.archiveURL,
                currentDatabasePath: databaseURL.path,
                safetyBackupDirectory: databaseURL.deletingLastPathComponent().appendingPathComponent("Backups", isDirectory: true),
                appVersion: "1.0",
                currentSchemaVersion: SQLiteWordStore.currentSchemaVersion
            )
            store = try SQLiteWordStore(path: databaseURL.path)
            try reloadWords()
            sessions = try store?.fetchSessions() ?? []
            answers = try store?.fetchAnswers(sessionID: nil) ?? []
            let restoredSettings = (try store?.fetchSettings() ?? AppSettings()).normalizedForUserInterface
            L10n.setLanguage(restoredSettings.language)
            settings = restoredSettings
            self.pendingBackupRestore = nil
            backupReportBox = BackupReportBox(restored: report)
            appendPersistedReport(.backupRestored(report))
        } catch {
            do {
                store = try SQLiteWordStore(path: databaseURL.path)
                try reloadWords()
            } catch {
                errorMessage = "Restore failed and database reopen failed: \(error)"
                return
            }
            errorMessage = String(describing: error)
        }
    }

    func cancelBackupRestore() {
        pendingBackupRestore = nil
        backupReportBox = nil
    }

    #if DEBUG
    func insertDevSeedData() {
        guard let store else { return }
        do {
            let existingKeys = Set(words.map { "\($0.wordKanji)|\($0.wordHiragana)|\($0.translationRU)" })
            for word in DevSeedFactory.sampleWords() {
                let key = "\(word.wordKanji)|\(word.wordHiragana)|\(word.translationRU)"
                if !existingKeys.contains(key) {
                    try store.upsertWord(word)
                }
            }
            try reloadWords()
        } catch {
            errorMessage = String(describing: error)
        }
    }
    #endif

    func exportCSV(fullRestore: Bool) {
        #if os(macOS)
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.nameFieldStringValue = fullRestore ? "KotobaCore_Full_Restore.csv" : "KotobaCore_User_Words.csv"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let exportedWords = fullRestore ? words : words.filter(\.isUserAdded)
            try CSVWordCodec.export(words: exportedWords).write(to: url, atomically: true, encoding: .utf8)
            appendPersistedReport(.csvExport(
                fileName: url.lastPathComponent,
                wordCount: exportedWords.count,
                fullRestore: fullRestore
            ))
            errorMessage = "CSV exported: \(url.lastPathComponent)"
        } catch {
            errorMessage = String(describing: error)
        }
        #else
        do {
            let exportedWords = fullRestore ? words : words.filter(\.isUserAdded)
            let fileName = fullRestore ? "KotobaCore_Full_Restore.csv" : "KotobaCore_User_Words.csv"
            pendingFileExport = PendingFileExport(
                data: Data(CSVWordCodec.export(words: exportedWords).utf8),
                contentType: .commaSeparatedText,
                defaultFilename: fileName,
                kind: .csv(fileName: fileName, wordCount: exportedWords.count, fullRestore: fullRestore)
            )
        }
        #endif
    }

    func exportCSVTemplate() {
        #if os(macOS)
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.nameFieldStringValue = "KotobaCore_Template.csv"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try CSVWordCodec.template().write(to: url, atomically: true, encoding: .utf8)
            appendPersistedReport(.csvTemplate(fileName: url.lastPathComponent))
            errorMessage = "CSV template exported: \(url.lastPathComponent)"
        } catch {
            errorMessage = String(describing: error)
        }
        #else
        pendingFileExport = PendingFileExport(
            data: Data(CSVWordCodec.template().utf8),
            contentType: .commaSeparatedText,
            defaultFilename: "KotobaCore_Template.csv",
            kind: .csvTemplate(fileName: "KotobaCore_Template.csv")
        )
        #endif
    }

    func previewCSVImport() {
        chooseCSVForPreview(mode: .userImport)
    }

    func previewFullRestoreCSVImport() {
        chooseCSVForPreview(mode: .fullRestore)
    }

    func confirmPendingCSVImport() {
        guard let pendingCSVImport else { return }
        importCSV(pendingCSVImport.csv, dryRun: false, mode: pendingCSVImport.mode)
        self.pendingCSVImport = nil
    }

    func cancelPendingCSVImport() {
        pendingCSVImport = nil
        csvReportBox = nil
    }

    func handleFileImportResult(_ result: Result<[URL], Error>) {
        guard let request = pendingFileImport else { return }
        pendingFileImport = nil
        do {
            guard let url = try result.get().first else { return }
            let didStartAccess = url.startAccessingSecurityScopedResource()
            defer {
                if didStartAccess {
                    url.stopAccessingSecurityScopedResource()
                }
            }
            switch request {
            case .csv(let mode):
                try previewCSVImport(url: url, mode: mode)
            case .backupRestore:
                try previewBackupRestore(url: url)
            }
        } catch {
            pendingCSVImport = nil
            pendingBackupRestore = nil
            errorMessage = String(describing: error)
        }
    }

    func handleFileExportResult(_ result: Result<URL, Error>) {
        guard let export = pendingFileExport else { return }
        pendingFileExport = nil
        switch result {
        case .success(let url):
            switch export.kind {
            case .csv(_, let wordCount, let fullRestore):
                appendPersistedReport(.csvExport(
                    fileName: url.lastPathComponent,
                    wordCount: wordCount,
                    fullRestore: fullRestore
                ))
                errorMessage = "CSV exported: \(url.lastPathComponent)"
            case .csvTemplate:
                appendPersistedReport(.csvTemplate(fileName: url.lastPathComponent))
                errorMessage = "CSV template exported: \(url.lastPathComponent)"
            case .backup:
                errorMessage = "Backup exported: \(url.lastPathComponent)"
            }
        case .failure(let error):
            errorMessage = String(describing: error)
        }
    }

    func saveSettings() {
        guard let store else { return }
        do {
            let normalizedSettings = settings.normalizedForUserInterface
            let saved = try SettingsMutation.savePreferences(normalizedSettings, repository: store)
            settings = saved
            L10n.setLanguage(saved.language)
        } catch {
            errorMessage = String(describing: error)
        }
    }

    func toggleFavoriteGrammar(_ id: String) {
        guard let store else { return }
        do {
            settings = try SettingsMutation.toggleGrammarFavorite(id, repository: store)
        } catch {
            errorMessage = String(describing: error)
        }
    }

    func setLevel(_ level: JLPTLevel, isActive: Bool) {
        if isActive {
            settings.activeLevels.insert(level)
        } else {
            settings.activeLevels.remove(level)
        }
        saveSettings()
    }

    func resetAllProgress() {
        updateWords(WordBulkOperations.resetProgress(words: words, now: Date()))
    }

    func resetApplicationToOnboarding() {
        guard let store else { return }
        do {
            try store.resetApplicationData(now: Date())
            try installBundledDictionaryIfNeeded(into: store, force: true)
            let resetSettings = AppSettings().normalizedForUserInterface
            L10n.setLanguage(resetSettings.language)
            settings = resetSettings
            sessions = []
            answers = []
            persistedReports = []
            try? PersistedReportStore(url: reportsURL).save([])
            try reloadWords()
            selectedSection = .study
        } catch {
            errorMessage = String(describing: error)
        }
    }

    func completeOnboarding(level: JLPTLevel) {
        let activeLevels = JLPTLevel.allCases.filter { $0.rank >= level.rank }
        settings.activeLevels = Set(activeLevels)
        settings.onboardingLevel = level
        settings.onboardingCompleted = true
        saveSettings()
    }

    func markFirstDueAnswer(correct: Bool) {
        guard let store, let word = words.first(where: {
            !$0.isArchived &&
            settings.activeLevels.contains($0.level) &&
            $0.isDue(at: Date())
        }) else { return }
        do {
            let now = Date()
            let baseWord = try store.fetchWord(id: word.id) ?? word
            let reviewed = scheduler.reviewed(baseWord, grade: correct ? .correct : .wrong, now: now)
            try store.upsertWord(reviewed)
            let session = StudySession(
                startedAt: now,
                finishedAt: now,
                mode: .mix,
                studyTaskMode: .dueToday,
                direction: settings.defaultDirection,
                requestedSize: 1,
                totalQuestions: 1,
                correctAnswers: correct ? 1 : 0,
                wrongAnswers: correct ? 0 : 1
            )
            try store.saveSession(session)
            let answer = AnswerHistory(
                sessionID: session.id,
                wordID: word.id,
                selectedAnswer: correct ? AnswerOptionGenerator.studyTranslation(from: word.localizedTranslation(for: settings.language)) : "",
                correctAnswer: AnswerOptionGenerator.studyTranslation(from: word.localizedTranslation(for: settings.language)),
                isCorrect: correct,
                answeredAt: now,
                direction: settings.defaultDirection,
                reviewRating: correct ? .good : .again
            )
            try store.saveAnswer(answer)
            try reloadWords()
            sessions = try store.fetchSessions()
            answers = try store.fetchAnswers(sessionID: nil)
        } catch {
            errorMessage = String(describing: error)
        }
    }

    func recordSessionAnswer(
        session: StudySession,
        word: Word,
        selectedAnswer: String,
        correctAnswer: String,
        isCorrect: Bool,
        reviewRating: ReviewRating,
        responseTimeMS: Int? = nil
    ) {
        guard let store else { return }
        do {
            #if !os(iOS)
            AppLog.persistence.info("recordSessionAnswer.begin session=\(session.id.uuidString, privacy: .private) word=\(word.id.uuidString, privacy: .private) kanji=\(word.wordKanji, privacy: .private) cardType=\(word.cardType.rawValue, privacy: .private) direction=\(session.direction.rawValue, privacy: .private) correct=\(isCorrect, privacy: .private) rating=\(reviewRating.rawValue, privacy: .private)")
            #endif
            AppLog.diagnostic("recordSessionAnswer.begin session=\(session.id.uuidString) word=\(word.id.uuidString) kanji=\(word.wordKanji) cardType=\(word.cardType.rawValue) correct=\(isCorrect) rating=\(reviewRating.rawValue)")
            let now = Date()
            let baseWord = try store.fetchWord(id: word.id) ?? word
            let reviewed = scheduler.reviewed(baseWord, rating: reviewRating, now: now)
            try store.upsertWord(reviewed)
            applyReviewProgress(from: reviewed)
            try store.saveSession(session)
            let answer = AnswerHistory(
                sessionID: session.id,
                wordID: word.id,
                selectedAnswer: selectedAnswer,
                correctAnswer: correctAnswer,
                isCorrect: isCorrect,
                answeredAt: now,
                responseTimeMS: responseTimeMS,
                direction: session.direction,
                reviewRating: reviewRating
            )
            try store.saveAnswer(answer)
            answers.append(answer)
            #if !os(iOS)
            AppLog.persistence.info("recordSessionAnswer.end session=\(session.id.uuidString, privacy: .private) word=\(word.id.uuidString, privacy: .private) status=\(reviewed.status.rawValue, privacy: .private) interval=\(reviewed.intervalDays, privacy: .private)")
            #endif
            AppLog.diagnostic("recordSessionAnswer.end session=\(session.id.uuidString) word=\(word.id.uuidString) status=\(reviewed.status.rawValue) interval=\(reviewed.intervalDays)")
        } catch {
            #if !os(iOS)
            AppLog.persistence.error("recordSessionAnswer.error session=\(session.id.uuidString, privacy: .private) word=\(word.id.uuidString, privacy: .private) error=\(String(describing: error), privacy: .private)")
            #endif
            AppLog.diagnostic("recordSessionAnswer.error session=\(session.id.uuidString) word=\(word.id.uuidString) error=\(String(describing: error))")
            errorMessage = String(describing: error)
        }
    }

    private func applyReviewProgress(from reviewed: Word) {
        guard let index = words.firstIndex(where: { $0.id == reviewed.id }) else { return }
        words[index].status = reviewed.status
        words[index].reviewCount = reviewed.reviewCount
        words[index].correctCount = reviewed.correctCount
        words[index].wrongCount = reviewed.wrongCount
        words[index].lastReviewedAt = reviewed.lastReviewedAt
        words[index].nextReviewAt = reviewed.nextReviewAt
        words[index].easeFactor = reviewed.easeFactor
        words[index].intervalDays = reviewed.intervalDays
        words[index].lastIntervalDays = reviewed.lastIntervalDays
        words[index].lapses = reviewed.lapses
        words[index].streak = reviewed.streak
        words[index].updatedAt = reviewed.updatedAt
    }

    func saveSession(_ session: StudySession) {
        guard let store else { return }
        do {
            #if !os(iOS)
            AppLog.persistence.info("saveSession.begin session=\(session.id.uuidString, privacy: .private) abandoned=\(session.wasAbandoned, privacy: .private) total=\(session.totalQuestions, privacy: .private) correct=\(session.correctAnswers, privacy: .private) wrong=\(session.wrongAnswers, privacy: .private)")
            #endif
            AppLog.diagnostic("saveSession.begin session=\(session.id.uuidString) abandoned=\(session.wasAbandoned) total=\(session.totalQuestions) correct=\(session.correctAnswers) wrong=\(session.wrongAnswers)")
            try store.saveSession(session)
            #if !os(iOS)
            AppLog.persistence.info("saveSession.end session=\(session.id.uuidString, privacy: .private)")
            #endif
            AppLog.diagnostic("saveSession.end session=\(session.id.uuidString)")
        } catch {
            #if !os(iOS)
            AppLog.persistence.error("saveSession.error session=\(session.id.uuidString, privacy: .private) error=\(String(describing: error), privacy: .private)")
            #endif
            AppLog.diagnostic("saveSession.error session=\(session.id.uuidString) error=\(String(describing: error))")
            errorMessage = String(describing: error)
        }
    }

    func updateWords(_ updatedWords: [Word]) {
        guard let store else { return }
        do {
            for word in updatedWords {
                if word.source == .builtin, !word.isUserAdded {
                    let existingOverride = try store.fetchOverride(builtinWordID: word.id)
                    try store.upsertOverride(BuiltinWordOverride(
                        id: existingOverride?.id ?? UUID(),
                        builtinWordID: word.id,
                        wordHiragana: existingOverride?.wordHiragana,
                        translationRU: existingOverride?.translationRU,
                        translationEN: existingOverride?.translationEN,
                        definitionRU: existingOverride?.definitionRU,
                        definitionEN: existingOverride?.definitionEN,
                        partOfSpeech: existingOverride?.partOfSpeech,
                        exampleJP: existingOverride?.exampleJP,
                        exampleRU: existingOverride?.exampleRU,
                        exampleEN: existingOverride?.exampleEN,
                        tags: word.tags,
                        isArchived: word.isArchived,
                        createdAt: existingOverride?.createdAt ?? Date(),
                        updatedAt: Date()
                    ))
                    var baseWord = try store.fetchWord(id: word.id) ?? word
                    baseWord.status = word.status
                    baseWord.reviewCount = word.reviewCount
                    baseWord.correctCount = word.correctCount
                    baseWord.wrongCount = word.wrongCount
                    baseWord.lastReviewedAt = word.lastReviewedAt
                    baseWord.nextReviewAt = word.nextReviewAt
                    baseWord.easeFactor = word.easeFactor
                    baseWord.intervalDays = word.intervalDays
                    baseWord.lastIntervalDays = word.lastIntervalDays
                    baseWord.lapses = word.lapses
                    baseWord.streak = word.streak
                    baseWord.updatedAt = word.updatedAt
                    try store.upsertWord(baseWord)
                } else {
                    try store.upsertWord(word)
                }
            }
            try reloadWords()
        } catch {
            errorMessage = String(describing: error)
        }
    }

    private func chooseCSVForPreview(mode: CSVImportMode) {
        #if os(macOS)
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.commaSeparatedText, .plainText]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }

        do {
            try previewCSVImport(url: url, mode: mode)
        } catch {
            pendingCSVImport = nil
            errorMessage = String(describing: error)
        }
        #else
        pendingFileImport = .csv(mode)
        #endif
    }

    private func previewCSVImport(url: URL, mode: CSVImportMode) throws {
        let csv = try String(contentsOf: url, encoding: .utf8)
        pendingCSVImport = PendingCSVImport(sourceURL: url, csv: csv, mode: mode)
        importCSV(csv, dryRun: true, mode: mode)
    }

    private func previewBackupRestore(url: URL) throws {
        let archiveURL = try stagedImportURL(for: url, preferredExtension: "zip")
        let inspection = try BackupService().inspectBackupArchive(
            archiveURL: archiveURL,
            currentSchemaVersion: SQLiteWordStore.currentSchemaVersion
        )
        let currentWords = try store?.fetchWords() ?? words
        let currentSessions = try store?.fetchSessions() ?? sessions
        let currentAnswers = try store?.fetchAnswers(sessionID: nil) ?? []
        let currentInspection = CurrentDatabaseInspection(
            wordCount: currentWords.count,
            sessionCount: currentSessions.count,
            answerCount: currentAnswers.count,
            wordIDs: Set(currentWords.map(\.id)),
            sessionIDs: Set(currentSessions.map(\.id)),
            answerIDs: Set(currentAnswers.map(\.id))
        )
        let pending = PendingBackupRestore(archiveURL: archiveURL, inspection: inspection, currentInspection: currentInspection)
        pendingBackupRestore = pending
        backupReportBox = BackupReportBox(preview: pending)
        appendPersistedReport(.backupPreview(pending))
    }

    private func stagedImportURL(for sourceURL: URL, preferredExtension: String) throws -> URL {
        let directory = databaseURL
            .deletingLastPathComponent()
            .appendingPathComponent("Incoming", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let baseName = sourceURL.deletingPathExtension().lastPathComponent.isEmpty ? "import" : sourceURL.deletingPathExtension().lastPathComponent
        let fileExtension = sourceURL.pathExtension.isEmpty ? preferredExtension : sourceURL.pathExtension
        let destination = directory
            .appendingPathComponent("\(baseName)-\(UUID().uuidString)")
            .appendingPathExtension(fileExtension)
        if FileManager.default.fileExists(atPath: destination.path) {
            try FileManager.default.removeItem(at: destination)
        }
        try FileManager.default.copyItem(at: sourceURL, to: destination)
        return destination
    }

    private func importCSV(_ csv: String, dryRun: Bool, mode: CSVImportMode) {
        guard let store else { return }
        do {
            let service = CSVImportService(repository: store) { [databaseURL] in
                try BackupService().createBackup(
                    databasePath: databaseURL.path,
                    destinationDirectory: databaseURL.deletingLastPathComponent().appendingPathComponent("Backups", isDirectory: true),
                    appVersion: "1.0",
                    schemaVersion: SQLiteWordStore.currentSchemaVersion
                )
            }
            let report = try service.importCSV(csv, dryRun: dryRun, mode: mode)
            csvReportBox = CSVReportBox(report: report)
            appendPersistedReport(.csv(report, mode: mode, fileName: pendingCSVImport?.sourceURL.lastPathComponent))
            if !dryRun {
                try reloadWords()
            }
        } catch {
            errorMessage = String(describing: error)
        }
    }

    private func reloadWords() throws {
        guard let store else {
            words = []
            overrides = []
            return
        }
        let rawWords = try store.fetchWords()
        overrides = try store.fetchOverrides()
        words = BuiltinWordOverrideResolver.apply(overrides, to: rawWords)
    }

    private func installBundledDictionaryIfNeeded(into store: SQLiteWordStore, force: Bool = false) throws {
        guard let url = Self.resourceURL(
            forResource: "builtin_dictionary",
            withExtension: "json",
            subdirectory: "BuiltinDictionaries"
        ) ?? Self.resourceURL(
            forResource: "builtin_dictionary",
            withExtension: "json",
            subdirectory: nil
        ) else {
            return
        }
        guard let kanjiURL = Self.resourceURL(forResource: "kanji_cards", withExtension: "json", subdirectory: "Kanji")
            ?? Self.resourceURL(forResource: "kanji_cards", withExtension: "json", subdirectory: nil) else {
            throw NSError(domain: "KotobaCore.BuiltinDictionary", code: 1, userInfo: [
                NSLocalizedDescriptionKey: NSLocalizedString("error.builtin_kanji_missing", comment: "Missing bundled kanji cards")
            ])
        }
        let bundledVersion = try Self.combinedBundledDictionaryVersion(vocabularyURL: url, kanjiURL: kanjiURL)
        if !force, let bundledVersion, try store.builtinDictionaryVersion() == bundledVersion {
            return
        }

        let data = try Data(contentsOf: url)
        var payload = try BuiltinDictionaryLoader.loadPayload(from: data, exactCountPerLevel: true)
        let kanjiData = try Data(contentsOf: kanjiURL)
        let kanjiPayload = try BuiltinDictionaryLoader.loadPayload(from: kanjiData, requiredCountPerLevel: 1)
        payload = BuiltinDictionaryPayload(
            dictionaryVersion: "\(payload.dictionaryVersion)+\(kanjiPayload.dictionaryVersion)",
            createdAt: max(payload.createdAt, kanjiPayload.createdAt),
            words: payload.words + kanjiPayload.words
        )
        _ = try BuiltinDictionaryInstaller.install(payload: payload, into: store, force: force)
    }

    nonisolated private static func combinedBundledDictionaryVersion(vocabularyURL: URL, kanjiURL: URL?) throws -> String? {
        guard let vocabularyVersion = try dictionaryVersionHeader(at: vocabularyURL) else { return nil }
        guard let kanjiURL else { return vocabularyVersion }
        guard let kanjiVersion = try dictionaryVersionHeader(at: kanjiURL) else { return nil }
        return "\(vocabularyVersion)+\(kanjiVersion)"
    }

    nonisolated private static func dictionaryVersionHeader(at url: URL) throws -> String? {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let data = try handle.read(upToCount: 8192) ?? Data()
        guard let text = String(data: data, encoding: .utf8),
              let keyRange = text.range(of: "\"dictionaryVersion\""),
              let colonRange = text[keyRange.upperBound...].range(of: ":"),
              let openingQuote = text[colonRange.upperBound...].firstIndex(of: "\"") else {
            return nil
        }
        let valueStart = text.index(after: openingQuote)
        guard let closingQuote = text[valueStart...].firstIndex(of: "\"") else {
            return nil
        }
        return String(text[valueStart..<closingQuote])
    }

    private func loadKanjiDetails() throws {
        kanjiDetails = try Self.loadKanjiDetailsPayload()
        hasLoadedKanjiResource = true
    }

    nonisolated private static func loadKanjiDetailsPayload() throws -> [KanjiDetail] {
        guard let url = Self.resourceURL(
            forResource: "kanji_details",
            withExtension: "json",
            subdirectory: "Kanji"
        ) ?? Self.resourceURL(
            forResource: "kanji_details",
            withExtension: "json",
            subdirectory: nil
        ) else {
            return []
        }
        let data = try Data(contentsOf: url)
        let decoder = JSONDecoder()
        return try decoder.decode(KanjiDetailsPayload.self, from: data).details
    }

    func kanjiDetail(for word: Word) -> KanjiDetail? {
        guard word.cardType == .kanji else { return nil }
        if let detail = kanjiDetails.first(where: { $0.kanji == word.wordKanji }) {
            return detail
        }
        guard hasLoadedKanjiResource, word.source == .builtin, !word.isUserAdded else { return nil }
        return KanjiDetail(retainedWord: word)
    }

    var referenceKanjiDetails: [KanjiDetail] {
        guard hasLoadedKanjiResource else { return kanjiDetails }
        let existing = Set(kanjiDetails.map(\.kanji))
        return kanjiDetails + RetainedKanjiSelector.missingDetails(words: words, referenceCharacters: existing)
            .map { KanjiDetail(retainedWord: $0) }
    }

    nonisolated private static func loadGrammarPointsPayload() throws -> (points: [GrammarPoint], suggestions: GrammarFavoriteSuggestionSet?, invalidSuggestions: Bool) {
        guard let url = Self.resourceURL(
            forResource: "grammar_points",
            withExtension: "json",
            subdirectory: "Grammar"
        ) ?? Self.resourceURL(
            forResource: "grammar_points",
            withExtension: "json",
            subdirectory: nil
        ) else {
            return ([], nil, false)
        }
        let data = try Data(contentsOf: url)
        let payload = try GrammarResourceLoader.decode(data)
        guard let suggestionsURL = Self.resourceURL(
            forResource: "grammar_favorite_preview", withExtension: "json", subdirectory: "Grammar"
        ) ?? Self.resourceURL(
            forResource: "grammar_favorite_preview", withExtension: "json", subdirectory: nil
        ) else {
            return (payload.points, nil, false)
        }
        do {
            let suggestionsData = try Data(contentsOf: suggestionsURL)
            let suggestions = try JSONDecoder().decode(GrammarFavoriteSuggestionSet.self, from: suggestionsData)
            _ = try GrammarFavoriteSelection.verifyCandidate(suggestions: suggestions, candidateData: data)
            return (payload.points, suggestions, false)
        } catch {
            return (payload.points, nil, true)
        }
    }

    private func loadSupplementaryResourcesAfterLaunch() {
        Task.detached { [weak self] in
            do {
                AppLog.loading.info("load.step supplementary.begin")
                let loadedGrammar = try Self.loadGrammarPointsPayload()
                let loadedKanjiDetails = try Self.loadKanjiDetailsPayload()
                await MainActor.run { [weak self] in
                    self?.grammarPoints = loadedGrammar.points
                    self?.grammarFavoriteSuggestions = loadedGrammar.suggestions
                    self?.hasLoadedGrammarResource = true
                    self?.kanjiDetails = loadedKanjiDetails
                    self?.hasLoadedKanjiResource = true
                    if loadedGrammar.invalidSuggestions {
                        self?.errorMessage = L10n.text("grammar.favorite_suggestions_invalid")
                    }
                    AppLog.loading.info("load.step supplementary.end grammar=\(loadedGrammar.points.count, privacy: .private) kanjiDetails=\(loadedKanjiDetails.count, privacy: .private)")
                }
            } catch {
                await MainActor.run { [weak self] in
                    self?.errorMessage = String(describing: error)
                    self?.hasLoadedKanjiResource = true
                    AppLog.loading.error("load.step supplementary.error \(String(describing: error), privacy: .private)")
                }
            }
        }
    }

    nonisolated fileprivate static func resourceURL(forResource name: String, withExtension ext: String, subdirectory: String?) -> URL? {
        for bundle in candidateResourceBundles {
            if let url = bundle.url(forResource: name, withExtension: ext, subdirectory: subdirectory) {
                return url
            }
        }
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        if let subdirectory {
            let url = root
                .appendingPathComponent("Sources/KotobaCoreApp/Resources")
                .appendingPathComponent(subdirectory)
                .appendingPathComponent("\(name).\(ext)")
            if FileManager.default.fileExists(atPath: url.path) {
                return url
            }
        }
        let flatURL = root
            .appendingPathComponent("Sources/KotobaCoreApp/Resources")
            .appendingPathComponent("\(name).\(ext)")
        return FileManager.default.fileExists(atPath: flatURL.path) ? flatURL : nil
    }

    nonisolated private static var candidateResourceBundles: [Bundle] {
        AppResourceBundles.candidates
    }

    private static func applicationSupportDirectory() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("KotobaCore", isDirectory: true)
    }

    func clearPersistedReports() {
        do {
            persistedReports = []
            try PersistedReportStore(url: reportsURL).save([])
        } catch {
            errorMessage = String(describing: error)
        }
    }

    private func appendPersistedReport(_ report: PersistedReport) {
        do {
            var reports = persistedReports
            reports.insert(report, at: 0)
            if reports.count > 50 {
                reports = Array(reports.prefix(50))
            }
            try PersistedReportStore(url: reportsURL).save(reports)
            persistedReports = reports
        } catch {
            errorMessage = String(describing: error)
        }
    }
}

struct KanjiDetailsPayload: Codable {
    var version: String
    var generatedAt: String
    var details: [KanjiDetail]
}

struct KanjiDetail: Identifiable, Codable, Equatable {
    var id: String
    var kanji: String
    var level: JLPTLevel
    var meaningRU: String
    var meaningEN: String
    var rawMeaningEN: String
    var readings: [String]
    var onyomi: [String]
    var kunyomi: [String]
    var nanori: [String]
    var strokeCount: Int?
    var radicalNumber: Int?
    var radicalNameRU: String?
    var radicalNameEN: String?
    var frequency: Int?
    var usedIn: Int?
    var componentIn: Int?
    var examples: [KanjiExample]
    var isRetainedLocalCard = false

    enum CodingKeys: String, CodingKey {
        case id
        case kanji
        case level
        case meaningRU = "meaning_ru"
        case meaningEN = "meaning_en"
        case rawMeaningEN = "raw_meaning_en"
        case readings
        case onyomi
        case kunyomi
        case nanori
        case strokeCount = "stroke_count"
        case radicalNumber = "radical_number"
        case radicalNameRU = "radical_name_ru"
        case radicalNameEN = "radical_name_en"
        case frequency
        case usedIn = "used_in"
        case componentIn = "component_in"
        case examples
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        kanji = try container.decode(String.self, forKey: .kanji)
        level = try container.decode(JLPTLevel.self, forKey: .level)
        meaningRU = try container.decode(String.self, forKey: .meaningRU)
        let decodedRawMeaningEN = try container.decodeIfPresent(String.self, forKey: .rawMeaningEN) ?? ""
        meaningEN = try container.decodeIfPresent(String.self, forKey: .meaningEN) ?? decodedRawMeaningEN
        rawMeaningEN = try container.decodeIfPresent(String.self, forKey: .rawMeaningEN) ?? ""
        readings = try container.decodeIfPresent([String].self, forKey: .readings) ?? []
        onyomi = try container.decodeIfPresent([String].self, forKey: .onyomi) ?? []
        kunyomi = try container.decodeIfPresent([String].self, forKey: .kunyomi) ?? []
        nanori = try container.decodeIfPresent([String].self, forKey: .nanori) ?? []
        strokeCount = try container.decodeIfPresent(Int.self, forKey: .strokeCount)
        radicalNumber = try container.decodeIfPresent(Int.self, forKey: .radicalNumber)
        radicalNameRU = try container.decodeIfPresent(String.self, forKey: .radicalNameRU)
        radicalNameEN = try container.decodeIfPresent(String.self, forKey: .radicalNameEN)
        frequency = try container.decodeIfPresent(Int.self, forKey: .frequency)
        usedIn = try container.decodeIfPresent(Int.self, forKey: .usedIn)
        componentIn = try container.decodeIfPresent(Int.self, forKey: .componentIn)
        examples = try container.decodeIfPresent([KanjiExample].self, forKey: .examples) ?? []
    }

    init(retainedWord word: Word) {
        id = "local-\(word.id.uuidString)"
        kanji = word.wordKanji
        level = word.level
        meaningRU = word.translationRU
        meaningEN = word.translationEN.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? word.translationRU : word.translationEN
        rawMeaningEN = meaningEN
        readings = word.wordHiragana.isEmpty ? [] : [word.wordHiragana]
        onyomi = []
        kunyomi = []
        nanori = []
        strokeCount = nil
        radicalNumber = nil
        radicalNameRU = nil
        radicalNameEN = nil
        frequency = nil
        usedIn = nil
        componentIn = nil
        examples = []
        isRetainedLocalCard = true
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(kanji, forKey: .kanji)
        try container.encode(level, forKey: .level)
        try container.encode(meaningRU, forKey: .meaningRU)
        try container.encode(meaningEN, forKey: .meaningEN)
        try container.encode(rawMeaningEN, forKey: .rawMeaningEN)
        try container.encode(readings, forKey: .readings)
        try container.encode(onyomi, forKey: .onyomi)
        try container.encode(kunyomi, forKey: .kunyomi)
        try container.encode(nanori, forKey: .nanori)
        try container.encodeIfPresent(strokeCount, forKey: .strokeCount)
        try container.encodeIfPresent(radicalNumber, forKey: .radicalNumber)
        try container.encodeIfPresent(radicalNameRU, forKey: .radicalNameRU)
        try container.encodeIfPresent(radicalNameEN, forKey: .radicalNameEN)
        try container.encodeIfPresent(frequency, forKey: .frequency)
        try container.encodeIfPresent(usedIn, forKey: .usedIn)
        try container.encodeIfPresent(componentIn, forKey: .componentIn)
        try container.encode(examples, forKey: .examples)
    }

    var readingSummary: String {
        var parts: [String] = []
        if !onyomi.isEmpty {
            parts.append("\(L10n.text("kanji.onyomi")): \(onyomi.joined(separator: ", "))")
        }
        if !kunyomi.isEmpty {
            parts.append("\(L10n.text("kanji.kunyomi")): \(kunyomi.joined(separator: ", "))")
        }
        if parts.isEmpty, !readings.isEmpty {
            parts.append(readings.joined(separator: ", "))
        }
        return parts.joined(separator: "; ")
    }

    func localizedMeaning(for language: AppLanguage) -> String {
        switch language {
        case .en:
            meaningEN.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? rawMeaningEN : meaningEN
        case .system, .ru:
            meaningRU
        }
    }

    func radicalLabel(for language: AppLanguage) -> String {
        guard let radicalNumber else { return L10n.text("filter.none") }
        let name: String?
        switch language {
        case .en:
            name = radicalNameEN?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false ? radicalNameEN : radicalNameRU
        case .system, .ru:
            name = radicalNameRU
        }
        if let name, !name.isEmpty {
            return "\(radicalNumber) · \(name)"
        }
        return String(radicalNumber)
    }
}

struct KanjiExample: Codable, Equatable, Identifiable {
    var word: String
    var reading: String
    var meaningRU: String
    var meaningEN: String

    var id: String { "\(word)|\(reading)" }

    enum CodingKeys: String, CodingKey {
        case word
        case reading
        case meaningRU = "meaning_ru"
        case meaningEN = "meaning_en"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        word = try container.decode(String.self, forKey: .word)
        reading = try container.decode(String.self, forKey: .reading)
        meaningRU = try container.decode(String.self, forKey: .meaningRU)
        meaningEN = try container.decodeIfPresent(String.self, forKey: .meaningEN) ?? meaningRU
    }

    func localizedMeaning(for language: AppLanguage) -> String {
        switch language {
        case .en:
            meaningEN.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? meaningRU : meaningEN
        case .system, .ru:
            meaningRU
        }
    }
}

struct GrammarLevelFilter: Hashable, Identifiable {
    static let all = GrammarLevelFilter(level: nil)

    var level: JLPTLevel?

    static var allCases: [GrammarLevelFilter] {
        [.all] + JLPTLevel.allCases.map { GrammarLevelFilter(level: $0) }
    }

    var id: String {
        level?.rawValue ?? "all"
    }

    var displayName: String {
        level?.rawValue ?? L10n.text("filter.all")
    }
}

enum AppSection: String, CaseIterable, Identifiable, Hashable {
    case study = "Study"
    case kanji = "Kanji"
    case dictionary = "Dictionary"
    case grammar = "Grammar"
    case kana = "Kana"
    case reference = "Reference"
    case statistics = "Statistics"
    case settings = "Settings"

    var id: String { rawValue }

    var localizedTitle: String {
        switch self {
        case .study:
            L10n.text("section.vocabulary")
        case .kanji:
            L10n.text("section.kanji")
        case .dictionary:
            L10n.text("section.dictionary")
        case .grammar:
            L10n.text("section.grammar")
        case .kana:
            L10n.text("section.kana")
        case .reference:
            L10n.text("section.reference")
        case .statistics:
            L10n.text("section.statistics")
        case .settings:
            L10n.text("section.settings")
        }
    }

    var icon: String {
        switch self {
        case .study: "rectangle.stack"
        case .kanji: "character"
        case .dictionary: "character.book.closed"
        case .grammar: "text.book.closed"
        case .kana: "tablecells"
        case .reference: "book.pages"
        case .statistics: "chart.bar"
        case .settings: "gearshape"
        }
    }
}

enum AppSectionGroup: String, CaseIterable, Identifiable {
    case study
    case reference
    case app

    var id: String { rawValue }

    var title: String {
        switch self {
        case .study:
            L10n.text("sidebar.group.study")
        case .reference:
            L10n.text("sidebar.group.reference")
        case .app:
            L10n.text("sidebar.group.app")
        }
    }

    var sections: [AppSection] {
        switch self {
        case .study:
            [.study, .kanji]
        case .reference:
            [.grammar, .kana, .reference]
        case .app:
            [.settings]
        }
    }
}

enum PersistedReportKind: String, Codable {
    case csvPreview
    case csvImport
    case csvExport
    case csvTemplate
    case backupCreated
    case backupPreview
    case backupRestore
}

struct PersistedReport: Identifiable, Codable, Equatable {
    var id: UUID
    var kind: PersistedReportKind
    var createdAt: Date
    var title: String
    var detail: String
    var fileName: String?
    var added: Int?
    var updated: Int?
    var skipped: Int?
    var errors: Int?
    var warnings: Int?
    var currentWordCount: Int?
    var backupWordCount: Int?
    var wordAddedByRestore: Int?
    var wordRemovedByRestore: Int?
    var wordSharedWithRestore: Int?

    init(
        id: UUID = UUID(),
        kind: PersistedReportKind,
        createdAt: Date = Date(),
        title: String,
        detail: String,
        fileName: String? = nil,
        added: Int? = nil,
        updated: Int? = nil,
        skipped: Int? = nil,
        errors: Int? = nil,
        warnings: Int? = nil,
        currentWordCount: Int? = nil,
        backupWordCount: Int? = nil,
        wordAddedByRestore: Int? = nil,
        wordRemovedByRestore: Int? = nil,
        wordSharedWithRestore: Int? = nil
    ) {
        self.id = id
        self.kind = kind
        self.createdAt = createdAt
        self.title = title
        self.detail = detail
        self.fileName = fileName
        self.added = added
        self.updated = updated
        self.skipped = skipped
        self.errors = errors
        self.warnings = warnings
        self.currentWordCount = currentWordCount
        self.backupWordCount = backupWordCount
        self.wordAddedByRestore = wordAddedByRestore
        self.wordRemovedByRestore = wordRemovedByRestore
        self.wordSharedWithRestore = wordSharedWithRestore
    }
}

extension PersistedReport {
    static func csv(_ report: CSVImportReport, mode: CSVImportMode, fileName: String?) -> PersistedReport {
        PersistedReport(
            kind: report.dryRun ? .csvPreview : .csvImport,
            title: report.dryRun ? L10n.text("csv.preview_title") : L10n.text("csv.import_report_title"),
            detail: L10n.format(
                "csv.persisted_report_detail_format",
                mode.displayName,
                report.added,
                report.updated,
                report.skipped,
                report.errors.count
            ),
            fileName: fileName,
            added: report.added,
            updated: report.updated,
            skipped: report.skipped,
            errors: report.errors.count,
            warnings: report.warnings.count
        )
    }

    static func backupCreated(fileName: String, createdAt: Date) -> PersistedReport {
        PersistedReport(
            kind: .backupCreated,
            createdAt: createdAt,
            title: L10n.text("report.backup_created_title"),
            detail: fileName,
            fileName: fileName
        )
    }

    static func csvExport(fileName: String, wordCount: Int, fullRestore: Bool) -> PersistedReport {
        PersistedReport(
            kind: .csvExport,
            title: fullRestore ? L10n.text("report.csv_export_full_title") : L10n.text("report.csv_export_user_title"),
            detail: L10n.format("report.csv_export_detail_format", wordCount),
            fileName: fileName,
            currentWordCount: wordCount
        )
    }

    static func csvTemplate(fileName: String) -> PersistedReport {
        PersistedReport(
            kind: .csvTemplate,
            title: L10n.text("report.csv_template_title"),
            detail: L10n.text("report.csv_template_detail"),
            fileName: fileName
        )
    }

    static func backupPreview(_ preview: PendingBackupRestore) -> PersistedReport {
        PersistedReport(
            kind: .backupPreview,
            title: L10n.text("backup.restore_preview_title"),
            detail: L10n.format(
                "report.backup_preview_detail_format",
                preview.currentInspection.wordCount,
                preview.inspection.wordCount,
                preview.wordIDsAddedByRestoreCount,
                preview.wordIDsRemovedByRestoreCount
            ),
            fileName: preview.archiveURL.lastPathComponent,
            currentWordCount: preview.currentInspection.wordCount,
            backupWordCount: preview.inspection.wordCount,
            wordAddedByRestore: preview.wordIDsAddedByRestoreCount,
            wordRemovedByRestore: preview.wordIDsRemovedByRestoreCount,
            wordSharedWithRestore: preview.wordIDsSharedWithRestoreCount
        )
    }

    static func backupRestored(_ report: BackupRestoreReport) -> PersistedReport {
        PersistedReport(
            kind: .backupRestore,
            createdAt: report.restoredAt,
            title: L10n.text("backup.restored_title"),
            detail: L10n.format("report.backup_restored_detail_format", report.safetyBackupURL.lastPathComponent),
            fileName: report.safetyBackupURL.lastPathComponent
        )
    }

    var localizedTitle: String {
        switch kind {
        case .csvPreview:
            L10n.text("csv.preview_title")
        case .csvImport:
            L10n.text("csv.import_report_title")
        case .csvExport:
            title.localizedCaseInsensitiveContains("full") || title.localizedCaseInsensitiveContains("полн")
                ? L10n.text("report.csv_export_full_title")
                : L10n.text("report.csv_export_user_title")
        case .csvTemplate:
            L10n.text("report.csv_template_title")
        case .backupCreated:
            L10n.text("report.backup_created_title")
        case .backupPreview:
            L10n.text("backup.restore_preview_title")
        case .backupRestore:
            L10n.text("backup.restored_title")
        }
    }

    var localizedDetail: String {
        switch kind {
        case .csvPreview, .csvImport:
            return detail
        case .csvExport:
            if let currentWordCount {
                return L10n.format("report.csv_export_detail_format", currentWordCount)
            }
            return detail
        case .csvTemplate:
            return L10n.text("report.csv_template_detail")
        case .backupCreated:
            return fileName ?? detail
        case .backupPreview:
            if let currentWordCount, let backupWordCount, let wordAddedByRestore, let wordRemovedByRestore {
                return L10n.format(
                    "report.backup_preview_detail_format",
                    currentWordCount,
                    backupWordCount,
                    wordAddedByRestore,
                    wordRemovedByRestore
                )
            }
            return detail
        case .backupRestore:
            if let fileName {
                return L10n.format("report.backup_restored_detail_format", fileName)
            }
            return detail
        }
    }
}

struct PersistedReportStore {
    var url: URL

    func load() throws -> [PersistedReport] {
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode([PersistedReport].self, from: Data(contentsOf: url))
    }

    func save(_ reports: [PersistedReport]) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(reports).write(to: url, options: .atomic)
    }
}

struct ContentView: View {
    @EnvironmentObject private var model: AppModel
    @State private var selectedSection: AppSection = .study

    var body: some View {
        filePresentationContent
    }

    private var rootContent: some View {
        Group {
            if !model.isLoaded {
                LoadingView(statusKey: model.loadingStatusKey)
            } else if !model.settings.onboardingCompleted {
                OnboardingView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            } else {
                #if os(iOS)
                NavigationStack {
                    AppSidebarView(selectedSection: $selectedSection)
                        .id(model.settings.language)
                        .navigationDestination(for: AppSection.self) { section in
                            sectionDetail(section)
                                .navigationBarTitleDisplayMode(.inline)
                                .toolbarBackground(.visible, for: .navigationBar)
                                .onAppear {
                                    selectedSection = section
                                }
                        }
                }
                #else
                NavigationSplitView {
                    AppSidebarView(selectedSection: $selectedSection)
                        .id(model.settings.language)
                } detail: {
                    sectionDetail(selectedSection)
                }
                #endif
            }
        }
    }

    private var lifecycleContent: some View {
        rootContent
            .onAppear {
                if selectedSection != model.selectedSection {
                    selectedSection = model.selectedSection
                }
                #if !os(iOS)
                AppLog.lifecycle.info("ContentView.appear isLoaded=\(model.isLoaded, privacy: .private) isLoading=\(model.isLoading, privacy: .private) selectedSection=\(selectedSection.rawValue, privacy: .private) modelSection=\(model.selectedSection.rawValue, privacy: .private)")
                #endif
                AppLog.diagnostic("ContentView.appear isLoaded=\(model.isLoaded) isLoading=\(model.isLoading) selectedSection=\(selectedSection.rawValue) modelSection=\(model.selectedSection.rawValue)")
            }
            .onChange(of: model.isLoaded) { _, newValue in
                #if !os(iOS)
                AppLog.lifecycle.info("ContentView.isLoaded.changed \(newValue, privacy: .private)")
                #endif
                AppLog.diagnostic("ContentView.isLoaded.changed \(newValue)")
            }
            .onChange(of: selectedSection) { _, newValue in
                #if !os(iOS)
                AppLog.navigation.info("ContentView.localSelectedSection.changed \(newValue.rawValue, privacy: .private)")
                #endif
                AppLog.diagnostic("ContentView.localSelectedSection.changed \(newValue.rawValue) modelSection=\(model.selectedSection.rawValue)")
                guard model.selectedSection != newValue else { return }
                DispatchQueue.main.async {
                    AppLog.diagnostic("ContentView.localSelectedSection.syncToModel \(newValue.rawValue)")
                    model.selectedSection = newValue
                }
            }
            .onChange(of: model.selectedSection) { _, newValue in
                #if !os(iOS)
                AppLog.navigation.info("ContentView.selectedSection.changed \(newValue.rawValue, privacy: .private)")
                #endif
                AppLog.diagnostic("ContentView.selectedSection.changed \(newValue.rawValue) localSection=\(selectedSection.rawValue)")
                guard selectedSection != newValue else { return }
                DispatchQueue.main.async {
                    AppLog.diagnostic("ContentView.selectedSection.syncToLocal \(newValue.rawValue)")
                    selectedSection = newValue
                }
            }
    }

    private var modalContent: some View {
        lifecycleContent
            .sheet(isPresented: $model.isShowingWordEditor) {
                WordEditorView(existingWord: model.editingWord)
                    .environmentObject(model)
            }
            .sheet(item: $model.sessionAnswersBox) { box in
                SessionAnswersView(box: box, words: model.words)
            }
            .sheet(item: Binding(
                get: { model.csvReportBox },
                set: { newValue in
                    model.csvReportBox = newValue
                    if newValue == nil {
                        model.pendingCSVImport = nil
                    }
                }
            )) { box in
                CSVImportReportView(
                    report: box.report,
                    pendingImport: model.pendingCSVImport,
                    onCancel: { model.cancelPendingCSVImport() },
                    onConfirm: { model.confirmPendingCSVImport() }
                )
            }
            .sheet(item: Binding(
                get: { model.backupReportBox },
                set: { newValue in
                    model.backupReportBox = newValue
                    if newValue == nil {
                        model.pendingBackupRestore = nil
                    }
                }
            )) { box in
                BackupRestoreReportView(
                    box: box,
                    onCancel: { model.cancelBackupRestore() },
                    onConfirm: { model.confirmBackupRestore() }
                )
            }
            .alert("KotobaCore", isPresented: Binding(
                get: { model.errorMessage != nil },
                set: { if !$0 { model.errorMessage = nil } }
            )) {
                Button(L10n.text("action.ok")) {}
            } message: {
                Text(model.errorMessage ?? "")
            }
    }

    private var filePresentationContent: some View {
        modalContent
            .fileImporter(
                isPresented: Binding(
                    get: { model.pendingFileImport != nil },
                    set: { if !$0 { model.pendingFileImport = nil } }
                ),
                allowedContentTypes: model.pendingFileImport?.allowedContentTypes ?? [.data],
                allowsMultipleSelection: false
            ) { result in
                model.handleFileImportResult(result)
            }
            .fileExporter(
                isPresented: Binding(
                    get: { model.pendingFileExport != nil },
                    set: { if !$0 { model.pendingFileExport = nil } }
                ),
                document: DataExportDocument(data: model.pendingFileExport?.data ?? Data()),
                contentType: model.pendingFileExport?.contentType ?? .data,
                defaultFilename: model.pendingFileExport?.defaultFilename ?? "KotobaCore"
            ) { result in
                model.handleFileExportResult(result)
            }
    }

    @ViewBuilder
    private func sectionDetail(_ section: AppSection) -> some View {
        switch section {
        case .study:
            VocabularyView()
        case .kanji:
            KanjiView()
        case .dictionary:
            DictionaryView(cardTypes: VocabularyView.vocabularyCardTypes)
        case .grammar:
            GrammarView()
        case .kana:
            KanaView()
        case .reference:
            ReferenceView()
        case .statistics:
            StatisticsView(cardTypes: VocabularyView.vocabularyCardTypes)
        case .settings:
            SettingsView()
        }
    }
}

private struct AppSidebarView: View {
    @Binding var selectedSection: AppSection

    var body: some View {
        #if os(iOS)
        List {
            ForEach(AppSectionGroup.allCases) { group in
                Section(group.title) {
                    ForEach(group.sections) { section in
                        NavigationLink(value: section) {
                            Label(section.localizedTitle, systemImage: section.icon)
                                .lineLimit(1)
                                .padding(.vertical, 8)
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                    }
                }
            }
        }
        .navigationTitle(L10n.text("app.title"))
        #else
        List(selection: $selectedSection) {
            ForEach(AppSectionGroup.allCases) { group in
                Section(group.title) {
                    ForEach(group.sections) { section in
                        Label(section.localizedTitle, systemImage: section.icon)
                            .tag(section)
                            .lineLimit(1)
                    }
                }
            }
        }
        .navigationTitle(L10n.text("app.title"))
        .navigationSplitViewColumnWidth(min: 250, ideal: 250, max: 250)
        #endif
    }
}

struct LoadingView: View {
    var statusKey: String

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "character.book.closed")
                .font(.system(size: 44, weight: .semibold))
                .foregroundStyle(.blue)
            Text(L10n.text("app.title"))
                .font(.title.bold())
            ProgressView()
                .controlSize(.large)
                .frame(width: 260)
            VStack(spacing: 6) {
                Text(L10n.text(statusKey))
                    .font(.headline)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.82)
                Text(L10n.text("loading.subtitle"))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                    .minimumScaleFactor(0.82)
            }
            .frame(maxWidth: 420)
        }
        .padding(36)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        .background(.background)
    }
}

struct StudyView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    private let titleKey: String
    private let readyIcon: String
    private let cardTypes: Set<CardType>
    private let allowedDirections: [CardDirection]
    @State private var studyMode: StudyMode = .mix
    @State private var taskMode: StudyTaskMode = .mixedSRS
    @State private var levelFilter: JLPTLevel?
    @State private var sessionSize = 10
    @State private var isInfiniteSession = false
    @State private var direction: CardDirection = .kanjiToRU
    @State private var plannedWords: [Word] = []
    @State private var currentIndex = 0
    @State private var currentOptions: [AnswerOption] = []
    @State private var selectedAnswer: AnswerOption?
    @State private var isAnswerRevealed = false
    @State private var hasRecordedCurrentAnswer = false
    @State private var isPromptHovered = false
    @State private var session: StudySession?
    @State private var correctAnswers = 0
    @State private var wrongAnswers = 0
    @State private var completedSummary: SessionSummary?

    init(
        titleKey: String = "section.study",
        readyIcon: String = "rectangle.stack",
        cardTypes: Set<CardType> = [.vocabulary, .grammar, .phrase, .sentence],
        allowedDirections: [CardDirection] = CardDirection.allCases,
        initialDirection: CardDirection = .kanjiToRU
    ) {
        self.titleKey = titleKey
        self.readyIcon = readyIcon
        self.cardTypes = cardTypes
        self.allowedDirections = allowedDirections
        _direction = State(initialValue: initialDirection)
    }

    private var dueNowCount: Int {
        model.words.filter { word in
            !word.isArchived &&
            cardTypes.contains(word.cardType) &&
            model.settings.activeLevels.contains(word.level) &&
            word.isDue(at: Date())
        }.count
    }

    private var availableWords: [Word] {
        model.words.filter { word in
            cardTypes.contains(word.cardType) &&
            !word.isArchived &&
            word.status != .suspended
        }
    }

    private var activeLevelFilterTitle: String {
        let levels = JLPTLevel.allCases
            .filter { model.settings.activeLevels.contains($0) }
            .map(\.rawValue)
            .joined(separator: " + ")
        return String(format: L10n.text("filter.active_levels_format"), levels.isEmpty ? L10n.text("filter.none") : levels)
    }

    private var shouldShowKeyboardHints: Bool {
        #if os(iOS)
        false
        #else
        true
        #endif
    }

    private var ratingContentAlignment: HorizontalAlignment {
        #if os(iOS)
        horizontalSizeClass == .compact ? .center : .leading
        #else
        .leading
        #endif
    }

    private var ratingTextAlignment: TextAlignment {
        #if os(iOS)
        horizontalSizeClass == .compact ? .center : .leading
        #else
        .leading
        #endif
    }

    private var ratingFrameAlignment: Alignment {
        #if os(iOS)
        horizontalSizeClass == .compact ? .center : .leading
        #else
        .leading
        #endif
    }

    private var answerButtonHeight: CGFloat {
        #if os(iOS)
        horizontalSizeClass == .compact ? 86 : 72
        #else
        56
        #endif
    }

    private var answerTextLineLimit: Int {
        #if os(iOS)
        horizontalSizeClass == .compact ? 2 : 3
        #else
        3
        #endif
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 12) {
                Image(systemName: readyIcon)
                    .font(.system(size: studyHeaderIconSize, weight: .semibold))
                    .foregroundStyle(.blue)
                    .frame(width: studyHeaderIconFrame, height: studyHeaderIconFrame)
                    .background(.blue.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .accessibilityHidden(true)
                VStack(alignment: .leading) {
                    Text(L10n.text(titleKey))
                        .font(.title.bold())
                    Text(String(format: L10n.text("study.due_now_format"), dueNowCount))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }

            ScrollView {
                Group {
                    if let session, currentIndex < plannedWords.count {
                        let renderWord = plannedWords[currentIndex]
                        let renderOptions = currentOptions.count
                        let renderState = "session=\(session.id.uuidString) index=\(currentIndex) word=\(renderWord.id.uuidString) kanji=\(renderWord.wordKanji) options=\(renderOptions) selected=\(selectedAnswer != nil) revealed=\(isAnswerRevealed) recorded=\(hasRecordedCurrentAnswer)"
                        let _ = AppLog.diagnostic("StudyView.body.active \(renderState)")
                        activeSessionView(session: session, word: plannedWords[currentIndex])
                    } else if let completedSummary {
                        let _ = AppLog.diagnostic("StudyView.body.summary total=\(completedSummary.totalQuestions) correct=\(completedSummary.correctAnswers) wrong=\(completedSummary.wrongAnswers)")
                        sessionSummaryView(completedSummary)
                    } else {
                        let _ = AppLog.diagnostic("StudyView.body.setup title=\(titleKey) planned=\(plannedWords.count) sessionActive=\(session != nil)")
                        sessionSetupView
                    }
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            .defaultScrollAnchor(.top)
        }
        .padding(studyOuterPadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .iosNavigationBackHidden(session != nil)
        .onAppear {
            let typeList = cardTypes.map(\.rawValue).sorted().joined(separator: ",")
            #if !os(iOS)
            AppLog.study.info("StudyView.appear title=\(titleKey, privacy: .private) cardTypes=\(typeList, privacy: .private) words=\(model.words.count, privacy: .private) kanjiDetails=\(model.kanjiDetails.count, privacy: .private)")
            #endif
            AppLog.diagnostic("StudyView.appear title=\(titleKey) cardTypes=\(typeList) words=\(model.words.count) kanjiDetails=\(model.kanjiDetails.count) sessionActive=\(session != nil) planned=\(plannedWords.count)")
        }
    }

    private var studyOuterPadding: CGFloat {
        #if os(iOS)
        horizontalSizeClass == .compact ? 18 : 28
        #else
        28
        #endif
    }

    private var studyHeaderIconSize: CGFloat {
        #if os(iOS)
        horizontalSizeClass == .compact ? 22 : 24
        #else
        22
        #endif
    }

    private var studyHeaderIconFrame: CGFloat {
        #if os(iOS)
        horizontalSizeClass == .compact ? 42 : 46
        #else
        40
        #endif
    }

    @ViewBuilder
    private var sessionSetupView: some View {
        #if os(iOS)
        if horizontalSizeClass == .compact {
            compactSessionSetupView
        } else {
            regularSessionSetupView
        }
        #else
        regularSessionSetupView
        #endif
    }

    private var regularSessionSetupView: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Picker(L10n.text("field.source"), selection: $studyMode) {
                    ForEach(StudyMode.allCases, id: \.self) { Text($0.displayName).tag($0) }
                }
                Picker(L10n.text("field.task"), selection: $taskMode) {
                    ForEach(StudyTaskMode.allCases, id: \.self) { Text($0.displayName).tag($0) }
                }
                Picker(L10n.text("field.level"), selection: $levelFilter) {
                    Text(activeLevelFilterTitle).tag(nil as JLPTLevel?)
                    ForEach(JLPTLevel.allCases, id: \.self) { Text($0.rawValue).tag($0 as JLPTLevel?) }
                }
            }
            HStack {
                Picker(L10n.text("field.direction"), selection: $direction) {
                    ForEach(allowedDirections, id: \.self) { Text($0.displayName).tag($0) }
                }
                Toggle(L10n.text("filter.all"), isOn: $isInfiniteSession)
                Picker(L10n.text("field.size"), selection: $sessionSize) {
                    ForEach([10, 25, 50, 75, 100], id: \.self) { Text("\($0)").tag($0) }
                }
                .disabled(isInfiniteSession)
                Toggle(L10n.text("settings.auto_rate_answers"), isOn: Binding(
                    get: { model.settings.autoRateAnswers },
                    set: { model.settings.autoRateAnswers = $0; model.saveSettings() }
                ))
                Button(L10n.text("study.start_session"), systemImage: "play.fill") {
                    startSession()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .iosLargeTapTarget(minHeight: 52)
                .accessibilityLabel(L10n.text("accessibility.start_session"))
            }
            Spacer(minLength: 0)
            HStack {
                Spacer(minLength: 0)
                ContentUnavailableView(
                    L10n.text("study.ready_title"),
                    systemImage: readyIcon,
                    description: Text(L10n.text("study.ready_description"))
                )
                .frame(maxWidth: 520)
                Spacer(minLength: 0)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    #if os(iOS)
    private var compactSessionSetupView: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(spacing: 0) {
                compactPickerRow(title: L10n.text("field.source"), value: studyMode.displayName) {
                    ForEach(StudyMode.allCases, id: \.self) { mode in
                        Button(mode.displayName) { studyMode = mode }
                    }
                }
                compactDivider
                compactPickerRow(title: L10n.text("field.task"), value: taskMode.displayName) {
                    ForEach(StudyTaskMode.allCases, id: \.self) { mode in
                        Button(mode.displayName) { taskMode = mode }
                    }
                }
                compactDivider
                compactPickerRow(title: L10n.text("field.level"), value: levelFilter?.rawValue ?? activeLevelFilterTitle) {
                    Button(activeLevelFilterTitle) { levelFilter = nil }
                    ForEach(JLPTLevel.allCases, id: \.self) { level in
                        Button(level.rawValue) { levelFilter = level }
                    }
                }
                compactDivider
                compactPickerRow(title: L10n.text("field.direction"), value: direction.displayName) {
                    ForEach(allowedDirections, id: \.self) { direction in
                        Button(direction.displayName) { self.direction = direction }
                    }
                }
                compactDivider
                Toggle(L10n.text("filter.all"), isOn: $isInfiniteSession)
                    .padding(.vertical, 12)
                compactDivider
                Stepper(
                    "\(L10n.text("field.size")): \(sessionSize)",
                    value: $sessionSize,
                    in: 10...100,
                    step: 5
                )
                .disabled(isInfiniteSession)
                .padding(.vertical, 12)
                compactDivider
                Toggle(L10n.text("settings.auto_rate_answers"), isOn: Binding(
                    get: { model.settings.autoRateAnswers },
                    set: { model.settings.autoRateAnswers = $0; model.saveSettings() }
                ))
                .padding(.vertical, 12)
            }
            .padding(.horizontal, 14)
            .background(.background.secondary, in: RoundedRectangle(cornerRadius: 14))

            Button {
                startSession()
            } label: {
                Label(L10n.text("study.start_session"), systemImage: "play.fill")
                    .frame(maxWidth: .infinity, minHeight: 48)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .iosLargeTapTarget(minHeight: 56)
            .accessibilityLabel(L10n.text("accessibility.start_session"))
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private var compactDivider: some View {
        Divider()
            .padding(.leading, 0)
    }

    private func compactPickerRow<Content: View>(
        title: String,
        value: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        HStack(alignment: .center, spacing: 10) {
            Text(title)
                .foregroundStyle(.primary)
                .lineLimit(2)
                .minimumScaleFactor(0.76)
                .frame(maxWidth: .infinity, alignment: .leading)
            Menu {
                content()
            } label: {
                HStack(spacing: 4) {
                    Text(value)
                        .lineLimit(1)
                        .multilineTextAlignment(.trailing)
                        .minimumScaleFactor(0.62)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.caption.weight(.semibold))
                }
                .frame(maxWidth: 190, alignment: .trailing)
                .foregroundStyle(.blue)
                .contentShape(Rectangle())
            }
        }
        .padding(.vertical, 12)
        .iosLargeTapTarget(minHeight: 54)
    }
    #endif

    private func activeSessionView(session: StudySession, word: Word) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text(isInfiniteSession ? String(format: L10n.text("study.card_all_loop_format"), correctAnswers + wrongAnswers + 1) : String(format: L10n.text("study.card_progress_format"), currentIndex + 1, plannedWords.count))
                    .font(.headline)
                Spacer()
                Text(String(format: L10n.text("study.score_format"), correctAnswers, wrongAnswers))
                    .foregroundStyle(.secondary)
                Button(L10n.text("action.exit"), systemImage: "xmark") {
                    AppLog.diagnostic("button.exit.tap session=\(session.id.uuidString)")
                    finishSession(abandoned: true)
                }
                #if !os(iOS)
                .keyboardShortcut(.escape, modifiers: [])
                #endif
                .accessibilityLabel(L10n.text("accessibility.exit_session"))
            }

            VStack(alignment: .leading, spacing: 10) {
                ZStack(alignment: .topTrailing) {
                    VStack(spacing: 8) {
                        Text(prompt(for: word))
                            .font(.system(size: 44, weight: .semibold))
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity)
                        if let readingHint = visiblePromptReadingHint(for: word) {
                            Text(readingHint)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                                .frame(maxWidth: .infinity)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .onHover { isPromptHovered = $0 }
                    .help(promptReadingHelp(for: word))
                    Text(word.level.rawValue)
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(.quaternary, in: Capsule())
                        .foregroundStyle(.secondary)
                }
                if isAnswerRevealed || selectedAnswer != nil {
                    Divider()
                    if let selectedAnswer {
                        Label(selectedAnswer.isCorrect ? L10n.text("result.correct") : L10n.text("result.wrong"), systemImage: selectedAnswer.isCorrect ? "checkmark.circle.fill" : "xmark.circle.fill")
                            .font(.headline)
                            .foregroundStyle(selectedAnswer.isCorrect ? .green : .red)
                    } else {
                        Label(L10n.text("study.answer_revealed"), systemImage: "eye")
                            .font(.headline)
                    }
                    Text(String(format: L10n.text("study.answer_format"), answer(for: word)))
                    if model.settings.showDefinitionAfterAnswer, let definition = visibleDefinition(for: word) {
                        Text(definition)
                            .foregroundStyle(.secondary)
                    }
                    if model.settings.showExampleAfterAnswer, let example = visibleExample(for: word) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(L10n.text("grammar.examples"))
                                .font(.headline)
                            Text(example.jp)
                            Text(example.translation)
                                .foregroundStyle(.secondary)
                        }
                        .fixedSize(horizontal: false, vertical: true)
                    }
                    if let examples = visibleKanjiExamples(for: word) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(L10n.text("kanji.examples"))
                                .font(.headline)
                            ForEach(examples) { example in
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("\(example.word)  \(example.reading)")
                                        .font(.headline)
                                    Text(example.localizedMeaning(for: model.settings.language))
                                        .foregroundStyle(.secondary)
                                }
                                .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .padding(.top, 4)
                    }
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.background.secondary, in: RoundedRectangle(cornerRadius: 8))

            if selectedAnswer == nil && !isAnswerRevealed {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 2), spacing: 12) {
                    ForEach(Array(currentOptions.enumerated()), id: \.offset) { index, option in
                        Button {
                            AppLog.diagnostic("answerButton.tap.enter index=\(index) session=\(session.id.uuidString) word=\(word.id.uuidString) option=\(option.text)")
                            submit(option, session: session, word: word)
                        } label: {
                            ZStack(alignment: .topTrailing) {
                                Text(option.text)
                                    .multilineTextAlignment(.center)
                                    .lineLimit(answerTextLineLimit)
                                    .truncationMode(.tail)
                                    .minimumScaleFactor(0.82)
                                    .padding(.horizontal, 24)
                                    .padding(.vertical, 8)
                                    .frame(maxWidth: .infinity, alignment: .center)
                                Text("\(index + 1)")
                                    .font(.caption2.weight(.bold))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 3)
                                    .background(.quaternary, in: Capsule())
                                    .foregroundStyle(.secondary)
                                    .padding(6)
                            }
                            .frame(maxWidth: .infinity, minHeight: answerButtonHeight, maxHeight: answerButtonHeight)
                            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }
                        .frame(maxWidth: .infinity)
                        #if !os(iOS)
                        .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: [])
                        #endif
                        .iosSessionButtonChrome()
                        .onAppear {
                            AppLog.diagnostic("answerButton.appear index=\(index) session=\(session.id.uuidString) word=\(word.id.uuidString) option=\(option.text) correct=\(option.isCorrect)")
                        }
                    }
                }
            }
            if shouldShowKeyboardHints {
                Text(model.settings.autoRateAnswers ? L10n.text("study.shortcuts_auto") : L10n.text("study.shortcuts_manual"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if selectedAnswer == nil && !isAnswerRevealed {
                Button {
                    AppLog.diagnostic("button.reveal.tap session=\(session.id.uuidString) word=\(word.id.uuidString)")
                    revealAnswer(session: session, word: word)
                } label: {
                    #if os(iOS)
                    Label(L10n.text("study.reveal_answer"), systemImage: "eye")
                        .frame(maxWidth: .infinity, minHeight: 52)
                    #else
                    Label(L10n.text("study.reveal_answer"), systemImage: "eye")
                    #endif
                }
                #if !os(iOS)
                .keyboardShortcut(.space, modifiers: [])
                #endif
                .iosBorderedButtonStyle()
                .iosLargeTapTarget(minHeight: 52)
                .accessibilityLabel(L10n.text("accessibility.reveal_answer"))
            }

            if selectedAnswer?.isCorrect == true && !hasRecordedCurrentAnswer && !model.settings.autoRateAnswers {
                VStack(alignment: .leading, spacing: 10) {
                    Text(L10n.text("srs.prompt"))
                        .font(.headline)
                    Text(L10n.text("srs.auto_rate_hint"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 2), spacing: 12) {
                        ForEach(ReviewRating.allCases, id: \.self) { rating in
                            Button {
                                AppLog.diagnostic("ratingButton.tap rating=\(rating.rawValue) session=\(session.id.uuidString) word=\(word.id.uuidString)")
                                recordRating(rating, session: session, word: word)
                            } label: {
                                ZStack(alignment: .topTrailing) {
                                    VStack(alignment: ratingContentAlignment, spacing: 3) {
                                        Text(rating.displayName)
                                            .font(.headline)
                                            .multilineTextAlignment(ratingTextAlignment)
                                        Text(rating.displayDescription)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .multilineTextAlignment(ratingTextAlignment)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                                    .frame(maxWidth: .infinity, minHeight: 68, alignment: ratingFrameAlignment)
                                    Text(rating.shortcutLabel)
                                        .font(.caption2.weight(.bold))
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 3)
                                        .background(.quaternary, in: Capsule())
                                        .foregroundStyle(.secondary)
                                        .padding(6)
                                }
                                .frame(maxWidth: .infinity, minHeight: 76)
                                .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                            }
                            .frame(maxWidth: .infinity)
                            #if !os(iOS)
                            .keyboardShortcut(rating.shortcut, modifiers: [])
                            #endif
                            .iosSessionButtonChrome()
                            .accessibilityLabel(rating.accessibilityLabel)
                            .onAppear {
                                AppLog.diagnostic("ratingButton.appear rating=\(rating.rawValue) session=\(session.id.uuidString) word=\(word.id.uuidString)")
                            }
                        }
                    }
                }
            }

            if hasRecordedCurrentAnswer {
                #if os(iOS)
                Button(L10n.text("action.next"), systemImage: "arrow.right") {
                    AppLog.diagnostic("button.next.tap session=\(session.id.uuidString) index=\(currentIndex)")
                    moveNext()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .frame(maxWidth: .infinity, minHeight: 56, alignment: .center)
                .iosLargeTapTarget(minHeight: 56)
                .accessibilityLabel(L10n.text("accessibility.next_card"))
                #else
                ZStack(alignment: .topLeading) {
                    Button(L10n.text("action.next"), systemImage: "arrow.right") {
                        AppLog.diagnostic("button.next.tap session=\(session.id.uuidString) index=\(currentIndex)")
                        moveNext()
                    }
                    .keyboardShortcut(.return, modifiers: [])
                    .accessibilityLabel(L10n.text("accessibility.next_card"))

                    Button("") {
                        AppLog.diagnostic("shortcut.space.next.tap session=\(session.id.uuidString) index=\(currentIndex)")
                        moveNext()
                    }
                    .keyboardShortcut(.space, modifiers: [])
                    .buttonStyle(.plain)
                    .frame(width: 1, height: 1)
                    .opacity(0.01)
                    .accessibilityHidden(true)
                }
                #endif
            }
        }
        .iosNextSwipeGesture(isEnabled: hasRecordedCurrentAnswer) {
            AppLog.diagnostic("gesture.next.swipe session=\(session.id.uuidString) index=\(currentIndex)")
            moveNext()
        }
        .onAppear {
            AppLog.diagnostic("activeSessionView.appear session=\(session.id.uuidString) word=\(word.id.uuidString) kanji=\(word.wordKanji) index=\(currentIndex) options=\(currentOptions.count) selected=\(selectedAnswer != nil) revealed=\(isAnswerRevealed) recorded=\(hasRecordedCurrentAnswer)")
        }
        .onChange(of: selectedAnswer?.text) { _, newValue in
            AppLog.diagnostic("activeSessionView.selectedAnswer.changed session=\(session.id.uuidString) new=\(newValue ?? "nil")")
        }
        .onChange(of: isAnswerRevealed) { _, newValue in
            AppLog.diagnostic("activeSessionView.isAnswerRevealed.changed session=\(session.id.uuidString) new=\(newValue)")
        }
        .onChange(of: hasRecordedCurrentAnswer) { _, newValue in
            AppLog.diagnostic("activeSessionView.hasRecorded.changed session=\(session.id.uuidString) new=\(newValue)")
        }
        .onChange(of: currentIndex) { _, newValue in
            let wordDescription = newValue < plannedWords.count ? "\(plannedWords[newValue].id.uuidString) \(plannedWords[newValue].wordKanji)" : "out-of-range"
            AppLog.diagnostic("activeSessionView.currentIndex.changed session=\(session.id.uuidString) new=\(newValue) word=\(wordDescription) planned=\(plannedWords.count)")
        }
    }

    private func startSession() {
        #if !os(iOS)
        AppLog.study.info("startSession.begin title=\(titleKey, privacy: .private) mode=\(studyMode.rawValue, privacy: .private) task=\(taskMode.rawValue, privacy: .private) direction=\(direction.rawValue, privacy: .private) level=\(levelFilter?.rawValue ?? "active", privacy: .private) size=\(isInfiniteSession ? "all" : String(sessionSize), privacy: .private) sourceWords=\(model.words.count, privacy: .private)")
        #endif
        AppLog.diagnostic("startSession.begin title=\(titleKey) mode=\(studyMode.rawValue) task=\(taskMode.rawValue) direction=\(direction.rawValue) level=\(levelFilter?.rawValue ?? "active") size=\(isInfiniteSession ? "all" : String(sessionSize)) sourceWords=\(model.words.count)")
        let request = SessionRequest(
            mode: studyMode,
            taskMode: taskMode,
            level: levelFilter,
            size: isInfiniteSession ? .all : .finite(sessionSize),
            settings: model.settings,
            cardTypes: cardTypes
        )
        plannedWords = SessionPlanner().plan(words: model.words, request: request, answers: model.answers, now: Date())
        #if !os(iOS)
        AppLog.study.info("startSession.planned count=\(plannedWords.count, privacy: .private)")
        #endif
        AppLog.diagnostic("startSession.planned count=\(plannedWords.count)")
        guard !plannedWords.isEmpty else {
            #if !os(iOS)
            AppLog.study.error("startSession.empty no cards match")
            #endif
            model.errorMessage = L10n.text("error.no_cards_match")
            return
        }
        plannedWords = plannedWords.filter { !answer(for: $0).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        #if !os(iOS)
        AppLog.study.info("startSession.filteredAnswerable count=\(plannedWords.count, privacy: .private)")
        #endif
        AppLog.diagnostic("startSession.filteredAnswerable count=\(plannedWords.count)")
        guard !plannedWords.isEmpty else {
            #if !os(iOS)
            AppLog.study.error("startSession.empty no answerable cards")
            #endif
            model.errorMessage = L10n.text("error.no_cards_match")
            return
        }
        completedSummary = nil
        currentIndex = 0
        correctAnswers = 0
        wrongAnswers = 0
        session = StudySession(
            startedAt: Date(),
            mode: studyMode,
            studyTaskMode: taskMode,
            levelFilter: levelFilter,
            direction: direction,
            requestedSize: isInfiniteSession ? nil : sessionSize,
            totalQuestions: isInfiniteSession ? 0 : plannedWords.count
        )
        #if !os(iOS)
        AppLog.study.info("startSession.end session=\(session?.id.uuidString ?? "nil", privacy: .private) firstWord=\(plannedWords.first?.id.uuidString ?? "nil", privacy: .private) firstKanji=\(plannedWords.first?.wordKanji ?? "nil", privacy: .private)")
        #endif
        AppLog.diagnostic("startSession.end session=\(session?.id.uuidString ?? "nil") firstWord=\(plannedWords.first?.id.uuidString ?? "nil") firstKanji=\(plannedWords.first?.wordKanji ?? "nil")")
        prepareOptions()
    }

    private func prepareOptions() {
        #if !os(iOS)
        AppLog.study.info("prepareOptions.begin index=\(currentIndex, privacy: .private) planned=\(plannedWords.count, privacy: .private)")
        #endif
        AppLog.diagnostic("prepareOptions.begin index=\(currentIndex) planned=\(plannedWords.count)")
        selectedAnswer = nil
        isAnswerRevealed = false
        hasRecordedCurrentAnswer = false
        isPromptHovered = false
        guard currentIndex < plannedWords.count else { return }
        currentOptions = makeOptions(
            for: plannedWords[currentIndex],
            candidates: availableWords
        )
        let word = plannedWords[currentIndex]
        #if !os(iOS)
        AppLog.study.info("prepareOptions.options word=\(word.id.uuidString, privacy: .private) kanji=\(word.wordKanji, privacy: .private) options=\(currentOptions.count, privacy: .private) correct=\(answer(for: word), privacy: .private)")
        #endif
        AppLog.diagnostic("prepareOptions.options word=\(word.id.uuidString) kanji=\(word.wordKanji) options=\(currentOptions.count) correct=\(answer(for: word))")
        guard !currentOptions.isEmpty else {
            #if !os(iOS)
            AppLog.study.error("prepareOptions.empty word=\(word.id.uuidString, privacy: .private) kanji=\(word.wordKanji, privacy: .private)")
            #endif
            model.errorMessage = L10n.text("error.no_cards_match")
            finishSession(abandoned: true)
            return
        }
    }

    private func submit(_ option: AnswerOption, session: StudySession, word: Word) {
        #if !os(iOS)
        AppLog.study.info("submit.begin session=\(session.id.uuidString, privacy: .private) word=\(word.id.uuidString, privacy: .private) kanji=\(word.wordKanji, privacy: .private) option=\(option.text, privacy: .private) correct=\(option.isCorrect, privacy: .private) autoRate=\(model.settings.autoRateAnswers, privacy: .private)")
        #endif
        AppLog.diagnostic("submit.begin session=\(session.id.uuidString) word=\(word.id.uuidString) kanji=\(word.wordKanji) option=\(option.text) correct=\(option.isCorrect) autoRate=\(model.settings.autoRateAnswers)")
        selectedAnswer = option
        isAnswerRevealed = true
        AnswerSoundPlayer.play(isCorrect: option.isCorrect, enabled: model.settings.answerSoundsEnabled)
        if model.settings.autoRateAnswers {
            recordRating(option.isCorrect ? .easy : .again, session: session, word: word)
        } else if !option.isCorrect {
            recordRating(.again, session: session, word: word)
        }
        #if !os(iOS)
        AppLog.study.info("submit.end selectedAnswerSet=\(selectedAnswer != nil, privacy: .private) revealed=\(isAnswerRevealed, privacy: .private) recorded=\(hasRecordedCurrentAnswer, privacy: .private)")
        #endif
        AppLog.diagnostic("submit.end selectedAnswerSet=\(selectedAnswer != nil) revealed=\(isAnswerRevealed) recorded=\(hasRecordedCurrentAnswer)")
    }

    private func revealAnswer(session: StudySession, word: Word) {
        #if !os(iOS)
        AppLog.study.info("revealAnswer session=\(session.id.uuidString, privacy: .private) word=\(word.id.uuidString, privacy: .private) kanji=\(word.wordKanji, privacy: .private)")
        #endif
        AppLog.diagnostic("revealAnswer.begin session=\(session.id.uuidString) word=\(word.id.uuidString) kanji=\(word.wordKanji)")
        isAnswerRevealed = true
        AnswerSoundPlayer.play(isCorrect: false, enabled: model.settings.answerSoundsEnabled)
        recordRating(.again, session: session, word: word)
        AppLog.diagnostic("revealAnswer.end session=\(session.id.uuidString) word=\(word.id.uuidString)")
    }

    private func recordRating(_ rating: ReviewRating, session: StudySession, word: Word) {
        guard !hasRecordedCurrentAnswer else { return }
        #if !os(iOS)
        AppLog.study.info("recordRating.begin session=\(session.id.uuidString, privacy: .private) word=\(word.id.uuidString, privacy: .private) kanji=\(word.wordKanji, privacy: .private) rating=\(rating.rawValue, privacy: .private)")
        #endif
        AppLog.diagnostic("recordRating.begin session=\(session.id.uuidString) word=\(word.id.uuidString) kanji=\(word.wordKanji) rating=\(rating.rawValue)")
        let selectedText = selectedAnswer?.text ?? (rating.answerGrade == .correct ? answer(for: word) : "")
        let correctText = answer(for: word)
        let isCorrect = selectedAnswer?.isCorrect ?? (rating.answerGrade == .correct)
        if isCorrect {
            correctAnswers += 1
        } else {
            wrongAnswers += 1
        }
        var updatedSession = session
        updatedSession.correctAnswers = correctAnswers
        updatedSession.wrongAnswers = wrongAnswers
        updatedSession.totalQuestions = isInfiniteSession ? correctAnswers + wrongAnswers : plannedWords.count
        updatedSession.finishedAt = !isInfiniteSession && currentIndex == plannedWords.count - 1 ? Date() : nil
        self.session = updatedSession
        hasRecordedCurrentAnswer = true
        #if !os(iOS)
        AppLog.study.info("recordRating.stateUpdated session=\(updatedSession.id.uuidString, privacy: .private) correct=\(correctAnswers, privacy: .private) wrong=\(wrongAnswers, privacy: .private) hasRecorded=\(hasRecordedCurrentAnswer, privacy: .private)")
        #endif
        AppLog.diagnostic("recordRating.stateUpdated session=\(updatedSession.id.uuidString) correct=\(correctAnswers) wrong=\(wrongAnswers) hasRecorded=\(hasRecordedCurrentAnswer)")
        deferredModelUpdate {
            #if !os(iOS)
            AppLog.study.info("recordRating.deferredSave.begin session=\(updatedSession.id.uuidString, privacy: .private) word=\(word.id.uuidString, privacy: .private)")
            #endif
            AppLog.diagnostic("recordRating.deferredSave.begin session=\(updatedSession.id.uuidString) word=\(word.id.uuidString)")
            model.recordSessionAnswer(
                session: updatedSession,
                word: word,
                selectedAnswer: selectedText,
                correctAnswer: correctText,
                isCorrect: isCorrect,
                reviewRating: rating
            )
            #if !os(iOS)
            AppLog.study.info("recordRating.deferredSave.end session=\(updatedSession.id.uuidString, privacy: .private) word=\(word.id.uuidString, privacy: .private)")
            #endif
            AppLog.diagnostic("recordRating.deferredSave.end session=\(updatedSession.id.uuidString) word=\(word.id.uuidString)")
        }
    }

    private func moveNext() {
        #if !os(iOS)
        AppLog.study.info("moveNext.begin index=\(currentIndex, privacy: .private) planned=\(plannedWords.count, privacy: .private) infinite=\(isInfiniteSession, privacy: .private)")
        #endif
        AppLog.diagnostic("moveNext.begin index=\(currentIndex) planned=\(plannedWords.count) infinite=\(isInfiniteSession) session=\(session?.id.uuidString ?? "nil")")
        if isInfiniteSession, !plannedWords.isEmpty {
            currentIndex = (currentIndex + 1) % plannedWords.count
            prepareOptions()
        } else if currentIndex + 1 >= plannedWords.count {
            finishSession(abandoned: false)
        } else {
            currentIndex += 1
            prepareOptions()
        }
        #if !os(iOS)
        AppLog.study.info("moveNext.end index=\(currentIndex, privacy: .private) sessionActive=\(session != nil, privacy: .private)")
        #endif
        let nextWord = currentIndex < plannedWords.count ? "\(plannedWords[currentIndex].id.uuidString) \(plannedWords[currentIndex].wordKanji)" : "none"
        AppLog.diagnostic("moveNext.end index=\(currentIndex) sessionActive=\(session != nil) nextWord=\(nextWord) options=\(currentOptions.count) selected=\(selectedAnswer != nil) revealed=\(isAnswerRevealed) recorded=\(hasRecordedCurrentAnswer)")
    }

    private func finishSession(abandoned: Bool) {
        #if !os(iOS)
        AppLog.study.info("finishSession.begin abandoned=\(abandoned, privacy: .private) session=\(session?.id.uuidString ?? "nil", privacy: .private) correct=\(correctAnswers, privacy: .private) wrong=\(wrongAnswers, privacy: .private)")
        #endif
        if var session {
            session.finishedAt = Date()
            session.wasAbandoned = abandoned
            session.correctAnswers = correctAnswers
            session.wrongAnswers = wrongAnswers
            session.totalQuestions = isInfiniteSession ? correctAnswers + wrongAnswers : plannedWords.count
            deferredModelUpdate {
                #if !os(iOS)
                AppLog.study.info("finishSession.deferredSave.begin session=\(session.id.uuidString, privacy: .private)")
                #endif
                model.saveSession(session)
                #if !os(iOS)
                AppLog.study.info("finishSession.deferredSave.end session=\(session.id.uuidString, privacy: .private)")
                #endif
            }
            completedSummary = SessionSummary(session: session)
        }
        session = nil
        plannedWords = []
        currentOptions = []
        selectedAnswer = nil
        currentIndex = 0
        #if !os(iOS)
        AppLog.study.info("finishSession.end")
        #endif
    }

    private func deferredModelUpdate(_ update: @escaping @Sendable @MainActor () -> Void) {
        Task { @MainActor in
            await Task.yield()
            update()
        }
    }

    private func sessionSummaryView(_ summary: SessionSummary) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(L10n.text("study.session_summary"))
                .font(.title2.bold())
            Grid(alignment: .leading, horizontalSpacing: 20, verticalSpacing: 8) {
                GridRow { Text(L10n.text("metric.answered")); Text("\(summary.totalQuestions)") }
                GridRow { Text(L10n.text("result.correct")); Text("\(summary.correctAnswers)") }
                GridRow { Text(L10n.text("result.wrong")); Text("\(summary.wrongAnswers)") }
                GridRow { Text(L10n.text("metric.accuracy")); Text(summary.accuracy.formatted(.percent.precision(.fractionLength(0)))) }
                GridRow { Text(L10n.text("field.status")); Text(summary.wasAbandoned ? L10n.text("status.abandoned") : L10n.text("status.finished")) }
            }
            HStack {
                Button(L10n.text("study.start_another_session"), systemImage: "play.fill") {
                    completedSummary = nil
                    startSession()
                }
                Button(L10n.text("study.change_settings"), systemImage: "slider.horizontal.3") {
                    completedSummary = nil
                }
            }
            Spacer()
        }
    }

    private func prompt(for word: Word) -> String {
        switch direction {
        case .kanjiToRU:
            return word.wordKanji
        case .hiraganaToRU:
            return word.wordHiragana
        case .ruToKanji:
            return studyTranslation(for: word)
        case .kanjiToHiragana:
            return word.wordKanji
        case .readingToKanji:
            if word.cardType == .kanji, let detail = model.kanjiDetail(for: word) {
                let summary = detail.readingSummary
                if !summary.isEmpty { return summary }
            }
            return word.wordHiragana
        case .mixed:
            return word.wordKanji
        }
    }

    private func answer(for word: Word) -> String {
        switch direction {
        case .kanjiToRU, .hiraganaToRU, .mixed:
            return studyTranslation(for: word)
        case .ruToKanji:
            return word.wordKanji
        case .readingToKanji:
            return word.wordKanji
        case .kanjiToHiragana:
            if word.cardType == .kanji, let detail = model.kanjiDetail(for: word) {
                let summary = detail.readingSummary
                if !summary.isEmpty { return summary }
            }
            return word.wordHiragana
        }
    }

    private func visiblePromptReadingHint(for word: Word) -> String? {
        guard model.settings.showFurigana else { return nil }
        guard direction != .hiraganaToRU else { return nil }
        guard isPromptHovered || isAnswerRevealed || selectedAnswer != nil else { return nil }
        let hint = promptReadingHelp(for: word).trimmingCharacters(in: .whitespacesAndNewlines)
        return hint.isEmpty ? nil : hint
    }

    private func promptReadingHelp(for word: Word) -> String {
        if word.cardType == .kanji, let detail = model.kanjiDetail(for: word) {
            let summary = detail.readingSummary
            if !summary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return summary
            }
        }
        return word.wordHiragana
    }

    private func visibleDefinition(for word: Word) -> String? {
        guard word.cardType != .kanji else { return nil }
        let definition = word.localizedDefinition(for: model.settings.language).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !definition.isEmpty else { return nil }
        guard !isNoisyStudyText(definition) else { return nil }
        guard definition != studyTranslation(for: word) else { return nil }
        return definition
    }

    private func visibleExample(for word: Word) -> (jp: String, translation: String)? {
        guard word.cardType != .kanji else { return nil }
        let jp = word.exampleJP.trimmingCharacters(in: .whitespacesAndNewlines)
        let translation = word.localizedExampleTranslation(for: model.settings.language).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !jp.isEmpty || !translation.isEmpty else { return nil }
        guard !isNoisyStudyText(jp), !isNoisyStudyText(translation) else { return nil }
        return (jp, translation)
    }

    private func visibleKanjiExamples(for word: Word) -> [KanjiExample]? {
        guard word.cardType == .kanji, let detail = model.kanjiDetail(for: word) else { return nil }
        let examples = detail.examples
            .filter {
                !$0.word.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
                !$0.reading.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
                !$0.localizedMeaning(for: model.settings.language).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            }
            .prefix(3)
        return examples.isEmpty ? nil : Array(examples)
    }

    private func isNoisyStudyText(_ text: String) -> Bool {
        let lowercased = text.lowercased()
        let noisyMarkers = ["вокабуляр", "карточка", "yandex", "pdf", "jlpt", "уровня n", "это слово"]
        return noisyMarkers.contains { lowercased.contains($0) }
    }

    private func studyTranslation(for word: Word) -> String {
        AnswerOptionGenerator.studyTranslation(from: word.localizedTranslation(for: model.settings.language))
    }

    private func makeOptions(for word: Word, candidates: [Word]) -> [AnswerOption] {
        let correctText = answer(for: word).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !correctText.isEmpty else { return [] }
        var seen = Set([correctText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()])
        let distractors = candidates.shuffled().compactMap { candidate -> AnswerOption? in
            guard candidate.id != word.id, !candidate.isArchived, candidate.status != .suspended else { return nil }
            let text = answer(for: candidate).trimmingCharacters(in: .whitespacesAndNewlines)
            let normalized = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !normalized.isEmpty, !seen.contains(normalized) else { return nil }
            seen.insert(normalized)
            return AnswerOption(text: text, definition: candidate.localizedDefinition(for: model.settings.language), isCorrect: false)
        }
        let options = [AnswerOption(text: correctText, definition: word.localizedDefinition(for: model.settings.language), isCorrect: true)]
            + Array(distractors.prefix(max(0, model.settings.answerOptionCount - 1)))
        guard !options.isEmpty else { return [] }
        return options.shuffled()
    }
}

private struct SessionSummary {
    var totalQuestions: Int
    var correctAnswers: Int
    var wrongAnswers: Int
    var wasAbandoned: Bool

    init(session: StudySession) {
        totalQuestions = session.totalQuestions
        correctAnswers = session.correctAnswers
        wrongAnswers = session.wrongAnswers
        wasAbandoned = session.wasAbandoned
    }

    var accuracy: Double {
        guard totalQuestions > 0 else { return 0 }
        return Double(correctAnswers) / Double(totalQuestions)
    }
}

struct KanjiStudyView: View {
    var body: some View {
        StudyView(
            titleKey: "section.kanji",
            readyIcon: "character",
            cardTypes: [.kanji],
            allowedDirections: [.kanjiToRU, .kanjiToHiragana, .readingToKanji, .ruToKanji],
            initialDirection: .kanjiToRU
        )
    }
}

private struct KanjiSessionDetailView: View {
    @EnvironmentObject private var model: AppModel
    var detail: KanjiDetail

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Divider()
            HStack(spacing: 14) {
                let readingSummary = detail.readingSummary
                if !readingSummary.isEmpty {
                    Label(readingSummary, systemImage: "textformat")
                }
                Label(String(format: L10n.text("kanji.strokes_format"), detail.strokeCount.map(String.init) ?? L10n.text("filter.none")), systemImage: "pencil.line")
                Label(String(format: L10n.text("kanji.radical_format"), detail.radicalLabel(for: model.settings.language)), systemImage: "square.grid.2x2")
            }
            .font(.caption)
            .foregroundStyle(.secondary)

            if !detail.examples.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text(L10n.text("kanji.examples"))
                        .font(.headline)
                    ForEach(detail.examples.prefix(3)) { example in
                        Text("\(example.word)（\(example.reading)） — \(example.localizedMeaning(for: model.settings.language))")
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }
}

struct VocabularyView: View {
    static let vocabularyCardTypes: Set<CardType> = [.vocabulary, .grammar, .phrase, .sentence]

    enum Tab: String, CaseIterable, Identifiable {
        case study
        case dictionary
        case statistics

        var id: String { rawValue }

        var title: String {
            switch self {
            case .study: L10n.text("vocabulary.tab.study")
            case .dictionary: L10n.text("vocabulary.tab.dictionary")
            case .statistics: L10n.text("vocabulary.tab.statistics")
            }
        }
    }

    @State private var tab: Tab = .study

    var body: some View {
        VStack(spacing: 0) {
            Picker("", selection: $tab) {
                ForEach(Tab.allCases) { tab in
                    Text(tab.title).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: 520)
            .padding(.top, 20)
            .padding(.horizontal, 28)

            switch tab {
            case .study:
                StudyView(
                    titleKey: "section.vocabulary",
                    readyIcon: "rectangle.stack",
                    cardTypes: Self.vocabularyCardTypes,
                    allowedDirections: CardDirection.allCases,
                    initialDirection: .kanjiToRU
                )
            case .dictionary:
                DictionaryView(cardTypes: Self.vocabularyCardTypes)
            case .statistics:
                StatisticsView(cardTypes: Self.vocabularyCardTypes)
            }
        }
    }
}

struct KanjiView: View {
    enum Tab: String, CaseIterable, Identifiable {
        case study
        case reference
        case statistics

        var id: String { rawValue }

        var title: String {
            switch self {
            case .study: L10n.text("kanji.tab.study")
            case .reference: L10n.text("kanji.tab.reference")
            case .statistics: L10n.text("kanji.tab.statistics")
            }
        }
    }

    @State private var tab: Tab = .study

    var body: some View {
        VStack(spacing: 0) {
            Picker("", selection: $tab) {
                ForEach(Tab.allCases) { tab in
                    Text(tab.title).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: 520)
            .padding(.top, 20)
            .padding(.horizontal, 28)

            switch tab {
            case .study:
                KanjiStudyView()
            case .reference:
                KanjiReferenceView()
            case .statistics:
                KanjiStatisticsView()
            }
        }
    }
}

struct KanjiReferenceView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var query = ""
    @State private var level: JLPTLevel?
    @State private var selection: KanjiDetail.ID?
    @State private var compactDetail: KanjiDetail?

    private var filteredDetails: [KanjiDetail] {
        let normalized = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return model.referenceKanjiDetails
            .filter { detail in
                guard let level else { return true }
                return detail.level == level
            }
            .filter { detail in
                guard !normalized.isEmpty else { return true }
                return searchableText(for: detail).contains(normalized)
            }
            .sorted { lhs, rhs in
                if lhs.level == rhs.level {
                    return (lhs.frequency ?? Int.max) < (rhs.frequency ?? Int.max)
                }
                return lhs.level.rawValue > rhs.level.rawValue
            }
    }

    private var selectedDetail: KanjiDetail? {
        if let selection, let detail = filteredDetails.first(where: { $0.id == selection }) {
            return detail
        }
        return filteredDetails.first
    }

    var body: some View {
        #if os(iOS)
        if horizontalSizeClass == .compact {
            compactBody
        } else {
            regularBody
        }
        #else
        regularBody
        #endif
    }

    private var regularBody: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline) {
                Text(L10n.text("kanji.reference.title"))
                    .font(.title.bold())
                Spacer()
                Text(String(format: L10n.text("kanji.count_format"), filteredDetails.count))
                    .foregroundStyle(.secondary)
            }

            HStack {
                TextField(L10n.text("kanji.search_placeholder"), text: $query)
                    .textFieldStyle(.roundedBorder)
                Picker(L10n.text("field.level"), selection: $level) {
                    Text(L10n.text("filter.all")).tag(nil as JLPTLevel?)
                    ForEach(JLPTLevel.allCases, id: \.self) { level in
                        Text(level.rawValue).tag(level as JLPTLevel?)
                    }
                }
                .frame(width: 160)
            }

            if filteredDetails.isEmpty {
                ContentUnavailableView(L10n.text("kanji.empty"), systemImage: "character.book.closed")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                HStack(alignment: .top, spacing: 20) {
                    Table(filteredDetails, selection: $selection) {
                        TableColumn(L10n.text("kanji.character")) { detail in
                            Text(detail.kanji)
                                .font(.title3.weight(.semibold))
                        }
                        TableColumn(L10n.text("field.level")) { detail in Text(detail.level.rawValue) }
                        TableColumn(L10n.text("kanji.meaning")) { detail in Text(detail.localizedMeaning(for: model.settings.language)).lineLimit(1) }
                        TableColumn(L10n.text("kanji.readings")) { detail in Text(detail.readings.prefix(3).joined(separator: ", ")).lineLimit(1) }
                    }
                    .frame(minWidth: 560)

                    if let selectedDetail {
                        KanjiDetailPanel(detail: selectedDetail)
                            .frame(minWidth: 360, maxWidth: 520, alignment: .topLeading)
                    }
                }
            }
        }
        .padding(28)
    }

    #if os(iOS)
    private var compactBody: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(L10n.text("kanji.reference.title"))
                    .font(.title2.bold())
                Spacer()
                Text(String(format: L10n.text("kanji.count_format"), filteredDetails.count))
                    .foregroundStyle(.secondary)
            }
            TextField(L10n.text("kanji.search_placeholder"), text: $query)
                .textFieldStyle(.roundedBorder)
            Picker(L10n.text("field.level"), selection: $level) {
                Text(L10n.text("filter.all")).tag(nil as JLPTLevel?)
                ForEach(JLPTLevel.allCases, id: \.self) { level in
                    Text(level.rawValue).tag(level as JLPTLevel?)
                }
            }
            .pickerStyle(.segmented)

            if filteredDetails.isEmpty {
                ContentUnavailableView(L10n.text("kanji.empty"), systemImage: "character.book.closed")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(filteredDetails) { detail in
                    Button {
                        compactDetail = detail
                    } label: {
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Text(detail.kanji)
                                .font(.title2.weight(.semibold))
                                .frame(width: 42, alignment: .leading)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(detail.localizedMeaning(for: model.settings.language))
                                    .font(.body)
                                    .foregroundStyle(.primary)
                                    .lineLimit(2)
                                Text("\(detail.level.rawValue) · \(detail.readings.prefix(3).joined(separator: ", "))")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                        .frame(maxWidth: .infinity, minHeight: 58, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                .listStyle(.plain)
            }
        }
        .padding(16)
        .sheet(item: $compactDetail) { detail in
            KanjiDetailPanel(detail: detail)
                .environmentObject(model)
                .padding(20)
        }
    }
    #endif

    private func searchableText(for detail: KanjiDetail) -> String {
        [
            detail.kanji,
            detail.level.rawValue,
            detail.meaningRU,
            detail.meaningEN,
            detail.rawMeaningEN,
            detail.readings.joined(separator: " "),
            detail.examples.map { "\($0.word) \($0.reading) \($0.meaningRU) \($0.meaningEN)" }.joined(separator: " ")
        ]
        .joined(separator: " ")
        .lowercased()
    }
}

struct KanjiDetailPanel: View {
    @EnvironmentObject private var model: AppModel
    var detail: KanjiDetail

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .top) {
                    Text(detail.kanji)
                        .font(.system(size: 72, weight: .semibold))
                    Spacer()
                    Text(detail.level.rawValue)
                        .font(.headline)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
                }

                if detail.isRetainedLocalCard {
                    Text(L10n.text("kanji.retained_local_card"))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }

                detailSection(L10n.text("kanji.meaning"), detail.localizedMeaning(for: model.settings.language))
                if !detail.onyomi.isEmpty {
                    detailSection(L10n.text("kanji.onyomi"), detail.onyomi.joined(separator: ", "))
                }
                if !detail.kunyomi.isEmpty {
                    detailSection(L10n.text("kanji.kunyomi"), detail.kunyomi.joined(separator: ", "))
                }
                if !detail.nanori.isEmpty {
                    detailSection(L10n.text("kanji.nanori"), detail.nanori.joined(separator: ", "))
                }
                if !detail.readings.isEmpty {
                    detailSection(L10n.text("kanji.example_readings"), detail.readings.joined(separator: ", "))
                }

                Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 8) {
                    GridRow { Text(L10n.text("kanji.strokes")); Text(optionalNumber(detail.strokeCount)) }
                    GridRow { Text(L10n.text("kanji.radical")); Text(detail.radicalLabel(for: model.settings.language)) }
                    GridRow { Text(L10n.text("kanji.frequency")); Text(optionalNumber(detail.frequency)) }
                    GridRow { Text(L10n.text("kanji.used_in")); Text(optionalNumber(detail.usedIn)) }
                }
                .foregroundStyle(.secondary)

                if !detail.examples.isEmpty {
                    Text(L10n.text("kanji.examples"))
                        .font(.headline)
                    ForEach(detail.examples) { example in
                        VStack(alignment: .leading, spacing: 3) {
                            Text("\(example.word)  \(example.reading)")
                                .font(.headline)
                            Text(example.localizedMeaning(for: model.settings.language))
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func detailSection(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.headline)
            Text(value)
                .textSelection(.enabled)
        }
    }

    private func optionalNumber(_ value: Int?) -> String {
        value.map(String.init) ?? L10n.text("filter.none")
    }
}

struct KanjiStatisticsView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    private var snapshot: StatisticsSnapshot {
        StatisticsService().snapshot(
            words: model.words,
            sessions: model.sessions,
            answers: model.answers,
            now: Date(),
            activeLevels: model.settings.activeLevels,
            cardTypes: [.kanji],
            mistakeLimit: 15,
            recentSessionLimit: 10
        )
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text(L10n.text("kanji.statistics.title"))
                    .font(.title.bold())

                Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 10) {
                    GridRow { Text(L10n.text("stats.total")); Text("\(snapshot.overall.total)") }
                    GridRow { Text(L10n.text("stats.new")); Text("\(snapshot.overall.new)") }
                    GridRow { Text(L10n.text("stats.learning")); Text("\(snapshot.overall.learning)") }
                    GridRow { Text(L10n.text("stats.review")); Text("\(snapshot.overall.review)") }
                    GridRow { Text(L10n.text("stats.mastered")); Text("\(snapshot.overall.mastered)") }
                    GridRow { Text(L10n.text("stats.due_today")); Text("\(snapshot.dueToday)") }
                }

                Divider()
                Text(L10n.text("stats.jlpt_progress"))
                    .font(.headline)
                horizontalStatisticsGrid {
                    kanjiJLPTProgressGrid
                }

                Divider()
                Text(L10n.text("stats.frequent_mistakes"))
                    .font(.headline)
                if snapshot.frequentMistakes.isEmpty {
                    Text(L10n.text("stats.no_mistakes")).foregroundStyle(.secondary)
                } else {
                    ForEach(snapshot.frequentMistakes) { word in
                        HStack {
                            Text(word.wordKanji)
                                .font(.title3.weight(.semibold))
                                .frame(width: 70, alignment: .leading)
                            Text(word.localizedTranslation(for: model.settings.language))
                                .lineLimit(1)
                            Spacer()
                            Text(String(format: L10n.text("stats.wrong_count_format"), word.wrongCount))
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                Divider()
                Text(L10n.text("stats.recent_sessions"))
                    .font(.headline)
                if snapshot.recentSessions.isEmpty {
                    Text(L10n.text("stats.no_sessions")).foregroundStyle(.secondary)
                } else {
                    Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 6) {
                        GridRow {
                            Text(L10n.text("answers.started")).bold()
                            Text(L10n.text("field.mode")).bold()
                            Text(L10n.text("field.task")).bold()
                            Text(L10n.text("answers.result")).bold()
                            Text(L10n.text("field.status")).bold()
                        }
                        ForEach(snapshot.recentSessions) { session in
                            GridRow {
                                Text(session.startedAt.formatted(date: .abbreviated, time: .shortened))
                                Text(session.mode.displayName)
                                Text(session.studyTaskMode.displayName)
                                Text("\(session.correctAnswers)/\(session.totalQuestions)")
                                Button(session.wasAbandoned ? L10n.text("status.abandoned") : L10n.text("status.finished")) {
                                    model.showSessionAnswers(session)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
            .padding(28)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var kanjiJLPTProgressGrid: some View {
        Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 6) {
            GridRow {
                Text(L10n.text("field.level")).bold()
                Text(L10n.text("stats.total")).bold()
                Text(L10n.text("stats.new")).bold()
                Text(L10n.text("stats.learning")).bold()
                Text(L10n.text("stats.review")).bold()
                Text(L10n.text("stats.mastered")).bold()
            }
            ForEach(JLPTLevel.allCases, id: \.self) { level in
                let counts = snapshot.byLevel[level] ?? StatusCounts(total: 0, new: 0, learning: 0, review: 0, mastered: 0, suspended: 0)
                GridRow {
                    Text(level.rawValue)
                    Text("\(counts.total)")
                    Text("\(counts.new)")
                    Text("\(counts.learning)")
                    Text("\(counts.review)")
                    Text("\(counts.mastered)")
                }
            }
        }
    }

    @ViewBuilder
    private func horizontalStatisticsGrid<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        #if os(iOS)
        if horizontalSizeClass == .compact {
            ScrollView(.horizontal, showsIndicators: false) {
                content()
                    .frame(minWidth: 560, alignment: .leading)
            }
        } else {
            content()
        }
        #else
        content()
        #endif
    }
}

struct DictionaryView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    var cardTypes: Set<CardType> = Set(CardType.allCases)
    @State private var query = ""
    @State private var level: JLPTLevel?
    @State private var source: WordSource?
    @State private var status: LearningStatus?
    @State private var includeArchived = false
    @State private var dueToday = false
    @State private var onlyOverrides = false
    @State private var selection = Set<Word.ID>()
    @State private var pendingBulkAction: BulkAction?
    @State private var isConfirmingOverrideReset = false
    @State private var areCompactFiltersExpanded = false

    private var filteredWords: [Word] {
        let searched = DictionarySearch.filter(
            words: model.words.filter { cardTypes.contains($0.cardType) },
            query: query,
            filters: DictionaryFilters(
                level: level,
                source: source,
                status: status,
                archivedOnly: includeArchived,
                dueToday: dueToday
            )
        )
        guard onlyOverrides else { return searched }
        let overrideIDs = Set(model.overrides.map(\.builtinWordID))
        return searched.filter { overrideIDs.contains($0.id) }
    }

    var body: some View {
        #if os(iOS)
        if horizontalSizeClass == .compact {
            compactBody
        } else {
            regularBody
        }
        #else
        regularBody
        #endif
    }

    private var regularBody: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(L10n.text("section.dictionary"))
                    .font(.title.bold())
                Spacer()
                Button(L10n.text("action.edit"), systemImage: "pencil") {
                    if let id = selection.first, let word = model.words.first(where: { $0.id == id }) {
                        model.showEditor(for: word)
                    }
                }
                .disabled(selection.count != 1)
                .accessibilityLabel(L10n.text("accessibility.edit_selected"))
                Button(L10n.text("action.add"), systemImage: "plus") {
                    model.showNewWordEditor()
                }
                .accessibilityLabel(L10n.text("accessibility.add_word"))
            }
            HStack {
                Button(L10n.text("action.archive"), systemImage: "archivebox") {
                    pendingBulkAction = .archive
                }
                .disabled(selection.isEmpty)
                .accessibilityLabel(L10n.text("accessibility.archive_selected"))
                Button(L10n.text("action.reset"), systemImage: "arrow.counterclockwise") {
                    pendingBulkAction = .resetProgress
                }
                .disabled(selection.isEmpty)
                .accessibilityLabel(L10n.text("accessibility.reset_selected_progress"))
                Button(L10n.text("action.suspend"), systemImage: "pause.circle") {
                    pendingBulkAction = .suspend
                }
                .disabled(selection.isEmpty)
                .accessibilityLabel(L10n.text("accessibility.suspend_selected"))
                Button(L10n.text("action.unsuspend"), systemImage: "play.circle") {
                    pendingBulkAction = .unsuspend
                }
                .disabled(selection.isEmpty)
                .accessibilityLabel(L10n.text("accessibility.unsuspend_selected"))
                Button(L10n.text("action.unarchive"), systemImage: "archivebox.fill") {
                    pendingBulkAction = .unarchive
                }
                .disabled(selection.isEmpty)
                .accessibilityLabel(L10n.text("accessibility.unarchive_selected"))
                Spacer()
            }
            TextField(L10n.text("dictionary.search_placeholder"), text: $query)
                .textFieldStyle(.roundedBorder)
                .accessibilityLabel(L10n.text("accessibility.dictionary_search"))
            HStack {
                Picker(L10n.text("field.level"), selection: $level) {
                    Text(L10n.text("filter.all")).tag(nil as JLPTLevel?)
                    ForEach(JLPTLevel.allCases, id: \.self) { level in
                        Text(level.rawValue).tag(level as JLPTLevel?)
                    }
                }
                .frame(width: 120)
                Picker(L10n.text("field.source"), selection: $source) {
                    Text(L10n.text("filter.all")).tag(nil as WordSource?)
                    ForEach(WordSource.allCases, id: \.self) { source in
                        Text(source.displayName).tag(source as WordSource?)
                    }
                }
                .frame(width: 150)
                Picker(L10n.text("field.status"), selection: $status) {
                    Text(L10n.text("filter.all")).tag(nil as LearningStatus?)
                    ForEach(LearningStatus.allCases, id: \.self) { status in
                        Text(status.displayName).tag(status as LearningStatus?)
                    }
                }
                .frame(width: 190)
                Toggle(L10n.text("filter.archived"), isOn: $includeArchived)
                Toggle(L10n.text("filter.due"), isOn: $dueToday)
                Toggle(L10n.text("filter.overrides"), isOn: $onlyOverrides)
                Spacer()
                Button(L10n.text("action.reset_overrides"), systemImage: "arrow.uturn.backward") {
                    isConfirmingOverrideReset = true
                }
                .disabled(selectedOverrideIDs.isEmpty)
                .accessibilityLabel(L10n.text("accessibility.reset_overrides_selected"))
            }
            .lineLimit(1)
            Table(filteredWords, selection: $selection) {
                TableColumn(L10n.text("column.japanese")) { word in
                    DictionaryJapaneseCell(word: word)
                    .contentShape(Rectangle())
                    .onTapGesture(count: 2) {
                        model.showEditor(for: word)
                    }
                    .contextMenu {
                        Button(word.source == .builtin ? L10n.text("action.override") : L10n.text("action.edit")) {
                            model.showEditor(for: word)
                        }
                        Button(L10n.text("action.select")) {
                            selection = [word.id]
                        }
                    }
                }
                TableColumn(L10n.text("column.translation")) { word in
                    Text(word.localizedTranslation(for: model.settings.language)).lineLimit(1)
                }
                TableColumn(L10n.text("field.level")) { Text($0.level.rawValue) }
                TableColumn(L10n.text("field.source")) { word in
                    Label(word.source.displayName, systemImage: word.source == .builtin ? "lock" : "pencil")
                        .foregroundStyle(word.source == .builtin ? .secondary : .primary)
                }
                TableColumn(L10n.text("field.type")) { Text($0.cardType.displayName) }
                TableColumn(L10n.text("field.status")) { Text($0.status.displayName) }
                TableColumn(L10n.text("column.action")) { word in
                    Button(word.source == .builtin ? L10n.text("action.override") : L10n.text("action.edit")) {
                        model.showEditor(for: word)
                    }
                    .accessibilityLabel(word.source == .builtin ? L10n.text("accessibility.override_card") : L10n.text("accessibility.edit_card"))
                }
            }
        }
        .padding(28)
            .onChange(of: model.focusedDictionaryWordID) { _, newValue in
            guard let newValue else { return }
            selection = [newValue]
            model.focusedDictionaryWordID = nil
        }
        .onChange(of: model.focusedDictionaryLevel) { _, newValue in
            guard let newValue else { return }
            level = newValue
            model.focusedDictionaryLevel = nil
        }
        .confirmationDialog(pendingBulkAction?.confirmationTitle(selectionCount: selection.count) ?? "", isPresented: Binding(
            get: { pendingBulkAction != nil },
            set: { if !$0 { pendingBulkAction = nil } }
        )) {
            Button(pendingBulkAction?.actionTitle ?? L10n.text("action.apply"), role: pendingBulkAction?.isDestructive == true ? .destructive : nil) {
                runPendingBulkAction()
            }
            Button(L10n.text("action.cancel"), role: .cancel) {
                pendingBulkAction = nil
            }
        }
        .confirmationDialog(String(format: L10n.text("confirm.reset_overrides_format"), selectedOverrideIDs.count), isPresented: $isConfirmingOverrideReset) {
            Button(L10n.text("action.reset_overrides"), role: .destructive) {
                model.resetOverrides(for: selectedOverrideIDs)
                selection.subtract(selectedOverrideIDs)
            }
            Button(L10n.text("action.cancel"), role: .cancel) {}
        }
    }

    #if os(iOS)
    private var compactBody: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(L10n.text("section.dictionary"))
                    .font(.title2.bold())
                Spacer()
                Menu {
                    Button(L10n.text("action.add"), systemImage: "plus") {
                        model.showNewWordEditor()
                    }
                    Button(L10n.text("action.archive"), systemImage: "archivebox") {
                        pendingBulkAction = .archive
                    }
                    .disabled(selection.isEmpty)
                    Button(L10n.text("action.reset"), systemImage: "arrow.counterclockwise") {
                        pendingBulkAction = .resetProgress
                    }
                    .disabled(selection.isEmpty)
                    Button(L10n.text("action.suspend"), systemImage: "pause.circle") {
                        pendingBulkAction = .suspend
                    }
                    .disabled(selection.isEmpty)
                    Button(L10n.text("action.unsuspend"), systemImage: "play.circle") {
                        pendingBulkAction = .unsuspend
                    }
                    .disabled(selection.isEmpty)
                    Button(L10n.text("action.unarchive"), systemImage: "archivebox.fill") {
                        pendingBulkAction = .unarchive
                    }
                    .disabled(selection.isEmpty)
                    Button(L10n.text("action.reset_overrides"), systemImage: "arrow.uturn.backward") {
                        isConfirmingOverrideReset = true
                    }
                    .disabled(selectedOverrideIDs.isEmpty)
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.title3)
                }
            }

            TextField(L10n.text("dictionary.search_placeholder"), text: $query)
                .textFieldStyle(.roundedBorder)
                .accessibilityLabel(L10n.text("accessibility.dictionary_search"))

            VStack(spacing: 8) {
                Picker(L10n.text("field.level"), selection: $level) {
                    Text(L10n.text("filter.all")).tag(nil as JLPTLevel?)
                    ForEach(JLPTLevel.allCases, id: \.self) { level in
                        Text(level.rawValue).tag(level as JLPTLevel?)
                    }
                }
                .pickerStyle(.segmented)

                DisclosureGroup(isExpanded: $areCompactFiltersExpanded) {
                    VStack(spacing: 0) {
                        compactFilterRow(title: L10n.text("field.source"), value: source?.displayName ?? L10n.text("filter.all")) {
                            Button(L10n.text("filter.all")) { source = nil }
                            ForEach(WordSource.allCases, id: \.self) { source in
                                Button(source.displayName) { self.source = source }
                            }
                        }
                        Divider()
                        compactFilterRow(title: L10n.text("field.status"), value: status?.displayName ?? L10n.text("filter.all")) {
                            Button(L10n.text("filter.all")) { status = nil }
                            ForEach(LearningStatus.allCases, id: \.self) { status in
                                Button(status.displayName) { self.status = status }
                            }
                        }
                        Divider()
                        Toggle(L10n.text("filter.archived"), isOn: $includeArchived)
                            .padding(.vertical, 10)
                        Divider()
                        Toggle(L10n.text("filter.due"), isOn: $dueToday)
                            .padding(.vertical, 10)
                        Divider()
                        Toggle(L10n.text("filter.overrides"), isOn: $onlyOverrides)
                            .padding(.vertical, 10)
                    }
                    .padding(.top, 8)
                } label: {
                    Text(L10n.text("dictionary.filters"))
                        .font(.headline)
                }
                .padding(12)
                .background(.background.secondary, in: RoundedRectangle(cornerRadius: 14))
            }

            if filteredWords.isEmpty {
                ContentUnavailableView(L10n.text("dictionary.empty"), systemImage: "tray")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(filteredWords) { word in
                    Button {
                        selection = [word.id]
                        model.showEditor(for: word)
                    } label: {
                        HStack(alignment: .top, spacing: 12) {
                            DictionaryJapaneseCell(word: word)
                                .frame(minWidth: 88, alignment: .leading)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(word.localizedTranslation(for: model.settings.language))
                                    .foregroundStyle(.primary)
                                    .lineLimit(2)
                                Text("\(word.level.rawValue) · \(word.cardType.displayName) · \(word.status.displayName)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            if selection.contains(word.id) {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(.blue)
                            }
                        }
                        .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button(L10n.text("action.edit")) {
                            selection = [word.id]
                            model.showEditor(for: word)
                        }
                        Button(L10n.text("action.archive"), role: .destructive) {
                            selection = [word.id]
                            pendingBulkAction = .archive
                        }
                    }
                    .contextMenu {
                        Button(L10n.text("action.select")) {
                            if selection.contains(word.id) {
                                selection.remove(word.id)
                            } else {
                                selection.insert(word.id)
                            }
                        }
                        Button(word.source == .builtin ? L10n.text("action.override") : L10n.text("action.edit")) {
                            selection = [word.id]
                            model.showEditor(for: word)
                        }
                    }
                }
                .listStyle(.plain)
            }
        }
        .padding(16)
        .onChange(of: model.focusedDictionaryWordID) { _, newValue in
            guard let newValue else { return }
            selection = [newValue]
            model.focusedDictionaryWordID = nil
        }
        .onChange(of: model.focusedDictionaryLevel) { _, newValue in
            guard let newValue else { return }
            level = newValue
            model.focusedDictionaryLevel = nil
        }
        .confirmationDialog(pendingBulkAction?.confirmationTitle(selectionCount: selection.count) ?? "", isPresented: Binding(
            get: { pendingBulkAction != nil },
            set: { if !$0 { pendingBulkAction = nil } }
        )) {
            Button(pendingBulkAction?.actionTitle ?? L10n.text("action.apply"), role: pendingBulkAction?.isDestructive == true ? .destructive : nil) {
                runPendingBulkAction()
            }
            Button(L10n.text("action.cancel"), role: .cancel) {
                pendingBulkAction = nil
            }
        }
        .confirmationDialog(String(format: L10n.text("confirm.reset_overrides_format"), selectedOverrideIDs.count), isPresented: $isConfirmingOverrideReset) {
            Button(L10n.text("action.reset_overrides"), role: .destructive) {
                model.resetOverrides(for: selectedOverrideIDs)
                selection.subtract(selectedOverrideIDs)
            }
            Button(L10n.text("action.cancel"), role: .cancel) {}
        }
    }

    #if os(iOS)
    private func compactFilterRow<Content: View>(
        title: String,
        value: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        HStack(spacing: 10) {
            Text(title)
                .lineLimit(1)
            Spacer(minLength: 10)
            Menu {
                content()
            } label: {
                HStack(spacing: 4) {
                    Text(value)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.caption.weight(.semibold))
                }
            }
        }
        .padding(.vertical, 10)
    }
    #endif
    #endif

    private var selectedOverrideIDs: Set<Word.ID> {
        let overrideIDs = Set(model.overrides.map(\.builtinWordID))
        return selection.intersection(overrideIDs)
    }

    private func applyBulk(_ operation: ([Word]) -> [Word]) {
        let selectedWords = model.words.filter { selection.contains($0.id) }
        model.updateWords(operation(selectedWords))
        selection.removeAll()
    }

    private func runPendingBulkAction() {
        guard let pendingBulkAction else { return }
        switch pendingBulkAction {
        case .archive:
            applyBulk { WordBulkOperations.setArchived(true, words: $0, now: Date()) }
        case .resetProgress:
            applyBulk { WordBulkOperations.resetProgress(words: $0, now: Date()) }
        case .suspend:
            applyBulk { WordBulkOperations.setSuspended(true, words: $0, now: Date()) }
        case .unsuspend:
            applyBulk { WordBulkOperations.setSuspended(false, words: $0, now: Date()) }
        case .unarchive:
            applyBulk { WordBulkOperations.setArchived(false, words: $0, now: Date()) }
        }
        self.pendingBulkAction = nil
    }
}

private struct DictionaryJapaneseCell: View {
    var word: Word
    @State private var isHovered = false

    var body: some View {
        VStack(alignment: .leading) {
            Text(word.wordKanji)
            if isHovered {
                Text(word.wordHiragana)
                    .foregroundStyle(.secondary)
            }
        }
        .onHover { isHovered = $0 }
        .help(word.wordHiragana)
    }
}

private enum BulkAction: Equatable {
    case archive
    case resetProgress
    case suspend
    case unsuspend
    case unarchive

    var isDestructive: Bool {
        switch self {
        case .archive, .resetProgress, .suspend:
            true
        case .unsuspend, .unarchive:
            false
        }
    }

    var actionTitle: String {
        switch self {
        case .archive:
            L10n.text("action.archive")
        case .resetProgress:
            L10n.text("action.reset_progress")
        case .suspend:
            L10n.text("action.suspend")
        case .unsuspend:
            L10n.text("action.unsuspend")
        case .unarchive:
            L10n.text("action.unarchive")
        }
    }

    func confirmationTitle(selectionCount: Int) -> String {
        String(format: L10n.text("confirm.apply_named_action_format"), actionTitle, selectionCount)
    }
}

struct GrammarView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var query = ""
    @State private var level: GrammarLevelFilter = .all
    @State private var selection: GrammarPoint.ID?
    @State private var compactPoint: GrammarPoint?

    private var unavailableFavoriteIDs: [String] {
        guard model.hasLoadedGrammarResource else { return [] }
        return GrammarFavoriteAvailability.unavailableIDs(
            favorites: model.settings.favoriteGrammarIDs,
            points: model.grammarPoints
        )
    }

    private func suggestedPoints(for legacyID: String) -> [GrammarPoint] {
        guard let entry = model.grammarFavoriteSuggestions?.entries[legacyID],
              entry.kind == "suggested", !entry.candidateIDs.isEmpty,
              Set(entry.candidateIDs).count == entry.candidateIDs.count else { return [] }
        let byID = Dictionary(model.grammarPoints.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let matches = entry.candidateIDs.compactMap { byID[$0] }
        return matches.count == entry.candidateIDs.count ? matches : []
    }

    private func openSuggestedPoint(_ point: GrammarPoint) {
        #if os(iOS)
        if horizontalSizeClass == .compact {
            compactPoint = point
            return
        }
        #endif
        query = ""
        level = .all
        selection = point.id
    }

    @ViewBuilder
    private var unavailableFavoritesNotice: some View {
        if !unavailableFavoriteIDs.isEmpty {
            DisclosureGroup(L10n.format("grammar.unavailable_favorites_count", unavailableFavoriteIDs.count)) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(L10n.text("grammar.unavailable_favorites_explanation"))
                    if model.grammarFavoriteSuggestions != nil {
                        Text(L10n.text("grammar.favorite_suggestions_explanation"))
                    }
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 4) {
                            ForEach(unavailableFavoriteIDs, id: \.self) { id in
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(id).textSelection(.enabled)
                                    ForEach(suggestedPoints(for: id)) { point in
                                        Button {
                                            openSuggestedPoint(point)
                                        } label: {
                                            Text("\(point.level.rawValue) · \(point.localizedTitle(for: model.settings.language))")
                                        }
                                        .buttonStyle(.plain)
                                        .foregroundStyle(.tint)
                                    }
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 120)
                }
                .font(.callout)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var filteredPoints: [GrammarPoint] {
        GrammarPointSearch.filter(model.grammarPoints, query: query, level: level.level)
            .sorted { lhs, rhs in
                let lhsFavorite = model.settings.favoriteGrammarIDs.contains(lhs.id)
                let rhsFavorite = model.settings.favoriteGrammarIDs.contains(rhs.id)
                if lhsFavorite != rhsFavorite {
                    return lhsFavorite && !rhsFavorite
                }
                if lhs.level != rhs.level {
                    return lhs.level.rank < rhs.level.rank
                }
                return lhs.id < rhs.id
            }
    }

    private var selectedPoint: GrammarPoint? {
        if let selection, let point = filteredPoints.first(where: { $0.id == selection }) {
            return point
        }
        return filteredPoints.first
    }

    var body: some View {
        #if os(iOS)
        if horizontalSizeClass == .compact {
            compactBody
        } else {
            regularBody
        }
        #else
        regularBody
        #endif
    }

    private var regularBody: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(L10n.text("section.grammar"))
                    .font(.title.bold())
                Spacer()
                Text(L10n.format("grammar.count", model.grammarPoints.count))
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 12) {
                TextField(L10n.text("grammar.search_placeholder"), text: $query)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityLabel(L10n.text("grammar.search_placeholder"))
                Picker(L10n.text("field.level"), selection: $level) {
                    ForEach(GrammarLevelFilter.allCases) { filter in
                        Text(filter.displayName).tag(filter)
                    }
                }
                .frame(width: 140)
            }

            unavailableFavoritesNotice

            if filteredPoints.isEmpty {
                ContentUnavailableView(L10n.text("grammar.empty"), systemImage: "text.book.closed")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                HStack(alignment: .top, spacing: 18) {
                    Table(filteredPoints, selection: $selection) {
                        TableColumn("") { point in
                            Button {
                                model.toggleFavoriteGrammar(point.id)
                            } label: {
                                Image(systemName: model.settings.favoriteGrammarIDs.contains(point.id) ? "star.fill" : "star")
                                    .foregroundStyle(model.settings.favoriteGrammarIDs.contains(point.id) ? .yellow : .secondary)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(L10n.text(model.settings.favoriteGrammarIDs.contains(point.id) ? "grammar.unfavorite" : "grammar.favorite"))
                        }
                        .width(34)
                        TableColumn(L10n.text("field.level")) { point in
                            Text(point.level.rawValue)
                                .font(.callout.weight(.semibold))
                        }
                        .width(54)
                        TableColumn(L10n.text("grammar.title")) { point in
                            VStack(alignment: .leading, spacing: 3) {
                                Text(point.localizedTitle(for: model.settings.language))
                                    .lineLimit(2)
                            }
                        }
                    }
                    .frame(minWidth: 420)
                    .onAppear {
                        selection = selectedPoint?.id
                    }
                    .onChange(of: query) { _, _ in
                        selection = selectedPoint?.id
                    }
                    .onChange(of: level) { _, _ in
                        selection = selectedPoint?.id
                    }

                    Divider()

                    if let selectedPoint {
                        GrammarDetailView(
                            point: selectedPoint,
                            isFavorite: model.settings.favoriteGrammarIDs.contains(selectedPoint.id),
                            onToggleFavorite: { model.toggleFavoriteGrammar(selectedPoint.id) }
                        )
                            .frame(minWidth: 420, maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
            }
        }
        .padding(28)
    }

    #if os(iOS)
    private var compactBody: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(L10n.text("section.grammar"))
                    .font(.title2.bold())
                Spacer()
                Text(L10n.format("grammar.count", model.grammarPoints.count))
                    .foregroundStyle(.secondary)
            }
            TextField(L10n.text("grammar.search_placeholder"), text: $query)
                .textFieldStyle(.roundedBorder)
                .accessibilityLabel(L10n.text("grammar.search_placeholder"))
            Picker(L10n.text("field.level"), selection: $level) {
                ForEach(GrammarLevelFilter.allCases) { filter in
                    Text(filter.displayName).tag(filter)
                }
            }
            .pickerStyle(.segmented)

            unavailableFavoritesNotice

            if filteredPoints.isEmpty {
                ContentUnavailableView(L10n.text("grammar.empty"), systemImage: "text.book.closed")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(filteredPoints) { point in
                    HStack(alignment: .top, spacing: 12) {
                        Button {
                            model.toggleFavoriteGrammar(point.id)
                        } label: {
                            Image(systemName: model.settings.favoriteGrammarIDs.contains(point.id) ? "star.fill" : "star")
                                .foregroundStyle(model.settings.favoriteGrammarIDs.contains(point.id) ? .yellow : .secondary)
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(L10n.text(model.settings.favoriteGrammarIDs.contains(point.id) ? "grammar.unfavorite" : "grammar.favorite"))

                        Button {
                            compactPoint = point
                        } label: {
                            HStack(alignment: .top, spacing: 12) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(point.localizedTitle(for: model.settings.language))
                                        .foregroundStyle(.primary)
                                        .lineLimit(2)
                                    Text(point.level.rawValue)
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                            }
                            .frame(maxWidth: .infinity, minHeight: 58, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .listStyle(.plain)
            }
        }
        .padding(16)
        .sheet(item: $compactPoint) { point in
            NavigationStack {
                GrammarDetailView(
                    point: point,
                    isFavorite: model.settings.favoriteGrammarIDs.contains(point.id),
                    onToggleFavorite: { model.toggleFavoriteGrammar(point.id) }
                )
                .environmentObject(model)
                .padding(20)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(L10n.text("action.close")) {
                            compactPoint = nil
                        }
                    }
                }
            }
        }
    }
    #endif
}

private struct GrammarDetailView: View {
    @EnvironmentObject private var model: AppModel

    var point: GrammarPoint
    var isFavorite: Bool
    var onToggleFavorite: () -> Void

    private var shouldShowFormation: Bool {
        let formation = point.formation.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !formation.isEmpty else { return false }
        if !point.aliases.isEmpty && formation == point.aliases.joined(separator: " / ") {
            return false
        }
        let compactTitle = point.title.replacingOccurrences(of: " ", with: "")
        let compactFormation = formation.replacingOccurrences(of: " ", with: "")
        return !compactTitle.contains(compactFormation)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .firstTextBaseline) {
                    Button(action: onToggleFavorite) {
                        Image(systemName: isFavorite ? "star.fill" : "star")
                            .foregroundStyle(isFavorite ? .yellow : .secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L10n.text(isFavorite ? "grammar.unfavorite" : "grammar.favorite"))

                    Text(point.localizedTitle(for: model.settings.language))
                        .font(.title2.bold())
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Text(point.level.rawValue)
                        .font(.headline)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
                }

                grammarSection(L10n.text("grammar.explanation")) {
                    Text(point.localizedExplanation(for: model.settings.language))
                        .textSelection(.enabled)
                }

                if shouldShowFormation {
                    grammarSection(L10n.text("grammar.formation")) {
                        Text(point.formation)
                            .textSelection(.enabled)
                    }
                }

                if !point.exampleJP.isEmpty || !point.localizedExampleTranslation(for: model.settings.language).isEmpty {
                    grammarSection(L10n.text("grammar.examples")) {
                        VStack(alignment: .leading, spacing: 8) {
                            if !point.exampleJP.isEmpty {
                                Text(point.exampleJP)
                                    .font(.title3)
                                    .textSelection(.enabled)
                            }
                            let exampleTranslation = point.localizedExampleTranslation(for: model.settings.language)
                            if !exampleTranslation.isEmpty {
                                Text(exampleTranslation)
                                    .foregroundStyle(.secondary)
                                    .textSelection(.enabled)
                            }
                        }
                    }
                }

                EmptyView()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func grammarSection<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.headline)
            content()
        }
    }
}

private extension GrammarPoint {
    func localizedTitle(for language: AppLanguage) -> String {
        guard language == .en else { return title }
        let meaning = meaningEN.removingGenericGrammarMeaningPrefix
        let pattern = englishTitlePattern.trimmingCharacters(in: .whitespacesAndNewlines)
        if !pattern.isEmpty && !meaning.isEmpty && pattern != meaning {
            return "\(pattern) - \(meaning)"
        }
        if !meaning.isEmpty { return meaning }
        if !pattern.isEmpty { return pattern }
        return title
    }

    func localizedExplanation(for language: AppLanguage) -> String {
        language == .en && !explanationEN.isEmpty ? explanationEN : explanationRU
    }

    func localizedExampleTranslation(for language: AppLanguage) -> String {
        language == .en && !exampleEN.isEmpty ? exampleEN : exampleRU
    }

    private var englishTitlePattern: String {
        if let alias = aliases.first(where: { !$0.containsCyrillicForUI }) {
            return alias
        }
        let formationValue = formation.trimmingCharacters(in: .whitespacesAndNewlines)
        if !formationValue.isEmpty && !formationValue.containsCyrillicForUI {
            return formationValue
        }
        return ""
    }
}

private extension String {
    var removingGenericGrammarMeaningPrefix: String {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        for prefix in ["grammar pattern ", "grammar point: ", "grammar point "] where trimmed.lowercased().hasPrefix(prefix) {
            return String(trimmed.dropFirst(prefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return trimmed
    }

    var containsCyrillicForUI: Bool {
        unicodeScalars.contains { scalar in
            (0x0400...0x052F).contains(Int(scalar.value))
        }
    }
}

private struct KanaView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var sessionItems: [KanaQuizItem] = []
    @State private var currentIndex = 0
    @State private var options: [String] = []
    @State private var selectedOption: String?
    @State private var correctAnswers = 0
    @State private var wrongAnswers = 0
    @State private var completedSummary: KanaSessionSummary?

    private let hiraganaRows: [[(String, String)]] = [
        [("あ", "a"), ("い", "i"), ("う", "u"), ("え", "e"), ("お", "o")],
        [("か", "ka"), ("き", "ki"), ("く", "ku"), ("け", "ke"), ("こ", "ko")],
        [("さ", "sa"), ("し", "shi"), ("す", "su"), ("せ", "se"), ("そ", "so")],
        [("た", "ta"), ("ち", "chi"), ("つ", "tsu"), ("て", "te"), ("と", "to")],
        [("な", "na"), ("に", "ni"), ("ぬ", "nu"), ("ね", "ne"), ("の", "no")],
        [("は", "ha"), ("ひ", "hi"), ("ふ", "fu"), ("へ", "he"), ("ほ", "ho")],
        [("ま", "ma"), ("み", "mi"), ("む", "mu"), ("め", "me"), ("も", "mo")],
        [("や", "ya"), ("", ""), ("ゆ", "yu"), ("", ""), ("よ", "yo")],
        [("ら", "ra"), ("り", "ri"), ("る", "ru"), ("れ", "re"), ("ろ", "ro")],
        [("わ", "wa"), ("", ""), ("ん", "n"), ("", ""), ("を", "wo")]
    ]

    private let katakanaRows: [[(String, String)]] = [
        [("ア", "a"), ("イ", "i"), ("ウ", "u"), ("エ", "e"), ("オ", "o")],
        [("カ", "ka"), ("キ", "ki"), ("ク", "ku"), ("ケ", "ke"), ("コ", "ko")],
        [("サ", "sa"), ("シ", "shi"), ("ス", "su"), ("セ", "se"), ("ソ", "so")],
        [("タ", "ta"), ("チ", "chi"), ("ツ", "tsu"), ("テ", "te"), ("ト", "to")],
        [("ナ", "na"), ("ニ", "ni"), ("ヌ", "nu"), ("ネ", "ne"), ("ノ", "no")],
        [("ハ", "ha"), ("ヒ", "hi"), ("フ", "fu"), ("ヘ", "he"), ("ホ", "ho")],
        [("マ", "ma"), ("ミ", "mi"), ("ム", "mu"), ("メ", "me"), ("モ", "mo")],
        [("ヤ", "ya"), ("", ""), ("ユ", "yu"), ("", ""), ("ヨ", "yo")],
        [("ラ", "ra"), ("リ", "ri"), ("ル", "ru"), ("レ", "re"), ("ロ", "ro")],
        [("ワ", "wa"), ("", ""), ("ン", "n"), ("", ""), ("ヲ", "wo")]
    ]

    private var allKanaItems: [KanaQuizItem] {
        (hiraganaRows + katakanaRows)
            .flatMap { $0 }
            .filter { !$0.0.isEmpty && !$0.1.isEmpty }
            .map { KanaQuizItem(kana: $0.0, reading: $0.1) }
    }

    var body: some View {
        if let completedSummary {
            VStack(alignment: .leading, spacing: 16) {
                Text(L10n.text("kana.session_complete"))
                    .font(.title.bold())
                Text(String(format: L10n.text("kana.result_format"), completedSummary.correct, completedSummary.total))
                    .font(.headline)
                Button(L10n.text("kana.start_session"), systemImage: "play.fill") {
                    startSession()
                }
                .buttonStyle(.borderedProminent)
            }
            .padding(kanaScreenPadding)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        } else if let item = currentItem {
            kanaSessionView(item: item)
                .padding(kanaScreenPadding)
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    HStack {
                        Text(L10n.text("section.kana"))
                            .font(.title.bold())
                        Spacer()
                        Button(L10n.text("kana.start_session"), systemImage: "play.fill") {
                            startSession()
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    #if os(iOS)
                    if horizontalSizeClass == .compact {
                        VStack(alignment: .leading, spacing: 24) {
                            responsiveKanaTable(title: L10n.text("kana.hiragana"), rows: hiraganaRows)
                            responsiveKanaTable(title: L10n.text("kana.katakana"), rows: katakanaRows)
                        }
                    } else {
                        HStack(alignment: .top, spacing: 28) {
                            kanaTable(title: L10n.text("kana.hiragana"), rows: hiraganaRows)
                            kanaTable(title: L10n.text("kana.katakana"), rows: katakanaRows)
                        }
                    }
                    #else
                    HStack(alignment: .top, spacing: 28) {
                        kanaTable(title: L10n.text("kana.hiragana"), rows: hiraganaRows)
                        kanaTable(title: L10n.text("kana.katakana"), rows: katakanaRows)
                    }
                    #endif
                }
                .padding(28)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var kanaScreenPadding: CGFloat {
        #if os(iOS)
        horizontalSizeClass == .compact ? 18 : 28
        #else
        28
        #endif
    }

    private var kanaPromptFontSize: CGFloat {
        #if os(iOS)
        horizontalSizeClass == .compact ? 68 : 92
        #else
        92
        #endif
    }

    private var currentItem: KanaQuizItem? {
        guard currentIndex < sessionItems.count else { return nil }
        return sessionItems[currentIndex]
    }

    private func kanaSessionView(item: KanaQuizItem) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text(String(format: L10n.text("study.card_progress_format"), currentIndex + 1, sessionItems.count))
                    .font(.headline)
                Spacer()
                Text("\(correctAnswers) \(L10n.text("metric.correct")) · \(wrongAnswers) \(L10n.text("metric.wrong"))")
                    .foregroundStyle(.secondary)
                Button(L10n.text("action.exit"), systemImage: "xmark") {
                    endSession()
                }
            }

            VStack(spacing: 10) {
                Text(item.kana)
                    .font(.system(size: kanaPromptFontSize, weight: .semibold))
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                if let selectedOption {
                    Label(
                        selectedOption == item.reading ? L10n.text("result.correct") : L10n.text("result.wrong"),
                        systemImage: selectedOption == item.reading ? "checkmark.circle.fill" : "xmark.circle.fill"
                    )
                    .font(.headline)
                    .foregroundStyle(selectedOption == item.reading ? .green : .red)
                    Text(String(format: L10n.text("study.answer_format"), item.reading))
                }
            }
            .padding(kanaScreenPadding)
            .frame(maxWidth: .infinity)
            .background(.background.secondary, in: RoundedRectangle(cornerRadius: 8))

            if selectedOption == nil {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 2), spacing: 12) {
                    ForEach(Array(options.enumerated()), id: \.offset) { index, option in
                        Button {
                            submit(option)
                        } label: {
                            ZStack(alignment: .topTrailing) {
                                Text(option)
                                    .font(.headline)
                                    .lineLimit(2)
                                    .truncationMode(.tail)
                                    .minimumScaleFactor(0.82)
                                    .frame(maxWidth: .infinity, alignment: .center)
                                Text("\(index + 1)")
                                    .font(.caption2.weight(.bold))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 3)
                                    .background(.quaternary, in: Capsule())
                                    .foregroundStyle(.secondary)
                                    .padding(6)
                            }
                            .frame(maxWidth: .infinity, minHeight: 64, maxHeight: 64)
                            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }
                        .frame(maxWidth: .infinity)
                        #if !os(iOS)
                        .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: [])
                        #endif
                        .iosSessionButtonChrome()
                    }
                }
            }

            if selectedOption != nil {
                Button(L10n.text("action.next"), systemImage: "arrow.right") {
                    moveNext()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .frame(maxWidth: .infinity, alignment: .center)
                #if !os(iOS)
                .keyboardShortcut(.return, modifiers: [])
                #endif
            }
        }
        .iosNextSwipeGesture(isEnabled: selectedOption != nil) {
            moveNext()
        }
    }

    private func startSession() {
        completedSummary = nil
        sessionItems = allKanaItems.shuffled()
        currentIndex = 0
        correctAnswers = 0
        wrongAnswers = 0
        selectedOption = nil
        prepareOptions()
    }

    private func prepareOptions() {
        selectedOption = nil
        guard let item = currentItem else { return }
        let wrongOptions = Array(Set(allKanaItems.map(\.reading)))
            .filter { $0 != item.reading }
            .shuffled()
            .prefix(3)
        options = ([item.reading] + wrongOptions).shuffled()
    }

    private func submit(_ option: String) {
        guard selectedOption == nil, let item = currentItem else { return }
        selectedOption = option
        let isCorrect = option == item.reading
        if isCorrect {
            correctAnswers += 1
        } else {
            wrongAnswers += 1
        }
        AnswerSoundPlayer.play(isCorrect: isCorrect, enabled: model.settings.answerSoundsEnabled)
    }

    private func moveNext() {
        if currentIndex + 1 >= sessionItems.count {
            endSession()
        } else {
            currentIndex += 1
            prepareOptions()
        }
    }

    private func endSession() {
        completedSummary = KanaSessionSummary(correct: correctAnswers, wrong: wrongAnswers)
        sessionItems = []
        currentIndex = 0
        options = []
        selectedOption = nil
    }

    private func kanaTable(title: String, rows: [[(String, String)]]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.title2.bold())
            Grid(horizontalSpacing: 8, verticalSpacing: 8) {
                GridRow {
                    ForEach(["a", "i", "u", "e", "o"], id: \.self) { vowel in
                        Text(vowel)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 74)
                    }
                }
                ForEach(rows.indices, id: \.self) { rowIndex in
                    GridRow {
                        ForEach(rows[rowIndex].indices, id: \.self) { columnIndex in
                            kanaCell(rows[rowIndex][columnIndex])
                        }
                    }
                }
            }
        }
        .frame(maxWidth: 430, alignment: .topLeading)
    }

    #if os(iOS)
    private func responsiveKanaTable(title: String, rows: [[(String, String)]]) -> some View {
        GeometryReader { proxy in
            let spacing: CGFloat = 6
            let cellWidth = max(44, floor((proxy.size.width - spacing * 4) / 5))
            VStack(alignment: .leading, spacing: 12) {
                Text(title)
                    .font(.title3.bold())
                Grid(horizontalSpacing: spacing, verticalSpacing: spacing) {
                    GridRow {
                        ForEach(["a", "i", "u", "e", "o"], id: \.self) { vowel in
                            Text(vowel)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .frame(width: cellWidth)
                        }
                    }
                    ForEach(rows.indices, id: \.self) { rowIndex in
                        GridRow {
                            ForEach(rows[rowIndex].indices, id: \.self) { columnIndex in
                                kanaCell(rows[rowIndex][columnIndex], width: cellWidth)
                            }
                        }
                    }
                }
            }
        }
        .frame(height: 778)
    }
    #endif

    private func kanaCell(_ item: (String, String)) -> some View {
        kanaCell(item, width: 74)
    }

    private func kanaCell(_ item: (String, String), width: CGFloat) -> some View {
        VStack(spacing: 4) {
            Text(item.0.isEmpty ? " " : item.0)
                .font(.system(size: min(30, width * 0.46), weight: .semibold))
            Text(item.1)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(width: width, height: max(58, width * 0.9))
        .background(.quaternary.opacity(item.0.isEmpty ? 0.2 : 1), in: RoundedRectangle(cornerRadius: 6))
    }
}

private struct KanaQuizItem: Identifiable, Equatable {
    var kana: String
    var reading: String
    var id: String { "\(kana)|\(reading)" }
}

private struct KanaSessionSummary: Equatable {
    var correct: Int
    var wrong: Int
    var total: Int { correct + wrong }
}

private struct ReferenceResourcePayload: Decodable {
    var version: String
    var categories: [ReferenceResourceCategory]
}

private struct ReferenceResourceCategory: Decodable, Identifiable, Equatable {
    var id: String
    var title: String
    var sections: [ReferenceResourceSection]
}

private struct ReferenceResourceSection: Decodable, Identifiable, Equatable {
    var title: String
    var headers: [String]
    var rows: [[String]]
    var notes: [String]

    var id: String { title }

    enum CodingKeys: String, CodingKey {
        case title
        case headers
        case rows
        case notes
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        title = try container.decode(String.self, forKey: .title)
        headers = try container.decodeIfPresent([String].self, forKey: .headers) ?? []
        rows = try container.decodeIfPresent([[String]].self, forKey: .rows) ?? []
        notes = try container.decodeIfPresent([String].self, forKey: .notes) ?? []
    }
}

private struct ReferenceView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var query = ""
    @State private var payload: ReferenceResourcePayload?
    @State private var selectedCategoryID = ""
    @State private var resourceError: String?

    private var normalizedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private var categories: [ReferenceResourceCategory] {
        payload?.categories ?? []
    }

    private var selectedCategory: ReferenceResourceCategory? {
        categories.first { $0.id == selectedCategoryID } ?? categories.first
    }

    private var filteredSections: [ReferenceResourceSection] {
        guard let selectedCategory else { return [] }
        guard !normalizedQuery.isEmpty else { return selectedCategory.sections }
        return selectedCategory.sections.compactMap { section in
            if containsQuery([section.title] + section.headers) {
                return section
            }
            var filtered = section
            filtered.rows = section.rows.filter { containsQuery($0) }
            filtered.notes = section.notes.filter { containsQuery([$0]) }
            return filtered.rows.isEmpty && filtered.notes.isEmpty ? nil : filtered
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(L10n.text("section.reference"))
                            .font(.title.bold())
                        Text(L10n.text("reference.subtitle"))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }

                TextField(L10n.text("reference.search_placeholder"), text: $query)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityLabel(L10n.text("reference.search_accessibility"))
                    .padding(.bottom, 4)

                if let resourceError {
                    ContentUnavailableView(
                        L10n.text("reference.unavailable"),
                        systemImage: "doc.text.magnifyingglass",
                        description: Text(resourceError)
                    )
                    .frame(maxWidth: .infinity, minHeight: 300)
                } else if categories.isEmpty {
                    ContentUnavailableView(L10n.text("reference.empty"), systemImage: "book.closed")
                        .frame(maxWidth: .infinity, minHeight: 300)
                } else {
                    #if os(iOS)
                    if horizontalSizeClass == .compact {
                        Menu {
                            ForEach(categories) { category in
                                Button(category.title) {
                                    selectedCategoryID = category.id
                                }
                            }
                        } label: {
                            HStack {
                                Text(L10n.text("reference.group_picker"))
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Text(selectedCategory?.title ?? "")
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.7)
                                Image(systemName: "chevron.up.chevron.down")
                                    .font(.caption.weight(.semibold))
                            }
                            .padding(12)
                            .frame(maxWidth: .infinity, minHeight: 52)
                            .background(.background.secondary, in: RoundedRectangle(cornerRadius: 14))
                            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                    } else {
                        Picker(L10n.text("reference.group_picker"), selection: $selectedCategoryID) {
                            ForEach(categories) { category in
                                Text(category.title).tag(category.id)
                            }
                        }
                        .pickerStyle(.segmented)
                        .font(.callout)
                        .frame(maxWidth: 760)
                    }
                    #else
                    Picker(L10n.text("reference.group_picker"), selection: $selectedCategoryID) {
                        ForEach(categories) { category in
                            Text(category.title).tag(category.id)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(maxWidth: 760)
                    #endif

                    if filteredSections.isEmpty {
                        ContentUnavailableView(
                            L10n.text("reference.no_results"),
                            systemImage: "doc.text.magnifyingglass",
                            description: Text(L10n.text("reference.no_results_description"))
                        )
                        .frame(maxWidth: .infinity, minHeight: 300)
                    }

                    ForEach(filteredSections) { section in
                        referenceSection(section)
                    }
                }
            }
            .padding(referenceScreenPadding)
            .frame(maxWidth: 1240, alignment: .leading)
        }
        .task {
            loadReferenceResource()
        }
        .onChange(of: model.settings.language) { _, _ in
            loadReferenceResource(force: true)
        }
    }

    private func loadReferenceResource(force: Bool = false) {
        guard force || payload == nil else { return }
        let resourceName = Self.referenceResourceName(for: model.settings.language)
        guard let url = Self.referenceResourceURL(named: resourceName) else {
            payload = nil
            resourceError = L10n.format("reference.resource_missing_format", resourceName)
            return
        }
        do {
            let data = try Data(contentsOf: url)
            let decoded = try JSONDecoder().decode(ReferenceResourcePayload.self, from: data)
            payload = decoded
            resourceError = nil
            selectedCategoryID = decoded.categories.first?.id ?? ""
        } catch {
            payload = nil
            resourceError = String(describing: error)
        }
    }

    private static func referenceResourceName(for language: AppLanguage) -> String {
        switch language {
        case .en:
            "reference_en"
        case .ru, .system:
            "reference_ru"
        }
    }

    private static func referenceResourceURL(named name: String) -> URL? {
        for bundle in candidateBundles {
            if let url = bundle.url(forResource: name, withExtension: "json", subdirectory: "Reference") {
                return url
            }
            if let url = bundle.url(forResource: name, withExtension: "json") {
                return url
            }
        }
        return nil
    }

    private static var candidateBundles: [Bundle] {
        AppResourceBundles.candidates
    }

    private func containsQuery(_ values: [String]) -> Bool {
        values
            .joined(separator: " ")
            .lowercased()
            .contains(normalizedQuery)
    }

    private func referenceSection(_ section: ReferenceResourceSection) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            referenceHeader(title: section.title, count: section.rows.isEmpty ? section.notes.count : section.rows.count)
            if !section.headers.isEmpty, !section.rows.isEmpty {
                #if os(iOS)
                if horizontalSizeClass == .compact {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(section.rows.indices, id: \.self) { rowIndex in
                            referenceCompactRow(headers: section.headers, values: section.rows[rowIndex])
                        }
                    }
                } else {
                    referenceGrid(section)
                }
                #else
                referenceGrid(section)
                #endif
            }
            if !section.notes.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(section.notes, id: \.self) { item in
                        Text("• \(item)")
                            .font(referenceBodyFont)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                    }
                }
            }
        }
        .padding(referenceCardPadding)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 8))
        .overlay(alignment: .leading) {
            Rectangle()
                .fill(.blue.opacity(0.65))
                .frame(width: 3)
        }
        .frame(maxWidth: 1180, alignment: .leading)
    }

    private func referenceGrid(_ section: ReferenceResourceSection) -> some View {
                Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 7) {
                    GridRow {
                        ForEach(section.headers, id: \.self) { header in
                            Text(header)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                        }
                    }
                    ForEach(section.rows.indices, id: \.self) { rowIndex in
                        GridRow {
                            ForEach(Array(section.rows[rowIndex].enumerated()), id: \.offset) { columnIndex, value in
                                referenceCell(value, prominent: columnIndex == 0)
                            }
                        }
                    }
                }
    }

    #if os(iOS)
    private func referenceCompactRow(headers: [String], values: [String]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(values.enumerated()), id: \.offset) { index, value in
                VStack(alignment: .leading, spacing: 2) {
                    if index < headers.count {
                        Text(headers[index])
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                    Text(value)
                        .font(index == 0 ? .body.weight(.semibold) : referenceBodyFont)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
            }
        }
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .bottom) {
            Divider()
        }
    }
    #endif

    private var referenceScreenPadding: CGFloat {
        #if os(iOS)
        horizontalSizeClass == .compact ? 16 : 28
        #else
        28
        #endif
    }

    private var referenceCardPadding: CGFloat {
        #if os(iOS)
        horizontalSizeClass == .compact ? 14 : 16
        #else
        16
        #endif
    }

    private var referenceBodyFont: Font {
        #if os(iOS)
        horizontalSizeClass == .compact ? .callout : .body
        #else
        .body
        #endif
    }

    private func referenceHeader(title: String, count: Int) -> some View {
        HStack {
            Text(title)
                .font(.title3.bold())
            Text("\(count)")
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(.quaternary, in: Capsule())
                .foregroundStyle(.secondary)
        }
    }

    private func referenceCell(_ value: String, prominent: Bool = false) -> some View {
        Text(value)
            .font(prominent ? .body.weight(.semibold) : .body)
            .fixedSize(horizontal: false, vertical: true)
            .textSelection(.enabled)
    }
}

struct StatisticsView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    var cardTypes: Set<CardType> = [.vocabulary, .grammar, .phrase, .sentence]

    private var snapshot: StatisticsSnapshot {
        StatisticsService().snapshot(
            words: model.words,
            sessions: model.sessions,
            answers: model.answers,
            now: Date(),
            activeLevels: model.settings.activeLevels,
            cardTypes: cardTypes,
            mistakeLimit: 15,
            recentSessionLimit: 10
        )
    }

    private var activeLevelsText: String {
        JLPTLevel.allCases
            .filter { model.settings.activeLevels.contains($0) }
            .map(\.rawValue)
            .joined(separator: " + ")
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
            Text(L10n.text("section.statistics"))
                .font(.title.bold())
            Text(String(format: L10n.text("stats.active_levels_format"), activeLevelsText.isEmpty ? L10n.text("filter.none") : activeLevelsText))
                .foregroundStyle(.secondary)
            Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 10) {
                GridRow {
                    Text(L10n.text("stats.total"))
                    Text("\(snapshot.overall.total)")
                }
                GridRow {
                    Text(L10n.text("stats.new"))
                    Text("\(snapshot.overall.new)")
                }
                GridRow {
                    Text(L10n.text("stats.learning"))
                    Text("\(snapshot.overall.learning)")
                }
                GridRow {
                    Text(L10n.text("stats.review"))
                    Text("\(snapshot.overall.review)")
                }
                GridRow {
                    Text(L10n.text("stats.mastered"))
                    Text("\(snapshot.overall.mastered)")
                }
                GridRow {
                    Text(L10n.text("stats.due_today"))
                    Text("\(snapshot.dueToday)")
                }
                GridRow {
                    Text(L10n.text("stats.builtin"))
                    Text("\(snapshot.builtinWords)")
                }
                GridRow {
                    Text(L10n.text("stats.user_ui"))
                    Text("\(snapshot.userUIWords)")
                }
                GridRow {
                    Text(L10n.text("stats.user_csv"))
                    Text("\(snapshot.userCSVWords)")
                }
            }
            Divider()
            Text(L10n.text("stats.jlpt_progress"))
                .font(.headline)
            #if os(iOS)
            if horizontalSizeClass == .compact {
                compactJLPTProgressList
            } else {
                horizontalStatisticsGrid {
                    jlptProgressGrid
                }
            }
            #else
            horizontalStatisticsGrid {
                jlptProgressGrid
            }
            #endif
            Divider()
            Text(L10n.text("stats.frequent_mistakes"))
                .font(.headline)
            if snapshot.frequentMistakes.isEmpty {
                Text(L10n.text("stats.no_mistakes")).foregroundStyle(.secondary)
            } else {
                ForEach(snapshot.frequentMistakes) { word in
                    Button {
                        model.showDictionaryWord(word.id)
                    } label: {
                    HStack {
                        Text(word.wordKanji).frame(width: 100, alignment: .leading)
                        Text(word.localizedTranslation(for: model.settings.language))
                        Spacer()
                        Text(String(format: L10n.text("stats.wrong_count_format"), word.wrongCount))
                            .foregroundStyle(.secondary)
                    }
                    }
                    .buttonStyle(.plain)
                }
            }
            Divider()
            Text(L10n.text("stats.recent_sessions"))
                .font(.headline)
            if snapshot.recentSessions.isEmpty {
                Text(L10n.text("stats.no_sessions")).foregroundStyle(.secondary)
            } else {
                #if os(iOS)
                if horizontalSizeClass == .compact {
                    compactRecentSessionsList
                } else {
                    recentSessionsGrid
                }
                #else
                recentSessionsGrid
                #endif
            }
            Spacer()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(statisticsPadding)
    }

    private var recentSessionsGrid: some View {
                Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 6) {
                    GridRow {
                        Text(L10n.text("answers.started")).bold()
                        Text(L10n.text("field.mode")).bold()
                        Text(L10n.text("field.task")).bold()
                        Text(L10n.text("answers.result")).bold()
                        Text(L10n.text("field.status")).bold()
                    }
                    ForEach(snapshot.recentSessions) { session in
                        GridRow {
                            Text(session.startedAt.formatted(date: .abbreviated, time: .shortened))
                            Text(session.mode.displayName)
                            Text(session.studyTaskMode.displayName)
                            Text("\(session.correctAnswers)/\(session.totalQuestions)")
                            Button(session.wasAbandoned ? L10n.text("status.abandoned") : L10n.text("status.finished")) {
                                model.showSessionAnswers(session)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
    }

    private var statisticsPadding: CGFloat {
        #if os(iOS)
        horizontalSizeClass == .compact ? 18 : 28
        #else
        28
        #endif
    }

    private var compactJLPTProgressList: some View {
        VStack(spacing: 10) {
            ForEach(JLPTLevel.allCases, id: \.self) { level in
                let counts = snapshot.byLevel[level] ?? StatusCounts(total: 0, new: 0, learning: 0, review: 0, mastered: 0, suspended: 0)
                let isActive = model.settings.activeLevels.contains(level)
                Button {
                    model.showDictionaryLevel(level)
                } label: {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text(level.rawValue)
                                .font(.headline)
                            Spacer()
                            Text(isActive ? L10n.text("state.active") : L10n.text("state.inactive"))
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(isActive ? .blue : .secondary)
                        }
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), alignment: .leading, spacing: 8) {
                            compactMetric(L10n.text("stats.total"), counts.total)
                            compactMetric(L10n.text("stats.new"), counts.new)
                            compactMetric(L10n.text("stats.learning"), counts.learning)
                            compactMetric(L10n.text("stats.review"), counts.review)
                            compactMetric(L10n.text("stats.mastered"), counts.mastered)
                        }
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.background.secondary, in: RoundedRectangle(cornerRadius: 14))
                }
                .buttonStyle(.plain)
                .opacity(isActive ? 1 : 0.62)
            }
        }
    }

    private var compactRecentSessionsList: some View {
        VStack(spacing: 10) {
            ForEach(snapshot.recentSessions) { session in
                Button {
                    model.showSessionAnswers(session)
                } label: {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(session.startedAt.formatted(date: .abbreviated, time: .shortened))
                                .font(.headline)
                            Spacer()
                            Text("\(session.correctAnswers)/\(session.totalQuestions)")
                                .font(.headline)
                        }
                        Text("\(session.mode.displayName) · \(session.studyTaskMode.displayName)")
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                        Text(session.wasAbandoned ? L10n.text("status.abandoned") : L10n.text("status.finished"))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(session.wasAbandoned ? .orange : .blue)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.background.secondary, in: RoundedRectangle(cornerRadius: 14))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func compactMetric(_ title: String, _ value: Int) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text("\(value)")
                .font(.headline)
        }
    }

    private var jlptProgressGrid: some View {
        Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 6) {
            GridRow {
                Text(L10n.text("field.level")).bold()
                Text(L10n.text("stats.total")).bold()
                Text(L10n.text("stats.new")).bold()
                Text(L10n.text("stats.learning")).bold()
                Text(L10n.text("stats.review")).bold()
                Text(L10n.text("stats.mastered")).bold()
            }
            ForEach(JLPTLevel.allCases, id: \.self) { level in
                let counts = snapshot.byLevel[level] ?? StatusCounts(total: 0, new: 0, learning: 0, review: 0, mastered: 0, suspended: 0)
                let isActive = model.settings.activeLevels.contains(level)
                GridRow {
                    Button(level.rawValue) {
                        model.showDictionaryLevel(level)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(isActive ? .primary : .secondary)
                    Text("\(counts.total)").foregroundStyle(isActive ? .primary : .secondary)
                    Text("\(counts.new)").foregroundStyle(isActive ? .primary : .secondary)
                    Text("\(counts.learning)").foregroundStyle(isActive ? .primary : .secondary)
                    Text("\(counts.review)").foregroundStyle(isActive ? .primary : .secondary)
                    Text("\(counts.mastered)").foregroundStyle(isActive ? .primary : .secondary)
                }
            }
        }
    }

    @ViewBuilder
    private func horizontalStatisticsGrid<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        #if os(iOS)
        if horizontalSizeClass == .compact {
            ScrollView(.horizontal, showsIndicators: false) {
                content()
                    .frame(minWidth: 560, alignment: .leading)
            }
        } else {
            content()
        }
        #else
        content()
        #endif
    }
}

private struct DataCreditsContent: View {
    @State private var showingDocuments = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.text("settings.kanjidic_credit"))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button(L10n.text("settings.license_documents")) {
                showingDocuments = true
            }
        }
        .sheet(isPresented: $showingDocuments) {
            DataLicenseDocumentsView()
        }
    }
}

private struct DataLicenseDocumentsView: View {
    private enum Document: String, CaseIterable, Identifiable, Sendable {
        case notices = "THIRD_PARTY_NOTICES"
        case license = "EDRDG-license"
        case jmdictDTD = "JMdict-DTD-documentation"
        case kanji = "KANJIDIC2-overview"
        case kanjiDTD = "KANJIDIC2-DTD-documentation"
        case cc = "CC-BY-SA-4.0"
        case projectMIT = "KotobaCore-MIT"

        var id: String { rawValue }
        var title: String {
            switch self {
            case .notices: L10n.text("settings.document_notices")
            case .license: "EDRDG"
            case .jmdictDTD: "JMdict DTD"
            case .kanji: "KANJIDIC2"
            case .kanjiDTD: "KANJIDIC2 DTD"
            case .cc: "CC BY-SA 4.0"
            case .projectMIT: "KotobaCore (MIT)"
            }
        }
    }

    @Environment(\.dismiss) private var dismiss
    @State private var selected: Document = .notices
    @State private var contents = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Picker(L10n.text("settings.license_documents"), selection: $selected) {
                    ForEach(Document.allCases) { document in
                        Text(document.title).tag(document)
                    }
                }
                Spacer()
                Button(L10n.text("action.close")) { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            ScrollView {
                Text(contents)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
            }
        }
        .padding(20)
        .frame(minWidth: 320, minHeight: 320)
        .task(id: selected) {
            let document = selected
            contents = L10n.text("settings.document_loading")
            let loaded = await Task.detached {
                guard let url = AppModel.resourceURL(forResource: document.rawValue, withExtension: "txt", subdirectory: "Licenses")
                    ?? AppModel.resourceURL(forResource: document.rawValue, withExtension: "txt", subdirectory: nil) else {
                    return nil as String?
                }
                return try? String(contentsOf: url, encoding: .utf8)
            }.value
            guard !Task.isCancelled else { return }
            contents = loaded ?? L10n.text("settings.document_unavailable")
        }
    }
}

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var isConfirmingReset = false
    @State private var isDataManagementExpanded = false

    private func reportIcon(for kind: PersistedReportKind) -> String {
        switch kind {
        case .csvPreview:
            "doc.text.magnifyingglass"
        case .csvImport:
            "square.and.arrow.down"
        case .csvExport:
            "square.and.arrow.up"
        case .csvTemplate:
            "doc.badge.plus"
        case .backupCreated:
            "externaldrive.badge.plus"
        case .backupPreview:
            "externaldrive.badge.questionmark"
        case .backupRestore:
            "externaldrive.badge.timemachine"
        }
    }

    var body: some View {
        Group {
            #if os(iOS)
            if horizontalSizeClass == .compact {
                compactSettingsBody
            } else {
                settingsForm
            }
            #else
            settingsForm
            #endif
        }
        .id(model.settings.language)
        .confirmationDialog(L10n.text("confirm.reset_app"), isPresented: $isConfirmingReset) {
            Button(L10n.text("action.reset_app"), role: .destructive) {
                model.resetApplicationToOnboarding()
            }
            Button(L10n.text("action.cancel"), role: .cancel) {}
        } message: {
            Text(L10n.text("confirm.reset_app_message"))
        }
    }

    private var settingsForm: some View {
        Form {
            Section(L10n.text("settings.defaults")) {
                Picker(L10n.text("settings.default_direction"), selection: Binding(
                    get: { model.settings.defaultDirection },
                    set: { model.settings.defaultDirection = $0; model.saveSettings() }
                )) {
                    ForEach(CardDirection.allCases, id: \.self) { direction in
                        Text(direction.displayName).tag(direction)
                    }
                }
                Picker(L10n.text("settings.answer_options"), selection: Binding(
                    get: { model.settings.answerOptionCount },
                    set: { model.settings.answerOptionCount = $0; model.saveSettings() }
                )) {
                    ForEach([4, 6, 8], id: \.self) { count in
                        Text("\(count)").tag(count)
                    }
                }
                Toggle(L10n.text("settings.show_furigana"), isOn: Binding(
                    get: { model.settings.showFurigana },
                    set: { model.settings.showFurigana = $0 }
                ))
                .onChange(of: model.settings.showFurigana) { _, _ in model.saveSettings() }
                Toggle(L10n.text("settings.auto_rate_answers"), isOn: Binding(
                    get: { model.settings.autoRateAnswers },
                    set: { model.settings.autoRateAnswers = $0; model.saveSettings() }
                ))
                Toggle(L10n.text("settings.answer_sounds"), isOn: Binding(
                    get: { model.settings.answerSoundsEnabled },
                    set: { model.settings.answerSoundsEnabled = $0; model.saveSettings() }
                ))
                Stepper(String(format: L10n.text("settings.daily_new_words_format"), model.settings.dailyNewWordLimit), value: Binding(
                    get: { model.settings.dailyNewWordLimit },
                    set: { model.settings.dailyNewWordLimit = $0 }
                ), in: 0...50, step: 5)
                .onChange(of: model.settings.dailyNewWordLimit) { _, _ in model.saveSettings() }
                Toggle(L10n.text("settings.show_definition_after_answer"), isOn: Binding(
                    get: { model.settings.showDefinitionAfterAnswer },
                    set: { model.settings.showDefinitionAfterAnswer = $0; model.saveSettings() }
                ))
                Toggle(L10n.text("settings.show_example_after_answer"), isOn: Binding(
                    get: { model.settings.showExampleAfterAnswer },
                    set: { model.settings.showExampleAfterAnswer = $0; model.saveSettings() }
                ))
                Picker(L10n.text("settings.new_word_order"), selection: Binding(
                    get: { model.settings.newWordOrder },
                    set: { model.settings.newWordOrder = $0; model.saveSettings() }
                )) {
                    ForEach(NewWordOrder.allCases, id: \.self) { order in
                        Text(order.displayName).tag(order)
                    }
                }
                Picker(L10n.text("settings.new_word_priority"), selection: Binding(
                    get: { model.settings.newWordSourcePriority },
                    set: { model.settings.newWordSourcePriority = $0; model.saveSettings() }
                )) {
                    ForEach(NewWordSourcePriority.allCases, id: \.self) { priority in
                        Text(priority.displayName).tag(priority)
                    }
                }
            }
            Section(L10n.text("settings.active_jlpt_levels")) {
                ForEach(JLPTLevel.allCases, id: \.self) { level in
                    Toggle(level.rawValue, isOn: Binding(
                        get: { model.settings.activeLevels.contains(level) },
                        set: { model.setLevel(level, isActive: $0) }
                    ))
                }
            }
            Section(L10n.text("settings.appearance")) {
                Picker(L10n.text("settings.theme"), selection: Binding(
                    get: { model.settings.theme },
                    set: { model.settings.theme = $0; model.saveSettings() }
                )) {
                    ForEach(AppTheme.userSelectableCases, id: \.self) { theme in
                        Text(theme.displayName).tag(theme)
                    }
                }
                Picker(L10n.text("settings.language"), selection: Binding(
                    get: { model.settings.language },
                    set: { model.settings.language = $0; model.saveSettings() }
                )) {
                    ForEach(AppLanguage.userSelectableCases, id: \.self) { language in
                        Text(language.displayName).tag(language)
                    }
                }
            }
            Section(L10n.text("settings.privacy")) {
                Label(L10n.text("settings.privacy_note"), systemImage: "lock.shield")
                    .foregroundStyle(.secondary)
            }
            Section(L10n.text("settings.data_credits")) {
                DataCreditsContent()
            }
            dataManagementSection
        }
        .formStyle(.grouped)
        .padding(settingsOuterPadding)
    }

    #if os(iOS)
    private var compactSettingsBody: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                compactSettingsSection(L10n.text("settings.defaults")) {
                    compactMenuRow(L10n.text("settings.default_direction"), value: model.settings.defaultDirection.displayName) {
                        ForEach(CardDirection.allCases, id: \.self) { direction in
                            Button(direction.displayName) {
                                model.settings.defaultDirection = direction
                                model.saveSettings()
                            }
                        }
                    }
                    compactMenuRow(L10n.text("settings.answer_options"), value: "\(model.settings.answerOptionCount)") {
                        ForEach([4, 6, 8], id: \.self) { count in
                            Button("\(count)") {
                                model.settings.answerOptionCount = count
                                model.saveSettings()
                            }
                        }
                    }
                    compactToggleRow(L10n.text("settings.show_furigana"), isOn: Binding(
                        get: { model.settings.showFurigana },
                        set: { model.settings.showFurigana = $0; model.saveSettings() }
                    ))
                    compactToggleRow(L10n.text("settings.auto_rate_answers"), isOn: Binding(
                        get: { model.settings.autoRateAnswers },
                        set: { model.settings.autoRateAnswers = $0; model.saveSettings() }
                    ))
                    compactToggleRow(L10n.text("settings.answer_sounds"), isOn: Binding(
                        get: { model.settings.answerSoundsEnabled },
                        set: { model.settings.answerSoundsEnabled = $0; model.saveSettings() }
                    ))
                    Stepper(String(format: L10n.text("settings.daily_new_words_format"), model.settings.dailyNewWordLimit), value: Binding(
                        get: { model.settings.dailyNewWordLimit },
                        set: { model.settings.dailyNewWordLimit = $0; model.saveSettings() }
                    ), in: 0...50, step: 5)
                    .padding(.vertical, 10)
                    compactToggleRow(L10n.text("settings.show_definition_after_answer"), isOn: Binding(
                        get: { model.settings.showDefinitionAfterAnswer },
                        set: { model.settings.showDefinitionAfterAnswer = $0; model.saveSettings() }
                    ))
                    compactToggleRow(L10n.text("settings.show_example_after_answer"), isOn: Binding(
                        get: { model.settings.showExampleAfterAnswer },
                        set: { model.settings.showExampleAfterAnswer = $0; model.saveSettings() }
                    ))
                    compactMenuRow(L10n.text("settings.new_word_order"), value: model.settings.newWordOrder.displayName) {
                        ForEach(NewWordOrder.allCases, id: \.self) { order in
                            Button(order.displayName) {
                                model.settings.newWordOrder = order
                                model.saveSettings()
                            }
                        }
                    }
                    compactMenuRow(L10n.text("settings.new_word_priority"), value: model.settings.newWordSourcePriority.displayName) {
                        ForEach(NewWordSourcePriority.allCases, id: \.self) { priority in
                            Button(priority.displayName) {
                                model.settings.newWordSourcePriority = priority
                                model.saveSettings()
                            }
                        }
                    }
                }

                compactSettingsSection(L10n.text("settings.active_jlpt_levels")) {
                    ForEach(JLPTLevel.allCases, id: \.self) { level in
                        compactToggleRow(level.rawValue, isOn: Binding(
                            get: { model.settings.activeLevels.contains(level) },
                            set: { model.setLevel(level, isActive: $0) }
                        ))
                    }
                }

                compactSettingsSection(L10n.text("settings.appearance")) {
                    compactMenuRow(L10n.text("settings.theme"), value: model.settings.theme.displayName) {
                        ForEach(AppTheme.userSelectableCases, id: \.self) { theme in
                            Button(theme.displayName) {
                                model.settings.theme = theme
                                model.saveSettings()
                            }
                        }
                    }
                    compactMenuRow(L10n.text("settings.language"), value: model.settings.language.displayName) {
                        ForEach(AppLanguage.userSelectableCases, id: \.self) { language in
                            Button(language.displayName) {
                                model.settings.language = language
                                model.saveSettings()
                            }
                        }
                    }
                }

                compactSettingsSection(L10n.text("settings.privacy")) {
                    Label(L10n.text("settings.privacy_note"), systemImage: "lock.shield")
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                compactSettingsSection(L10n.text("settings.data_credits")) {
                    DataCreditsContent()
                }

                dataManagementSection
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func compactSettingsSection<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.headline)
                .foregroundStyle(.secondary)
            VStack(spacing: 0) {
                content()
            }
            .padding(.horizontal, 14)
            .background(.background.secondary, in: RoundedRectangle(cornerRadius: 16))
        }
    }

    private func compactToggleRow(_ title: String, isOn: Binding<Bool>) -> some View {
        Toggle(title, isOn: isOn)
            .padding(.vertical, 11)
    }

    private func compactMenuRow<Content: View>(_ title: String, value: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .foregroundStyle(.primary)
            Menu {
                content()
            } label: {
                HStack {
                    Text(value)
                        .lineLimit(1)
                        .minimumScaleFactor(0.72)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.caption.weight(.semibold))
                }
                .foregroundStyle(.blue)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
        }
        .padding(.vertical, 11)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    #endif

    private var settingsOuterPadding: CGFloat {
        #if os(iOS)
        0
        #else
        28
        #endif
    }

    private var dataManagementSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 0) {
                Button {
                    withAnimation(.snappy(duration: 0.18)) {
                        isDataManagementExpanded.toggle()
                    }
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: isDataManagementExpanded ? "chevron.down" : "chevron.right")
                            .font(.caption.weight(.semibold))
                            .frame(width: 12)
                        Label(L10n.text("settings.data_management"), systemImage: "externaldrive")
                            .font(.headline)
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 14)
                    .padding(.horizontal, 12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L10n.text("settings.data_management"))
                .accessibilityValue(isDataManagementExpanded ? L10n.text("state.expanded") : L10n.text("state.collapsed"))

                if isDataManagementExpanded {
                    VStack(alignment: .leading, spacing: 14) {
                        Group {
                            LabeledContent(L10n.text("settings.storage")) {
                                Text(model.databaseURL.path)
                                    .font(.caption)
                                    .textSelection(.enabled)
                            }
                            LabeledContent(L10n.text("settings.reports")) {
                                Text(model.reportsURL.path)
                                    .font(.caption)
                                    .textSelection(.enabled)
                            }
                            LabeledContent(L10n.text("settings.backups")) {
                                Text(model.databaseURL.deletingLastPathComponent().appendingPathComponent("Backups", isDirectory: true).path)
                                    .font(.caption)
                                    .textSelection(.enabled)
                            }
                        }

                        Divider()

                        SettingsSubsection(title: L10n.text("settings.backups")) {
                            Button(L10n.text("action.create_backup"), systemImage: "externaldrive.badge.plus") {
                                model.createBackup()
                            }
                            .accessibilityLabel(L10n.text("accessibility.create_backup"))
                            Button(L10n.text("action.restore_backup"), systemImage: "externaldrive.badge.timemachine") {
                                model.previewBackupRestore()
                            }
                            .accessibilityLabel(L10n.text("accessibility.restore_backup"))
                        }

                        SettingsSubsection(title: L10n.text("settings.export")) {
                            Button(L10n.text("action.export_user_csv"), systemImage: "square.and.arrow.up") {
                                model.exportCSV(fullRestore: false)
                            }
                            .accessibilityLabel(L10n.text("accessibility.export_user_csv"))
                            Button(L10n.text("action.export_full_restore_csv"), systemImage: "externaldrive.badge.checkmark") {
                                model.exportCSV(fullRestore: true)
                            }
                            .accessibilityLabel(L10n.text("accessibility.export_full_restore_csv"))
                            Button(L10n.text("action.export_csv_template"), systemImage: "doc.badge.plus") {
                                model.exportCSVTemplate()
                            }
                            .accessibilityLabel(L10n.text("accessibility.export_csv_template"))
                        }

                        SettingsSubsection(title: L10n.text("settings.import")) {
                            Button(L10n.text("action.import_csv_preview"), systemImage: "doc.text.magnifyingglass") {
                                model.previewCSVImport()
                            }
                            .accessibilityLabel(L10n.text("accessibility.import_csv_preview"))
                            Button(L10n.text("action.full_restore_csv_preview"), systemImage: "doc.text.magnifyingglass") {
                                model.previewFullRestoreCSVImport()
                            }
                            .accessibilityLabel(L10n.text("accessibility.full_restore_csv_preview"))
                        }

                        SettingsSubsection(title: L10n.text("settings.recent_reports")) {
                            if model.persistedReports.isEmpty {
                                Text(L10n.text("settings.no_reports"))
                                    .foregroundStyle(.secondary)
                            } else {
                                ForEach(model.persistedReports.prefix(10)) { report in
                                    VStack(alignment: .leading, spacing: 4) {
                                        HStack {
                                            Label(report.localizedTitle, systemImage: reportIcon(for: report.kind))
                                            Spacer()
                                            Text(report.createdAt.formatted(date: .abbreviated, time: .shortened))
                                                .foregroundStyle(.secondary)
                                        }
                                        Text(report.localizedDetail)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                        if let fileName = report.fileName {
                                            Text(fileName)
                                                .font(.caption2)
                                                .foregroundStyle(.tertiary)
                                                .lineLimit(1)
                                        }
                                    }
                                }
                                Button(L10n.text("action.clear_reports"), systemImage: "trash") {
                                    model.clearPersistedReports()
                                }
                                .accessibilityLabel(L10n.text("accessibility.clear_reports"))
                            }
                        }

                        SettingsSubsection(title: L10n.text("settings.danger_zone")) {
                            Button(L10n.text("action.reset_app"), systemImage: "exclamationmark.triangle") {
                                isConfirmingReset = true
                            }
                            .tint(.red)
                        }
                    }
                    .padding(.top, 12)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
    }
}

private struct SettingsSubsection<Content: View>: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    var title: String
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.headline)
            content()
        }
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .buttonStyle(.bordered)
        .controlSize(settingsControlSize)
        .font(settingsFont)
    }

    private var settingsControlSize: ControlSize {
        #if os(iOS)
        horizontalSizeClass == .compact ? .small : .regular
        #else
        .regular
        #endif
    }

    private var settingsFont: Font {
        #if os(iOS)
        horizontalSizeClass == .compact ? .callout : .body
        #else
        .body
        #endif
    }
}

private extension AppTheme {
    var colorScheme: ColorScheme? {
        switch self {
        case .system:
            nil
        case .light:
            .light
        case .dark:
            .dark
        }
    }
}

private extension AppSettings {
    var normalizedForUserInterface: AppSettings {
        var normalized = self
        if normalized.language == .system {
            normalized.language = .ru
        }
        if normalized.theme == .system {
            normalized.theme = .dark
        }
        return normalized
    }
}

private extension AppLanguage {
    static var userSelectableCases: [AppLanguage] {
        [.ru, .en]
    }

    var locale: Locale {
        switch self {
        case .system:
            Locale.current
        case .ru:
            Locale(identifier: "ru")
        case .en:
            Locale(identifier: "en")
        }
    }

    var displayName: String {
        switch self {
        case .system:
            L10n.text("language.system")
        case .ru:
            "🇷🇺 Русский"
        case .en:
            "🇺🇸 English"
        }
    }
}

private extension AppTheme {
    static var userSelectableCases: [AppTheme] {
        [.light, .dark]
    }

    var displayName: String {
        switch self {
        case .system:
            L10n.text("theme.system")
        case .light:
            L10n.text("theme.light")
        case .dark:
            L10n.text("theme.dark")
        }
    }
}

private extension StudyMode {
    var displayName: String {
        switch self {
        case .mix:
            L10n.text("study_mode.mix")
        case .builtin:
            L10n.text("study_mode.builtin")
        case .user:
            L10n.text("study_mode.user")
        }
    }
}

private extension StudyTaskMode {
    var displayName: String {
        switch self {
        case .dueToday:
            L10n.text("task.due_today")
        case .newOnly:
            L10n.text("task.new_only")
        case .mixedSRS:
            L10n.text("task.mixed_srs")
        case .studied:
            L10n.text("task.studied")
        case .free:
            L10n.text("task.free")
        }
    }
}

private extension CardDirection {
    var displayName: String {
        switch self {
        case .kanjiToRU:
            L10n.text("direction.kanji_to_ru")
        case .hiraganaToRU:
            L10n.text("direction.hiragana_to_ru")
        case .ruToKanji:
            L10n.text("direction.ru_to_kanji")
        case .kanjiToHiragana:
            L10n.text("direction.kanji_to_hiragana")
        case .readingToKanji:
            L10n.text("direction.reading_to_kanji")
        case .mixed:
            L10n.text("direction.mixed")
        }
    }
}

private extension WordSource {
    var displayName: String {
        switch self {
        case .builtin:
            L10n.text("source.builtin")
        case .userUI:
            L10n.text("source.user_ui")
        case .userCSV:
            L10n.text("source.user_csv")
        }
    }
}

private extension LearningStatus {
    var displayName: String {
        switch self {
        case .new:
            L10n.text("learning_status.new")
        case .learning:
            L10n.text("learning_status.learning")
        case .review:
            L10n.text("learning_status.review")
        case .mastered:
            L10n.text("learning_status.mastered")
        case .suspended:
            L10n.text("learning_status.suspended")
        }
    }
}

private extension CardType {
    var displayName: String {
        switch self {
        case .vocabulary:
            L10n.text("card_type.vocabulary")
        case .kanji:
            L10n.text("card_type.kanji")
        case .grammar:
            L10n.text("card_type.grammar")
        case .phrase:
            L10n.text("card_type.phrase")
        case .sentence:
            L10n.text("card_type.sentence")
        }
    }
}

private extension PartOfSpeech {
    var displayName: String {
        switch self {
        case .noun:
            L10n.text("part_of_speech.noun")
        case .verb:
            L10n.text("part_of_speech.verb")
        case .iAdjective:
            L10n.text("part_of_speech.i_adjective")
        case .naAdjective:
            L10n.text("part_of_speech.na_adjective")
        case .adverb:
            L10n.text("part_of_speech.adverb")
        case .particle:
            L10n.text("part_of_speech.particle")
        case .expression:
            L10n.text("part_of_speech.expression")
        case .counter:
            L10n.text("part_of_speech.counter")
        case .other:
            L10n.text("part_of_speech.other")
        }
    }
}

private extension NewWordOrder {
    var displayName: String {
        switch self {
        case .jlpt:
            L10n.text("new_word_order.jlpt")
        case .createdAt:
            L10n.text("new_word_order.created_at")
        case .random:
            L10n.text("new_word_order.random")
        }
    }
}

private extension NewWordSourcePriority {
    var displayName: String {
        switch self {
        case .userFirst:
            L10n.text("new_word_priority.user_first")
        case .builtinFirst:
            L10n.text("new_word_priority.builtin_first")
        case .mixed:
            L10n.text("new_word_priority.mixed")
        }
    }
}

private extension ReviewRating {
    var displayName: String {
        switch self {
        case .again:
            L10n.text("srs.again")
        case .hard:
            L10n.text("srs.hard")
        case .good:
            L10n.text("srs.good")
        case .easy:
            L10n.text("srs.easy")
        }
    }

    var displayDescription: String {
        switch self {
        case .again:
            L10n.text("srs.again_description")
        case .hard:
            L10n.text("srs.hard_description")
        case .good:
            L10n.text("srs.good_description")
        case .easy:
            L10n.text("srs.easy_description")
        }
    }

    var accessibilityLabel: String {
        "\(displayName). \(displayDescription)"
    }

    var shortcut: KeyEquivalent {
        switch self {
        case .again:
            "1"
        case .hard:
            "2"
        case .good:
            "3"
        case .easy:
            "4"
        }
    }

    var shortcutLabel: String {
        switch self {
        case .again:
            "1"
        case .hard:
            "2"
        case .good:
            "3"
        case .easy:
            "4"
        }
    }
}

struct WordDraft {
    var kanji = ""
    var hiragana = ""
    var translation = ""
    var translationEN = ""
    var definition = ""
    var definitionEN = ""
    var level: JLPTLevel = .n5
    var partOfSpeech: PartOfSpeech = .noun
    var cardType: CardType = .vocabulary
    var exampleJP = ""
    var exampleRU = ""
    var exampleEN = ""
    var tags = ""
}

extension WordDraft {
    init(word: Word) {
        kanji = word.wordKanji
        hiragana = word.wordHiragana
        translation = word.translationRU
        translationEN = word.translationEN
        definition = word.definitionRU
        definitionEN = word.definitionEN
        level = word.level
        partOfSpeech = word.partOfSpeech
        cardType = word.cardType
        exampleJP = word.exampleJP
        exampleRU = word.exampleRU
        exampleEN = word.exampleEN
        tags = word.tags.joined(separator: ";")
    }
}

struct OnboardingView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var level: JLPTLevel = .n5
    @State private var step: OnboardingStep = .language

    private var activeLevelsPreview: String {
        JLPTLevel.allCases
            .filter { $0.rank >= level.rank }
            .map(\.rawValue)
            .reversed()
            .joined(separator: " + ")
    }

    var body: some View {
        #if os(iOS)
        if horizontalSizeClass == .compact {
            compactBody
        } else {
            iPadBody
        }
        #else
        regularBody
        #endif
    }

    private var regularBody: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("KotobaCore")
                .font(.largeTitle.bold())
            Text(L10n.text("onboarding.description"))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Label(L10n.text("onboarding.builtin_sets_note"), systemImage: "shippingbox")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Picker(L10n.text("onboarding.language"), selection: Binding(
                get: { model.settings.language },
                set: { language in
                    model.settings.language = language
                    model.saveSettings()
                }
            )) {
                ForEach(AppLanguage.userSelectableCases, id: \.self) { language in
                    Text(language.displayName).tag(language)
                }
            }
            .pickerStyle(.segmented)
            Picker(L10n.text("onboarding.jlpt_level"), selection: $level) {
                ForEach(JLPTLevel.allCases, id: \.self) { level in
                    Text(level.rawValue).tag(level)
                }
            }
            .pickerStyle(.segmented)
            Text(String(format: L10n.text("onboarding.selected_sets_format"), activeLevelsPreview))
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button(L10n.text("action.continue")) {
                model.completeOnboarding(level: level)
            }
            .keyboardShortcut(.return, modifiers: [])
        }
        .padding(40)
        .frame(maxWidth: 640, alignment: .leading)
    }

    #if os(iOS)
    private var iPadBody: some View {
        ZStack {
            VStack(alignment: .leading, spacing: 22) {
                Text("KotobaCore")
                    .font(.largeTitle.bold())
                Text(L10n.text("onboarding.description"))
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Label(L10n.text("onboarding.builtin_sets_note"), systemImage: "shippingbox")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                VStack(spacing: 14) {
                    Picker(L10n.text("onboarding.language"), selection: Binding(
                        get: { model.settings.language },
                        set: { language in
                            model.settings.language = language
                            model.saveSettings()
                        }
                    )) {
                        ForEach(AppLanguage.userSelectableCases, id: \.self) { language in
                            Text(language.displayName).tag(language)
                        }
                    }
                    .pickerStyle(.segmented)

                    Picker(L10n.text("onboarding.jlpt_level"), selection: $level) {
                        ForEach(JLPTLevel.allCases, id: \.self) { level in
                            Text(level.rawValue).tag(level)
                        }
                    }
                    .pickerStyle(.segmented)
                }
                Text(String(format: L10n.text("onboarding.selected_sets_format"), activeLevelsPreview))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button {
                    model.completeOnboarding(level: level)
                } label: {
                    HStack {
                        Spacer()
                        Text(L10n.text("action.continue"))
                            .font(.headline)
                        Spacer()
                    }
                    .frame(minHeight: 52)
                    .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .foregroundStyle(.white)
                }
                .buttonStyle(.plain)
                .controlSize(.large)
            }
            .padding(36)
            .frame(maxWidth: 760, alignment: .leading)
            .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .stroke(Color.secondary.opacity(0.18), lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.18), radius: 18, y: 8)
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
    }

    private var compactBody: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("KotobaCore")
                .font(.largeTitle.bold())
            VStack(alignment: .leading, spacing: 18) {
                switch step {
                case .language:
                    Text(L10n.text("onboarding.language"))
                        .font(.title2.bold())
                    Picker(L10n.text("onboarding.language"), selection: Binding(
                        get: { model.settings.language },
                        set: { language in
                            model.settings.language = language
                            model.saveSettings()
                        }
                    )) {
                        ForEach(AppLanguage.userSelectableCases, id: \.self) { language in
                            Text(language.displayName).tag(language)
                        }
                    }
                    .pickerStyle(.segmented)
                    Button(L10n.text("action.continue")) {
                        step = .level
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                case .level:
                    Text(L10n.text("onboarding.jlpt_level"))
                        .font(.title2.bold())
                    Text(L10n.text("onboarding.description"))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Picker(L10n.text("onboarding.jlpt_level"), selection: $level) {
                        ForEach(JLPTLevel.allCases, id: \.self) { level in
                            Text(level.rawValue).tag(level)
                        }
                    }
                    .pickerStyle(.segmented)
                    Text(String(format: L10n.text("onboarding.selected_sets_format"), activeLevelsPreview))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    HStack {
                        Button(L10n.text("action.back")) {
                            step = .language
                        }
                        Spacer()
                        Button(L10n.text("action.continue")) {
                            step = .ready
                        }
                        .buttonStyle(.borderedProminent)
                    }
                case .ready:
                    Label(L10n.text("onboarding.builtin_sets_note"), systemImage: "shippingbox")
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(String(format: L10n.text("onboarding.selected_sets_format"), activeLevelsPreview))
                        .font(.headline)
                    HStack {
                        Button(L10n.text("action.back")) {
                            step = .level
                        }
                        Spacer()
                        Button(L10n.text("action.continue")) {
                            model.completeOnboarding(level: level)
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.background.secondary, in: RoundedRectangle(cornerRadius: 18))
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 28)
        .padding(.top, 64)
        .padding(.bottom, 28)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
    #endif
}

private enum OnboardingStep {
    case language
    case level
    case ready
}

struct CSVReportBox: Identifiable, Equatable {
    let id = UUID()
    var report: CSVImportReport
}

struct PendingCSVImport: Identifiable {
    let id = UUID()
    var sourceURL: URL
    var csv: String
    var mode: CSVImportMode
}

struct PendingBackupRestore: Identifiable {
    let id = UUID()
    var archiveURL: URL
    var inspection: BackupInspectionReport
    var currentInspection: CurrentDatabaseInspection

    var wordIDsAddedByRestoreCount: Int {
        inspection.wordIDs.subtracting(currentInspection.wordIDs).count
    }

    var wordIDsRemovedByRestoreCount: Int {
        currentInspection.wordIDs.subtracting(inspection.wordIDs).count
    }

    var wordIDsSharedWithRestoreCount: Int {
        currentInspection.wordIDs.intersection(inspection.wordIDs).count
    }

    var sessionIDsAddedByRestoreCount: Int {
        inspection.sessionIDs.subtracting(currentInspection.sessionIDs).count
    }

    var sessionIDsRemovedByRestoreCount: Int {
        currentInspection.sessionIDs.subtracting(inspection.sessionIDs).count
    }

    var answerIDsAddedByRestoreCount: Int {
        inspection.answerIDs.subtracting(currentInspection.answerIDs).count
    }

    var answerIDsRemovedByRestoreCount: Int {
        currentInspection.answerIDs.subtracting(inspection.answerIDs).count
    }
}

struct CurrentDatabaseInspection {
    var wordCount: Int
    var sessionCount: Int
    var answerCount: Int
    var wordIDs: Set<UUID>
    var sessionIDs: Set<UUID>
    var answerIDs: Set<UUID>
}

struct BackupReportBox: Identifiable {
    let id = UUID()
    var preview: PendingBackupRestore?
    var restored: BackupRestoreReport?

    init(preview: PendingBackupRestore) {
        self.preview = preview
        self.restored = nil
    }

    init(restored: BackupRestoreReport) {
        self.preview = nil
        self.restored = restored
    }
}

struct CSVImportReportView: View {
    var report: CSVImportReport
    var pendingImport: PendingCSVImport?
    var onCancel: () -> Void
    var onConfirm: () -> Void

    private var canConfirm: Bool {
        report.dryRun && pendingImport != nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(report.dryRun ? L10n.text("csv.preview_title") : L10n.text("csv.import_report_title"))
                .font(.title2.bold())
            if let pendingImport {
                LabeledContent(L10n.text("field.file"), value: pendingImport.sourceURL.lastPathComponent)
                LabeledContent(L10n.text("field.mode"), value: pendingImport.mode.displayName)
            }
            Grid(alignment: .leading, horizontalSpacing: 20, verticalSpacing: 8) {
                GridRow { Text(L10n.text("metric.added")); Text("\(report.added)") }
                GridRow { Text(L10n.text("metric.updated")); Text("\(report.updated)") }
                GridRow { Text(L10n.text("metric.skipped")); Text("\(report.skipped)") }
                if let backupURL = report.backupURL {
                    GridRow { Text(L10n.text("settings.backups")); Text(backupURL.lastPathComponent) }
                }
            }
            if !report.warnings.isEmpty {
                Text(L10n.text("csv.warnings")).font(.headline)
                ForEach(report.warnings.indices, id: \.self) { index in
                    Text(report.warnings[index].message).foregroundStyle(.secondary)
                }
            }
            if !report.errors.isEmpty {
                Text(L10n.text("csv.errors")).font(.headline)
                Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 4) {
                    GridRow {
                        Text(L10n.text("field.field")).bold()
                        Text(L10n.text("field.reason")).bold()
                        Text(L10n.text("metric.count")).bold()
                    }
                    ForEach(errorGroups) { group in
                        GridRow {
                            Text(group.field)
                            Text(group.reason)
                            Text("\(group.count)")
                        }
                    }
                }
                #if os(iOS)
                List(report.errors.indices.map { ReportErrorRow(index: $0, error: report.errors[$0]) }) { row in
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(L10n.text("field.row")) \(row.error.rowNumber)")
                            .font(.headline)
                        if let field = row.error.field, !field.isEmpty {
                            Text("\(L10n.text("field.field")): \(field)")
                        }
                        if let value = row.error.value, !value.isEmpty {
                            Text("\(L10n.text("field.value")): \(value)")
                                .lineLimit(2)
                        }
                        Text(row.error.reason)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                }
                .frame(minHeight: 220)
                #else
                Table(report.errors.indices.map { ReportErrorRow(index: $0, error: report.errors[$0]) }) {
                    TableColumn(L10n.text("field.row")) { Text("\($0.error.rowNumber)") }
                    TableColumn(L10n.text("field.field")) { Text($0.error.field ?? "") }
                    TableColumn(L10n.text("field.value")) { Text($0.error.value ?? "") }
                    TableColumn(L10n.text("field.reason")) { Text($0.error.reason) }
                }
                .frame(minHeight: 220)
                #endif
            }
            Spacer()
            HStack {
                Spacer()
                Button(report.dryRun ? L10n.text("action.cancel") : L10n.text("action.close")) {
                    onCancel()
                }
                if canConfirm {
                    Button(L10n.text("csv.import_this_file"), systemImage: "square.and.arrow.down") {
                        onConfirm()
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!report.errors.isEmpty)
                }
            }
        }
        .padding(24)
        .kotobaCoreSheetFrame(minWidth: 620, minHeight: 320)
    }

    private var errorGroups: [CSVErrorGroup] {
        let grouped = Dictionary(grouping: report.errors) { error in
            "\(error.field ?? "row")|\(error.reason)"
        }
        return grouped.map { _, errors in
            let first = errors[0]
            return CSVErrorGroup(field: first.field ?? "row", reason: first.reason, count: errors.count)
        }
        .sorted {
            if $0.count != $1.count {
                return $0.count > $1.count
            }
            if $0.field != $1.field {
                return $0.field < $1.field
            }
            return $0.reason < $1.reason
        }
    }
}

private struct CSVErrorGroup: Identifiable {
    var field: String
    var reason: String
    var count: Int
    var id: String { "\(field)|\(reason)" }
}

struct BackupRestoreReportView: View {
    var box: BackupReportBox
    var onCancel: () -> Void
    var onConfirm: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let preview = box.preview {
                let metadata = preview.inspection.metadata
                Text(L10n.text("backup.restore_preview_title"))
                    .font(.title2.bold())
                LabeledContent(L10n.text("field.file"), value: preview.archiveURL.lastPathComponent)
                LabeledContent(L10n.text("field.created"), value: metadata.createdAt.formatted(date: .abbreviated, time: .standard))
                LabeledContent(L10n.text("backup.app_version"), value: metadata.appVersion)
                LabeledContent(L10n.text("backup.schema_version"), value: "\(metadata.schemaVersion)")
                LabeledContent(L10n.text("backup.format"), value: "\(metadata.backupFormatVersion)")
                Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 6) {
                    GridRow {
                        Text(L10n.text("backup.dataset")).bold()
                        Text(L10n.text("backup.current")).bold()
                        Text(L10n.text("settings.backups")).bold()
                    }
                    GridRow {
                        Text(L10n.text("dataset.words"))
                        Text("\(preview.currentInspection.wordCount)")
                        Text("\(preview.inspection.wordCount)")
                    }
                    GridRow {
                        Text(L10n.text("dataset.sessions"))
                        Text("\(preview.currentInspection.sessionCount)")
                        Text("\(preview.inspection.sessionCount)")
                    }
                    GridRow {
                        Text(L10n.text("dataset.answers"))
                        Text("\(preview.currentInspection.answerCount)")
                        Text("\(preview.inspection.answerCount)")
                    }
                }
                Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 6) {
                    GridRow {
                        Text(L10n.text("backup.restore_diff")).bold()
                        Text(L10n.text("metric.added")).bold()
                        Text(L10n.text("metric.removed")).bold()
                        Text(L10n.text("metric.shared")).bold()
                    }
                    GridRow {
                        Text(L10n.text("dataset.words"))
                        Text("\(preview.wordIDsAddedByRestoreCount)")
                        Text("\(preview.wordIDsRemovedByRestoreCount)")
                        Text("\(preview.wordIDsSharedWithRestoreCount)")
                    }
                    GridRow {
                        Text(L10n.text("dataset.sessions"))
                        Text("\(preview.sessionIDsAddedByRestoreCount)")
                        Text("\(preview.sessionIDsRemovedByRestoreCount)")
                        Text("-")
                    }
                    GridRow {
                        Text(L10n.text("dataset.answers"))
                        Text("\(preview.answerIDsAddedByRestoreCount)")
                        Text("\(preview.answerIDsRemovedByRestoreCount)")
                        Text("-")
                    }
                }
                LabeledContent(L10n.text("backup.datasets"), value: metadata.datasets.joined(separator: ", "))
                Text(L10n.text("backup.validation_passed"))
                    .foregroundStyle(.secondary)
                Spacer()
                HStack {
                    Spacer()
                    Button(L10n.text("action.cancel")) { onCancel() }
                    Button(L10n.text("backup.restore_this_backup"), systemImage: "externaldrive.badge.timemachine") {
                        onConfirm()
                    }
                    .buttonStyle(.borderedProminent)
                }
            } else if let restored = box.restored {
                Text(L10n.text("backup.restored_title"))
                    .font(.title2.bold())
                LabeledContent(L10n.text("backup.restored_schema"), value: "\(restored.restoredSchemaVersion)")
                LabeledContent(L10n.text("backup.restored_at"), value: restored.restoredAt.formatted(date: .abbreviated, time: .standard))
                LabeledContent(L10n.text("backup.safety_backup"), value: restored.safetyBackupURL.lastPathComponent)
                Text(L10n.text("backup.safety_backup_note"))
                    .foregroundStyle(.secondary)
                Spacer()
                HStack {
                    Spacer()
                    Button(L10n.text("action.close")) { onCancel() }
                }
            }
        }
        .padding(24)
        .kotobaCoreSheetFrame(minWidth: 620, minHeight: 320)
    }
}

private extension CSVImportMode {
    var displayName: String {
        switch self {
        case .userImport:
            L10n.text("csv.mode_user_import")
        case .fullRestore:
            L10n.text("csv.mode_full_restore")
        }
    }
}

struct ReportErrorRow: Identifiable {
    var index: Int
    var error: CSVImportError
    var id: Int { index }
}

struct SessionAnswersBox: Identifiable {
    let id = UUID()
    var session: StudySession
    var answers: [AnswerHistory]
}

struct SessionAnswersView: View {
    var box: SessionAnswersBox
    var words: [Word]
    @State private var query = ""
    @State private var mistakesOnly = false

    private var filteredAnswers: [AnswerHistory] {
        box.answers.filter { answer in
            if mistakesOnly, answer.isCorrect { return false }
            let word = words.first { $0.id == answer.wordID }
            let haystack = [
                word?.wordKanji,
                word?.wordHiragana,
                word?.translationRU,
                word?.translationEN,
                answer.selectedAnswer,
                answer.correctAnswer,
                answer.reviewRating?.rawValue
            ]
            .compactMap { $0 }
            .joined(separator: " ")
            .lowercased()
            let normalizedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            return normalizedQuery.isEmpty || haystack.contains(normalizedQuery)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(L10n.text("answers.title"))
                .font(.title2.bold())
            LabeledContent(L10n.text("answers.started"), value: box.session.startedAt.formatted(date: .abbreviated, time: .shortened))
            LabeledContent(L10n.text("answers.result"), value: "\(box.session.correctAnswers)/\(box.session.totalQuestions)")
            HStack {
                TextField(L10n.text("answers.search_placeholder"), text: $query)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityLabel(L10n.text("accessibility.answer_search"))
                Toggle(L10n.text("answers.mistakes"), isOn: $mistakesOnly)
            }
            if filteredAnswers.isEmpty {
                ContentUnavailableView(L10n.text("answers.empty"), systemImage: "list.bullet.clipboard")
            } else {
                #if os(iOS)
                List(filteredAnswers) { answer in
                    let word = words.first { $0.id == answer.wordID }
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(word?.wordKanji ?? answer.wordID.uuidString)
                                .font(.headline)
                            Spacer()
                            Label(answer.isCorrect ? L10n.text("result.correct") : L10n.text("result.wrong"), systemImage: answer.isCorrect ? "checkmark.circle.fill" : "xmark.circle.fill")
                                .foregroundStyle(answer.isCorrect ? .green : .red)
                        }
                        Text("\(L10n.text("answers.selected")): \(answer.selectedAnswer)")
                            .lineLimit(2)
                        Text("\(L10n.text("answers.correct_answer")): \(answer.correctAnswer)")
                            .lineLimit(2)
                        HStack {
                            Text(answer.reviewRating?.displayName ?? "")
                            Spacer()
                            Text(answer.answeredAt.formatted(date: .omitted, time: .shortened))
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                }
                .frame(minHeight: 280)
                #else
                Table(filteredAnswers) {
                    TableColumn(L10n.text("answers.card")) { answer in
                        let word = words.first { $0.id == answer.wordID }
                        Text(word?.wordKanji ?? answer.wordID.uuidString)
                    }
                    TableColumn(L10n.text("answers.selected"), value: \.selectedAnswer)
                    TableColumn(L10n.text("answers.correct_answer"), value: \.correctAnswer)
                    TableColumn(L10n.text("answers.result")) { answer in
                        Label(answer.isCorrect ? L10n.text("result.correct") : L10n.text("result.wrong"), systemImage: answer.isCorrect ? "checkmark.circle.fill" : "xmark.circle.fill")
                            .foregroundStyle(answer.isCorrect ? .green : .red)
                    }
                    TableColumn(L10n.text("answers.rating")) { answer in
                        Text(answer.reviewRating?.displayName ?? "")
                    }
                    TableColumn(L10n.text("answers.answered")) { answer in
                        Text(answer.answeredAt.formatted(date: .omitted, time: .shortened))
                    }
                }
                .frame(minHeight: 280)
                #endif
            }
        }
        .padding(24)
        .kotobaCoreSheetFrame(minWidth: 720, minHeight: 420)
    }
}

struct WordEditorView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var draft = WordDraft()
    var existingWord: Word?

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(existingWord == nil ? L10n.text("editor.new_card") : L10n.text("editor.edit_card"))
                .font(.title2.bold())
            if isBuiltinEdit {
                Text(L10n.text("editor.builtin_override_note"))
                    .foregroundStyle(.secondary)
            }
            Form {
                #if os(iOS)
                Section(L10n.text("editor.section_basic")) {
                    TextField(fieldLabels.japanese, text: $draft.kanji)
                        .disabled(isBuiltinEdit)
                    TextField(fieldLabels.reading, text: $draft.hiragana)
                    Text(fieldLabels.readingHint)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Section(L10n.text("editor.section_translations")) {
                    TextField(fieldLabels.translation, text: $draft.translation)
                    TextField(L10n.text("editor.translation_en"), text: $draft.translationEN)
                    TextField(fieldLabels.definition, text: $draft.definition)
                    TextField(L10n.text("editor.definition_en"), text: $draft.definitionEN)
                }
                Section(L10n.text("editor.section_examples")) {
                    TextField(L10n.text("editor.example_jp"), text: $draft.exampleJP)
                    TextField(L10n.text("editor.example_ru"), text: $draft.exampleRU)
                    TextField(L10n.text("editor.example_en"), text: $draft.exampleEN)
                }
                Section(L10n.text("editor.section_service")) {
                    Picker(L10n.text("field.level"), selection: $draft.level) {
                        ForEach(JLPTLevel.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    .disabled(isBuiltinEdit)
                    Picker(L10n.text("editor.part_of_speech"), selection: $draft.partOfSpeech) {
                        ForEach(PartOfSpeech.allCases, id: \.self) { Text($0.displayName).tag($0) }
                    }
                    Picker(L10n.text("editor.card_type"), selection: $draft.cardType) {
                        ForEach(CardType.allCases, id: \.self) { Text($0.displayName).tag($0) }
                    }
                    .disabled(isBuiltinEdit)
                }
                #else
                TextField(fieldLabels.japanese, text: $draft.kanji)
                    .disabled(isBuiltinEdit)
                TextField(fieldLabels.reading, text: $draft.hiragana)
                Text(fieldLabels.readingHint)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextField(fieldLabels.translation, text: $draft.translation)
                TextField(L10n.text("editor.translation_en"), text: $draft.translationEN)
                TextField(fieldLabels.definition, text: $draft.definition)
                TextField(L10n.text("editor.definition_en"), text: $draft.definitionEN)
                Picker(L10n.text("field.level"), selection: $draft.level) {
                    ForEach(JLPTLevel.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .disabled(isBuiltinEdit)
                Picker(L10n.text("editor.part_of_speech"), selection: $draft.partOfSpeech) {
                    ForEach(PartOfSpeech.allCases, id: \.self) { Text($0.displayName).tag($0) }
                }
                Picker(L10n.text("editor.card_type"), selection: $draft.cardType) {
                    ForEach(CardType.allCases, id: \.self) { Text($0.displayName).tag($0) }
                }
                .disabled(isBuiltinEdit)
                TextField(L10n.text("editor.example_jp"), text: $draft.exampleJP)
                TextField(L10n.text("editor.example_ru"), text: $draft.exampleRU)
                TextField(L10n.text("editor.example_en"), text: $draft.exampleEN)
                #endif
            }
            HStack {
                if isBuiltinEdit, model.overrides.contains(where: { $0.builtinWordID == existingWord?.id }) {
                    Button(L10n.text("editor.reset_override"), systemImage: "arrow.uturn.backward") {
                        if let existingWord {
                            model.resetOverride(for: existingWord)
                            dismiss()
                        }
                    }
                }
                Spacer()
                Button(L10n.text("action.cancel")) {
                    dismiss()
                }
                #if !os(iOS)
                .keyboardShortcut(.escape, modifiers: [])
                #endif
                Button(L10n.text("action.save")) {
                    model.saveWord(draft, existing: existingWord)
                }
                #if !os(iOS)
                .keyboardShortcut(.return, modifiers: [])
                #endif
            }
        }
        .padding(24)
        .kotobaCoreEditorFrame()
        .onAppear {
            guard let existingWord else { return }
            draft = WordDraft(word: existingWord)
        }
    }

    private var fieldLabels: CardFieldLabels {
        CardFieldLabels(cardType: draft.cardType)
    }

    private var isBuiltinEdit: Bool {
        existingWord?.source == .builtin
    }
}

private struct CardFieldLabels {
    var japanese: String
    var reading: String
    var translation: String
    var definition: String
    var readingHint: String

    init(cardType: CardType) {
        switch cardType {
        case .vocabulary:
            japanese = L10n.text("editor.word_kanji")
            reading = L10n.text("editor.hiragana_reading")
            translation = L10n.text("editor.translation_ru")
            definition = L10n.text("editor.definition_ru")
            readingHint = L10n.text("editor.hiragana_strict_hint")
        case .kanji:
            japanese = L10n.text("editor.kanji")
            reading = L10n.text("editor.kanji_readings")
            translation = L10n.text("editor.meaning_ru")
            definition = L10n.text("editor.kanji_note_ru")
            readingHint = L10n.text("editor.hiragana_strict_hint")
        case .grammar:
            japanese = L10n.text("editor.grammar_pattern")
            reading = L10n.text("editor.grammar_hint")
            translation = L10n.text("editor.meaning_ru")
            definition = L10n.text("editor.rule_ru")
            readingHint = L10n.text("editor.flexible_reading_hint")
        case .phrase:
            japanese = L10n.text("editor.phrase")
            reading = L10n.text("editor.phrase_hint")
            translation = L10n.text("editor.phrase_translation_ru")
            definition = L10n.text("editor.usage_note_ru")
            readingHint = L10n.text("editor.flexible_reading_hint")
        case .sentence:
            japanese = L10n.text("editor.sentence")
            reading = L10n.text("editor.sentence_hint")
            translation = L10n.text("editor.sentence_translation_ru")
            definition = L10n.text("editor.context_note_ru")
            readingHint = L10n.text("editor.flexible_reading_hint")
        }
    }
}
