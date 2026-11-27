import Foundation

public protocol SettingsRepository {
    func saveSettings(_ settings: AppSettings) throws
    func fetchSettings() throws -> AppSettings
    /// The read, transformation, and write must be one atomic operation.
    func updateSettingsAtomically(_ update: (AppSettings) throws -> AppSettings) throws -> AppSettings
}

public enum SettingsMutation {
    /// Saves the UI preference snapshot while retaining the latest persisted favorites.
    public static func savePreferences(_ snapshot: AppSettings, repository: any SettingsRepository) throws -> AppSettings {
        try repository.updateSettingsAtomically { current in
            var next = snapshot
            next.favoriteGrammarIDs = current.favoriteGrammarIDs
            return next
        }
    }

    /// Changes only the requested favorite on the latest persisted settings.
    public static func toggleGrammarFavorite(_ id: String, repository: any SettingsRepository) throws -> AppSettings {
        try repository.updateSettingsAtomically { current in
            var next = current
            if next.favoriteGrammarIDs.contains(id) {
                next.favoriteGrammarIDs.remove(id)
            } else {
                next.favoriteGrammarIDs.insert(id)
            }
            return next
        }
    }
}
